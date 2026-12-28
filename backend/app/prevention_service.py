"""Transactional preventive inventory, reviews and private evidence."""

import base64
from hashlib import sha256
from io import BytesIO

from PIL import Image
from sqlalchemy import select
from sqlalchemy.orm import defer

from .audit import record
from .errors import fail
from .models import CatalogItem, User, utcnow
from .prevention_metrics import counts_for, summaries
from .prevention_models import HomeReview, PointRevision, WaterPoint
from .services import find, institution
from .territory_models import PropertySpace
from .territory_service import (
    authorized_property,
    category_item,
    institutional_date,
    lock_territory,
)


def writable_home(db, user, property_id):
    lock_territory(db)
    home = authorized_property(db, user, property_id)
    if home.status != "active":
        fail(409, "inactive_property", "El inmueble no está activo; conserva su historial.")
    return home


def request_hash(payload, target):
    return sha256((target + payload.model_dump_json()).encode()).hexdigest()


def require_replay(existing, fingerprint):
    if existing.request_hash != fingerprint:
        fail(
            409,
            "request_conflict",
            "La solicitud ya se utilizó con otros datos. Actualiza la ficha.",
        )


def sanitize_photo(payload):
    if payload is None:
        return None, None
    try:
        raw = base64.b64decode(payload.base64_data, validate=True)
        if len(raw) > 500000:
            raise ValueError
        expected = "PNG" if payload.content_type == "image/png" else "JPEG"
        with Image.open(BytesIO(raw)) as image:
            if image.format != expected or not (
                1 <= image.width <= 2048 and 1 <= image.height <= 2048
            ):
                raise ValueError
            image.verify()
        with Image.open(BytesIO(raw)) as image:
            clean = image.convert("RGB")
            clean.thumbnail((1024, 1024))
            output = BytesIO()
            clean.save(output, format="JPEG", quality=80, optimize=True)
        result = output.getvalue()
        if len(result) > 500000:
            raise ValueError
        return result, "image/jpeg"
    except ValueError, OSError, Image.DecompressionBombError:
        fail(
            422, "invalid_evidence", "Selecciona una foto PNG/JPG válida de hasta 500 KB y 2048 px."
        )


def snapshot(point):
    return {
        key: getattr(point, key)
        for key in ("name", "type_id", "space_id", "status", "notes", "version")
    }


def get_point(db, home, point_id):
    point = db.scalar(
        select(WaterPoint).where(WaterPoint.id == point_id, WaterPoint.property_id == home.id)
    )
    if point is None:
        fail(404, "not_found", "No se encontró el punto de agua.")
    return point


def save_point(db, user, property_id, payload, point_id=None):
    home = writable_home(db, user, property_id)
    fingerprint = request_hash(payload, property_id + (point_id or "create"))
    existing = db.scalar(
        select(PointRevision)
        .options(defer(PointRevision.photo))
        .where(
            PointRevision.actor_id == user.id, PointRevision.request_id == str(payload.request_id)
        )
    )
    if existing:
        require_replay(existing, fingerprint)
        return get_point(db, home, existing.point_id)
    point = get_point(db, home, point_id) if point_id else None
    if point and point.version != payload.version:
        fail(409, "stale_version", "El punto cambió. Actualiza el inventario antes de guardar.")
    if point and point.status == "eliminated":
        fail(
            409,
            "removed_point",
            "El punto eliminado conserva su historial. Registra uno nuevo si corresponde.",
        )
    if not point and payload.status == "eliminated":
        fail(422, "invalid_status", "Registra un punto activo antes de eliminarlo.")
    if (
        point and point.status != payload.status or payload.status == "eliminated"
    ) and not payload.action_note.strip():
        fail(422, "action_required", "Describe la acción o el motivo del cambio de estado.")
    space = db.scalar(
        select(PropertySpace).where(
            PropertySpace.id == payload.space_id,
            PropertySpace.property_id == home.id,
            PropertySpace.active.is_(True),
        )
    )
    if space is None:
        fail(422, "invalid_space", "Selecciona un espacio activo de este inmueble.")
    category_item(db, payload.type_id, "water_point_type", point.type_id if point else None)
    photo, photo_type = sanitize_photo(payload.photo)
    before = snapshot(point) if point else None
    if point is None:
        point = WaterPoint(property_id=home.id, created_by=user.id, updated_by=user.id)
        db.add(point)
    else:
        point.version += 1
    for key in ("name", "type_id", "space_id", "status", "notes"):
        setattr(point, key, getattr(payload, key))
    point.updated_by, point.updated_at = user.id, utcnow()
    db.flush()
    home.prevention_revision += 1
    db.add(
        PointRevision(
            point_id=point.id,
            version=point.version,
            actor_id=user.id,
            actor_role=user.role,
            request_id=str(payload.request_id),
            request_hash=fingerprint,
            before=before,
            after=snapshot(point),
            action_note=payload.action_note.strip(),
            photo=photo,
            photo_type=photo_type,
        )
    )
    record(
        db,
        user,
        "point.updated" if before else "point.created",
        "property",
        home.id,
        before={"status": before["status"], "version": before["version"]} if before else None,
        after={"point_id": point.id, "status": point.status, "version": point.version},
    )
    return point


