"""Territorial authorization, invariants and views shared by all endpoints."""

from unicodedata import combining, normalize
from uuid import uuid4
from zoneinfo import ZoneInfo

from sqlalchemy import and_, or_, select
from sqlalchemy.orm import Session

from .audit import record
from .errors import fail
from .geometry import contains, distance_m, require_contains
from .models import AuditEvent, CatalogItem, Sector, User, utcnow
from .prevention_metrics import aggregate, summaries
from .prevention_models import WaterPoint
from .security import allowed_sector_ids
from .services import find, institution, lock_administrator_changes
from .territory_models import HouseholdLink, Property, PropertySpace

DUPLICATE_METERS = 20


def lock_territory(db):
    # Same lock as sector edits; prevents cross-row races with boundaries and duplicate checks.
    lock_administrator_changes(db)


def accessible_properties(db: Session, user: User):
    stmt = select(Property)
    if user.role == "citizen":
        stmt = stmt.where(
            Property.id.in_(
                select(HouseholdLink.property_id).where(
                    HouseholdLink.citizen_id == user.id, HouseholdLink.status == "approved"
                )
            )
        )
    elif user.role == "worker":
        stmt = stmt.where(Property.sector_id.in_(allowed_sector_ids(db, user)))
    return stmt


def community_sector_ids(db, user):
    """Only active sectors of active homes linked to this citizen."""
    return set(
        db.scalars(
            accessible_properties(db, user)
            .with_only_columns(Property.sector_id)
            .where(
                Property.status == "active", Property.sector_id.in_(allowed_sector_ids(db, user))
            )
        )
    )


def authorized_property(db, user, property_id):
    value = db.scalar(accessible_properties(db, user).where(Property.id == property_id))
    if value is None:
        fail(404, "not_found", "No se encontró el inmueble.")
    return value


def validate_sector(db, user, location):
    sector = find(db, Sector, location.sector_id)
    if not sector.active or sector.id not in allowed_sector_ids(db, user):
        fail(403, "territory_forbidden", "Selecciona un sector activo y autorizado.")
    require_contains(sector.boundary, location.latitude, location.longitude)
    return sector


def address_key(address):
    return " ".join(
        "".join(c for c in normalize("NFKD", address.casefold()) if not combining(c)).split()
    )[:200]


def duplicate_candidates(db, location, exclude_id=None):
    # The bounded spatial query also detects nearby points across configured sector boundaries.
    lat, lng = location.latitude, location.longitude
    stmt = select(Property).where(
        Property.status != "archived",
        or_(
            and_(
                Property.sector_id == location.sector_id,
                Property.address_key == address_key(location.address),
            ),
            and_(
                Property.latitude.between(lat - 0.0003, lat + 0.0003),
                Property.longitude.between(lng - 0.004, lng + 0.004),
            ),
        ),
    )
    if exclude_id:
        stmt = stmt.where(Property.id != exclude_id)
    return [
        p
        for p in db.scalars(stmt)
        if (
            (p.sector_id == location.sector_id and p.address_key == address_key(location.address))
            or distance_m(lat, lng, p.latitude, p.longitude) <= DUPLICATE_METERS
        )
    ]


def guard_duplicate(db, user, payload, exclude_id=None):
    if duplicate_candidates(db, payload, exclude_id) and not (
        user.role == "admin" and payload.duplicate_reason
    ):
        fail(
            409,
            "possible_duplicate",
            "Existe una posible coincidencia. Solicita un vínculo o revisión administrativa.",
        )


def category_item(db, item_id, category, previous_id=None):
    item = find(db, CatalogItem, item_id)
    if item.category != category or (not item.active and item.id != previous_id):
        fail(422, "invalid_catalog", "Selecciona una opción vigente del catálogo correspondiente.")
    return item


def property_snapshot(value):
    # No address, coordinates, residents or free text in the general audit.
    return {
        k: getattr(value, k)
        for k in (
            "sector_id",
            "status",
            "floors",
            "property_type_id",
            "version",
            "share_location",
            "share_prevention",
            "share_campaign",
            "share_prevention_details",
            "share_verification",
            "duplicate_of_id",
        )
    }


