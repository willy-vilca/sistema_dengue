"""Commands for campaign planning and interventions. No writes to prevention or cases."""

from sqlalchemy import delete, select

from . import campaign_access as access
from .campaign_models import (
    OPEN_CAMPAIGNS,
    Campaign,
    CampaignAssignment,
    CampaignRound,
    CampaignSector,
    CampaignTarget,
    CampaignTask,
)
from .errors import fail
from .geometry import contains
from .inspection_service import check_version, require_admin, today
from .models import Sector, User, utcnow
from .security import allowed_sector_ids
from .territory_models import Property
from .territory_service import lock_territory


def planning_command(db, user, campaign_id, payload, kind):
    require_admin(user)
    lock_territory(db)
    campaign = access.get_campaign(db, user, campaign_id)
    event, fingerprint = access.replay(db, user, payload, kind + campaign_id)
    if event:
        return campaign, fingerprint, True
    check_version(campaign, payload)
    if campaign.status not in OPEN_CAMPAIGNS:
        fail(409, "campaign_closed", "La campaña está cerrada.")
    return campaign, fingerprint, False


def validate_sectors(db, sector_ids):
    if set(
        db.scalars(select(Sector.id).where(Sector.id.in_(sector_ids), Sector.active.is_(True)))
    ) != set(sector_ids):
        fail(422, "invalid_sector", "Selecciona sectores activos.")


def set_fields(campaign, payload):
    for field in (
        "name",
        "reason",
        "description",
        "notes",
        "announcement",
        "start_date",
        "end_date",
    ):
        setattr(campaign, field, getattr(payload, field))


def plan_snapshot(db, campaign):
    db.flush()
    return {
        **access.campaign_snapshot(campaign),
        "reason": campaign.reason,
        "description": campaign.description,
        "notes": campaign.notes,
        "announcement": campaign.announcement,
        "sector_ids": access.campaign_sectors(db, campaign),
        "rounds": [
            {
                "id": r.id,
                "name": r.name,
                "number": r.number,
                "schedule_date": r.schedule_date.isoformat(),
            }
            for r in access.rounds_for(db, campaign)
        ],
    }


def create(db, user, payload):
    require_admin(user)
    lock_territory(db)
    event, fingerprint = access.replay(db, user, payload, "create")
    if event:
        return access.get_campaign(db, user, event.campaign_id)
    validate_sectors(db, payload.sector_ids)
    campaign = Campaign(created_by=user.id)
    set_fields(campaign, payload)
    db.add(campaign)
    db.flush()
    db.add_all([CampaignSector(campaign_id=campaign.id, sector_id=s) for s in payload.sector_ids])
    for number, fields in enumerate(payload.rounds, 1):
        db.add(
            CampaignRound(
                campaign_id=campaign.id,
                number=number,
                name=fields.name,
                schedule_date=fields.schedule_date,
            )
        )
    access.log_event(
        db, user, campaign, payload, fingerprint, "create", plan_snapshot(db, campaign)
    )
    return campaign


def edit(db, user, campaign_id, payload):
    campaign, fingerprint, repeated = planning_command(db, user, campaign_id, payload, "edit")
    if repeated:
        return campaign
    if campaign.status != "draft":
        fail(409, "draft_required", "Edita la planificación antes de programar.")
    validate_sectors(db, payload.sector_ids)
    targets = access.target_rows(db, campaign, active=False)
    rounds = access.rounds_for(db, campaign)
    if targets and (
        len(payload.rounds) != len(rounds)
        or not {t.sector_id for t in targets}.issubset(payload.sector_ids)
    ):
        fail(
            409,
            "roster_defined",
            "Con padrón definido conserva las rondas y sectores; puedes editar sus fechas y nombres.",
        )
    before = plan_snapshot(db, campaign)
    set_fields(campaign, payload)
    db.execute(delete(CampaignSector).where(CampaignSector.campaign_id == campaign.id))
    db.add_all([CampaignSector(campaign_id=campaign.id, sector_id=s) for s in payload.sector_ids])
    for index, fields in enumerate(payload.rounds):
        if index < len(rounds):
            rounds[index].name, rounds[index].schedule_date = fields.name, fields.schedule_date
        else:
            db.add(
                CampaignRound(
                    campaign_id=campaign.id,
                    number=index + 1,
                    name=fields.name,
                    schedule_date=fields.schedule_date,
                )
            )
    for row in rounds[len(payload.rounds) :]:
        db.delete(row)
    campaign.version += 1
    access.log_event(
        db,
        user,
        campaign,
        payload,
        fingerprint,
        "edit",
        plan_snapshot(db, campaign),
        before=before,
    )
    return campaign


