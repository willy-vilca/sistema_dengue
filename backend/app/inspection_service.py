"""Transactional field inspection workflow, permission checked and replay safe."""

from datetime import datetime
from uuid import NAMESPACE_URL, uuid5
from zoneinfo import ZoneInfo

from sqlalchemy import func, select
from sqlalchemy.orm import defer

from .audit import record
from .errors import fail
from .inspection_models import (
    OBSERVED_VISITS,
    OPEN_TASKS,
    OPEN_VISITS,
    VISIT_RESULTS,
    FollowUp,
    Inspection,
    InspectionEvent,
    InspectionResult,
)
from .models import Sector, User, utcnow
from .prevention_models import PointRevision, WaterPoint
from .prevention_schemas import ReviewInput
from .prevention_service import (
    get_point,
    request_hash,
    require_replay,
    review_home,
    sanitize_photo,
    save_point,
    snapshot,
    writable_home,
)
from .security import allowed_sector_ids
from .services import find, institution
from .territory_models import Property, PropertySpace
from .territory_service import (
    accessible_properties,
    authorized_property,
    institutional_date,
    lock_territory,
)


def today(db):
    return datetime.now(ZoneInfo(institution(db).timezone)).date()


def validate_date(db, value):
    if value < today(db):
        fail(422, "past_date", "Selecciona una fecha de agenda o plazo desde hoy.")


def require_admin(user):
    if user.role != "admin":
        fail(403, "admin_required", "Solo administración puede asignar actividades.")


def worker_for(db, home, worker_id):
    worker = find(db, User, worker_id)
    if (
        worker.role != "worker"
        or not worker.active
        or home.sector_id not in allowed_sector_ids(db, worker)
    ):
        fail(422, "invalid_worker", "Selecciona un trabajador activo asignado a este sector.")
    return worker


def visit_query(db, user):
    homes = accessible_properties(db, user).with_only_columns(Property.id)
    query = select(Inspection).where(Inspection.property_id.in_(homes))
    if user.role == "worker":
        query = query.where(Inspection.worker_id == user.id)
    return query


def task_query(db, user):
    homes = accessible_properties(db, user).with_only_columns(Property.id)
    query = select(FollowUp).where(FollowUp.property_id.in_(homes))
    if user.role == "worker":
        query = query.where(FollowUp.worker_id == user.id)
    return query


def get_visit(db, user, visit_id):
    value = db.scalar(visit_query(db, user).where(Inspection.id == visit_id))
    if value is None:
        fail(404, "not_found", "No se encontró la visita.")
    return value


def get_task(db, user, task_id):
    value = db.scalar(task_query(db, user).where(FollowUp.id == task_id))
    if value is None:
        fail(404, "not_found", "No se encontró el seguimiento.")
    return value


def require_worker(db, user, home, worker_id):
    if (
        user.role != "worker"
        or user.id != worker_id
        or home.sector_id not in allowed_sector_ids(db, user)
    ):
        fail(
            403,
            "assigned_worker_required",
            "Solo el trabajador asignado puede efectuar esta actividad.",
        )


def check_version(value, payload):
    if value.version != payload.version:
        fail(409, "stale_version", "El registro cambió. Actualiza antes de guardar.")


def visit_snapshot(visit):
    return {
        "status": visit.status,
        "version": visit.version,
        "worker_id": visit.worker_id,
        "schedule_date": visit.schedule_date.isoformat(),
    }


def task_snapshot(task):
    return {
        "status": task.status,
        "version": task.version,
        "worker_id": task.worker_id,
        "due_date": task.due_date.isoformat(),
        "followup_visit_id": task.followup_visit_id,
    }


def replay(db, user, payload, target):
    fingerprint = request_hash(payload, target)
    event = db.scalar(
        select(InspectionEvent)
        .options(defer(InspectionEvent.photo))
        .where(
            InspectionEvent.actor_id == user.id,
            InspectionEvent.request_id == str(payload.request_id),
        )
    )
    if event:
        require_replay(event, fingerprint)
    return event, fingerprint