def point_view(db, point):
    from .inspection_verification import verification

    space = find(db, PropertySpace, point.space_id)
    category = find(db, CatalogItem, point.type_id)
    return {
        **snapshot(point),
        "id": point.id,
        "space_name": space.name,
        "floor": space.floor,
        "type_label": category.label,
        "type_code": category.code,
        "created_at": point.created_at,
        "updated_at": point.updated_at,
        "updated_at_local": institutional_date(point.updated_at, institution(db).timezone),
        "created_by": find(db, User, point.created_by).name,
        "updated_by": find(db, User, point.updated_by).name,
        **verification(db, point),
    }


def revisions(db, point, offset, limit):
    zone = institution(db).timezone
    rows = db.execute(
        select(PointRevision, User.name, PointRevision.photo.is_not(None))
        .options(defer(PointRevision.photo))
        .join(User, User.id == PointRevision.actor_id)
        .where(PointRevision.point_id == point.id)
        .order_by(PointRevision.version.desc())
        .offset(offset)
        .limit(limit)
    )
    return [
        {
            "id": event.id,
            "version": event.version,
            "before": event.before,
            "after": event.after,
            "note": event.action_note,
            "has_photo": has_photo,
            "actor": name,
            "role": event.actor_role,
            "occurred_at": event.occurred_at,
            "occurred_at_local": institutional_date(event.occurred_at, zone),
        }
        for event, name, has_photo in rows
    ]


def review_home(db, user, property_id, payload, *, inspection_id=None, reviewed_at=None):
    home = writable_home(db, user, property_id)
    target = f"{property_id}:inspection:{inspection_id}" if inspection_id else property_id
    fingerprint = request_hash(payload, target)
    prior = db.scalar(
        select(HomeReview).where(
            HomeReview.actor_id == user.id, HomeReview.request_id == str(payload.request_id)
        )
    )
    if prior:
        require_replay(prior, fingerprint)
        return prior
    if payload.inventory_revision != home.prevention_revision:
        fail(
            409,
            "stale_inventory",
            "El inventario cambió. Actualiza y revisa nuevamente los espacios.",
        )
    spaces = list(
        db.scalars(
            select(PropertySpace).where(
                PropertySpace.property_id == home.id, PropertySpace.active.is_(True)
            )
        )
    )
    if (
        not spaces
        or set(payload.space_ids) != {s.id for s in spaces}
        or len(payload.space_ids) != len(spaces)
    ):
        fail(
            422,
            "review_spaces",
            "Confirma todos los espacios activos; agrega un espacio si aún no existe.",
        )
    counts = counts_for(db, [home.id])[home.id]
    active = counts["risk"] + counts["protected"] + counts["pending"]
    if payload.no_points != (active == 0):
        fail(
            422, "review_empty", "Declara sin puntos únicamente si el inventario activo está vacío."
        )
    review = HomeReview(
        property_id=home.id,
        actor_id=user.id,
        actor_role=user.role,
        request_id=str(payload.request_id),
        request_hash=fingerprint,
        inventory_revision=home.prevention_revision,
        no_points=payload.no_points,
        spaces=[{"id": s.id, "name": s.name, "floor": s.floor} for s in spaces],
        counts=counts,
        reviewed_at=reviewed_at or utcnow(),
    )
    db.add(review)
    db.flush()
    record(
        db,
        user,
        "prevention.reviewed",
        "property",
        home.id,
        after={
            "review_id": review.id,
            "counts": counts,
            "no_points": review.no_points,
            **({"inspection_id": inspection_id} if inspection_id else {}),
        },
    )
    return review


def review_view(db, review):
    return {
        "id": review.id,
        "reviewed_at": review.reviewed_at,
        "reviewed_at_local": institutional_date(review.reviewed_at, institution(db).timezone),
        "actor": find(db, User, review.actor_id).name,
        "role": review.actor_role,
        "counts": review.counts,
        "spaces": review.spaces,
        "no_points": review.no_points,
    }


def home_summary(db, home):
    config = institution(db)
    value = summaries(db, [home], config.review_days)[home.id]
    value.update(
        {"inventory_revision": home.prevention_revision, "review_days": config.review_days}
    )
    for key in ("last_review_at", "next_review_at"):
        value[key + "_local"] = (
            institutional_date(value[key], config.timezone) if value[key] else None
        )
    return value


def alerts_for(summary):
    alerts = []
    if summary["last_review_at"] is None:
        alerts.append("Realiza la primera revisión de todos los espacios.")
    elif summary["review_expired"]:
        alerts.append("La fecha de revisión ha vencido. Actualiza tu inventario.")
    elif summary["review_changed"]:
        alerts.append(
            "El inventario cambió desde la última revisión. Confirma los espacios nuevamente."
        )
    if summary["risk"]:
        alerts.append(
            f"Revisa las recomendaciones para {summary['risk']} punto(s) en riesgo declarado."
        )
    if summary["pending"]:
        alerts.append(f"Completa la evaluación de {summary['pending']} punto(s) pendiente(s).")
    return alerts
