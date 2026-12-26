"""Field visits, immutable observations and preventive follow-ups."""

from datetime import date, datetime

from sqlalchemy import (
    JSON,
    CheckConstraint,
    Date,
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

OPEN_VISITS = ("scheduled", "in_progress")
VISIT_RESULTS = ("completed", "partial", "closed", "uninhabited", "denied", "rescheduled")
OBSERVED_VISITS = ("completed", "partial")
OPEN_TASKS = ("pending", "done", "reopened")


class Inspection(Base):
    __tablename__ = "inspections"
    __table_args__ = (
        CheckConstraint(
            "status IN ('scheduled','in_progress','completed','partial','closed',"
            "'uninhabited','denied','rescheduled')",
            name="ck_inspection_status",
        ),
        CheckConstraint("version >= 1", name="ck_inspection_version"),
    )
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    property_id: Mapped[str] = mapped_column(ForeignKey("properties.id"), index=True)
    sector_id: Mapped[str] = mapped_column(ForeignKey("sectors.id"), index=True)
    worker_id: Mapped[str] = mapped_column(ForeignKey("users.id"), index=True)
    parent_id: Mapped[str | None] = mapped_column(ForeignKey("inspections.id"))
    schedule_date: Mapped[date] = mapped_column(Date, index=True)
    status: Mapped[str] = mapped_column(String(16), default="scheduled", index=True)
    note: Mapped[str] = mapped_column(String(1000), default="")
    spaces: Mapped[list] = mapped_column(JSON, default=list)
    version: Mapped[int] = mapped_column(Integer, default=1)
    created_by: Mapped[str] = mapped_column(ForeignKey("users.id"))
    started_by: Mapped[str | None] = mapped_column(ForeignKey("users.id"))
    finished_by: Mapped[str | None] = mapped_column(ForeignKey("users.id"))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    started_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    finished_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))


class InspectionResult(Base):
    __tablename__ = "inspection_results"
    __table_args__ = (
        UniqueConstraint(
            "inspection_id", "point_id", "point_version", name="uq_inspection_point_version"
        ),
    )
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    inspection_id: Mapped[str] = mapped_column(ForeignKey("inspections.id"), index=True)
    point_id: Mapped[str] = mapped_column(ForeignKey("water_points.id"), index=True)
    point_version: Mapped[int] = mapped_column(Integer)
    actor_id: Mapped[str] = mapped_column(ForeignKey("users.id"))
    declared: Mapped[dict | None] = mapped_column(JSON)
    observed: Mapped[dict] = mapped_column(JSON)
    note: Mapped[str] = mapped_column(String(1000), default="")
    occurred_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)


class FollowUp(Base):
    __tablename__ = "inspection_followups"
    __table_args__ = (
        CheckConstraint(
            "status IN ('pending','done','verified','reopened')", name="ck_followup_status"
        ),
        CheckConstraint(
            "responsibility IN ('household','worker')", name="ck_followup_responsibility"
        ),
        CheckConstraint("version >= 1", name="ck_followup_version"),
    )
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    inspection_id: Mapped[str] = mapped_column(ForeignKey("inspections.id"), index=True)
    point_id: Mapped[str | None] = mapped_column(ForeignKey("water_points.id"))
    property_id: Mapped[str] = mapped_column(ForeignKey("properties.id"), index=True)
    worker_id: Mapped[str] = mapped_column(ForeignKey("users.id"), index=True)
    followup_visit_id: Mapped[str | None] = mapped_column(ForeignKey("inspections.id"))
    finding: Mapped[str] = mapped_column(String(1000))
    recommendation: Mapped[str] = mapped_column(String(1000))
    responsibility: Mapped[str] = mapped_column(String(12))
    due_date: Mapped[date] = mapped_column(Date, index=True)
    status: Mapped[str] = mapped_column(String(12), default="pending", index=True)
    version: Mapped[int] = mapped_column(Integer, default=1)
    created_by: Mapped[str] = mapped_column(ForeignKey("users.id"))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)


class InspectionEvent(Base):
    """Attribution, idempotency and restricted evidence, including transitions and results."""

    __tablename__ = "inspection_events"
    __table_args__ = (
        UniqueConstraint("actor_id", "request_id", name="uq_inspection_event_request"),
    )
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    inspection_id: Mapped[str] = mapped_column(ForeignKey("inspections.id"), index=True)
    followup_id: Mapped[str | None] = mapped_column(
        ForeignKey("inspection_followups.id"), index=True
    )
    result_id: Mapped[str | None] = mapped_column(ForeignKey("inspection_results.id"))
    actor_id: Mapped[str] = mapped_column(ForeignKey("users.id"))
    actor_role: Mapped[str] = mapped_column(String(12))
    request_id: Mapped[str] = mapped_column(String(36))
    request_hash: Mapped[str] = mapped_column(String(64))
    kind: Mapped[str] = mapped_column(String(30))
    before: Mapped[dict | None] = mapped_column(JSON)
    after: Mapped[dict] = mapped_column(JSON)
    note: Mapped[str] = mapped_column(String(1000), default="")
    photo: Mapped[bytes | None] = mapped_column(LargeBinary)
    photo_type: Mapped[str | None] = mapped_column(String(20))
    occurred_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