def log_event(
    db,
    user,
    visit,
    payload,
    fingerprint,
    kind,
    after,
    *,
    before=None,
    note="",
    photo=None,
    task=None,
    result=None,
):
    image, image_type = sanitize_photo(photo)
    event = InspectionEvent(
        inspection_id=visit.id,
        followup_id=task.id if task else None,
        result_id=result.id if result else None,
        actor_id=user.id,
        actor_role=user.role,
        request_id=str(payload.request_id),
        request_hash=fingerprint,
        kind=kind,
        before=before,
        after=after,
        note=note,
        photo=image,
        photo_type=image_type,
    )
    db.add(event)
    record(
        db,
        user,
        "inspection." + kind,
        "property",
        visit.property_id,
        before=before,
        after={"visit_id": visit.id, "task_id": task.id if task else None, **after},
    )
    return event


def new_visit(db, user, home, worker_id, schedule_date, note="", parent_id=None):
    validate_date(db, schedule_date)
    worker_for(db, home, worker_id)
    if db.scalar(
        select(Inspection.id)
        .where(Inspection.property_id == home.id, Inspection.status.in_(OPEN_VISITS))
        .limit(1)
    ):
        fail(409, "visit_pending", "Ya existe una visita pendiente o en curso para este inmueble.")
    visit = Inspection(
        property_id=home.id,
        sector_id=home.sector_id,
        worker_id=worker_id,
        schedule_date=schedule_date,
        note=note,
        parent_id=parent_id,
        created_by=user.id,
    )
    db.add(visit)
    db.flush()
    return visit


def create_visit(db, user, payload):
    require_admin(user)
    home = writable_home(db, user, payload.property_id)
    prior, fingerprint = replay(db, user, payload, "visit:create:" + home.id)
    if prior:
        return get_visit(db, user, prior.inspection_id)
    visit = new_visit(db, user, home, payload.worker_id, payload.schedule_date, payload.note)
    log_event(
        db, user, visit, payload, fingerprint, "assigned", visit_snapshot(visit), note=payload.note
    )
    return visit


def assign_visit(db, user, visit_id, payload):
    require_admin(user)
    lock_territory(db)
    visit = get_visit(db, user, visit_id)
    home = writable_home(db, user, visit.property_id)
    prior, fingerprint = replay(db, user, payload, "visit:assign:" + visit_id)
    if prior:
        return visit
    check_version(visit, payload)
    if visit.status not in OPEN_VISITS:
        fail(409, "visit_finished", "No se reasigna una visita finalizada. Programa una nueva.")
    validate_date(db, payload.schedule_date)
    worker_for(db, home, payload.worker_id)
    before = visit_snapshot(visit)
    visit.worker_id, visit.schedule_date = payload.worker_id, payload.schedule_date
    visit.sector_id = home.sector_id
    visit.version += 1
    log_event(
        db,
        user,
        visit,
        payload,
        fingerprint,
        "reassigned",
        visit_snapshot(visit),
        before=before,
        note=payload.note,
    )
    return visit


def start_visit(db, user, visit_id, payload):
    lock_territory(db)
    visit = get_visit(db, user, visit_id)
    home = writable_home(db, user, visit.property_id)
    require_worker(db, user, home, visit.worker_id)
    prior, fingerprint = replay(db, user, payload, "visit:start:" + visit_id)
    if prior:
        return visit
    check_version(visit, payload)
    if visit.status != "scheduled":
        fail(409, "invalid_transition", "Solo una visita programada puede iniciarse.")
    before = visit_snapshot(visit)
    visit.status, visit.started_by, visit.started_at = "in_progress", user.id, utcnow()
    visit.version += 1
    log_event(
        db, user, visit, payload, fingerprint, "started", visit_snapshot(visit), before=before
    )
    return visit


