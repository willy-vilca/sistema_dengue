import base64
import binascii
from io import BytesIO

from fastapi import APIRouter, Query, Response
from PIL import Image, UnidentifiedImageError
from sqlalchemy import select

from ..audit import record
from ..errors import fail
from ..geometry import contains
from ..models import CatalogItem, Sector
from ..schemas import (
    CatalogEdit,
    CatalogInput,
    CatalogView,
    Category,
    InstitutionInput,
    InstitutionView,
    LogoInput,
    SectorInput,
    SectorView,
)
from ..security import Admin, Current, Db, allowed_sector_ids, require_sector
from ..services import (
    commit,
    find,
    institution,
    institution_snapshot,
    lock_administrator_changes,
)
from ..territory_models import Property

router = APIRouter(tags=["Configuración"])


def institution_view(value):
    return InstitutionView(**institution_snapshot(value), has_logo=value.logo is not None)


@router.get("/institution/public")
def public_institution(db: Db):
    value = institution(db)
    return {
        "name": value.name,
        "locality": value.locality,
        "contact": value.contact,
        "has_logo": value.logo is not None,
    }


@router.get("/institution", response_model=InstitutionView)
def get_institution(auth: Current, db: Db):
    return institution_view(institution(db))


@router.put("/institution", response_model=InstitutionView)
def set_institution(payload: InstitutionInput, auth: Admin, db: Db):
    value = institution(db)
    before = institution_snapshot(value)
    for key, val in payload.model_dump().items():
        setattr(value, key, val)
    record(
        db,
        auth.user,
        "institution.updated",
        "institution",
        "1",
        before=before,
        after=payload.model_dump(),
    )
    commit(db)
    return institution_view(value)


@router.get("/institution/logo")
def get_logo(db: Db):
    value = institution(db)
    if not value.logo:
        fail(404, "no_logo", "No hay logotipo configurado.")
    return Response(
        value.logo,
        media_type=value.logo_type,
        headers={"Cache-Control": "no-cache", "X-Content-Type-Options": "nosniff"},
    )


@router.put("/institution/logo", status_code=204)
def set_logo(payload: LogoInput, auth: Admin, db: Db):
    try:
        raw = base64.b64decode(payload.base64_data, validate=True)
    except ValueError, binascii.Error:
        fail(422, "invalid_image", "El archivo no es una imagen válida.")
    if len(raw) > 500000:
        fail(422, "invalid_image", "Utiliza una imagen PNG o JPG de hasta 500 KB.")
    try:
        with Image.open(BytesIO(raw)) as image:
            expected = "PNG" if payload.content_type == "image/png" else "JPEG"
            if image.format != expected or not (
                1 <= image.width <= 2048 and 1 <= image.height <= 2048
            ):
                fail(422, "invalid_image", "Formato o dimensiones de logotipo inválidos.")
            image.verify()
        with Image.open(BytesIO(raw)) as image:
            clean = image.convert("RGBA" if expected == "PNG" else "RGB")
            clean.thumbnail((512, 512))
            # Re-encode without EXIF, metadata, appended data or arbitrary content.
            buffer = BytesIO()
            clean.save(buffer, format=expected, optimize=True)
            raw = buffer.getvalue()
            if len(raw) > 500000:
                fail(422, "invalid_image", "El logotipo optimizado supera 500 KB.")
    except OSError, UnidentifiedImageError, ValueError, Image.DecompressionBombError:
        fail(422, "invalid_image", "No se pudo validar la imagen.")
    value = institution(db)
    value.logo, value.logo_type = raw, payload.content_type
    record(
        db,
        auth.user,
        "institution.logo_updated",
        "institution",
        "1",
        after={"has_logo": True, "size_bytes": len(raw)},
    )
    commit(db)


@router.delete("/institution/logo", status_code=204)
def delete_logo(auth: Admin, db: Db):
    value = institution(db)
    value.logo, value.logo_type = None, None
    record(db, auth.user, "institution.logo_removed", "institution", "1")
    commit(db)


@router.get("/sectors", response_model=list[SectorView])
def sectors(auth: Current, db: Db):
    stmt = select(Sector)
    if auth.user.role != "admin":
        stmt = stmt.where(Sector.id.in_(allowed_sector_ids(db, auth.user)))
    return list(db.scalars(stmt.order_by(Sector.name, Sector.id)))


@router.get("/sectors/{sector_id}", response_model=SectorView)
def sector_detail(sector_id: str, auth: Current, db: Db):
    if auth.user.role == "worker":
        require_sector(db, auth.user, sector_id)
    elif auth.user.role == "citizen" and sector_id not in allowed_sector_ids(db, auth.user):
        fail(404, "not_found", "No se encontró el sector.")
    return find(db, Sector, sector_id)


def sector_snapshot(value: Sector):
    return SectorView.model_validate(value).model_dump()


