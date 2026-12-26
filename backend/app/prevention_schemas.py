from typing import Annotated, Literal
from uuid import UUID

from pydantic import Field, StringConstraints

from .schemas import LogoInput, Strict


class PointFields(Strict):
    name: Annotated[str, StringConstraints(strip_whitespace=True, min_length=2, max_length=120)]
    type_id: str
    space_id: str
    status: Literal["pending", "risk", "protected", "eliminated"]
    notes: str = Field(default="", max_length=1000)
    action_note: str = Field(default="", max_length=1000)
    photo: LogoInput | None = None
    request_id: UUID


class PointEdit(PointFields):
    version: int = Field(ge=1)


class ReviewInput(Strict):
    request_id: UUID
    inventory_revision: int = Field(ge=1)
    space_ids: list[str] = Field(max_length=200)
    no_points: bool