def observation(db, user, visit_id, payload):
    lock_territory(db)
    visit = get_visit(db, user, visit_id)
    home = writable_home(db, user, visit.property_id)
    require_worker(db, user, home, visit.worker_id)
    prior, fingerprint = replay(db, user, payload, "visit:observe:" + visit_id)
    if prior:
        return visit
    check_version(visit, payload)
    if visit.status != "in_progress":
        fail(409, "visit_not_started", "Inicia la visita antes de registrar resultados.")
    point = get_point(db, home, payload.point_id) if payload.point_id else None
    if point and point.version != payload.point_version:
        fail(409, "stale_version", "El punto cambió. Actualiza el inventario.")
    if point and point.status == "eliminated":
        fail(409, "removed_point", "El punto ya fue eliminado.")
    declared = snapshot(point) if point else None
    if payload.point:
        if db.scalar(
            select(PointRevision.id).where(
                PointRevision.actor_id == user.id,
                PointRevision.request_id == str(payload.point.request_id),
            )
        ):
            fail(409, "request_conflict", "El identificador del cambio ya se utilizó.")
        point = save_point(db, user, home.id, payload.point, payload.point_id)
    if db.scalar(
        select(InspectionResult.id).where(
            InspectionResult.inspection_id == visit.id,
            InspectionResult.point_id == point.id,
            InspectionResult.point_version == point.version,
        )
    ):
        fail(409, "already_observed", "Esta versión del punto ya fue revisada en la visita.")
    result = InspectionResult(
        inspection_id=visit.id,
        point_id=point.id,
        point_version=point.version,
        actor_id=user.id,
        declared=declared,
        observed=snapshot(point),
        note=payload.note or (payload.point.action_note if payload.point else ""),
    )
    db.add(result)
    db.flush()
    before = visit_snapshot(visit)
    visit.version += 1
    log_event(
        db,
        user,
        visit,
        payload,
        fingerprint,
        "point_observed",
        {**visit_snapshot(visit), "point_id": point.id, "point_version": point.version},
        before=before,
        note=result.note,
        photo=payload.photo,
        result=result,
    )
    return visit


def finish_visit(db, user, visit_id, payload):
    lock_territory(db)
    visit = get_visit(db, user, visit_id)
    home = writable_home(db, user, visit.property_id)
    require_worker(db, user, home, visit.worker_id)
    prior, fingerprint = replay(db, user, payload, "visit:finish:" + visit_id)
    if prior:
        return visit
    check_version(visit, payload)
    if visit.status != "in_progress":
        fail(409, "invalid_transition", "Solo se finaliza una visita en curso.")
    if payload.status != "completed" and not payload.note:
        fail(422, "reason_required", "Indica el motivo del resultado de visita.")
    if payload.status in ("partial", "rescheduled") and not payload.next_date:
        fail(422, "schedule_required", "Indica la fecha de la nueva visita.")
    if payload.next_date:
        validate_date(db, payload.next_date)
    spaces = list(
        db.scalars(
            select(PropertySpace).where(
                PropertySpace.property_id == home.id, PropertySpace.active.is_(True)
            )
        )
    )
    selected = set(payload.space_ids)
    available = {s.id for s in spaces}
    if not selected <= available or len(selected) != len(payload.space_ids):
        fail(422, "invalid_spaces", "Selecciona únicamente espacios activos de este inmueble.")
    results = list(
        db.scalars(select(InspectionResult).where(InspectionResult.inspection_id == visit.id))
    )
    if payload.status not in OBSERVED_VISITS:
        if (
            results
            or selected
            or db.scalar(select(FollowUp.id).where(FollowUp.inspection_id == visit.id).limit(1))
        ):
            fail(
                409,
                "observations_exist",
                "Si hubo inspección o hallazgos, registra una visita parcial.",
            )
    if payload.status == "completed":
        active = list(
            db.scalars(
                select(WaterPoint).where(
                    WaterPoint.property_id == home.id, WaterPoint.status != "eliminated"
                )
            )
        )
        observed = {(r.point_id, r.point_version) for r in results}
        if (
            not available
            or selected != available
            or any((p.id, p.version) not in observed for p in active)
        ):
            fail(
                422,
                "incomplete_inspection",
                "Confirma todos los espacios y revisa cada punto en su versión actual.",
            )
    before = visit_snapshot(visit)
    visit.spaces = [
        {"id": s.id, "name": s.name, "floor": s.floor} for s in spaces if s.id in selected
    ]
    visit.status, visit.finished_at, visit.finished_by = payload.status, utcnow(), user.id
    visit.note = payload.note
    visit.version += 1
    db.flush()
    review = None
    if visit.status == "completed":
        # The complete visit has checked every active space and current point version.
        # Renew the preventive review in the same transaction, without changing point states.
        review = review_home(
            db,
            user,
            home.id,
            ReviewInput(
                request_id=uuid5(NAMESPACE_URL, f"dengue360:inspection-review:{visit.id}"),
                inventory_revision=home.prevention_revision,
                space_ids=sorted(selected),
                no_points=not active,
            ),
            inspection_id=visit.id,
            reviewed_at=visit.finished_at,
        )
    next_visit = None
    if payload.next_date:
        next_visit = new_visit(
            db,
            user,
            home,
            visit.worker_id,
            payload.next_date,
            "Visita posterior programada",
            parent_id=visit.id,
        )
    log_event(
        db,
        user,
        visit,
        payload,
        fingerprint,
        "finished",
        {
            **visit_snapshot(visit),
            "next_visit_id": next_visit.id if next_visit else None,
            **({"home_review_id": review.id} if review else {}),
        },
        before=before,
        note=payload.note,
        photo=payload.photo,
    )
    return visit


