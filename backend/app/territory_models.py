"""Territorial register; stable identifiers survive logical removal."""

from datetime import datetime

from sqlalchemy import (
    Boolean,
    CheckConstraint,
    DateTime,
    Float,
    ForeignKey,
    Integer,
    String,
    UniqueConstraint,
)
from sqlalchemy.orm import Mapped, mapped_column

from .db import Base
from .models import uid, utcnow


class Property(Base):
    __tablename__ = "properties"
    __table_args__ = (
        CheckConstraint(
            "latitude BETWEEN -85 AND 85 AND longitude BETWEEN -180 AND 180",
            name="ck_property_coordinates",
        ),
        CheckConstraint("floors BETWEEN 1 AND 50", name="ck_property_floors"),
        CheckConstraint("status IN ('active','inactive','archived')", name="ck_property_status"),
        CheckConstraint("location_source IN ('manual','gps')", name="ck_property_source"),
        UniqueConstraint("created_by", "request_id", name="uq_property_request"),
        CheckConstraint(
            "(NOT share_campaign OR share_location) AND "
            "(NOT share_prevention_details OR (share_location AND share_prevention)) AND "
            "(NOT share_verification OR share_prevention_details)",
            name="ck_community_sharing",
        ),
    )
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    code: Mapped[str] = mapped_column(String(32), unique=True)
    sector_id: Mapped[str] = mapped_column(ForeignKey("sectors.id"), index=True)
    property_type_id: Mapped[str] = mapped_column(ForeignKey("catalog_items.id"))
    address: Mapped[str] = mapped_column(String(200))
    address_key: Mapped[str] = mapped_column(String(200), index=True)
    reference: Mapped[str] = mapped_column(String(250), default="")
    latitude: Mapped[float] = mapped_column(Float)
    longitude: Mapped[float] = mapped_column(Float)
    location_source: Mapped[str] = mapped_column(String(8))
    floors: Mapped[int] = mapped_column(Integer)
    status: Mapped[str] = mapped_column(String(12), default="active", index=True)
    version: Mapped[int] = mapped_column(Integer, default=1)
    prevention_revision: Mapped[int] = mapped_column(Integer, default=1, server_default="1")
    share_location: Mapped[bool] = mapped_column(Boolean, default=False)
    share_prevention: Mapped[bool] = mapped_column(Boolean, default=False, server_default="false")
    share_campaign: Mapped[bool] = mapped_column(Boolean, default=False, server_default="false")
    share_prevention_details: Mapped[bool] = mapped_column(
        Boolean, default=False, server_default="false"
    )
    share_verification: Mapped[bool] = mapped_column(Boolean, default=False, server_default="false")
    primary_citizen_id: Mapped[str | None] = mapped_column(ForeignKey("users.id"))
    duplicate_of_id: Mapped[str | None] = mapped_column(ForeignKey("properties.id"))
    request_id: Mapped[str] = mapped_column(String(36))
    created_by: Mapped[str] = mapped_column(ForeignKey("users.id"))
    updated_by: Mapped[str] = mapped_column(ForeignKey("users.id"))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow, onupdate=utcnow
    )

    def clear_community_sharing(self):
        """Revoke every individual disclosure when location or ownership is invalidated."""
        self.share_location = False
        self.share_prevention = False
        self.share_campaign = False
        self.share_prevention_details = False
        self.share_verification = False


class PropertySpace(Base):
    __tablename__ = "property_spaces"
    __table_args__ = (CheckConstraint("floor BETWEEN 1 AND 50", name="ck_space_floor"),)
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    property_id: Mapped[str] = mapped_column(ForeignKey("properties.id"), index=True)
    type_id: Mapped[str] = mapped_column(ForeignKey("catalog_items.id"))
    name: Mapped[str] = mapped_column(String(120))
    floor: Mapped[int] = mapped_column(Integer)
    active: Mapped[bool] = mapped_column(Boolean, default=True)
    created_by: Mapped[str] = mapped_column(ForeignKey("users.id"))
    updated_by: Mapped[str] = mapped_column(ForeignKey("users.id"))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow, onupdate=utcnow
    )


class HouseholdLink(Base):
    __tablename__ = "household_links"
    __table_args__ = (
        UniqueConstraint("property_id", "citizen_id", name="uq_household_link"),
        CheckConstraint(
            "status IN ('pending','approved','rejected','revoked')", name="ck_link_status"
        ),
    )
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    property_id: Mapped[str] = mapped_column(ForeignKey("properties.id"), index=True)
    citizen_id: Mapped[str] = mapped_column(ForeignKey("users.id"), index=True)
    status: Mapped[str] = mapped_column(String(12), default="pending", index=True)
    reason: Mapped[str] = mapped_column(String(300), default="")
    decided_by: Mapped[str | None] = mapped_column(ForeignKey("users.id"))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow, onupdate=utcnow
    )
