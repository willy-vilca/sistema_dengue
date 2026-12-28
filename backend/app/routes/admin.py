from datetime import date
from zoneinfo import ZoneInfo

from fastapi import APIRouter, Query
from sqlalchemy import delete, func, or_, select

from ..audit import record
from ..errors import fail
from ..models import AuditEvent, Sector, User, WorkerSector
from ..report_filters import Filters
from ..schemas import (
    Assignments,
    AuditView,
    CreateUser,
    ResetPassword,
    Role,
    UserEdit,
    UserView,
)
from ..security import Admin, Db, hash_password, revoke_sessions
from ..services import (
    assignment_ids,
    commit,
    create_user,
    ensure_admin_remains,
    find,
    institution,
    invalidate_user_access,
    lock_administrator_changes,
    user_snapshot,
)

router = APIRouter(prefix="/admin", tags=["Administración"])


@router.get("/summary")
def summary(auth: Admin, db: Db):
    counts = dict(
        db.execute(
            select(User.role, func.count()).where(User.active.is_(True)).group_by(User.role)
        ).all()
    )
    return {
        "citizens": counts.get("citizen", 0),
        "workers": counts.get("worker", 0),
        "admins": counts.get("admin", 0),
        "sectors": db.scalar(
            select(func.count()).select_from(Sector).where(Sector.active.is_(True))
        ),
        "audit_events": db.scalar(select(func.count()).select_from(AuditEvent)),
    }


@router.get("/users", response_model=list[UserView])
def users(
    auth: Admin,
    db: Db,
    search: str = Query("", max_length=120),
    role: Role | None = None,
    active: bool | None = None,
    offset: int = Query(0, ge=0),
    limit: int = Query(50, ge=1, le=100),
):
    stmt = select(User)
    if search:
        stmt = stmt.where(
            or_(
                User.name.icontains(search, autoescape=True),
                User.email.icontains(search, autoescape=True),
            )
        )
    if role:
        stmt = stmt.where(User.role == role)
    if active is not None:
        stmt = stmt.where(User.active.is_(active))
    return list(db.scalars(stmt.order_by(User.name, User.id).offset(offset).limit(limit)))


@router.post("/users", response_model=UserView, status_code=201)
def new_user(payload: CreateUser, auth: Admin, db: Db):
    return create_user(
        db,
        payload,
        payload.role,
        auth.user,
        temporary=True,
        case_access=payload.case_access,
        case_verify=payload.case_verify,
    )


@router.patch("/users/{user_id}", response_model=UserView)
def edit_user(user_id: str, payload: UserEdit, auth: Admin, db: Db):
    lock_administrator_changes(db)
    user = find(db, User, user_id)
    if user.id == auth.user.id and (payload.role != "admin" or not payload.active):
        fail(
            409,
            "self_lockout",
            "No puedes desactivar ni reducir los permisos de tu propia cuenta.",
        )
    ensure_admin_remains(db, user, payload.role, payload.active)
    email = str(payload.email).lower()
    if db.scalar(select(User.id).where(User.email == email, User.id != user.id)):
        fail(409, "email_exists", "Ya existe una cuenta con este correo.")
    before = user_snapshot(user)
    before["name"] = user.name
    email_changed = user.email != email
    phone_changed = user.phone != (payload.phone or None)
    if payload.case_verify and (not payload.case_access or payload.role == "citizen"):
        fail(422, "invalid_case_permission", "La verificación requiere acceso autorizado a casos.")
    old_identity = (user.email, user.role, user.active, user.case_access, user.case_verify)
    user.name, user.email, user.phone = payload.name, email, payload.phone or None
    user.role, user.active = payload.role, payload.active
    user.case_access = payload.case_access if user.role != "citizen" else False
    user.case_verify = payload.case_verify if user.role != "citizen" else False
    if old_identity != (user.email, user.role, user.active, user.case_access, user.case_verify):
        invalidate_user_access(db, user, auth.user)
    record(
        db,
        auth.user,
        "user.updated",
        "user",
        user.id,
        before=before,
        after={
            **user_snapshot(user),
            "name": user.name,
            "email_changed": email_changed,
            "phone_changed": phone_changed,
        },
        reason=payload.reason,
    )
    commit(db)
    return user