def save_spaces(db, user, value, requested):
    existing = {
        s.id: s
        for s in db.scalars(select(PropertySpace).where(PropertySpace.property_id == value.id))
    }
    retained = set()
    changed = False
    for item in requested:
        old = existing.get(item.id) if item.id else None
        if item.id and old is None:
            fail(422, "invalid_space", "El espacio no pertenece al inmueble.")
        category_item(db, item.type_id, "space_type", old.type_id if old else None)
        fields = item.model_dump(exclude={"id"})
        if old:
            retained.add(old.id)
            if not old.active or any(getattr(old, k) != v for k, v in fields.items()):
                changed = True
                for key, field in fields.items():
                    setattr(old, key, field)
                old.active, old.updated_by = True, user.id
                record(db, user, "space.updated", "property", value.id, after={"space_id": old.id})
        else:
            changed = True
            space = PropertySpace(
                property_id=value.id, **fields, created_by=user.id, updated_by=user.id
            )
            db.add(space)
            db.flush()
            record(db, user, "space.created", "property", value.id, after={"space_id": space.id})
    for old in existing.values():
        if old.id not in retained and old.active:
            if db.scalar(
                select(WaterPoint.id)
                .where(WaterPoint.space_id == old.id, WaterPoint.status != "eliminated")
                .limit(1)
            ):
                fail(
                    409,
                    "space_has_points",
                    "Traslada o elimina los puntos activos antes de retirar el espacio.",
                )
            changed = True
            old.active, old.updated_by = False, user.id
            record(db, user, "space.archived", "property", value.id, after={"space_id": old.id})
    return changed


def write_property_fields(value, payload):
    for key in (
        "sector_id",
        "address",
        "reference",
        "latitude",
        "longitude",
        "location_source",
        "property_type_id",
        "floors",
    ):
        setattr(value, key, getattr(payload, key))
    value.address_key = address_key(payload.address)


def create_property(db, user, payload):
    lock_territory(db)
    previous = db.scalar(
        select(Property).where(
            Property.created_by == user.id, Property.request_id == str(payload.request_id)
        )
    )
    if previous:
        return authorized_property(db, user, previous.id)
    validate_sector(db, user, payload)
    guard_duplicate(db, user, payload)
    category_item(db, payload.property_type_id, "property_type")
    value = Property(
        code="INM-" + uuid4().hex[:16].upper(),
        request_id=str(payload.request_id),
        created_by=user.id,
        updated_by=user.id,
        primary_citizen_id=user.id if user.role == "citizen" else None,
    )
    write_property_fields(value, payload)
    db.add(value)
    db.flush()
    save_spaces(db, user, value, payload.spaces)
    if user.role == "citizen":
        db.add(
            HouseholdLink(
                property_id=value.id, citizen_id=user.id, status="approved", decided_by=user.id
            )
        )
    record(
        db,
        user,
        "property.created",
        "property",
        value.id,
        after=property_snapshot(value),
        reason=payload.duplicate_reason if user.role == "admin" else None,
    )
    return value


def require_version(value, version):
    if value.version != version:
        fail(409, "stale_version", "El inmueble cambió. Actualiza la ficha antes de guardar.")


def increment(value, user):
    value.version += 1
    value.updated_by = user.id
    value.updated_at = utcnow()


def update_property(db, user, value, payload):
    require_version(value, payload.version)
    if value.status == "archived" and (user.role != "admin" or value.duplicate_of_id):
        fail(409, "archived", "Reactiva el inmueble antes de editarlo.")
    if value.sector_id != payload.sector_id and user.role == "citizen":
        fail(
            403, "sector_change_forbidden", "Solicita la reasignación del sector al administrador."
        )
    validate_sector(db, user, payload)
    # Only recheck duplicates when location/address changes; a resolved false positive remains editable.
    if any(
        getattr(value, k) != getattr(payload, k)
        for k in ("sector_id", "address", "latitude", "longitude")
    ):
        guard_duplicate(db, user, payload, value.id)
    category_item(db, payload.property_type_id, "property_type", value.property_type_id)
    before = property_snapshot(value)
    # Consent is specific to the previously declared location; moving it requires fresh consent.
    if (value.sector_id, value.latitude, value.longitude) != (
        payload.sector_id,
        payload.latitude,
        payload.longitude,
    ):
        value.clear_community_sharing()
    floors_changed = value.floors != payload.floors
    write_property_fields(value, payload)
    if save_spaces(db, user, value, payload.spaces) or floors_changed:
        value.prevention_revision += 1
    increment(value, user)
    record(
        db,
        user,
        "property.updated",
        "property",
        value.id,
        before=before,
        after=property_snapshot(value),
        reason=payload.reason,
    )


