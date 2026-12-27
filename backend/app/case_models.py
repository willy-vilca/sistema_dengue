"""Restricted household reports; no individual patient identifiers."""

from datetime import date, datetime

from sqlalchemy import (
    JSON,
    Boolean,
    CheckConstraint,
    Date,
    DateTime,
    ForeignKey,
    Index,
    Integer,
    String,
    UniqueConstraint,
)
from sqlalchemy.orm import Mapped, mapped_column

from .db import Base
from .models import uid, utcnow


class CaseReport(Base):
    __tablename__ = "case_reports"
    __table_args__ = (
        CheckConstraint(
            "quantity BETWEEN 1 AND 1000 AND verified BETWEEN 0 AND quantity", name="ck_case_counts"
        ),
        CheckConstraint(
            "status IN ('reported','reviewing','partial','verified','discarded')",
            name="ck_case_status",
        ),
        CheckConstraint(
            "(status = 'verified' AND verified = quantity) OR (status = 'partial' AND verified > 0 AND verified < quantity) OR (status IN ('reported','reviewing','discarded') AND verified = 0)",
            name="ck_case_status_count",
        ),
        CheckConstraint("version >= 1", name="ck_case_version"),
        Index("ix_case_home_date", "property_id", "diagnosis_date"),
    )
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    property_id: Mapped[str] = mapped_column(ForeignKey("properties.id"), index=True)
    diagnosis_date: Mapped[date] = mapped_column(Date, index=True)
    quantity: Mapped[int] = mapped_column(Integer)
    verified: Mapped[int] = mapped_column(Integer, default=0)
    status: Mapped[str] = mapped_column(String(12), default="reported")
    source: Mapped[str] = mapped_column(String(24))
    privacy_ack: Mapped[bool] = mapped_column(Boolean)
    note: Mapped[str] = mapped_column(String(240), default="")
    created_by: Mapped[str] = mapped_column(ForeignKey("users.id"))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    verified_by: Mapped[str | None] = mapped_column(ForeignKey("users.id"))
    verified_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    verification_source: Mapped[str | None] = mapped_column(String(24))
    assigned_to: Mapped[str | None] = mapped_column(ForeignKey("users.id"))
    due_date: Mapped[date | None] = mapped_column(Date)
    inspection_id: Mapped[str | None] = mapped_column(ForeignKey("inspections.id"))
    followup_id: Mapped[str | None] = mapped_column(ForeignKey("inspection_followups.id"))
    closed: Mapped[bool] = mapped_column(Boolean, default=False)
    version: Mapped[int] = mapped_column(Integer, default=1)


class CaseEvent(Base):
    """Access-controlled history; never copy health data to the general audit."""

    __tablename__ = "case_events"
    __table_args__ = (UniqueConstraint("actor_id", "request_id", name="uq_case_event_request"),)
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    report_id: Mapped[str] = mapped_column(ForeignKey("case_reports.id"), index=True)
    actor_id: Mapped[str] = mapped_column(ForeignKey("users.id"))
    actor_role: Mapped[str] = mapped_column(String(12))
    kind: Mapped[str] = mapped_column(String(24))
    occurred_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    request_id: Mapped[str] = mapped_column(String(36))
    request_hash: Mapped[str] = mapped_column(String(64))
    before: Mapped[dict | None] = mapped_column(JSON)
    after: Mapped[dict] = mapped_column(JSON)
    reason: Mapped[str] = mapped_column(String(240), default="")
