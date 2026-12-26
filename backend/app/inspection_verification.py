"""Field-verification projection, separate from preventive status and reviews."""

from sqlalchemy import select

from .inspection_models import OBSERVED_VISITS, Inspection, InspectionResult
from .models import User
from .services import institution
from .territory_service import institutional_date


def verification(db, point):
    row = db.execute(
        select(InspectionResult, User.name)
        .join(Inspection, Inspection.id == InspectionResult.inspection_id)
        .join(User, User.id == InspectionResult.actor_id)
        .where(InspectionResult.point_id == point.id, Inspection.status.in_(OBSERVED_VISITS))
        .order_by(InspectionResult.occurred_at.desc(), InspectionResult.id)
        .limit(1)
    ).first()
    if row is None:
        return {"verification": "not_verified", "last_verification": None}
    result, actor = row
    return {
        "verification": "verified"
        if result.point_version == point.version
        else "pending_reverification",
        "last_verification": {
            "version": result.point_version,
            "status": result.observed["status"],
            "declared": result.declared,
            "observed": result.observed,
            "actor": actor,
            "at_local": institutional_date(result.occurred_at, institution(db).timezone),
        },
    }