def create_task(db, user, visit_id, payload):
    lock_territory(db)
    visit = get_visit(db, user, visit_id)
    home = writable_home(db, user, visit.property_id)
    require_worker(db, user, home, visit.worker_id)
    prior, fingerprint = replay(db, user, payload, "task:create:" + visit_id)
    if prior:
        return get_task(db, user, prior.followup_id)
    check_version(visit, payload)
    if visit.status not in ("in_progress", *OBSERVED_VISITS):
        fail(409, "invalid_visit", "Registra hallazgos de una visita iniciada o inspeccionada.")
    validate_date(db, payload.due_date)
    if payload.point_id:
        get_point(db, home, payload.point_id)
    task = FollowUp(
        inspection_id=visit.id,
        property_id=home.id,
        point_id=payload.point_id,
        worker_id=visit.worker_id,
        finding=payload.finding,
        recommendation=payload.recommendation,
        responsibility=payload.responsibility,
        due_date=payload.due_date,
        created_by=user.id,
    )
    db.add(task)
    db.flush()
    visit.version += 1
    log_event(
        db,
        user,
        visit,
        payload,
        fingerprint,
        "task_created",
        task_snapshot(task),
        note=payload.finding,
        photo=payload.photo,
        task=task,
    )
    return task


def change_task(db, user, task_id, payload):
    lock_territory(db)
    task = get_task(db, user, task_id)
    home = writable_home(db, user, task.property_id)
    visit = find(db, Inspection, task.inspection_id)
    prior, fingerprint = replay(db, user, payload, "task:change:" + task_id)
    if prior:
        return task
    check_version(task, payload)
    if visit.status not in OBSERVED_VISITS:
        fail(
            409,
            "visit_pending",
            "Finaliza la visita inspeccionada antes de atender el seguimiento.",
        )
    if payload.status == "done":
        if task.responsibility == "household" and user.role != "citizen":
            fail(403, "household_required", "La corrección corresponde al hogar vinculado.")
        if task.responsibility == "worker":
            require_worker(db, user, home, task.worker_id)
        valid = task.status in ("pending", "reopened")
    else:
        require_worker(db, user, home, task.worker_id)
        valid = (
            task.status == "done"
            if payload.status == "verified"
            else task.status in ("done", "verified")
        )
    if not valid:
        fail(409, "invalid_transition", "No es posible realizar esta transición del seguimiento.")
    if payload.next_date and payload.status != "reopened":
        fail(422, "invalid_schedule", "Programa una nueva visita al reabrir el seguimiento.")
    before = task_snapshot(task)
    if payload.next_date:
        next_visit = new_visit(
            db,
            user,
            home,
            task.worker_id,
            payload.next_date,
            "Seguimiento reabierto",
            parent_id=visit.id,
        )
        task.followup_visit_id = next_visit.id
    task.status = payload.status
    task.version += 1
    log_event(
        db,
        user,
        visit,
        payload,
        fingerprint,
        "task_" + payload.status,
        task_snapshot(task),
        before=before,
        note=payload.note,
        photo=payload.photo,
        task=task,
    )
    return task