@router.post("/users/{user_id}/reset-password", status_code=204)
def reset_password(user_id: str, payload: ResetPassword, auth: Admin, db: Db):
    user = find(db, User, user_id)
    if user.id == auth.user.id:
        fail(409, "self_reset", "Utiliza el cambio de contraseña en tu perfil.")
    user.password_hash = hash_password(payload.temporary_password)
    user.must_change_password = True
    revoke_sessions(db, user.id)
    record(db, auth.user, "auth.password_reset", "user", user.id, reason=payload.reason)
    commit(db)


@router.post("/users/{user_id}/revoke-sessions", status_code=204)
def revoke(user_id: str, auth: Admin, db: Db):
    user = find(db, User, user_id)
    revoke_sessions(db, user.id)
    record(db, auth.user, "auth.sessions_revoked", "user", user.id)
    commit(db)


@router.get("/users/{user_id}/sectors")
def get_assignments(user_id: str, auth: Admin, db: Db):
    user = find(db, User, user_id)
    if user.role != "worker":
        fail(400, "not_worker", "Solo se pueden asignar sectores a trabajadores.")
    return {"sector_ids": assignment_ids(db, user.id)}


@router.put("/users/{user_id}/sectors")
def assign(user_id: str, payload: Assignments, auth: Admin, db: Db):
    lock_administrator_changes(db)
    user = find(db, User, user_id)
    if user.role != "worker" or not user.active:
        fail(400, "not_worker", "Selecciona un trabajador activo.")
    valid = set(
        db.scalars(
            select(Sector.id).where(Sector.id.in_(payload.sector_ids), Sector.active.is_(True))
        )
    )
    if valid != set(payload.sector_ids):
        fail(
            422,
            "invalid_sectors",
            "Uno o más sectores no existen o están desactivados.",
        )
    old = assignment_ids(db, user.id)
    db.execute(delete(WorkerSector).where(WorkerSector.worker_id == user.id))
    db.add_all(WorkerSector(worker_id=user.id, sector_id=i) for i in payload.sector_ids)
    record(
        db,
        auth.user,
        "worker.sectors_assigned",
        "user",
        user.id,
        before={"sector_ids": old},
        after={"sector_ids": payload.sector_ids},
    )
    commit(db)
    return {"sector_ids": sorted(payload.sector_ids)}


@router.get("/audit", response_model=list[AuditView])
def audit(
    auth: Admin,
    db: Db,
    action: str | None = Query(None, max_length=60),
    actor: str | None = Query(None, max_length=120),
    entity: str | None = Query(None, max_length=60),
    entity_id: str | None = Query(None, max_length=80),
    date_from: date | None = None,
    date_to: date | None = None,
    offset: int = Query(0, ge=0),
    limit: int = Query(50, ge=1, le=100),
):
    stmt = select(AuditEvent, User.name).outerjoin(User, User.id == AuditEvent.actor_id)
    if actor:
        stmt = stmt.where(
            or_(AuditEvent.actor_id == actor, User.name.icontains(actor, autoescape=True))
        )
    if entity:
        stmt = stmt.where(AuditEvent.entity == entity)
    if entity_id:
        stmt = stmt.where(AuditEvent.entity_id == entity_id)
    stmt = (
        Filters(date_from=date_from, date_to=date_to)
        .validate(db)
        .period(stmt, AuditEvent.occurred_at, timestamp=True)
    )
    if action:
        stmt = stmt.where(AuditEvent.action == action)
    timezone = institution(db).timezone
    events = db.execute(
        stmt.order_by(AuditEvent.occurred_at.desc(), AuditEvent.id).offset(offset).limit(limit)
    )
    return [
        AuditView.model_validate(event).model_copy(
            update={
                "occurred_at_local": event.occurred_at.astimezone(ZoneInfo(timezone)).strftime(
                    "%d/%m/%Y %H:%M"
                ),
                "timezone": timezone,
                "actor_name": name,
                "source": "Sistema" if event.actor_id is None else "Cuenta autenticada",
            }
        )
        for event, name in events
    ]
