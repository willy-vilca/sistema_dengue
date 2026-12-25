from dataclasses import dataclass
from datetime import timedelta
from hashlib import sha256
from secrets import token_urlsafe
from threading import Lock
from time import monotonic
from typing import Annotated

from argon2 import PasswordHasher
from argon2.exceptions import InvalidHashError, VerificationError
from fastapi import Depends, Request
from sqlalchemy import select, update
from sqlalchemy.orm import Session

from .config import get_settings
from .db import get_db
from .errors import fail
from .models import LoginSession, Sector, User, WorkerSector, utcnow

COOKIE = "dengue360_session"
hasher = PasswordHasher()
# Equalize work for nonexistent accounts. This hash is not a real credential.
_dummy_hash = hasher.hash(token_urlsafe(32))
Db = Annotated[Session, Depends(get_db)]


def hash_password(value: str) -> str:
    return hasher.hash(value)


def verify_password(value: str, hashed: str | None) -> bool:
    try:
        result = hasher.verify(hashed or _dummy_hash, value)
        return bool(result and hashed)
    except VerificationError, InvalidHashError:
        return False


def token_digest(token: str) -> str:
    return sha256(token.encode()).hexdigest()


def issue_session(db: Session, user: User) -> tuple[str, LoginSession]:
    token = token_urlsafe(48)
    session = LoginSession(
        user_id=user.id,
        token_hash=token_digest(token),
        expires_at=utcnow() + timedelta(hours=get_settings().session_hours),
    )
    db.add(session)
    return token, session


def revoke_sessions(db: Session, user_id: str, except_id: str | None = None):
    stmt = update(LoginSession).where(
        LoginSession.user_id == user_id, LoginSession.revoked_at.is_(None)
    )
    if except_id:
        stmt = stmt.where(LoginSession.id != except_id)
    db.execute(stmt.values(revoked_at=utcnow()))


@dataclass(frozen=True)
class Auth:
    user: User
    session: LoginSession


def authenticate(request: Request, db: Db) -> Auth:
    authorization = request.headers.get("Authorization", "")
    token = (
        authorization[7:] if authorization.startswith("Bearer ") else request.cookies.get(COOKIE)
    )
    if not token or len(token) > 160:
        fail(401, "unauthenticated", "Inicia sesión para continuar.")
    row = db.execute(
        select(LoginSession, User)
        .join(User, User.id == LoginSession.user_id)
        .where(
            LoginSession.token_hash == token_digest(token),
            LoginSession.revoked_at.is_(None),
            LoginSession.expires_at > utcnow(),
            User.active.is_(True),
        )
    ).one_or_none()
    if row is None:
        fail(401, "session_expired", "Tu sesión ha finalizado. Inicia sesión nuevamente.")
    return Auth(user=row[1], session=row[0])


AnyAuth = Annotated[Auth, Depends(authenticate)]


def ready_auth(auth: AnyAuth) -> Auth:
    if auth.user.must_change_password:
        fail(403, "password_change_required", "Debes cambiar tu contraseña temporal.")
    return auth


Current = Annotated[Auth, Depends(ready_auth)]


def administrator(auth: Current) -> Auth:
    if auth.user.role != "admin":
        fail(403, "forbidden", "No tienes permiso para esta operación.")
    return auth


Admin = Annotated[Auth, Depends(administrator)]


def allowed_sector_ids(db: Session, user: User) -> list[str]:
    """Exact active assignments; later modules must call require_sector before access."""
    stmt = select(Sector.id).where(Sector.active.is_(True))
    if user.role == "worker":
        stmt = stmt.join(WorkerSector, WorkerSector.sector_id == Sector.id).where(
            WorkerSector.worker_id == user.id
        )
    return list(db.scalars(stmt))


def require_sector(db: Session, user: User, sector_id: str):
    if user.role not in {"admin", "worker"} or sector_id not in allowed_sector_ids(db, user):
        fail(403, "territory_forbidden", "No tienes acceso a este sector.")


class LoginThrottle:
    """Bounded local throttle; deploy one API process initially, gateway limits in phase 8."""

    def __init__(self):
        self.entries: dict[str, tuple[int, float]] = {}
        self.lock = Lock()

    def check(self, key: str):
        with self.lock:
            now = monotonic()
            self.entries = {k: v for k, v in self.entries.items() if v[1] > now}
            count, _ = self.entries.get(key, (0, now))
            if count >= 8:
                fail(
                    429,
                    "too_many_attempts",
                    "Demasiados intentos. Espera cinco minutos.",
                )
            if len(self.entries) >= 10000 and key not in self.entries:
                fail(429, "too_many_attempts", "Inténtalo de nuevo más tarde.")

    def failed(self, key: str):
        with self.lock:
            count, expiry = self.entries.get(key, (0, monotonic() + 300))
            self.entries[key] = (count + 1, expiry)

    def clear(self, key: str):
        with self.lock:
            self.entries.pop(key, None)


throttle = LoginThrottle()