def assign_task(db, user, task_id, payload):
    require_admin(user)
    lock_territory(db)
    task = get_task(db, user, task_id)
    home = writable_home(db, user, task.property_id)
    prior, fingerprint = replay(db, user, payload, "task:assign:" + task_id)
    if prior:
        return task
    check_version(task, payload)
    if task.status not in OPEN_TASKS:
        fail(409, "task_finished", "Reabre el seguimiento antes de reasignarlo.")
    worker_for(db, home, payload.worker_id)
    validate_date(db, payload.due_date)
    before = task_snapshot(task)
    task.worker_id, task.due_date = payload.worker_id, payload.due_date
    task.version += 1
    log_event(
        db,
        user,
        find(db, Inspection, task.inspection_id),
        payload,
        fingerprint,
        "task_reassigned",
        task_snapshot(task),
        before=before,
        note=payload.note,
        task=task,
    )
    return task


def worker_options(db, user, property_id):
    require_admin(user)
    home = authorized_property(db, user, property_id)
    return [
        {"id": w.id, "name": w.name}
        for w in db.scalars(
            select(User).where(User.role == "worker", User.active.is_(True)).order_by(User.name)
        )
        if home.sector_id in allowed_sector_ids(db, w)
    ]


def visit_view(db, user, visit):
    home = find(db, Property, visit.property_id)
    zone = institution(db).timezone
    return {
        "id": visit.id,
        "property_id": home.id,
        "code": home.code,
        "address": home.address,
        "sector_id": visit.sector_id,
        "sector": find(db, Sector, visit.sector_id).name,
        "worker": find(db, User, visit.worker_id).name,
        "parent_id": visit.parent_id,
        "created_by": find(db, User, visit.created_by).name,
        "created_at_local": institutional_date(visit.created_at, zone),
        **visit_snapshot(visit),
        "note": visit.note,
        "spaces": visit.spaces,
        "started_at_local": institutional_date(visit.started_at, zone)
        if visit.started_at
        else None,
        "finished_at_local": institutional_date(visit.finished_at, zone)
        if visit.finished_at
        else None,
        "started_by": find(db, User, visit.started_by).name if visit.started_by else None,
        "finished_by": find(db, User, visit.finished_by).name if visit.finished_by else None,
        "can_work": user.role == "worker"
        and user.id == visit.worker_id
        and home.status == "active",
        "property_active": home.status == "active",
    }


def task_view(db, user, task):
    home = find(db, Property, task.property_id)
    visit = find(db, Inspection, task.inspection_id)
    return {
        "id": task.id,
        "inspection_id": visit.id,
        "property_id": task.property_id,
        "code": home.code,
        "address": home.address,
        "point_id": task.point_id,
        "point": get_point(db, home, task.point_id).name if task.point_id else None,
        "finding": task.finding,
        "recommendation": task.recommendation,
        "responsibility": task.responsibility,
        "worker": find(db, User, task.worker_id).name,
        **task_snapshot(task),
        "visit_finished": visit.status in OBSERVED_VISITS,
        "overdue": task.status in ("pending", "reopened") and task.due_date < today(db),
        "can_report": home.status == "active"
        and visit.status in OBSERVED_VISITS
        and (
            user.role == "citizen"
            and task.responsibility == "household"
            or user.role == "worker"
            and user.id == task.worker_id
            and task.responsibility == "worker"
        ),
        "can_verify": home.status == "active"
        and user.role == "worker"
        and user.id == task.worker_id,
    }


def result_views(db, visit):
    zone = institution(db).timezone
    return [
        {
            "id": r.id,
            "point_id": r.point_id,
            "point_version": r.point_version,
            "declared": r.declared,
            "observed": r.observed,
            "note": r.note,
            "actor": find(db, User, r.actor_id).name,
            "occurred_at_local": institutional_date(r.occurred_at, zone),
        }
        for r in db.scalars(
            select(InspectionResult)
            .where(InspectionResult.inspection_id == visit.id)
            .order_by(InspectionResult.occurred_at.desc(), InspectionResult.id)
        )
    ]


def event_views(db, query, offset, limit):
    zone = institution(db).timezone
    rows = db.execute(
        query.with_only_columns(InspectionEvent, User.name, InspectionEvent.photo.is_not(None))
        .options(defer(InspectionEvent.photo))
        .join(User, User.id == InspectionEvent.actor_id)
        .order_by(InspectionEvent.occurred_at.desc(), InspectionEvent.id)
        .offset(offset)
        .limit(limit)
    )
    return [
        {
            "id": e.id,
            "kind": e.kind,
            "actor": name,
            "role": e.actor_role,
            "note": e.note,
            "before": e.before,
            "after": e.after,
            "result_id": e.result_id,
            "has_photo": has_photo,
            "occurred_at_local": institutional_date(e.occurred_at, zone),
        }
        for e, name, has_photo in rows
    ]


