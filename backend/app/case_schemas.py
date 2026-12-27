from datetime import date
from typing import Annotated, Literal

from pydantic import Field, StringConstraints, model_validator

from .inspection_schemas import Command, Versioned

Quantity = Annotated[int, Field(strict=True, ge=1, le=1000)]
ShortNote = Annotated[str, StringConstraints(strip_whitespace=True, max_length=240)]
Reason = Annotated[str, StringConstraints(strip_whitespace=True, min_length=3, max_length=240)]


class CaseCreate(Command):
    property_id: str
    diagnosis_date: date
    quantity: Quantity
    diagnosis_declared: Literal[True]
    privacy_ack: Literal[True]
    source: Literal["household", "health_professional", "authorized_record"]
    note: ShortNote = ""
    duplicate_ack: bool = False


class CaseChange(Versioned):
    action: Literal["review", "correct", "verify", "discard", "followup", "close", "reopen"]
    reason: Reason
    quantity: Quantity | None = None
    verified: Annotated[int, Field(strict=True, ge=1, le=1000)] | None = None
    verification_source: Literal["health_professional", "authorized_record"] | None = None
    assigned_to: str | None = None
    due_date: date | None = None
    inspection_id: str | None = None
    followup_id: str | None = None

    @model_validator(mode="after")
    def valid_fields(self):
        allowed = {
            "correct": {"quantity"},
            "verify": {"verified", "verification_source"},
            "followup": {"assigned_to", "due_date", "inspection_id", "followup_id"},
        }.get(self.action, set())
        fields = {
            "quantity",
            "verified",
            "verification_source",
            "assigned_to",
            "due_date",
            "inspection_id",
            "followup_id",
        }
        if any(getattr(self, f) is not None for f in fields - allowed):
            raise ValueError("Campos incompatibles con la acción.")
        required = {
            "correct": ("quantity",),
            "verify": ("verified", "verification_source"),
            "followup": ("assigned_to", "due_date"),
        }.get(self.action, ())
        if any(getattr(self, f) is None for f in required):
            raise ValueError("Completa los campos requeridos de la acción.")
        return self
