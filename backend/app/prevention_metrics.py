"""Single source of truth for declared prevention indicators and expiry."""

from datetime import timedelta

from sqlalchemy import func, select
from sqlalchemy.dialects.postgresql import distinct_on
from sqlalchemy.orm import defer

from .models import utcnow
from .prevention_models import HomeReview, WaterPoint


def counts_for(db, ids):
    counts = {pid: {"pending": 0, "risk": 0, "protected": 0, "eliminated": 0} for pid in ids}
    for pid, status, quantity in db.execute(
        select(WaterPoint.property_id, WaterPoint.status, func.count())
        .where(WaterPoint.property_id.in_(ids))
        .group_by(WaterPoint.property_id, WaterPoint.status)
    ):
        counts[pid][status] = quantity
    return counts


def percentage(numerator, denominator):
    return round(100 * numerator / denominator, 1) if denominator else None


def prevention_state(counts, revision, review, review_days, now):
    evaluated = counts["risk"] + counts["protected"]
    active = evaluated + counts["pending"]
    due = review.reviewed_at + timedelta(days=review_days) if review else None
    expired = due is not None and now >= due
    changed = review is not None and review.inventory_revision != revision
    current = review is not None and not expired and not changed
    complete = current and counts["pending"] == 0 and (active > 0 or review.no_points)
    if counts["risk"]:
        status = "risk"
    elif complete:
        status = "protected" if active else "no_points"
    elif review or active:
        status = "pending"
    else:
        status = "not_evaluated"
    return {
        **counts,
        "active": active,
        "evaluated_points": evaluated,
        "protection_percent": percentage(counts["protected"] if current else 0, evaluated),
        "declared_protection_percent": percentage(counts["protected"], evaluated),
        "current_protected": counts["protected"] if current else 0,
        "risk_percent": percentage(counts["risk"], evaluated),
        "status": status,
        "evaluated": complete,
        "review_current": current,
        "review_expired": expired,
        "review_changed": changed,
        "last_review_at": review.reviewed_at if review else None,
        "next_review_at": due,
        "no_points_declared": bool(review and review.no_points),
    }


def summaries(db, properties, review_days):
    ids = [p.id for p in properties]
    if not ids:
        return {}
    counts = counts_for(db, ids)
    # PostgreSQL DISTINCT ON selects one latest review per property without loading history.
    reviews = {
        r.property_id: r
        for r in db.scalars(
            select(HomeReview)
            .options(defer(HomeReview.spaces), defer(HomeReview.counts))
            .where(HomeReview.property_id.in_(ids))
            .ext(distinct_on(HomeReview.property_id))
            .order_by(HomeReview.property_id, HomeReview.reviewed_at.desc(), HomeReview.id.desc())
        )
    }
    now = utcnow()
    return {
        p.id: prevention_state(
            counts[p.id], p.prevention_revision, reviews.get(p.id), review_days, now
        )
        for p in properties
    }


def aggregate(properties, states):
    out = {
        "registered": 0,
        "evaluated": 0,
        "active": 0,
        "risk": 0,
        "protected": 0,
        "pending": 0,
        "current_protected": 0,
        "evaluated_points": 0,
        "no_points": 0,
        "review_expired": 0,
    }
    for p in properties:
        if p.status != "active":
            continue
        state = states[p.id]
        out["registered"] += 1
        for key in (
            "evaluated",
            "active",
            "risk",
            "protected",
            "pending",
            "current_protected",
            "evaluated_points",
            "review_expired",
        ):
            out[key] += state[key]
        out["no_points"] += state["status"] == "no_points"
    out["coverage_percent"] = percentage(out["evaluated"], out["registered"])
    out["protection_percent"] = percentage(out["current_protected"], out["evaluated_points"])
    out["risk_percent"] = percentage(out["risk"], out["evaluated_points"])
    return out
