from sqlalchemy import delete, func, select, text
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from .audit import record
from .errors import fail
from .models import CatalogItem, Institution, User, WorkerSector, utcnow
from .schemas import Registration
from .security import hash_password, revoke_sessions


def commit(db: Session):
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        fail(
            409,
            "conflict",
            "El registro ya existe o entra en conflicto con otro registro.",
        )


def find(db: Session, model, entity_id):
    value = db.get(model, entity_id)
    if value is None:
        fail(404, "not_found", "No se encontró el registro.")
    return value


def user_snapshot(user: User) -> dict:
    # Personal email/phone/password omitted from general audit.
    return {
        key: getattr(user, key)
        for key in ("id", "role", "active", "must_change_password", "case_access", "case_verify")
    }


def create_user(
    db: Session,
    payload: Registration,
    role: str,
    actor: User | None,
    *,
    temporary: bool = False,
    case_access: bool = False,
    case_verify: bool = False,
) -> User:
    if case_verify and (not case_access or role == "citizen"):
        fail(422, "invalid_case_permission", "La verificación requiere acceso autorizado a casos.")
    email = str(payload.email).lower()
    if db.scalar(select(User.id).where(User.email == email)):
        fail(409, "email_exists", "Ya existe una cuenta con este correo.")
    user = User(
        name=payload.name,
        email=email,
        phone=payload.phone or None,
        password_hash=hash_password(payload.password),
        role=role,
        must_change_password=temporary,
        case_access=case_access if role != "citizen" else False,
        case_verify=case_verify if role != "citizen" else False,
    )
    db.add(user)
    try:
        db.flush()
    except IntegrityError:
        db.rollback()
        fail(409, "email_exists", "Ya existe una cuenta con este correo.")
    record(db, actor or user, "user.created", "user", user.id, after=user_snapshot(user))
    commit(db)
    return user


def lock_administrator_changes(db: Session):
    # Serialize admin/territory mutations that enforce cross-row invariants.
    db.execute(text("SELECT pg_advisory_xact_lock(360001)"))


def ensure_admin_remains(db: Session, user: User, next_role: str, next_active: bool):
    if user.role == "admin" and user.active and (next_role != "admin" or not next_active):
        count = db.scalar(
            select(func.count())
            .select_from(User)
            .where(User.role == "admin", User.active.is_(True))
        )
        if count <= 1:
            fail(409, "last_admin", "Debe permanecer al menos un administrador activo.")


def invalidate_user_access(db: Session, user: User, actor: User):
    revoke_sessions(db, user.id)
    if user.role != "citizen" or not user.active:
        from .territory_models import Property

        for value in db.scalars(
            select(Property).where(
                Property.primary_citizen_id == user.id, Property.share_location.is_(True)
            )
        ):
            value.share_location = False
            value.share_prevention = False
            value.share_campaign = False
            value.version += 1
            value.updated_by = actor.id
            value.updated_at = utcnow()
            record(
                db,
                actor,
                "property.consent_revoked",
                "property",
                value.id,
                before={"share_location": True},
                after={"share_location": False},
                reason="Cambio de estado o rol del titular",
            )
    if user.role != "worker":
        db.execute(delete(WorkerSector).where(WorkerSector.worker_id == user.id))


def institution(db: Session) -> Institution:
    return find(db, Institution, 1)


def institution_snapshot(value: Institution) -> dict:
    from .schemas import InstitutionInput

    return InstitutionInput.model_validate(value, from_attributes=True).model_dump()


def assignment_ids(db: Session, worker_id: str) -> list[str]:
    return list(
        db.scalars(
            select(WorkerSector.sector_id)
            .where(WorkerSector.worker_id == worker_id)
            .order_by(WorkerSector.sector_id)
        )
    )


DEFAULT_CATALOGS = {
    "property_type": [
        ("home", "Vivienda"),
        ("business", "Establecimiento"),
        ("other", "Otro inmueble"),
    ],
    "space_type": [
        ("patio", "Patio"),
        ("kitchen", "Cocina"),
        ("roof", "Azotea"),
        ("garden", "Jardín"),
        ("other", "Otro espacio"),
    ],
    "water_point_type": [
        ("tank", "Tanque"),
        ("bucket", "Balde"),
        ("drum", "Cilindro"),
        ("pot", "Maceta"),
        ("other", "Otro recipiente"),
    ],
    "education": [
        ("identify", "Identificar recipientes que acumulan agua"),
        ("review", "Revisar el inventario periódicamente"),
    ],
    "recommendation": [
        ("cover", "Mantener los recipientes tapados"),
        ("remove", "Retirar recipientes innecesarios"),
    ],
}


def seed_defaults(db: Session):
    if db.get(Institution, 1) is None:
        db.add(Institution(id=1))
    for category, items in DEFAULT_CATALOGS.items():
        for order, (code, label) in enumerate(items):
            if not db.scalar(
                select(CatalogItem.id).where(
                    CatalogItem.category == category, CatalogItem.code == code
                )
            ):
                db.add(CatalogItem(category=category, code=code, label=label, sort_order=order))
    commit(db)
