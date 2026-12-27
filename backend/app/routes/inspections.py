import base64
from datetime import date

from fastapi import APIRouter, Query
from sqlalchemy import select

from .. import inspection_service as svc
from ..campaign_views import pending_tasks
from ..errors import fail
from ..inspection_models import FollowUp, Inspection, InspectionEvent
from ..inspection_schemas import (
    FollowUpAssign,
    FollowUpChange,
    FollowUpCreate,
    Observation,
    Versioned,
    VisitAssign,
    VisitCreate,
    VisitFinish,
)
from ..security import Current, Db
from ..services import commit

router = APIRouter(tags=["Inspecciones"])


@router.get("/inspections/panel")
def panel(auth: Current, db: Db):
    return {**svc.panel(db, auth.user), "campaign_tasks_pending": pending_tasks(db, auth.user)}


@router.get("/inspections/workers")
def workers(property_id: str, auth: Current, db: Db):
    return svc.worker_options(db, auth.user, property_id)


@router.get("/inspections")
def visits(
    auth: Current,
    db: Db,
    property_id: str | None = None,
    sector_id: str | None = None,
    worker_id: str | None = None,
    status: str | None = None,
    search: str | None = Query(None, max_length=180),
    date_from: date | None = None,
    date_to: date | None = None,
    offset: int = Query(0, ge=0),
    limit: int = Query(30, ge=1, le=100),
):
    if date_from and date_to and date_from > date_to:
        fail(422, "invalid_period", "La fecha inicial debe ser anterior a la final.")
    query = svc.filter_visits(
        db,
        auth.user,
        property_id=property_id,
        sector_id=sector_id,
        worker_id=worker_id,
        status=status,
        search=search,
        date_from=date_from,
        date_to=date_to,
    )
    return [
        svc.visit_view(db, auth.user, v)
        for v in db.scalars(
            query.order_by(
                Inspection.schedule_date.desc(), Inspection.created_at.desc(), Inspection.id
            )
            .offset(offset)
            .limit(limit)
        )
    ]


@router.post("/inspections", status_code=201)
def create_visit(payload: VisitCreate, auth: Current, db: Db):
    visit = svc.create_visit(db, auth.user, payload)
    commit(db)
    return svc.visit_view(db, auth.user, visit)


@router.get("/inspections/{visit_id}")
def detail(visit_id: str, auth: Current, db: Db):
    visit = svc.get_visit(db, auth.user, visit_id)
    return {
        **svc.visit_view(db, auth.user, visit),
        "results": svc.result_views(db, visit),
        "tasks": [
            svc.task_view(db, auth.user, t)
            for t in db.scalars(
                svc.task_query(db, auth.user)
                .where(FollowUp.inspection_id == visit_id)
                .order_by(FollowUp.created_at.desc())
            )
        ],
    }


@router.put("/inspections/{visit_id}/assignment")
def assignment(visit_id: str, payload: VisitAssign, auth: Current, db: Db):
    visit = svc.assign_visit(db, auth.user, visit_id, payload)
    commit(db)
    return svc.visit_view(db, auth.user, visit)


@router.post("/inspections/{visit_id}/start")
def start(visit_id: str, payload: Versioned, auth: Current, db: Db):
    visit = svc.start_visit(db, auth.user, visit_id, payload)
    commit(db)
    return svc.visit_view(db, auth.user, visit)


@router.post("/inspections/{visit_id}/observations")
def observe(visit_id: str, payload: Observation, auth: Current, db: Db):
    visit = svc.observation(db, auth.user, visit_id, payload)
    commit(db)
    return svc.visit_view(db, auth.user, visit)


@router.post("/inspections/{visit_id}/finish")
def finish(visit_id: str, payload: VisitFinish, auth: Current, db: Db):
    visit = svc.finish_visit(db, auth.user, visit_id, payload)
    commit(db)
    return svc.visit_view(db, auth.user, visit)


@router.get("/inspections/{visit_id}/history")
def visit_history(
    visit_id: str,
    auth: Current,
    db: Db,
    offset: int = Query(0, ge=0),
    limit: int = Query(30, ge=1, le=100),
):
    svc.get_visit(db, auth.user, visit_id)
    return svc.event_views(
        db,
        select(InspectionEvent).where(
            InspectionEvent.inspection_id == visit_id, InspectionEvent.followup_id.is_(None)
        ),
        offset,
        limit,
    )


@router.get("/followups")
def tasks(
    auth: Current,
    db: Db,
    property_id: str | None = None,
    status: str | None = None,
    offset: int = Query(0, ge=0),
    limit: int = Query(30, ge=1, le=100),
):
    query = svc.task_query(db, auth.user)
    if property_id:
        query = query.where(FollowUp.property_id == property_id)
    if status:
        query = query.where(FollowUp.status == status)
    return [
        svc.task_view(db, auth.user, t)
        for t in db.scalars(
            query.order_by(FollowUp.due_date, FollowUp.id).offset(offset).limit(limit)
        )
    ]


@router.post("/inspections/{visit_id}/followups", status_code=201)
def create_task(visit_id: str, payload: FollowUpCreate, auth: Current, db: Db):
    task = svc.create_task(db, auth.user, visit_id, payload)
    commit(db)
    return svc.task_view(db, auth.user, task)


@router.get("/followups/{task_id}")
def task_detail(task_id: str, auth: Current, db: Db):
    return svc.task_view(db, auth.user, svc.get_task(db, auth.user, task_id))


@router.post("/followups/{task_id}/transition")
def task_transition(task_id: str, payload: FollowUpChange, auth: Current, db: Db):
    task = svc.change_task(db, auth.user, task_id, payload)
    commit(db)
    return svc.task_view(db, auth.user, task)


@router.put("/followups/{task_id}/assignment")
def task_assignment(task_id: str, payload: FollowUpAssign, auth: Current, db: Db):
    task = svc.assign_task(db, auth.user, task_id, payload)
    commit(db)
    return svc.task_view(db, auth.user, task)


@router.get("/followups/{task_id}/history")
def task_history(
    task_id: str,
    auth: Current,
    db: Db,
    offset: int = Query(0, ge=0),
    limit: int = Query(30, ge=1, le=100),
):
    svc.get_task(db, auth.user, task_id)
    return svc.event_views(
        db, select(InspectionEvent).where(InspectionEvent.followup_id == task_id), offset, limit
    )


@router.get("/inspection-evidence/{event_id}")
def evidence(event_id: str, auth: Current, db: Db):
    event = db.get(InspectionEvent, event_id)
    if not event:
        fail(404, "not_found", "No se encontró la evidencia.")
    if event.followup_id:
        svc.get_task(db, auth.user, event.followup_id)
    else:
        svc.get_visit(db, auth.user, event.inspection_id)
    if event.photo is None:
        fail(404, "not_found", "No se encontró la evidencia.")
    return {"content_type": event.photo_type, "base64_data": base64.b64encode(event.photo).decode()}
