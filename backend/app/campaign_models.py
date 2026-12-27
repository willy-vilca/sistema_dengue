"""Fixed campaign roster, independent round tasks and append-only field history."""

from datetime import date, datetime

from sqlalchemy import (
    JSON,
    Boolean,
    CheckConstraint,
    Date,
    DateTime,
    Float,
    ForeignKey,
    Integer,
    LargeBinary,
    String,
    UniqueConstraint,
)
from sqlalchemy.orm import Mapped, mapped_column

from .db import Base
from .models import uid, utcnow

OPEN_CAMPAIGNS = ("draft", "scheduled", "in_progress")
RESULTS = ("performed", "closed", "denied", "partial", "not_performed", "rescheduled")


class Campaign(Base):
    __tablename__ = "campaigns"
    __table_args__ = (
        CheckConstraint(
            "status IN ('draft','scheduled','in_progress','completed','cancelled')",
            name="ck_campaign_status",
        ),
        CheckConstraint(
            "start_date <= end_date AND version >= 1", name="ck_campaign_dates_version"
        ),
    )
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    name: Mapped[str] = mapped_column(String(140))
    reason: Mapped[str] = mapped_column(String(500))
    description: Mapped[str] = mapped_column(String(1000), default="")
    notes: Mapped[str] = mapped_column(String(1000), default="")
    announcement: Mapped[str] = mapped_column(String(500), default="")
    start_date: Mapped[date] = mapped_column(Date)
    end_date: Mapped[date] = mapped_column(Date)
    status: Mapped[str] = mapped_column(String(16), default="draft", index=True)
    version: Mapped[int] = mapped_column(Integer, default=1)
    created_by: Mapped[str] = mapped_column(ForeignKey("users.id"))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)


class CampaignSector(Base):
    __tablename__ = "campaign_sectors"
    campaign_id: Mapped[str] = mapped_column(ForeignKey("campaigns.id"), primary_key=True)
    sector_id: Mapped[str] = mapped_column(ForeignKey("sectors.id"), primary_key=True)


class CampaignRound(Base):
    __tablename__ = "campaign_rounds"
    __table_args__ = (UniqueConstraint("campaign_id", "number", name="uq_campaign_round_number"),)
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    campaign_id: Mapped[str] = mapped_column(ForeignKey("campaigns.id"), index=True)
    number: Mapped[int] = mapped_column(Integer)
    name: Mapped[str] = mapped_column(String(100))
    schedule_date: Mapped[date] = mapped_column(Date)


class CampaignTarget(Base):
    __tablename__ = "campaign_targets"
    __table_args__ = (UniqueConstraint("campaign_id", "property_id", name="uq_campaign_property"),)
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    campaign_id: Mapped[str] = mapped_column(ForeignKey("campaigns.id"), index=True)
    property_id: Mapped[str] = mapped_column(ForeignKey("properties.id"), index=True)
    sector_id: Mapped[str] = mapped_column(ForeignKey("sectors.id"))
    latitude: Mapped[float] = mapped_column(Float)
    longitude: Mapped[float] = mapped_column(Float)
    address: Mapped[str] = mapped_column(String(200))
    active: Mapped[bool] = mapped_column(Boolean, default=True)


class CampaignTask(Base):
    __tablename__ = "campaign_tasks"
    __table_args__ = (
        UniqueConstraint("round_id", "target_id", name="uq_round_target"),
        CheckConstraint(
            "status IN ('pending','performed','closed','denied','partial','not_performed','rescheduled')",
            name="ck_campaign_task_status",
        ),
        CheckConstraint("version >= 1", name="ck_campaign_task_version"),
        CheckConstraint(
            "(status = 'performed') = (executor_id IS NOT NULL)", name="ck_campaign_task_executor"
        ),
    )
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    round_id: Mapped[str] = mapped_column(ForeignKey("campaign_rounds.id"), index=True)
    target_id: Mapped[str] = mapped_column(ForeignKey("campaign_targets.id"), index=True)
    status: Mapped[str] = mapped_column(String(16), default="pending", index=True)
    version: Mapped[int] = mapped_column(Integer, default=1)
    next_date: Mapped[date | None] = mapped_column(Date)
    executor_id: Mapped[str | None] = mapped_column(ForeignKey("users.id"))
    executed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))


class CampaignAssignment(Base):
    __tablename__ = "campaign_assignments"
    task_id: Mapped[str] = mapped_column(ForeignKey("campaign_tasks.id"), primary_key=True)
    worker_id: Mapped[str] = mapped_column(ForeignKey("users.id"), primary_key=True, index=True)


class CampaignEvent(Base):
    __tablename__ = "campaign_events"
    __table_args__ = (UniqueConstraint("actor_id", "request_id", name="uq_campaign_event_request"),)
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    campaign_id: Mapped[str] = mapped_column(ForeignKey("campaigns.id"), index=True)
    task_id: Mapped[str | None] = mapped_column(ForeignKey("campaign_tasks.id"), index=True)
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
