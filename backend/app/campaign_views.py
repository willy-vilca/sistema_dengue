"""Role-specific, bounded campaign read models and operational metrics."""

from collections import defaultdict

from sqlalchemy import func, select
from sqlalchemy.orm import defer

from . import campaign_access as access
from .campaign_models import (
    Campaign,
    CampaignEvent,
    CampaignRound,
    CampaignSector,
    CampaignTarget,
    CampaignTask,
)
from .errors import fail
from .inspection_service import today
from .models import Sector, User
from .services import institution
from .territory_models import Property
from .territory_service import accessible_properties, institutional_date


def round_view(round_):
    return {
        "id": round_.id,
        "number": round_.number,
        "name": round_.name,
        "schedule_date": round_.schedule_date,
    }


def campaign_header(db, user, campaign):
    sector_ids = access.campaign_sectors(db, campaign)
    if user.role == "citizen":
        own = set(db.scalars(accessible_properties(db, user).with_only_columns(Property.sector_id)))
        sector_ids = [s for s in sector_ids if s in own]
    elif user.role == "worker":
        sector_ids = list(
            set(
                db.scalars(
                    access.visible_tasks(db, user)
                    .where(CampaignTarget.campaign_id == campaign.id)
                    .with_only_columns(CampaignTarget.sector_id)
                )
            )
        )
    names = access.sector_names(db, sector_ids)
    result = {
        "id": campaign.id,
        "name": campaign.name,
        "status": campaign.status,
        "start_date": campaign.start_date,
        "end_date": campaign.end_date,
        "announcement": campaign.announcement,
        "sectors": [{"id": s, "name": names[s]} for s in sector_ids],
        "rounds": [round_view(r) for r in access.rounds_for(db, campaign)],
    }
    if user.role == "admin":
        result.update(
            reason=campaign.reason,
            description=campaign.description,
            notes=campaign.notes,
            version=campaign.version,
            created_at=campaign.created_at,
            created_by=campaign.created_by,
        )
    return result


def counts(rows):
    total = len(rows)
    done = sum(task.status == "performed" for task, *_ in rows)
    return {
        "total": total,
        "performed": done,
        "pending": total - done,
        "percent": round(100 * done / total, 1) if total else None,
    }


def detail(db, user, campaign):
    output = campaign_header(db, user, campaign)
    if user.role == "citizen":
        return output
    rows = db.execute(
        access.visible_tasks(db, user).where(
            CampaignTarget.campaign_id == campaign.id, CampaignTarget.active.is_(True)
        )
    ).all()
    grouped = defaultdict(list)
    for row in rows:
        grouped[row[1].id].append(row)
    complete = sum(all(t.status == "performed" for t, *_ in group) for group in grouped.values())
    output["progress"] = counts(rows)
    output["coverage"] = {
        "total": len(grouped),
        "complete": complete,
        "percent": round(100 * complete / len(grouped), 1) if grouped else None,
    }
    for item in output["rounds"]:
        item["progress"] = counts([r for r in rows if r[2].id == item["id"]])
    for item in output["sectors"]:
        item["progress"] = counts([r for r in rows if r[1].sector_id == item["id"]])
    if user.role == "admin":
        assigned = access.assignment_ids(db, [t.id for t, *_ in rows])
        all_ids = set(w for ids in assigned.values() for w in ids) | {
            t.executor_id for t, *_ in rows if t.executor_id
        }
        names = dict(db.execute(select(User.id, User.name).where(User.id.in_(all_ids))).all())
        output["workers"] = [
            {
                "id": worker,
                "name": names[worker],
                "assigned": counts([row for row in rows if worker in assigned[row[0].id]]),
                "executed": sum(t.executor_id == worker for t, *_ in rows),
            }
            for worker in sorted(all_ids, key=lambda w: names[w])
        ]
        output["unassigned"] = sum(not assigned[t.id] and t.status != "performed" for t, *_ in rows)
    return output