def institutional_date(value, zone):
    return value.astimezone(ZoneInfo(zone)).strftime("%d/%m/%Y %H:%M")


def summary(value, sector_name, type_label, zone, prevention=None):
    return {
        **{
            k: getattr(value, k)
            for k in (
                "id",
                "code",
                "sector_id",
                "address",
                "reference",
                "latitude",
                "longitude",
                "location_source",
                "floors",
                "status",
                "version",
                "property_type_id",
            )
        },
        "sector_name": sector_name,
        "type_label": type_label,
        "created_at": value.created_at,
        "updated_at": value.updated_at,
        "created_at_local": institutional_date(value.created_at, zone),
        "updated_at_local": institutional_date(value.updated_at, zone),
        "timezone": zone,
        "prevention_status": prevention["status"] if prevention else "not_evaluated",
        "prevention_counts": (
            {key: prevention[key] for key in ("active", "protected", "risk", "pending")}
            if prevention
            else None
        ),
    }


def detail(db, user, value):
    sector = find(db, Sector, value.sector_id)
    result = summary(
        value,
        sector.name,
        find(db, CatalogItem, value.property_type_id).label,
        institution(db).timezone,
        summaries(db, [value], institution(db).review_days)[value.id],
    )
    result.update(
        {
            "share_location": value.share_location,
            "share_prevention": value.share_prevention,
            "share_campaign": value.share_campaign,
            "share_prevention_details": value.share_prevention_details,
            "share_verification": value.share_verification,
            "can_share": user.role == "citizen"
            and value.primary_citizen_id == user.id
            and value.status == "active",
            "duplicate_of_id": value.duplicate_of_id if user.role == "admin" else None,
            "created_by": find(db, User, value.created_by).name,
            "updated_by": find(db, User, value.updated_by).name,
            "spaces": [
                {
                    "id": s.id,
                    "type_id": s.type_id,
                    "name": s.name,
                    "floor": s.floor,
                    "active": s.active,
                    "type_label": label,
                }
                for s, label in db.execute(
                    select(PropertySpace, CatalogItem.label)
                    .join(CatalogItem, CatalogItem.id == PropertySpace.type_id)
                    .where(PropertySpace.property_id == value.id)
                    .order_by(PropertySpace.floor, PropertySpace.name)
                )
            ],
        }
    )
    result["overlapping_sectors"] = [
        s.name
        for s in db.scalars(
            select(Sector).where(
                Sector.active.is_(True),
                Sector.id != value.sector_id,
            )
        )
        if contains(s.boundary, value.latitude, value.longitude)
    ]
    if user.role != "citizen":
        result["residents"] = [
            {"name": u.name, "email": u.email, "phone": u.phone}
            for u in db.scalars(
                select(User)
                .join(HouseholdLink, HouseholdLink.citizen_id == User.id)
                .where(
                    HouseholdLink.property_id == value.id,
                    HouseholdLink.status == "approved",
                    User.role == "citizen",
                    User.active.is_(True),
                )
            )
        ]
    return result


def history(db, value, offset=0, limit=100):
    zone = institution(db).timezone
    return [
        {
            "action": event.action,
            "actor": name,
            "role": event.actor_role,
            "occurred_at": event.occurred_at,
            "occurred_at_local": institutional_date(event.occurred_at, zone),
            "timezone": zone,
        }
        for event, name in db.execute(
            select(AuditEvent, User.name)
            .outerjoin(User, AuditEvent.actor_id == User.id)
            .where(AuditEvent.entity == "property", AuditEvent.entity_id == value.id)
            .order_by(AuditEvent.occurred_at.desc(), AuditEvent.id)
            .offset(offset)
            .limit(limit)
        )
    ]


