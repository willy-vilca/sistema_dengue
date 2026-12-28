from typing import Annotated, Literal
from uuid import UUID

from pydantic import Field, StringConstraints, model_validator

from .schemas import Strict

Address = Annotated[str, StringConstraints(strip_whitespace=True, min_length=3, max_length=200)]
Reason = Annotated[str, StringConstraints(strip_whitespace=True, min_length=3, max_length=300)]


class LocationInput(Strict):
    sector_id: str
    address: Address
    latitude: float = Field(ge=-85, le=85, allow_inf_nan=False)
    longitude: float = Field(ge=-180, le=180, allow_inf_nan=False)


class SpaceInput(Strict):
    id: str | None = None
    type_id: str
    name: Annotated[str, StringConstraints(strip_whitespace=True, min_length=2, max_length=120)]
    floor: int = Field(ge=1, le=50)


class PropertyFields(LocationInput):
    reference: str = Field(default="", max_length=250)
    property_type_id: str
    location_source: Literal["gps", "manual"] = "manual"
    floors: int = Field(ge=1, le=50)
    spaces: list[SpaceInput] = Field(default_factory=list, max_length=200)

    @model_validator(mode="after")
    def valid_spaces(self):
        keys = [(s.floor, s.name.casefold()) for s in self.spaces]
        ids = [s.id for s in self.spaces if s.id]
        if len(set(keys)) != len(keys) or len(set(ids)) != len(ids):
            raise ValueError("Los espacios no deben repetirse.")
        if any(s.floor > self.floors for s in self.spaces):
            raise ValueError("El piso del espacio excede los pisos del inmueble.")
        return self


class PropertyCreate(PropertyFields):
    request_id: UUID
    duplicate_reason: Reason | None = None


class PropertyEdit(PropertyFields):
    version: int = Field(ge=1)
    reason: Reason
    duplicate_reason: Reason | None = None


class PropertyStatus(Strict):
    status: Literal["active", "inactive", "archived"]
    version: int = Field(ge=1)
    reason: Reason


class ShareInput(Strict):
    share_location: bool
    share_prevention: bool = False
    share_campaign: bool = False
    share_prevention_details: bool = False
    share_verification: bool = False
    version: int = Field(ge=1)


class LinkInput(Strict):
    code: str = Field(min_length=8, max_length=32)


class LinkDecision(Strict):
    status: Literal["approved", "rejected", "revoked"]
    reason: Reason


class DuplicateResolution(Strict):
    canonical_id: str
    version: int = Field(ge=1)
    reason: Reason