def task_views(db, user, rows, campaign):
    if user.role == "citizen":
        return [
            {
                "id": task.id,
                "code": home.code,
                "round_id": round_.id,
                "schedule_date": round_.schedule_date,
                "next_date": task.next_date,
                "status": task.status if target.active else "removed",
            }
            for task, target, round_, home in rows
        ]
    assigned = access.assignment_ids(db, [t.id for t, *_ in rows])
    user_ids = set(w for ids in assigned.values() for w in ids) | {
        t.executor_id for t, *_ in rows if t.executor_id
    }
    people = dict(db.execute(select(User.id, User.name).where(User.id.in_(user_ids))).all())
    names = access.sector_names(db, {t.sector_id for _, t, *_ in rows})
    zone = institution(db).timezone
    current_date = today(db)
    return [
        {
            "id": task.id,
            "property_id": home.id,
            "code": home.code,
            "address": target.address,
            "sector_id": target.sector_id,
            "sector": names[target.sector_id],
            "latitude": target.latitude,
            "longitude": target.longitude,
            "round_id": round_.id,
            "round": round_.name,
            "schedule_date": round_.schedule_date,
            "status": task.status,
            "active": target.active,
            "version": task.version,
            "next_date": task.next_date,
            "assignees": [{"id": w, "name": people[w]} for w in assigned[task.id]],
            "executor": people.get(task.executor_id),
            "executed_at": task.executed_at,
            "executed_at_local": institutional_date(task.executed_at, zone)
            if task.executed_at
            else None,
            "not_yet_due": current_date < (task.next_date or round_.schedule_date),
            "can_record": user.role == "worker"
            and target.active
            and campaign.status == "in_progress"
            and home.status == "active"
            and home.sector_id == target.sector_id
            and home.latitude == target.latitude
            and home.longitude == target.longitude
            and task.status != "performed"
            and current_date >= (task.next_date or round_.schedule_date),
            "can_correct": user.role == "admin"
            and target.active
            and campaign.status == "in_progress"
            and task.status != "pending",
            "location_changed": home.sector_id != target.sector_id
            or home.status != "active"
            or home.latitude != target.latitude
            or home.longitude != target.longitude,
        }
        for task, target, round_, home in rows
    ]


def task_query(
    db,
    user,
    campaign,
    round_id=None,
    sector_id=None,
    status=None,
    worker_id=None,
    include_removed=False,
):
    query = access.visible_tasks(db, user).where(CampaignTarget.campaign_id == campaign.id)
    if user.role == "worker" or (user.role == "admin" and not include_removed):
        query = query.where(CampaignTarget.active.is_(True))
    if round_id:
        if not db.scalar(
            select(CampaignRound.id).where(
                CampaignRound.id == round_id, CampaignRound.campaign_id == campaign.id
            )
        ):
            fail(404, "not_found", "No se encontró la ronda.")
        query = query.where(CampaignRound.id == round_id)
    if sector_id:
        query = query.where(CampaignTarget.sector_id == sector_id)
    if status:
        query = query.where(CampaignTask.status == status)
    if worker_id:
        if user.role != "admin":
            fail(403, "forbidden", "Filtro reservado a administración.")
        from .campaign_models import CampaignAssignment

        query = query.where(
            CampaignTask.id.in_(
                select(CampaignAssignment.task_id).where(CampaignAssignment.worker_id == worker_id)
            )
        )
    return query