def validate_parent(db: Db, parent_id: str | None, own_id: str | None):
    visited = {own_id}
    while parent_id:
        if parent_id in visited:
            fail(
                422,
                "territory_cycle",
                "La jerarquía territorial no puede tener ciclos.",
            )
        visited.add(parent_id)
        parent = find(db, Sector, parent_id)
        if not parent.active:
            fail(422, "inactive_parent", "El territorio superior debe estar activo.")
        parent_id = parent.parent_id


@router.post("/sectors", response_model=SectorView, status_code=201)
def create_sector(payload: SectorInput, auth: Admin, db: Db):
    lock_administrator_changes(db)
    validate_parent(db, payload.parent_id, None)
    value = Sector(**payload.model_dump())
    db.add(value)
    # Collision is checked explicitly; concurrent writes serialized.
    if db.scalar(
        select(Sector.id).where(Sector.code == payload.code),
        execution_options={"autoflush": False},
    ):
        fail(409, "sector_code_exists", "Ya existe un territorio con este código.")
    db.flush()
    record(
        db,
        auth.user,
        "sector.created",
        "sector",
        value.id,
        after=sector_snapshot(value),
    )
    commit(db)
    return value


@router.put("/sectors/{sector_id}", response_model=SectorView)
def edit_sector(sector_id: str, payload: SectorInput, auth: Admin, db: Db):
    lock_administrator_changes(db)
    value = find(db, Sector, sector_id)
    validate_parent(db, payload.parent_id, sector_id)
    # An older client may omit boundary. Preserve the existing perimeter in that case.
    if "boundary" not in payload.model_fields_set:
        payload.boundary = value.boundary
    residents = db.execute(
        select(Property.latitude, Property.longitude).where(
            Property.sector_id == sector_id, Property.status != "archived"
        )
    ).all()
    if residents and (
        not payload.active
        or any(not contains(payload.boundary, lat, lng) for lat, lng in residents)
    ):
        fail(
            409,
            "sector_has_properties",
            "Reasigna los inmuebles antes de desactivar o reducir el perímetro.",
        )
    if not payload.active and db.scalar(
        select(Sector.id).where(Sector.parent_id == sector_id, Sector.active.is_(True)).limit(1)
    ):
        fail(
            409,
            "active_children",
            "Desactiva o reasigna primero los territorios dependientes.",
        )
    before = sector_snapshot(value)
    for key, val in payload.model_dump().items():
        setattr(value, key, val)
    record(
        db,
        auth.user,
        "sector.updated",
        "sector",
        value.id,
        before=before,
        after=sector_snapshot(value),
    )
    commit(db)
    return value


@router.get("/catalogs", response_model=list[CatalogView])
def catalogs(
    auth: Current,
    db: Db,
    category: Category | None = None,
    include_inactive: bool = False,
    offset: int = Query(0, ge=0),
    limit: int = Query(100, ge=1, le=200),
):
    stmt = select(CatalogItem)
    if category:
        stmt = stmt.where(CatalogItem.category == category)
    if auth.user.role != "admin" or not include_inactive:
        stmt = stmt.where(CatalogItem.active.is_(True))
    return list(
        db.scalars(
            stmt.order_by(
                CatalogItem.category, CatalogItem.sort_order, CatalogItem.label, CatalogItem.id
            )
            .offset(offset)
            .limit(limit)
        )
    )


def catalog_snapshot(value: CatalogItem):
    return CatalogView.model_validate(value).model_dump()


@router.post("/catalogs", response_model=CatalogView, status_code=201)
def create_catalog(payload: CatalogInput, auth: Admin, db: Db):
    value = CatalogItem(**payload.model_dump())
    if db.scalar(
        select(CatalogItem.id).where(
            CatalogItem.code == value.code, CatalogItem.category == value.category
        )
    ):
        fail(409, "catalog_code_exists", "Ya existe este código en el catálogo.")
    db.add(value)
    from sqlalchemy.exc import IntegrityError

    try:
        db.flush()
    except IntegrityError:
        db.rollback()
        fail(409, "catalog_code_exists", "Ya existe este código en el catálogo.")
    record(
        db,
        auth.user,
        "catalog.created",
        "catalog",
        value.id,
        after=catalog_snapshot(value),
    )
    commit(db)
    return value


@router.patch("/catalogs/{item_id}", response_model=CatalogView)
def edit_catalog(item_id: str, payload: CatalogEdit, auth: Admin, db: Db):
    value = find(db, CatalogItem, item_id)
    before = catalog_snapshot(value)
    for key, val in payload.model_dump().items():
        setattr(value, key, val)
    record(
        db,
        auth.user,
        "catalog.updated",
        "catalog",
        value.id,
        before=before,
        after=catalog_snapshot(value),
    )
    commit(db)
    return value