def list_properties(db, user, *, sector_id, status, search, offset, limit):
    stmt = accessible_properties(db, user)
    if sector_id:
        stmt = stmt.where(Property.sector_id == sector_id)
    if status:
        stmt = stmt.where(Property.status == status)
    if search:
        stmt = stmt.where(
            or_(
                Property.address.icontains(search, autoescape=True),
                Property.code.icontains(search, autoescape=True),
            )
        )
    # Querying authorized list only; wildcard search never grants access.
    rows = db.execute(
        stmt.add_columns(Sector.name, CatalogItem.label)
        .join(Sector, Sector.id == Property.sector_id)
        .join(CatalogItem, CatalogItem.id == Property.property_type_id)
        .order_by(Property.updated_at.desc(), Property.id)
        .offset(offset)
        .limit(limit)
    ).all()
    config = institution(db)
    states = summaries(db, [row[0] for row in rows], config.review_days)
    return [summary(*row, config.timezone, states[row[0].id]) for row in rows]


def map_data(db, user, sector_id, layer, date_from=None, date_to=None):
    if date_from and date_to and date_from > date_to:
        fail(422, "invalid_period", "Selecciona un período válido.")
    if layer == "cases":
        from .case_service import map_data as case_map

        return case_map(db, user, sector_id, date_from, date_to)
    sectors = list(
        db.scalars(
            select(Sector)
            .where(
                Sector.active.is_(True),
                Sector.id.in_(allowed_sector_ids(db, user)),
            )
            .order_by(Sector.name)
        )
    )
    own = accessible_properties(db, user).where(Property.status == "active")
    if user.role == "citizen":
        # Scope community aggregates to sectors where this citizen has an approved active home.
        home_sector_ids = community_sector_ids(db, user)
        sectors = [s for s in sectors if s.id in home_sector_ids]
    if sector_id:
        sectors = [s for s in sectors if s.id == sector_id]
    ids = [s.id for s in sectors]
    all_homes = list(
        db.scalars(select(Property).where(Property.status == "active", Property.sector_id.in_(ids)))
    )
    states = summaries(db, all_homes, institution(db).review_days)
    by_sector = {sid: [] for sid in ids}
    for home in all_homes:
        by_sector[home.sector_id].append(home)
    markers = []
    if layer == "properties":
        for p in db.scalars(
            own.where(Property.sector_id.in_(ids)).order_by(Property.id).limit(2000)
        ):
            markers.append(
                {
                    "id": p.id,
                    "latitude": p.latitude,
                    "longitude": p.longitude,
                    "code": p.code,
                    "sector_id": p.sector_id,
                    "kind": "authorized",
                    "prevention_status": states[p.id]["status"],
                }
            )
        if user.role == "citizen":
            own_ids = own.with_only_columns(Property.id)
            # Legacy consent shares location/summary only; details have explicit separate opt-in.
            for p in db.scalars(
                select(Property)
                .join(User, User.id == Property.primary_citizen_id)
                .join(
                    HouseholdLink,
                    (HouseholdLink.property_id == Property.id)
                    & (HouseholdLink.citizen_id == User.id),
                )
                .where(
                    HouseholdLink.status == "approved",
                    Property.status == "active",
                    Property.share_location.is_(True),
                    User.active.is_(True),
                    User.role == "citizen",
                    Property.sector_id.in_(ids),
                    Property.id.not_in(own_ids),
                )
                .order_by(Property.id)
                .limit(2000)
            ):
                marker = {"latitude": p.latitude, "longitude": p.longitude, "kind": "shared"}
                if p.share_prevention:
                    marker["prevention_status"] = states[p.id]["status"]
                    if p.share_prevention_details:
                        # This identifier is accepted only by the public projection route.
                        marker["id"] = "shared:" + p.id
                        marker["code"] = "Vivienda con prevención compartida"
                markers.append(marker)
    if layer == "inspections":
        from .inspection_service import inspection_markers

        markers = inspection_markers(db, user, ids, date_from, date_to)
    return {
        "sectors": [
            {
                "id": s.id,
                "name": s.name,
                "boundary": s.boundary,
                **aggregate(by_sector[s.id], states),
            }
            for s in sectors
        ],
        "markers": markers,
        "layer": layer,
    }
