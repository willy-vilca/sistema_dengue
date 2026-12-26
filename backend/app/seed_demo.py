"""Optional, explicitly invoked synthetic Ica demo. Never seeds automatically."""

from sqlalchemy import select
from sqlalchemy.orm import Session

from .audit import record
from .db import get_engine
from .models import CatalogItem, Sector, User
from .services import commit, lock_administrator_changes
from .territory_models import Property
from .territory_schemas import PropertyCreate
from .territory_service import create_property

DEMO = (
    ("D360-DEMO-A", "Sector ficticio Ica A", -14.05, -75.69),
    ("D360-DEMO-B", "Sector ficticio Ica B", -14.05, -75.67),
)


def seed_demo(db):
    """Only synthetic points/labels, no actual address, resident or case record."""
    lock_administrator_changes(db)
    admin = db.scalar(select(User).where(User.role == "admin", User.active.is_(True)).limit(1))
    if admin is None:
        raise RuntimeError("Inicializa el administrador antes de cargar la demostración.")
    category = db.scalar(
        select(CatalogItem).where(
            CatalogItem.category == "property_type",
            CatalogItem.code == "home",
            CatalogItem.active.is_(True),
        )
    )
    space = db.scalar(
        select(CatalogItem).where(
            CatalogItem.category == "space_type",
            CatalogItem.code == "patio",
            CatalogItem.active.is_(True),
        )
    )
    if category is None or space is None:
        raise RuntimeError("Los catálogos Vivienda y Patio deben estar activos.")
    for code, name, lat, lng in DEMO:
        sector = db.scalar(select(Sector).where(Sector.code == code))
        if sector:
            # Never overwrite sectors that the administrator may have changed.
            continue
        ring = [
            [lng, lat],
            [lng + 0.008, lat],
            [lng + 0.008, lat + 0.008],
            [lng, lat + 0.008],
            [lng, lat],
        ]
        sector = Sector(name=name, code=code, boundary={"type": "Polygon", "coordinates": [ring]})
        db.add(sector)
        db.flush()
        record(db, admin, "sector.created", "sector", sector.id, after={"code": code, "demo": True})
        from uuid import NAMESPACE_URL, uuid5

        payload = PropertyCreate(
            request_id=uuid5(NAMESPACE_URL, code),
            sector_id=sector.id,
            address=f"Inmueble sintético {code[-1]} (sin domicilio real)",
            reference="Punto de prueba; no representa un hogar real.",
            latitude=lat + 0.004,
            longitude=lng + 0.004,
            property_type_id=category.id,
            location_source="manual",
            floors=2,
            spaces=[{"name": "Patio ficticio", "type_id": space.id, "floor": 1}],
        )
        if not db.scalar(
            select(Property.id).where(
                Property.created_by == admin.id, Property.request_id == str(payload.request_id)
            )
        ):
            create_property(db, admin, payload)
    commit(db)


if __name__ == "__main__":
    import argparse

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--confirm-synthetic", action="store_true", required=True)
    parser.parse_args()
    with Session(get_engine(), expire_on_commit=False) as session:
        seed_demo(session)
    print("Demostración territorial sintética preparada.")