def select_homes(db, campaign, payload):
    sectors = set(access.campaign_sectors(db, campaign))
    requested = set(payload.sector_ids) or sectors
    if not requested.issubset(sectors):
        fail(422, "outside_campaign", "Selecciona sectores de esta campaña.")
    validate_sectors(db, requested)
    query = select(Property).where(Property.status == "active", Property.sector_id.in_(requested))
    if payload.mode == "individual":
        query = query.where(Property.id.in_(payload.property_ids))
    homes = list(db.scalars(query))
    if payload.mode == "individual" and {h.id for h in homes} != set(payload.property_ids):
        fail(
            422, "invalid_target", "Hay inmuebles inactivos o fuera de los sectores de la campaña."
        )
    if payload.mode == "perimeter":
        homes = [h for h in homes if contains(payload.boundary, h.latitude, h.longitude)]
    return homes


def change_targets(db, user, campaign_id, payload):
    campaign, fingerprint, repeated = planning_command(db, user, campaign_id, payload, "targets")
    if repeated:
        return campaign
    existing = {t.property_id: t for t in access.target_rows(db, campaign, active=False)}
    rounds = access.rounds_for(db, campaign)
    changed = []
    if payload.mode == "remove":
        for property_id in set(payload.property_ids):
            target = existing.get(property_id)
            if not target or not target.active:
                fail(422, "invalid_target", "Selecciona objetivos activos.")
            if db.scalar(
                select(CampaignTask.id)
                .where(CampaignTask.target_id == target.id, CampaignTask.status == "performed")
                .limit(1)
            ):
                fail(409, "performed_target", "No se retira una vivienda con intervención válida.")
            target.active = False
            for task in db.scalars(select(CampaignTask).where(CampaignTask.target_id == target.id)):
                task.version += 1
            changed.append(property_id)
    else:
        for home in select_homes(db, campaign, payload):
            target = existing.get(home.id)
            if target:
                if target.active:
                    continue
                if target.sector_id != home.sector_id:
                    fail(
                        409,
                        "relocated_target",
                        "La vivienda cambió de sector; planifica otra campaña.",
                    )
                target.active = True
                target.address, target.latitude, target.longitude = (
                    home.address,
                    home.latitude,
                    home.longitude,
                )
                for task in db.scalars(
                    select(CampaignTask).where(CampaignTask.target_id == target.id)
                ):
                    task.version += 1
            else:
                target = CampaignTarget(
                    campaign_id=campaign.id,
                    property_id=home.id,
                    sector_id=home.sector_id,
                    address=home.address,
                    latitude=home.latitude,
                    longitude=home.longitude,
                )
                db.add(target)
                db.flush()
                db.add_all([CampaignTask(round_id=r.id, target_id=target.id) for r in rounds])
            changed.append(home.id)
    if not changed:
        fail(422, "empty_selection", "La selección no cambia el padrón.")
    campaign.version += 1
    access.log_event(
        db,
        user,
        campaign,
        payload,
        fingerprint,
        "targets",
        {
            "version": campaign.version,
            "mode": payload.mode,
            "property_ids": changed,
            "boundary": payload.boundary,
        },
        note=payload.reason,
    )
    return campaign


def assign(db, user, campaign_id, payload):
    campaign, fingerprint, repeated = planning_command(db, user, campaign_id, payload, "assign")
    if repeated:
        return campaign
    query = access.visible_tasks(db, user).where(
        CampaignTarget.campaign_id == campaign.id,
        CampaignTarget.active.is_(True),
        CampaignTask.status != "performed",
    )
    if payload.round_id:
        query = query.where(CampaignRound.id == payload.round_id)
    if payload.sector_id:
        query = query.where(CampaignTarget.sector_id == payload.sector_id)
    if payload.property_id:
        query = query.where(CampaignTarget.property_id == payload.property_id)
    rows = db.execute(query).all()
    if not rows:
        fail(422, "empty_selection", "No hay tareas pendientes en la selección.")
    workers = list(
        db.scalars(
            select(User).where(
                User.id.in_(payload.worker_ids), User.role == "worker", User.active.is_(True)
            )
        )
    )
    if len(workers) != len(payload.worker_ids):
        fail(422, "invalid_worker", "Selecciona trabajadores activos.")
    for worker in workers:
        sectors = set(allowed_sector_ids(db, worker))
        if any(
            t.sector_id not in sectors or h.sector_id != t.sector_id or h.status != "active"
            for _, t, _, h in rows
        ):
            fail(
                422,
                "invalid_worker",
                "Todos los responsables deben tener acceso a todas las viviendas seleccionadas.",
            )
    old = access.assignment_ids(db, [task.id for task, *_ in rows])
    for task, *_ in rows:
        db.execute(delete(CampaignAssignment).where(CampaignAssignment.task_id == task.id))
        db.add_all([CampaignAssignment(task_id=task.id, worker_id=w.id) for w in workers])
        task.version += 1
    campaign.version += 1
    access.log_event(
        db,
        user,
        campaign,
        payload,
        fingerprint,
        "assign",
        {"version": campaign.version, "task_ids": list(old), "worker_ids": payload.worker_ids},
        before={"assignments": old},
        note=payload.reason,
    )
    return campaign