def filter_visits(
    db,
    user,
    *,
    property_id=None,
    sector_id=None,
    worker_id=None,
    status=None,
    search=None,
    date_from=None,
    date_to=None,
):
    query = visit_query(db, user)
    for key, value in [("property_id", property_id), ("sector_id", sector_id), ("status", status)]:
        if value:
            query = query.where(getattr(Inspection, key) == value)
    if worker_id:
        require_admin(user)
        acted = select(InspectionEvent.inspection_id).where(InspectionEvent.actor_id == worker_id)
        query = query.where((Inspection.worker_id == worker_id) | Inspection.id.in_(acted))
    if search and search.strip():
        match = search.strip()
        query = query.where(
            Inspection.property_id.in_(
                select(Property.id).where(
                    Property.code.icontains(match, autoescape=True)
                    | Property.address.icontains(match, autoescape=True)
                )
            )
        )
    if date_from:
        query = query.where(Inspection.schedule_date >= date_from)
    if date_to:
        query = query.where(Inspection.schedule_date <= date_to)
    return query


def panel(db, user):
    query = visit_query(db, user).subquery()
    counts = dict(db.execute(select(query.c.status, func.count()).group_by(query.c.status)).all())
    tasks = task_query(db, user).subquery()
    task_counts = dict(
        db.execute(select(tasks.c.status, func.count()).group_by(tasks.c.status)).all()
    )
    homes = list(db.scalars(accessible_properties(db, user).where(Property.status == "active")))
    from .prevention_metrics import summaries

    states = summaries(db, homes, institution(db).review_days)
    return {
        "visits": {s: counts.get(s, 0) for s in (*OPEN_VISITS, *VISIT_RESULTS)},
        "tasks": {s: task_counts.get(s, 0) for s in ("pending", "done", "verified", "reopened")},
        "expired_reviews": sum(1 for s in states.values() if s["review_expired"]),
        "pending_homes": sum(1 for s in states.values() if not s["evaluated"]),
        "sectors": len({h.sector_id for h in homes}),
    }


def alert_messages(db, user, home):
    visits = list(
        db.scalars(
            visit_query(db, user)
            .where(Inspection.property_id == home.id, Inspection.status.in_(OPEN_VISITS))
            .order_by(Inspection.schedule_date)
            .limit(5)
        )
    )
    tasks = list(
        db.scalars(
            task_query(db, user)
            .where(FollowUp.property_id == home.id, FollowUp.status.in_(OPEN_TASKS))
            .order_by(FollowUp.due_date)
            .limit(20)
        )
    )
    messages = [
        f"Visita {v.schedule_date:%d/%m/%Y}: {'en curso' if v.status == 'in_progress' else 'programada'}."
        for v in visits
    ]
    if tasks:
        messages.append(
            "Hay seguimientos pendientes de atención o verificación. Consulta Inspecciones y seguimientos."
        )
    return messages


def inspection_markers(db, user, sector_ids, date_from=None, date_to=None):
    if user.role == "citizen":
        fail(403, "forbidden_layer", "La capa de visitas es de uso operativo.")
    query = (
        visit_query(db, user)
        .join(Property, Property.id == Inspection.property_id)
        .where(Property.status == "active", Property.sector_id.in_(sector_ids))
    )
    if date_from:
        query = query.where(Inspection.schedule_date >= date_from)
    if date_to:
        query = query.where(Inspection.schedule_date <= date_to)
    visits = db.scalars(
        query.order_by(
            Inspection.schedule_date.desc(), Inspection.created_at.desc(), Inspection.id
        ).limit(2000)
    )
    markers = {}
    for visit in visits:
        home = find(db, Property, visit.property_id)
        old = markers.get(home.id)
        if old and (old["inspection_status"] in OPEN_VISITS or visit.status not in OPEN_VISITS):
            continue
        markers[home.id] = {
            "id": home.id,
            "latitude": home.latitude,
            "longitude": home.longitude,
            "code": home.code,
            "sector_id": home.sector_id,
            "kind": "authorized",
            "inspection_status": visit.status,
        }
    return list(markers.values())
