"""Versioned territorial API; privacy boundaries enforced independently of the UI."""

from datetime import date

from fastapi import APIRouter, Query
from sqlalchemy import select

from ..audit import record
from ..community_prevention import shared_property
from ..config import get_settings
from ..errors import fail
from ..geometry import contains, require_contains
from ..models import Sector, User, utcnow
from ..security import Admin, Current, Db
from ..services import commit, find, institution
from ..territory_models import HouseholdLink, Property
from ..territory_schemas import (
    DuplicateResolution,
    LinkDecision,
    LinkInput,
    LocationInput,
    PropertyCreate,
    PropertyEdit,
    PropertyStatus,
    ShareInput,
)
from ..territory_service import (
    address_key,
    authorized_property,
    create_property,
    detail,
    duplicate_candidates,
    history,
    increment,
    institutional_date,
    list_properties,
    lock_territory,
    map_data,
    property_snapshot,
    require_version,
    update_property,
    validate_sector,
)

router = APIRouter(tags=["Territorio e inmuebles"])


@router.get("/territory/map-config")
def map_config(auth: Current, db: Db):
    value = institution(db)
    settings = get_settings()
    return {
        "latitude": value.map_lat,
        "longitude": value.map_lng,
        "zoom": value.map_zoom,
        "tile_url": settings.map_tile_url if settings.map_tiles_enabled else None,
        "attribution": "© OpenStreetMap contributors",
    }


@router.get("/territory/map")
def territorial_map(
    auth: Current,
    db: Db,
    sector_id: str | None = None,
    layer: str = Query("properties", pattern="^(properties|sectors|inspections|cases)$"),
    date_from: date | None = None,
    date_to: date | None = None,
):
    return map_data(db, auth.user, sector_id, layer, date_from, date_to)


@router.get("/territory/shared-properties/{property_id}")
def shared_prevention(
    property_id: str,
    auth: Current,
    db: Db,
    offset: int = Query(0, ge=0),
    limit: int = Query(11, ge=1, le=11),
):
    return shared_property(db, auth.user, property_id, offset, limit)


@router.get("/properties")
def properties(
    auth: Current,
    db: Db,
    sector_id: str | None = None,
    status: str | None = Query(None, pattern="^(active|inactive|archived)$"),
    search: str = Query("", max_length=120),
    offset: int = Query(0, ge=0),
    limit: int = Query(50, ge=1, le=100),
):
    return list_properties(
        db,
        auth.user,
        sector_id=sector_id,
        status=status,
        search=search.strip(),
        offset=offset,
        limit=limit,
    )


@router.post("/properties/check-location")
def check_location(payload: LocationInput, auth: Current, db: Db):
    validate_sector(db, auth.user, payload)
    matches = [
        s.name
        for s in db.scalars(
            select(Sector).where(Sector.active.is_(True), Sector.id != payload.sector_id)
        )
        if s.boundary and contains(s.boundary, payload.latitude, payload.longitude)
    ]
    return {
        "possible_duplicate": bool(duplicate_candidates(db, payload)),
        "overlapping_sectors": matches,
    }


@router.post("/properties", status_code=201)
def add_property(payload: PropertyCreate, auth: Current, db: Db):
    value = create_property(db, auth.user, payload)
    commit(db)
    return detail(db, auth.user, value)


@router.get("/properties/{property_id}")
def property_detail(property_id: str, auth: Current, db: Db):
    return detail(db, auth.user, authorized_property(db, auth.user, property_id))


@router.get("/properties/{property_id}/history")
def property_history(
    property_id: str,
    auth: Current,
    db: Db,
    offset: int = Query(0, ge=0),
    limit: int = Query(100, ge=1, le=100),
):
    return history(db, authorized_property(db, auth.user, property_id), offset, limit)


@router.put("/properties/{property_id}")
def edit_property(property_id: str, payload: PropertyEdit, auth: Current, db: Db):
    lock_territory(db)
    value = authorized_property(db, auth.user, property_id)
    update_property(db, auth.user, value, payload)
    commit(db)
    return detail(db, auth.user, value)


