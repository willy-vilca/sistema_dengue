from datetime import date
from typing import Annotated, Literal
from uuid import UUID

from pydantic import Field, StringConstraints, model_validator

from .prevention_schemas import PointEdit, PointFields
from .schemas import LogoInput, Strict

Note = Annotated[str, StringConstraints(strip_whitespace=True, max_length=1000)]
RequiredNote = Annotated[
    str, StringConstraints(strip_whitespace=True, min_length=2, max_length=1000)
]


class Command(Strict):
    request_id: UUID


class Versioned(Command):
    version: int = Field(ge=1)


class VisitCreate(Command):
    property_id: str
    worker_id: str
    schedule_date: date
    note: Note = ""


class VisitAssign(Versioned):
    worker_id: str
    schedule_date: date
    note: RequiredNote


class VisitFinish(Versioned):
    status: Literal["completed", "partial", "closed", "uninhabited", "denied", "rescheduled"]
    note: Note = ""
    space_ids: list[str] = Field(default_factory=list, max_length=200)
    next_date: date | None = None
    photo: LogoInput | None = None


class Observation(Command):
    version: int = Field(ge=1)
    point_id: str | None = None
    point_version: int | None = Field(default=None, ge=1)
    point: PointEdit | PointFields | None = None
    note: Note = ""
    photo: LogoInput | None = None

    @model_validator(mode="after")
    def validate_mode(self):
        if self.point is None:
            if not self.point_id or self.point_version is None:
                raise ValueError("Selecciona un punto existente y su versión.")
        elif self.point_id:
            if not isinstance(self.point, PointEdit) or self.point_version != self.point.version:
                raise ValueError("La corrección requiere la versión actual del punto.")
        elif isinstance(self.point, PointEdit) or self.point_version is not None:
            raise ValueError("Un punto nuevo no tiene versión anterior.")
        return self


class FollowUpCreate(Versioned):
    point_id: str | None = None
    finding: RequiredNote
    recommendation: RequiredNote
    responsibility: Literal["household", "worker"]
    due_date: date
    photo: LogoInput | None = None


class FollowUpChange(Versioned):
    status: Literal["done", "verified", "reopened"]
    note: RequiredNote
    next_date: date | None = None
    photo: LogoInput | None = None


class FollowUpAssign(Versioned):
    worker_id: str
    due_date: date
    note: RequiredNote
