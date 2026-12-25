from fastapi import APIRouter, Request, Response
from sqlalchemy import select

from ..audit import record
from ..config import get_settings
from ..errors import fail
from ..models import User, utcnow
from ..schemas import Login, PasswordChange, ProfileEdit, Registration, UserView
from ..security import (
    COOKIE,
    AnyAuth,
    Current,
    Db,
    hash_password,
    issue_session,
    revoke_sessions,
    throttle,
    verify_password,
)
from ..services import commit, create_user

router = APIRouter(prefix="/auth", tags=["Acceso"])


@router.post("/register", response_model=UserView, status_code=201)
def register(payload: Registration, db: Db):
    return create_user(db, payload, "citizen", None)


@router.post("/login")
def login(payload: Login, request: Request, response: Response, db: Db):
    email = str(payload.email).lower()
    key = f"{request.client.host if request.client else 'unknown'}:{email}"
    throttle.check(key)
    user = db.scalar(select(User).where(User.email == email))
    if (
        not verify_password(payload.password, user.password_hash if user else None)
        or not user
        or not user.active
    ):
        throttle.failed(key)
        fail(
            401,
            "invalid_credentials",
            "Correo o contraseña incorrectos, o cuenta desactivada.",
        )
    throttle.clear(key)
    if payload.client == "web" and user.role != "admin":
        fail(
            403,
            "portal_admin_only",
            "El portal web es exclusivo para administradores. Usa la aplicación móvil.",
        )
    if payload.client == "mobile" and request.headers.get("origin"):
        fail(400, "invalid_client", "Utiliza la sesión web en el navegador.")
    token, session = issue_session(db, user)
    record(db, user, "auth.login", "user", user.id)
    commit(db)
    view = UserView.model_validate(user).model_dump(mode="json")
    result = {"user": view, "expires_at": session.expires_at.isoformat()}
    if payload.client == "web":
        settings = get_settings()
        response.set_cookie(
            COOKIE,
            token,
            max_age=settings.session_hours * 3600,
            httponly=True,
            secure=settings.cookie_secure,
            samesite="strict",
            path="/api/v1",
        )
    else:
        result["token"] = token
    return result


@router.get("/me", response_model=UserView)
def me(auth: AnyAuth):
    return auth.user


@router.post("/logout", status_code=204)
def logout(auth: AnyAuth, response: Response, db: Db):
    auth.session.revoked_at = utcnow()
    record(db, auth.user, "auth.logout", "user", auth.user.id)
    commit(db)
    response.delete_cookie(COOKIE, path="/api/v1")


@router.patch("/profile", response_model=UserView)
def update_profile(payload: ProfileEdit, auth: Current, db: Db):
    before = {"name": auth.user.name}
    auth.user.name = payload.name
    auth.user.phone = payload.phone or None
    record(
        db,
        auth.user,
        "user.profile_changed",
        "user",
        auth.user.id,
        before=before,
        after={"name": auth.user.name},
    )
    commit(db)
    return auth.user


@router.post("/password", status_code=204)
def change_password(payload: PasswordChange, auth: AnyAuth, db: Db):
    if not verify_password(payload.current_password, auth.user.password_hash):
        fail(400, "incorrect_password", "La contraseña actual es incorrecta.")
    if payload.new_password == payload.current_password:
        fail(422, "same_password", "La contraseña nueva debe ser diferente.")
    auth.user.password_hash = hash_password(payload.new_password)
    auth.user.must_change_password = False
    revoke_sessions(db, auth.user.id, except_id=auth.session.id)
    record(db, auth.user, "auth.password_changed", "user", auth.user.id)
    commit(db)
