import base64

from fastapi import APIRouter, Query
from sqlalchemy import select

from .. import campaign_access as access
from .. import campaign_service as svc
from .. import campaign_views as views
from ..campaign_community import community_map
from ..campaign_models import Campaign, CampaignEvent, CampaignRound, CampaignTarget
from ..campaign_schemas import (
    AssignmentChange,
    CampaignCreate,
    CampaignEdit,
    CampaignTransition,
    TargetChange,
    TaskCorrection,
    TaskResult,
)
from ..errors import fail
from ..security import Admin, Current, Db
from ..services import commit
from ..territory_models import Property

router = APIRouter(tags=["Campañas"])


@router.get("/campaigns")
def campaigns(
    auth: Current, db: Db, offset: int = Query(0, ge=0), limit: int = Query(30, ge=1, le=100)
):
    query = access.campaign_query(db, auth.user).order_by(Campaign.created_at.desc(), Campaign.id)
    return [
        views.campaign_header(db, auth.user, c)
        for c in db.scalars(query.offset(offset).limit(limit))
    ]


@router.post("/campaigns", status_code=201)
def create(payload: CampaignCreate, auth: Admin, db: Db):
    campaign = svc.create(db, auth.user, payload)
    commit(db)
    return views.detail(db, auth.user, campaign)


@router.get("/campaigns/{campaign_id}")
def detail(campaign_id: str, auth: Current, db: Db):
    return views.detail(db, auth.user, access.get_campaign(db, auth.user, campaign_id))


@router.put("/campaigns/{campaign_id}")
def edit(campaign_id: str, payload: CampaignEdit, auth: Admin, db: Db):
    campaign = svc.edit(db, auth.user, campaign_id, payload)
    commit(db)
    return views.detail(db, auth.user, campaign)


@router.post("/campaigns/{campaign_id}/targets")
def targets(campaign_id: str, payload: TargetChange, auth: Admin, db: Db):
    campaign = svc.change_targets(db, auth.user, campaign_id, payload)
    commit(db)
    return views.detail(db, auth.user, campaign)


@router.post("/campaigns/{campaign_id}/assignments")
def assignments(campaign_id: str, payload: AssignmentChange, auth: Admin, db: Db):
    campaign = svc.assign(db, auth.user, campaign_id, payload)
    commit(db)
    return views.detail(db, auth.user, campaign)


@router.post("/campaigns/{campaign_id}/transition")
def transition(campaign_id: str, payload: CampaignTransition, auth: Admin, db: Db):
    campaign = svc.transition(db, auth.user, campaign_id, payload)
    commit(db)
    return views.detail(db, auth.user, campaign)


@router.get("/campaigns/{campaign_id}/tasks")
def tasks(
    campaign_id: str,
    auth: Current,
    db: Db,
    round_id: str | None = None,
    sector_id: str | None = None,
    status: str | None = None,
    worker_id: str | None = None,
    include_removed: bool = False,
    offset: int = Query(0, ge=0),
    limit: int = Query(30, ge=1, le=100),
):
    campaign = access.get_campaign(db, auth.user, campaign_id)
    query = views.task_query(
        db, auth.user, campaign, round_id, sector_id, status, worker_id, include_removed
    )
    rows = db.execute(
        query.order_by(CampaignRound.number, CampaignTarget.id).offset(offset).limit(limit)
    ).all()
    return views.task_views(db, auth.user, rows, campaign)


@router.get("/campaigns/{campaign_id}/candidates")
def candidates(
    campaign_id: str,
    auth: Admin,
    db: Db,
    offset: int = Query(0, ge=0),
    limit: int = Query(200, ge=1, le=500),
):
    campaign = access.get_campaign(db, auth.user, campaign_id)
    rows = list(
        db.scalars(
            select(Property)
            .where(
                Property.status == "active",
                Property.sector_id.in_(access.campaign_sectors(db, campaign)),
            )
            .order_by(Property.id)
            .offset(offset)
            .limit(limit + 1)
        )
    )
    return {
        "markers": [
            {
                "latitude": h.latitude,
                "longitude": h.longitude,
                "code": h.code,
                "campaign_status": "outside",
            }
            for h in rows[:limit]
        ],
        "has_more": len(rows) > limit,
    }


@router.get("/campaigns/{campaign_id}/map")
def campaign_map(
    campaign_id: str,
    round_id: str,
    auth: Current,
    db: Db,
    sector_id: str | None = None,
    offset: int = Query(0, ge=0),
    limit: int = Query(100, ge=1, le=200),
):
    return views.map_data(
        db,
        auth.user,
        access.get_campaign(db, auth.user, campaign_id),
        round_id,
        sector_id,
        offset,
        limit,
    )


@router.get("/campaigns/{campaign_id}/community-map")
def citizen_campaign_map(
    campaign_id: str,
    auth: Current,
    db: Db,
    round_id: str | None = None,
    sector_id: str | None = None,
    offset: int = Query(0, ge=0),
    limit: int = Query(100, ge=1, le=200),
):
    return community_map(
        db,
        auth.user,
        access.get_campaign(db, auth.user, campaign_id),
        round_id,
        sector_id,
        offset,
        limit,
    )


@router.get("/campaigns/{campaign_id}/history")
def campaign_history(
    campaign_id: str,
    auth: Admin,
    db: Db,
    offset: int = Query(0, ge=0),
    limit: int = Query(30, ge=1, le=100),
):
    access.get_campaign(db, auth.user, campaign_id)
    return views.history(
        db, select(CampaignEvent).where(CampaignEvent.campaign_id == campaign_id), offset, limit
    )


@router.get("/campaign-tasks/{task_id}")
def task_detail(task_id: str, auth: Current, db: Db):
    row = access.get_task(db, auth.user, task_id)
    campaign = access.get_campaign(db, auth.user, row[1].campaign_id)
    return views.task_views(db, auth.user, [row], campaign)[0]


@router.post("/campaign-tasks/{task_id}/result")
def result(task_id: str, payload: TaskResult, auth: Current, db: Db):
    svc.record_result(db, auth.user, task_id, payload)
    commit(db)
    return task_detail(task_id, auth, db)


@router.post("/campaign-tasks/{task_id}/correct")
def correction(task_id: str, payload: TaskCorrection, auth: Admin, db: Db):
    svc.record_result(db, auth.user, task_id, payload, correction=True)
    commit(db)
    return task_detail(task_id, auth, db)


@router.get("/campaign-tasks/{task_id}/history")
def task_history(
    task_id: str,
    auth: Current,
    db: Db,
    offset: int = Query(0, ge=0),
    limit: int = Query(30, ge=1, le=100),
):
    access.get_task(db, auth.user, task_id)
    if auth.user.role == "citizen":
        fail(403, "forbidden", "Consulta el estado de tu vivienda en la agenda.")
    return views.history(
        db, select(CampaignEvent).where(CampaignEvent.task_id == task_id), offset, limit
    )


@router.get("/campaign-evidence/{event_id}")
def evidence(event_id: str, auth: Current, db: Db):
    event = db.get(CampaignEvent, event_id)
    if auth.user.role == "citizen" or not event or not event.task_id or event.photo is None:
        fail(404, "not_found", "No se encontró la evidencia.")
    access.get_task(db, auth.user, event.task_id)
    return {"content_type": event.photo_type, "base64_data": base64.b64encode(event.photo).decode()}
