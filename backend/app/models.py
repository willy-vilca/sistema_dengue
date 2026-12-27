from datetime import UTC, datetime
from uuid import uuid4

from sqlalchemy import (
    JSON,
    Boolean,
    CheckConstraint,
    DateTime,
    Float,
    ForeignKey,
    Integer,
    LargeBinary,
    String,
    Text,
    UniqueConstraint,
)
from sqlalchemy.orm import Mapped, mapped_column

from .db import Base


def uid() -> str:
    return str(uuid4())


def utcnow() -> datetime:
    return datetime.now(UTC)


class User(Base):
    __tablename__ = "users"
    __table_args__ = (
        CheckConstraint("role IN ('admin','worker','citizen')", name="ck_users_role"),
    )
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    name: Mapped[str] = mapped_column(String(120))
    email: Mapped[str] = mapped_column(String(254), unique=True, index=True)
    phone: Mapped[str | None] = mapped_column(String(30))
    password_hash: Mapped[str] = mapped_column(String(255))
    role: Mapped[str] = mapped_column(String(12), index=True)
    active: Mapped[bool] = mapped_column(Boolean, default=True)
    must_change_password: Mapped[bool] = mapped_column(Boolean, default=False)
    case_access: Mapped[bool] = mapped_column(Boolean, default=False)
    case_verify: Mapped[bool] = mapped_column(Boolean, default=False)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow, onupdate=utcnow
    )


class LoginSession(Base):
    __tablename__ = "login_sessions"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id"), index=True)
    token_hash: Mapped[str] = mapped_column(String(64), unique=True, index=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), index=True)
    revoked_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))


class Sector(Base):
    __tablename__ = "sectors"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    name: Mapped[str] = mapped_column(String(120))
    code: Mapped[str] = mapped_column(String(32), unique=True)
    parent_id: Mapped[str | None] = mapped_column(ForeignKey("sectors.id"), index=True)
    kind: Mapped[str] = mapped_column(String(40), default="Sector")
    active: Mapped[bool] = mapped_column(Boolean, default=True)
    boundary: Mapped[dict | None] = mapped_column(JSON)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)


class WorkerSector(Base):
    __tablename__ = "worker_sectors"
    worker_id: Mapped[str] = mapped_column(ForeignKey("users.id"), primary_key=True)
    sector_id: Mapped[str] = mapped_column(ForeignKey("sectors.id"), primary_key=True, index=True)


class Institution(Base):
    __tablename__ = "institution"
    __table_args__ = (
        CheckConstraint("id = 1", name="ck_single_institution"),
        CheckConstraint(
            "map_lat BETWEEN -90 AND 90 AND map_lng BETWEEN -180 AND 180",
            name="ck_map_coordinates",
        ),
        CheckConstraint("map_zoom BETWEEN 1 AND 19", name="ck_map_zoom"),
        CheckConstraint(
            "review_days BETWEEN 1 AND 365 AND case_threshold >= 5",
            name="ck_institution_parameters",
        ),
    )
    id: Mapped[int] = mapped_column(Integer, primary_key=True, default=1)
    name: Mapped[str] = mapped_column(String(140), default="Dengue360")
    locality: Mapped[str] = mapped_column(String(140), default="Ica, Perú")
    contact: Mapped[str] = mapped_column(String(200), default="")
    timezone: Mapped[str] = mapped_column(String(80), default="America/Lima")
    map_lat: Mapped[float] = mapped_column(Float, default=-14.0678)
    map_lng: Mapped[float] = mapped_column(Float, default=-75.7286)
    map_zoom: Mapped[int] = mapped_column(Integer, default=13)
    territory_labels: Mapped[list] = mapped_column(
        JSON, default=lambda: ["Departamento", "Provincia", "Distrito", "Sector"]
    )
    review_days: Mapped[int] = mapped_column(Integer, default=7)
    case_threshold: Mapped[int] = mapped_column(Integer, default=5)
    logo: Mapped[bytes | None] = mapped_column(LargeBinary)
    logo_type: Mapped[str | None] = mapped_column(String(40))
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow, onupdate=utcnow
    )


class CatalogItem(Base):
    __tablename__ = "catalog_items"
    __table_args__ = (UniqueConstraint("category", "code", name="uq_catalog_category_code"),)
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    category: Mapped[str] = mapped_column(String(32), index=True)
    code: Mapped[str] = mapped_column(String(40))
    label: Mapped[str] = mapped_column(String(140))
    description: Mapped[str] = mapped_column(Text, default="")
    active: Mapped[bool] = mapped_column(Boolean, default=True)
    sort_order: Mapped[int] = mapped_column(Integer, default=0)


class AuditEvent(Base):
    __tablename__ = "audit_events"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    occurred_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow, index=True
    )
    actor_id: Mapped[str | None] = mapped_column(ForeignKey("users.id"), index=True)
    actor_role: Mapped[str] = mapped_column(String(20))
    action: Mapped[str] = mapped_column(String(60), index=True)
    entity: Mapped[str] = mapped_column(String(60))
    entity_id: Mapped[str] = mapped_column(String(80), index=True)
    reason: Mapped[str | None] = mapped_column(String(300))
    before: Mapped[dict | None] = mapped_column(JSON)
    after: Mapped[dict | None] = mapped_column(JSON)
