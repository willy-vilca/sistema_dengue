"""Idempotent initialization after migrations; no passwords in source code."""

from sqlalchemy import select
from sqlalchemy.orm import Session

from .config import get_settings
from .db import get_engine
from .models import User
from .schemas import Registration
from .services import create_user, seed_defaults


def main():
    settings = get_settings()
    with Session(get_engine(), expire_on_commit=False) as db:
        seed_defaults(db)
        if db.scalar(select(User.id).where(User.role == "admin")):
            print("Administrador existente; no se modificó ninguna credencial.")
            return
        if not settings.bootstrap_admin_email or not settings.bootstrap_admin_password:
            raise SystemExit(
                "Define BOOTSTRAP_ADMIN_EMAIL y BOOTSTRAP_ADMIN_PASSWORD (10 caracteres mínimo)."
            )
        registration = Registration(
            name=settings.bootstrap_admin_name,
            email=settings.bootstrap_admin_email,
            password=settings.bootstrap_admin_password,
        )
        create_user(db, registration, "admin", None, temporary=True)
        print("Administrador inicial creado; deberá cambiar su contraseña al ingresar.")


if __name__ == "__main__":
    main()
