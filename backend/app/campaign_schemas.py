from datetime import date
from typing import Annotated, Literal

from pydantic import Field, StringConstraints, field_validator, model_validator

from .geometry import validate_polygon
from .inspection_schemas import Command, Note, RequiredNote, Versioned
from .schemas import LogoInput, Strict

Label = Annotated[str, StringConstraints(strip_whitespace=True, min_length=2, max_length=140)]
ShortNote = Annotated[str, StringConstraints(strip_whitespace=True, max_length=500)]
IdList = Annotated[list[str], Field(max_length=2000)]


class RoundFields(Strict):
    name: Annotated[str, StringConstraints(strip_whitespace=True, min_length=2, max_length=100)]
    schedule_date: date


class CampaignFields(Strict):
    name: Label
    reason: RequiredNote
    description: Note = ""
    notes: Note = ""
    announcement: ShortNote = ""
    start_date: date
    end_date: date
    sector_ids: Annotated[list[str], Field(min_length=1, max_length=100)]
    rounds: Annotated[list[RoundFields], Field(min_length=1, max_length=20)]

    @model_validator(mode="after")
    def dates(self):
        if self.start_date > self.end_date or any(
            not self.start_date <= r.schedule_date <= self.end_date for r in self.rounds
        ):
            raise ValueError("Las rondas deben estar dentro de las fechas de campaña.")
        if len(set(self.sector_ids)) != len(self.sector_ids):
            raise ValueError("No repitas sectores.")
        if [r.schedule_date for r in self.rounds] != sorted(r.schedule_date for r in self.rounds):
            raise ValueError("Ordena las rondas por fecha.")
        return self

    @field_validator("reason")
    @classmethod
    def reason_length(cls, value):
        if len(value) > 500:
            raise ValueError("Motivo de hasta 500 caracteres.")
        return value


class CampaignCreate(CampaignFields, Command):
    pass


class CampaignEdit(CampaignFields, Versioned):
    pass


class TargetChange(Versioned):
    mode: Literal["sector", "individual", "perimeter", "remove"]
    sector_ids: IdList = Field(default_factory=list)
    property_ids: IdList = Field(default_factory=list)
    boundary: dict | None = None
    reason: RequiredNote

    @field_validator("boundary")
    @classmethod
    def polygon(cls, value):
        return validate_polygon(value)

    @model_validator(mode="after")
    def selection(self):
        if self.mode == "sector" and not self.sector_ids:
            raise ValueError("Selecciona sectores.")
        if self.mode in ("individual", "remove") and not self.property_ids:
            raise ValueError("Selecciona viviendas.")
        if self.mode == "perimeter" and self.boundary is None:
            raise ValueError("Dibuja un perímetro.")
        return self


class AssignmentChange(Versioned):
    scope: Literal["campaign", "round", "sector", "property"]
    round_id: str | None = None
    sector_id: str | None = None
    property_id: str | None = None
    worker_ids: Annotated[list[str], Field(max_length=10)]
    reason: RequiredNote

    @model_validator(mode="after")
    def scope_fields(self):
        if self.scope == "round" and not self.round_id:
            raise ValueError("Selecciona ronda.")
        if self.scope == "sector" and not self.sector_id:
            raise ValueError("Selecciona sector.")
        if self.scope == "property" and not self.property_id:
            raise ValueError("Selecciona inmueble.")
        if len(set(self.worker_ids)) != len(self.worker_ids):
            raise ValueError("No repitas trabajadores.")
        return self


class CampaignTransition(Versioned):
    status: Literal["scheduled", "in_progress", "completed", "cancelled"]
    reason: Note = ""
    acknowledge_pending: bool = False


class TaskResult(Versioned):
    status: Literal["performed", "closed", "denied", "partial", "not_performed", "rescheduled"]
    note: Note = ""
    next_date: date | None = None
    photo: LogoInput | None = None

    @model_validator(mode="after")
    def result_fields(self):
        if self.status != "performed" and len(self.note) < 2:
            raise ValueError("Describe la incidencia.")
        if self.status == "rescheduled" and not self.next_date:
            raise ValueError("Indica la próxima fecha.")
        if self.status == "performed" and self.next_date:
            raise ValueError("Una intervención realizada no se reprograma.")
        return self


class TaskCorrection(Versioned):
    reason: RequiredNote
    # Invalidate an erroneous result, retaining the original executor and evidence in history.
