"""Minimal neighbor-facing preventive read model; never delegates to full property APIs."""

from zoneinfo import ZoneInfo

from sqlalchemy import select
from sqlalchemy.dialects.postgresql import distinct_on
from sqlalchemy.orm import aliased

from .errors import fail
from .inspection_models import OBSERVED_VISITS, Inspection, InspectionResult
from .models import CatalogItem, User
from .prevention_metrics import summaries
from .prevention_models import WaterPoint
from .services import institution
from .territory_models import HouseholdLink, Property, PropertySpace
from .territory_service import community_sector_ids


def shared_property(db, user, property_id, offset, limit):
    if user.role != "citizen":
        fail(403, "forbidden", "Consulta la ficha operativa de tu ámbito.")
    value = db.scalar(
        select(Property)
        .join(User, User.id == Property.primary_citizen_id)
        .join(
            HouseholdLink,
            (HouseholdLink.property_id == Property.id) & (HouseholdLink.citizen_id == User.id),
        )
        .where(
            Property.id == property_id,
            Property.status == "active",
            Property.sector_id.in_(community_sector_ids(db, user)),
            Property.share_location.is_(True),
            Property.share_prevention.is_(True),
            Property.share_prevention_details.is_(True),
            User.active.is_(True),
            User.role == "citizen",
            HouseholdLink.status == "approved",
        )
    )
    if value is None:
        fail(404, "not_found", "La información compartida ya no está disponible.")
    config = institution(db)
    state = summaries(db, [value], config.review_days)[value.id]
    zone = ZoneInfo(config.timezone)

    def day(date):
        return date.astimezone(zone).strftime("%d/%m/%Y") if date else None

    space_type = aliased(CatalogItem)
    point_type = aliased(CatalogItem)
    # Use catalog labels, not citizen free-text, floor/space names, notes, evidence or identities.
    rows = db.execute(
        select(
            WaterPoint.id, WaterPoint.version, WaterPoint.status, point_type.label, space_type.label
        )
        .join(point_type, point_type.id == WaterPoint.type_id)
        .join(PropertySpace, PropertySpace.id == WaterPoint.space_id)
        .join(space_type, space_type.id == PropertySpace.type_id)
        .where(
            WaterPoint.property_id == value.id,
            PropertySpace.property_id == value.id,
            PropertySpace.active.is_(True),
            WaterPoint.status != "eliminated",
        )
        .order_by(point_type.label, space_type.label, WaterPoint.id)
        .offset(offset)
        .limit(limit)
    ).all()
    observations = {}
    if value.share_verification and rows:
        observations = {
            point_id: (version, status, observed_at)
            for point_id, version, status, observed_at in db.execute(
                select(
                    InspectionResult.point_id,
                    InspectionResult.point_version,
                    InspectionResult.observed["status"].as_string(),
                    InspectionResult.occurred_at,
                )
                .join(Inspection, Inspection.id == InspectionResult.inspection_id)
                .where(
                    InspectionResult.point_id.in_([row[0] for row in rows]),
                    Inspection.status.in_(OBSERVED_VISITS),
                )
                .ext(distinct_on(InspectionResult.point_id))
                .order_by(
                    InspectionResult.point_id,
                    InspectionResult.occurred_at.desc(),
                    InspectionResult.id,
                )
            )
        }
    points = []
    for point_id, version, status, kind, space in rows:
        point = {"type": kind, "space_type": space, "status": status}
        if value.share_verification:
            observed = observations.get(point_id)
            point["verification"] = (
                "not_verified"
                if observed is None
                else "verified"
                if observed[0] == version
                else "pending_reverification"
            )
            if observed is not None:
                point["observed_status"] = observed[1]
                point["observed_date"] = day(observed[2])
        points.append(point)
    return {
        "prevention_status": state["status"],
        "counts": {key: state[key] for key in ("active", "protected", "risk", "pending")},
        "review_current": state["review_current"],
        "review_date": day(state["last_review_at"]),
        "review_due": day(state["next_review_at"]),
        "share_verification": value.share_verification,
        "points": points,
    }