@router.patch("/properties/{property_id}/status")
def property_status(property_id: str, payload: PropertyStatus, auth: Admin, db: Db):
    lock_territory(db)
    value = find(db, Property, property_id)
    require_version(value, payload.version)
    if payload.status != "archived":
        if value.duplicate_of_id:
            fail(409, "resolved_duplicate", "El inmueble fue archivado como duplicado.")
        sector = find(db, Sector, value.sector_id)
        if not sector.active:
            fail(409, "inactive_sector", "Reactiva el sector antes de recuperar el inmueble.")
        require_contains(sector.boundary, value.latitude, value.longitude)
        if (
            payload.status == "active"
            and value.status != "active"
            and duplicate_candidates(db, value, value.id)
        ):
            fail(409, "possible_duplicate", "Revisa los posibles duplicados antes de reactivar.")
    before = property_snapshot(value)
    value.status = payload.status
    if value.status != "active":
        value.clear_community_sharing()
    increment(value, auth.user)
    record(
        db,
        auth.user,
        "property.status",
        "property",
        value.id,
        before=before,
        after=property_snapshot(value),
        reason=payload.reason,
    )
    commit(db)
    return detail(db, auth.user, value)


@router.patch("/properties/{property_id}/share")
def share_property(property_id: str, payload: ShareInput, auth: Current, db: Db):
    lock_territory(db)
    value = authorized_property(db, auth.user, property_id)
    require_version(value, payload.version)
    if auth.user.role != "citizen" or (
        payload.share_location
        and (value.primary_citizen_id != auth.user.id or value.status != "active")
    ):
        fail(
            403,
            "consent_forbidden",
            "Solo el ciudadano titular puede autorizar compartir su ubicación.",
        )
    before = property_snapshot(value)
    value.share_location = payload.share_location
    value.share_prevention = payload.share_location and payload.share_prevention
    value.share_campaign = payload.share_location and payload.share_campaign
    value.share_prevention_details = value.share_prevention and payload.share_prevention_details
    value.share_verification = value.share_prevention_details and payload.share_verification
    increment(value, auth.user)
    record(
        db,
        auth.user,
        "property.consent",
        "property",
        value.id,
        before=before,
        after=property_snapshot(value),
    )
    commit(db)
    return detail(db, auth.user, value)


@router.post("/properties/{property_id}/resolve-duplicate")
def resolve_duplicate(property_id: str, payload: DuplicateResolution, auth: Admin, db: Db):
    lock_territory(db)
    value, canonical = find(db, Property, property_id), find(db, Property, payload.canonical_id)
    require_version(value, payload.version)
    if value.id == canonical.id or canonical.status != "active" or value.duplicate_of_id:
        fail(422, "invalid_duplicate", "Selecciona otro inmueble activo como registro principal.")
    if db.scalar(select(Property.id).where(Property.duplicate_of_id == value.id).limit(1)):
        fail(409, "has_duplicates", "El inmueble ya es registro principal de otros duplicados.")
    before = property_snapshot(value)
    value.status, value.duplicate_of_id = "archived", canonical.id
    value.clear_community_sharing()
    increment(value, auth.user)
    record(
        db,
        auth.user,
        "property.duplicate_resolved",
        "property",
        value.id,
        before=before,
        after=property_snapshot(value),
        reason=payload.reason,
    )
    commit(db)
    return detail(db, auth.user, value)


def link_view(db, user, link):
    value = find(db, Property, link.property_id)
    base = {
        "id": link.id,
        "status": link.status,
        "created_at": link.created_at,
        "updated_at": link.updated_at,
        "updated_at_local": institutional_date(link.updated_at, institution(db).timezone),
        "sector_name": find(db, Sector, value.sector_id).name,
    }
    if user.role == "admin":
        citizen = find(db, User, link.citizen_id)
        base.update(
            {
                "property_id": value.id,
                "code": value.code,
                "address": value.address,
                "citizen_name": citizen.name,
                "email": citizen.email,
                "reason": link.reason,
            }
        )
    elif link.status == "approved":
        base.update({"property_id": value.id, "code": value.code})
    return base