def map_data(db, user, campaign, round_id, sector_id, offset, limit):
    if user.role == "citizen":
        fail(403, "forbidden", "Consulta únicamente la agenda de tu vivienda.")
    query = task_query(db, user, campaign, round_id, sector_id)
    tasks = db.execute(query.order_by(CampaignTarget.id).offset(offset).limit(limit + 1)).all()
    items = task_views(db, user, tasks[:limit], campaign)
    markers = [
        {
            **{k: t[k] for k in ("id", "code", "latitude", "longitude")},
            "campaign_status": t["status"],
        }
        for t in items
    ]
    sectors = access.campaign_sectors(db, campaign)
    if user.role == "worker":
        sectors = list(set(db.scalars(query.with_only_columns(CampaignTarget.sector_id))))
    if sector_id:
        sectors = [s for s in sectors if s == sector_id]
    boundaries = [
        {"id": s.id, "name": s.name, "boundary": s.boundary}
        for s in db.scalars(select(Sector).where(Sector.id.in_(sectors)))
    ]
    # Separate, bounded preview of homes outside the frozen roster; admin only.
    if user.role == "admin":
        other = select(Property).where(
            Property.status == "active",
            Property.sector_id.in_(sectors),
            Property.id.not_in(
                select(CampaignTarget.property_id).where(
                    CampaignTarget.campaign_id == campaign.id, CampaignTarget.active.is_(True)
                )
            ),
        )
        outside = list(db.scalars(other.order_by(Property.id).offset(offset).limit(limit + 1)))
        markers += [
            {
                "id": None,
                "code": h.code,
                "latitude": h.latitude,
                "longitude": h.longitude,
                "campaign_status": "outside",
            }
            for h in outside[:limit]
        ]
    else:
        outside = []
    return {
        "markers": markers,
        "tasks": items,
        "sectors": boundaries,
        "has_more": len(tasks) > limit or len(outside) > limit,
    }


def history(db, query, offset, limit):
    events = list(
        db.scalars(
            query.options(defer(CampaignEvent.photo))
            .order_by(CampaignEvent.occurred_at.desc(), CampaignEvent.id)
            .offset(offset)
            .limit(limit)
        )
    )
    names = dict(
        db.execute(
            select(User.id, User.name).where(User.id.in_({e.actor_id for e in events}))
        ).all()
    )
    zone = institution(db).timezone
    return [
        {
            "id": e.id,
            "task_id": e.task_id,
            "kind": e.kind,
            "actor": names[e.actor_id],
            "actor_role": e.actor_role,
            "occurred_at": e.occurred_at,
            "occurred_at_local": institutional_date(e.occurred_at, zone),
            "before": e.before,
            "after": e.after,
            "note": e.note,
            "has_photo": e.photo_type is not None,
        }
        for e in events
    ]


def pending_tasks(db, user):
    query = (
        access.visible_tasks(db, user)
        .where(
            CampaignTarget.active.is_(True),
            Campaign.status.in_(("scheduled", "in_progress")),
            CampaignTask.status != "performed",
        )
        .subquery()
    )
    return db.scalar(select(func.count()).select_from(query))


def alerts_for_home(db, user, home):
    if user.role not in ("citizen", "worker"):
        return []
    messages = []
    if user.role == "citizen":
        notices = db.scalars(
            select(Campaign)
            .join(CampaignSector)
            .where(
                CampaignSector.sector_id == home.sector_id,
                Campaign.status.in_(("scheduled", "in_progress")),
            )
            .order_by(Campaign.start_date)
            .limit(5)
        )
        messages = [
            f"Campaña {c.name}: {c.start_date:%d/%m/%Y} – {c.end_date:%d/%m/%Y}. Consulta Campañas."
            for c in notices
        ]
    rows = db.execute(
        access.visible_tasks(db, user)
        .where(
            CampaignTarget.property_id == home.id,
            CampaignTarget.active.is_(True),
            Campaign.status.in_(("scheduled", "in_progress")),
            CampaignTask.status != "performed",
        )
        .order_by(CampaignRound.schedule_date)
        .limit(5)
    ).all()
    return messages + [
        f"Jornada de fumigación prevista: {(task.next_date or round_.schedule_date):%d/%m/%Y}. Consulta Campañas."
        for task, _, round_, _ in rows
    ]
