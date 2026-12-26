"""Preventive declarations and immutable, attributable revisions (not inspections)."""

from datetime import datetime

from sqlalchemy import (
    JSON,
    Boolean,
    CheckConstraint,
    DateTime,
    ForeignKey,
    Integer,
    LargeBinary,
    String,
    UniqueConstraint,
)
from sqlalchemy.orm import Mapped, mapped_column

from .db import Base
from .models import uid, utcnow


class TutorialCompletion(Base):
    __tablename__ = "tutorial_completions"
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id"), primary_key=True)
    completed_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)


class WaterPoint(Base):
    __tablename__ = "water_points"
    __table_args__ = (
        CheckConstraint(
            "status IN ('pending','risk','protected','eliminated')", name="ck_point_status"
        ),
        CheckConstraint("version >= 1", name="ck_point_version"),
    )
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    property_id: Mapped[str] = mapped_column(ForeignKey("properties.id"), index=True)
    space_id: Mapped[str] = mapped_column(ForeignKey("property_spaces.id"), index=True)
    type_id: Mapped[str] = mapped_column(ForeignKey("catalog_items.id"))
    name: Mapped[str] = mapped_column(String(120))
    status: Mapped[str] = mapped_column(String(12), default="pending")
    notes: Mapped[str] = mapped_column(String(1000), default="")
    version: Mapped[int] = mapped_column(Integer, default=1)
    created_by: Mapped[str] = mapped_column(ForeignKey("users.id"))
    updated_by: Mapped[str] = mapped_column(ForeignKey("users.id"))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)


class PointRevision(Base):
    __tablename__ = "point_revisions"
    __table_args__ = (
        UniqueConstraint("actor_id", "request_id", name="uq_point_revision_request"),
        UniqueConstraint("point_id", "version", name="uq_point_revision_version"),
    )
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    point_id: Mapped[str] = mapped_column(ForeignKey("water_points.id"), index=True)
    version: Mapped[int] = mapped_column(Integer)
    actor_id: Mapped[str] = mapped_column(ForeignKey("users.id"))
    actor_role: Mapped[str] = mapped_column(String(12))
    request_id: Mapped[str] = mapped_column(String(36))
    request_hash: Mapped[str] = mapped_column(String(64))
    before: Mapped[dict | None] = mapped_column(JSON)
    after: Mapped[dict] = mapped_column(JSON)
    action_note: Mapped[str] = mapped_column(String(1000), default="")
    photo: Mapped[bytes | None] = mapped_column(LargeBinary)
    photo_type: Mapped[str | None] = mapped_column(String(20))
    occurred_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)


class HomeReview(Base):
    __tablename__ = "home_reviews"
    __table_args__ = (UniqueConstraint("actor_id", "request_id", name="uq_home_review_request"),)
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    property_id: Mapped[str] = mapped_column(ForeignKey("properties.id"), index=True)
    actor_id: Mapped[str] = mapped_column(ForeignKey("users.id"))
    actor_role: Mapped[str] = mapped_column(String(12))
    request_id: Mapped[str] = mapped_column(String(36))
    request_hash: Mapped[str] = mapped_column(String(64))
    inventory_revision: Mapped[int] = mapped_column(Integer)
    spaces: Mapped[list] = mapped_column(JSON)
    counts: Mapped[dict] = mapped_column(JSON)
    no_points: Mapped[bool] = mapped_column(Boolean)
    reviewed_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