def request_link(db, user, value):
    if user.role != "citizen":
        fail(403, "forbidden", "Los vínculos se solicitan desde una cuenta ciudadana.")
    if value is None or value.status != "active":
        fail(404, "link_not_found", "No se encontró una coincidencia disponible para el vínculo.")
    existing = db.scalar(
        select(HouseholdLink).where(
            HouseholdLink.property_id == value.id, HouseholdLink.citizen_id == user.id
        )
    )
    if existing:
        if existing.status in {"pending", "approved"}:
            return existing
        existing.status, existing.reason, existing.decided_by = "pending", "", None
        existing.updated_at = utcnow()
        link = existing
    else:
        link = HouseholdLink(property_id=value.id, citizen_id=user.id)
        db.add(link)
        db.flush()
    record(db, user, "property.link_requested", "property", value.id, after={"link_id": link.id})
    return link


@router.get("/household-links")
def links(
    auth: Current,
    db: Db,
    offset: int = Query(0, ge=0),
    limit: int = Query(100, ge=1, le=100),
    status: str | None = Query(None, pattern="^(pending|approved|rejected|revoked)$"),
):
    stmt = select(HouseholdLink)
    if auth.user.role == "citizen":
        stmt = stmt.where(HouseholdLink.citizen_id == auth.user.id)
    elif auth.user.role != "admin":
        fail(403, "forbidden", "No tienes permiso para gestionar vínculos.")
    if status:
        stmt = stmt.where(HouseholdLink.status == status)
    return [
        link_view(db, auth.user, link)
        for link in db.scalars(
            stmt.order_by(HouseholdLink.updated_at.desc()).offset(offset).limit(limit)
        )
    ]


@router.post("/household-links", status_code=201)
def link_by_code(payload: LinkInput, auth: Current, db: Db):
    lock_territory(db)
    value = db.scalar(select(Property).where(Property.code == payload.code.strip().upper()))
    link = request_link(db, auth.user, value)
    commit(db)
    return link_view(db, auth.user, link)


@router.post("/household-links/locate", status_code=201)
def link_by_location(payload: LocationInput, auth: Current, db: Db):
    lock_territory(db)
    if auth.user.role != "citizen":
        fail(403, "forbidden", "Solo una cuenta ciudadana puede solicitar un vínculo.")
    validate_sector(db, auth.user, payload)
    matches = [
        p
        for p in duplicate_candidates(db, payload)
        if p.sector_id == payload.sector_id
        and p.address_key == address_key(payload.address)
        and p.status == "active"
    ]
    if len(matches) != 1:
        fail(
            409, "link_ambiguous", "Solicita el código del inmueble al responsable para continuar."
        )
    link = request_link(db, auth.user, matches[0])
    commit(db)
    return link_view(db, auth.user, link)


@router.patch("/household-links/{link_id}")
def decide_link(link_id: str, payload: LinkDecision, auth: Admin, db: Db):
    lock_territory(db)
    link = find(db, HouseholdLink, link_id)
    value, citizen = find(db, Property, link.property_id), find(db, User, link.citizen_id)
    if payload.status == "approved" and (
        link.status != "pending"
        or value.status != "active"
        or not citizen.active
        or citizen.role != "citizen"
    ):
        fail(
            409,
            "invalid_link",
            "El vínculo debe estar pendiente y el inmueble y ciudadano activos.",
        )
    if (
        payload.status == "rejected"
        and link.status != "pending"
        or (payload.status == "revoked" and link.status != "approved")
    ):
        fail(409, "invalid_link", "La transición del vínculo no es válida.")
    before = link.status
    link.status, link.reason, link.decided_by = payload.status, payload.reason, auth.user.id
    if payload.status == "approved" and not value.primary_citizen_id:
        value.primary_citizen_id = citizen.id
        increment(value, auth.user)
    if payload.status == "revoked" and value.primary_citizen_id == citizen.id:
        value.primary_citizen_id = None
        value.clear_community_sharing()
        increment(value, auth.user)
    record(
        db,
        auth.user,
        "property.link_decided",
        "property",
        value.id,
        before={"status": before},
        after={"link_id": link.id, "status": link.status},
        reason=payload.reason,
    )
    commit(db)
    return link_view(db, auth.user, link)
