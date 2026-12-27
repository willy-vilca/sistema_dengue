import base64

from fastapi import APIRouter, Query
from sqlalchemy import select

from ..audit import record
from ..campaign_views import alerts_for_home
from ..errors import fail
from ..inspection_service import alert_messages
from ..models import CatalogItem
from ..prevention_metrics import summaries
from ..prevention_models import HomeReview, PointRevision, TutorialCompletion, WaterPoint
from ..prevention_schemas import PointEdit, PointFields, ReviewInput
from ..prevention_service import (
    alerts_for,
    get_point,
    home_summary,
    point_view,
    review_home,
    review_view,
    revisions,
    save_point,
)
from ..security import Current, Db
from ..services import commit, institution
from ..territory_models import Property
from ..territory_service import accessible_properties, authorized_property, lock_territory

router = APIRouter(tags=["Prevención"])


@router.get("/prevention/tutorial")
def tutorial(auth: Current, db: Db):
    completion = db.get(TutorialCompletion, auth.user.id)
    items = list(
        db.scalars(
            select(CatalogItem)
            .where(
                CatalogItem.active.is_(True),
                CatalogItem.category.in_(["education", "recommendation"]),
            )
            .order_by(CatalogItem.sort_order, CatalogItem.label)
        )
    )
    return {
        "completed": completion is not None,
        "completed_at": completion.completed_at if completion else None,
        "items": [
            {"code": i.code, "category": i.category, "label": i.label, "description": i.description}
            for i in items
        ],
    }


@router.post("/prevention/tutorial/complete")
def complete_tutorial(auth: Current, db: Db):
    lock_territory(db)
    if db.get(TutorialCompletion, auth.user.id) is None:
        db.add(TutorialCompletion(user_id=auth.user.id))
        record(db, auth.user, "tutorial.completed", "user", auth.user.id)
        commit(db)
    return {"completed": True}


@router.get("/prevention/alerts")
def alerts(
    auth: Current, db: Db, offset: int = Query(0, ge=0), limit: int = Query(30, ge=1, le=100)
):
    homes = list(
        db.scalars(
            accessible_properties(db, auth.user)
            .where(Property.status == "active")
            .order_by(Property.id)
            .offset(offset)
            .limit(limit)
        )
    )
    states = summaries(db, homes, institution(db).review_days)
    return [
        {
            "property_id": h.id,
            "code": h.code,
            "messages": alerts_for(states[h.id])
            + alert_messages(db, auth.user, h)
            + alerts_for_home(db, auth.user, h),
            "next_review_at": states[h.id]["next_review_at"],
        }
        for h in homes
    ]


@router.get("/properties/{property_id}/prevention")
def prevention(property_id: str, auth: Current, db: Db):
    home = authorized_property(db, auth.user, property_id)
    summary = home_summary(db, home)
    return {**summary, "alerts": alerts_for(summary)}


@router.get("/properties/{property_id}/points")
def points(
    property_id: str,
    auth: Current,
    db: Db,
    offset: int = Query(0, ge=0),
    limit: int = Query(30, ge=1, le=100),
    include_eliminated: bool = False,
):
    home = authorized_property(db, auth.user, property_id)
    stmt = select(WaterPoint).where(WaterPoint.property_id == home.id)
    if not include_eliminated:
        stmt = stmt.where(WaterPoint.status != "eliminated")
    return [
        point_view(db, p)
        for p in db.scalars(
            stmt.order_by(WaterPoint.updated_at.desc(), WaterPoint.id).offset(offset).limit(limit)
        )
    ]


@router.post("/properties/{property_id}/points", status_code=201)
def create_point(property_id: str, payload: PointFields, auth: Current, db: Db):
    point = save_point(db, auth.user, property_id, payload)
    commit(db)
    return point_view(db, point)


@router.put("/properties/{property_id}/points/{point_id}")
def edit_point(property_id: str, point_id: str, payload: PointEdit, auth: Current, db: Db):
    point = save_point(db, auth.user, property_id, payload, point_id)
    commit(db)
    return point_view(db, point)


@router.get("/properties/{property_id}/points/{point_id}/history")
def point_history(
    property_id: str,
    point_id: str,
    auth: Current,
    db: Db,
    offset: int = Query(0, ge=0),
    limit: int = Query(50, ge=1, le=100),
):
    home = authorized_property(db, auth.user, property_id)
    return revisions(db, get_point(db, home, point_id), offset, limit)


@router.get("/properties/{property_id}/points/{point_id}/history/{revision_id}/photo")
def photo(property_id: str, point_id: str, revision_id: str, auth: Current, db: Db):
    home = authorized_property(db, auth.user, property_id)
    point = get_point(db, home, point_id)
    event = db.scalar(
        select(PointRevision).where(
            PointRevision.id == revision_id, PointRevision.point_id == point.id
        )
    )
    if event is None or event.photo is None:
        fail(404, "not_found", "No se encontró la evidencia.")
    return {"content_type": event.photo_type, "base64_data": base64.b64encode(event.photo).decode()}


@router.post("/properties/{property_id}/reviews", status_code=201)
def create_review(property_id: str, payload: ReviewInput, auth: Current, db: Db):
    review = review_home(db, auth.user, property_id, payload)
    commit(db)
    return review_view(db, review)


@router.get("/properties/{property_id}/reviews")
def reviews(
    property_id: str,
    auth: Current,
    db: Db,
    offset: int = Query(0, ge=0),
    limit: int = Query(30, ge=1, le=100),
):
    home = authorized_property(db, auth.user, property_id)
    return [
        review_view(db, r)
        for r in db.scalars(
            select(HomeReview)
            .where(HomeReview.property_id == home.id)
            .order_by(HomeReview.reviewed_at.desc(), HomeReview.id.desc())
            .offset(offset)
            .limit(limit)
        )
    ]