def transition(db, user, campaign_id, payload):
    campaign, fingerprint, repeated = planning_command(db, user, campaign_id, payload, "transition")
    if repeated:
        return campaign
    allowed = {
        "draft": ("scheduled", "cancelled"),
        "scheduled": ("in_progress", "cancelled"),
        "in_progress": ("completed", "cancelled"),
    }
    if payload.status not in allowed[campaign.status]:
        fail(409, "invalid_transition", "La transición de campaña no está permitida.")
    tasks = db.execute(
        access.visible_tasks(db, user).where(
            CampaignTarget.campaign_id == campaign.id, CampaignTarget.active.is_(True)
        )
    ).all()
    unfinished = sum(t.status != "performed" for t, *_ in tasks)
    if payload.status == "scheduled":
        validate_sectors(db, access.campaign_sectors(db, campaign))
        if not tasks or not access.rounds_for(db, campaign) or campaign.end_date < today(db):
            fail(
                422,
                "invalid_plan",
                "Define objetivos, rondas y fechas vigentes antes de programar.",
            )
        if any(h.status != "active" or h.sector_id != t.sector_id for _, t, _, h in tasks):
            fail(409, "invalid_target", "Revisa las viviendas inactivas o trasladadas.")
    if (
        payload.status == "completed"
        and unfinished
        and (not payload.acknowledge_pending or len(payload.reason) < 2)
    ):
        fail(422, "pending_tasks", "Confirma el cierre con pendientes y registra el motivo.")
    if payload.status == "cancelled" and len(payload.reason) < 2:
        fail(422, "reason_required", "Indica el motivo de cancelación.")
    before = access.campaign_snapshot(campaign)
    campaign.status = payload.status
    campaign.version += 1
    access.log_event(
        db,
        user,
        campaign,
        payload,
        fingerprint,
        "transition",
        {**access.campaign_snapshot(campaign), "unfinished_tasks": unfinished},
        before=before,
        note=payload.reason,
    )
    return campaign


def record_result(db, user, task_id, payload, correction=False):
    lock_territory(db)
    task, target, round_, home = access.get_task(db, user, task_id)
    campaign = access.get_campaign(db, user, target.campaign_id)
    if (correction and user.role != "admin") or (not correction and user.role != "worker"):
        fail(403, "forbidden", "No tienes permiso para registrar esta operación.")
    event, fingerprint = access.replay(
        db, user, payload, ("correct" if correction else "result") + task_id
    )
    if event:
        return task
    check_version(task, payload)
    if campaign.status != "in_progress" or not target.active:
        fail(409, "campaign_not_running", "La tarea no pertenece a una campaña en ejecución.")
    workers = access.assignment_ids(db, [task.id])[task.id]
    before = access.task_snapshot(task, workers)
    if correction:
        if task.status == "pending":
            fail(409, "no_result", "No hay un resultado que corregir.")
        task.status, task.next_date, task.executor_id, task.executed_at = (
            "pending",
            None,
            None,
            None,
        )
        note, photo, kind = payload.reason, None, "correct"
    else:
        if (
            home.status != "active"
            or home.sector_id != target.sector_id
            or home.latitude != target.latitude
            or home.longitude != target.longitude
        ):
            fail(409, "target_changed", "La vivienda ya no está activa en el sector objetivo.")
        if task.status == "performed":
            fail(409, "already_performed", "La ronda ya está realizada en esta vivienda.")
        current_date = today(db)
        if current_date < round_.schedule_date or (
            task.next_date and current_date < task.next_date
        ):
            fail(422, "before_schedule", "La fecha de la jornada aún no ha llegado.")
        if payload.next_date and not current_date <= payload.next_date <= campaign.end_date:
            fail(
                422,
                "invalid_next_date",
                "La reprogramación debe estar entre hoy y el fin de la campaña.",
            )
        task.status, task.next_date = payload.status, payload.next_date
        task.executor_id = user.id if task.status == "performed" else None
        task.executed_at = utcnow() if task.status == "performed" else None
        note, photo, kind = payload.note, payload.photo, "result"
    task.version += 1
    # Also invalidate any stale administrative plan or closure preview.
    campaign.version += 1
    access.log_event(
        db,
        user,
        campaign,
        payload,
        fingerprint,
        kind,
        access.task_snapshot(task, workers),
        before=before,
        note=note,
        task=task,
        photo=photo,
    )
    return task
