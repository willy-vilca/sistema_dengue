from datetime import datetime
from typing import Annotated, Literal
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from pydantic import (
    BaseModel,
    ConfigDict,
    EmailStr,
    Field,
    StringConstraints,
    field_validator,
)

Role = Literal["admin", "worker", "citizen"]
Category = Literal["property_type", "space_type", "water_point_type", "education", "recommendation"]
Name = Annotated[str, StringConstraints(strip_whitespace=True, min_length=2, max_length=120)]
Password = Annotated[str, StringConstraints(min_length=10, max_length=128)]
Code = Annotated[str, StringConstraints(strip_whitespace=True, pattern=r"^[a-zA-Z0-9_-]{1,40}$")]
Phone = Annotated[
    str,
    StringConstraints(strip_whitespace=True, max_length=30, pattern=r"^[+0-9 ()-]*$"),
]


class Strict(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=False)


class Registration(Strict):
    name: Name
    email: EmailStr
    password: Password
    phone: Phone | None = None


class CreateUser(Registration):
    role: Literal["admin", "worker"]
    case_access: bool = False
    case_verify: bool = False


class UserEdit(Strict):
    name: Name
    email: EmailStr
    phone: Phone | None = None
    role: Role
    active: bool
    case_access: bool = False
    case_verify: bool = False
    reason: str = Field(min_length=3, max_length=300)


class ProfileEdit(Strict):
    name: Name
    phone: Phone | None = None


class Login(Strict):
    email: EmailStr
    password: str = Field(min_length=1, max_length=128)
    client: Literal["web", "mobile"]


class PasswordChange(Strict):
    current_password: str = Field(min_length=1, max_length=128)
    new_password: Password


class ResetPassword(Strict):
    temporary_password: Password
    reason: str = Field(min_length=3, max_length=300)


class UserView(BaseModel):
    model_config = ConfigDict(from_attributes=True)
    id: str
    name: str
    email: str
    phone: str | None
    role: Role
    active: bool
    must_change_password: bool
    case_access: bool
    case_verify: bool
    created_at: datetime


class SectorInput(Strict):
    name: Name
    code: Annotated[str, StringConstraints(strip_whitespace=True, pattern=r"^[a-zA-Z0-9_-]{1,32}$")]
    kind: Annotated[str, StringConstraints(strip_whitespace=True, min_length=2, max_length=40)] = (
        "Sector"
    )
    parent_id: str | None = None
    active: bool = True
    boundary: dict | None = None

    @field_validator("boundary")
    @classmethod
    def valid_boundary(cls, value):
        from .geometry import validate_polygon

        return validate_polygon(value)


class SectorView(SectorInput):
    model_config = ConfigDict(from_attributes=True)
    id: str


class Assignments(Strict):
    sector_ids: list[str] = Field(max_length=200)

    @field_validator("sector_ids")
    @classmethod
    def unique_ids(cls, value):
        if len(value) != len(set(value)):
            raise ValueError("Los sectores no deben repetirse")
        return value


class InstitutionInput(Strict):
    name: Annotated[str, StringConstraints(strip_whitespace=True, min_length=2, max_length=140)]
    locality: Annotated[str, StringConstraints(strip_whitespace=True, min_length=2, max_length=140)]
    contact: str = Field(max_length=200)
    timezone: str = Field(max_length=80)
    map_lat: float = Field(ge=-90, le=90, allow_inf_nan=False)
    map_lng: float = Field(ge=-180, le=180, allow_inf_nan=False)
    map_zoom: int = Field(ge=1, le=19)
    territory_labels: list[
        Annotated[str, StringConstraints(strip_whitespace=True, min_length=2, max_length=40)]
    ] = Field(min_length=1, max_length=8)
    review_days: int = Field(ge=1, le=365)
    case_threshold: int = Field(ge=5, le=1000)

    @field_validator("timezone")
    @classmethod
    def valid_timezone(cls, value):
        try:
            ZoneInfo(value)
        except ZoneInfoNotFoundError, ValueError:
            raise ValueError("Zona horaria IANA inválida") from None
        return value

    @field_validator("territory_labels")
    @classmethod
    def unique_labels(cls, value):
        if len({x.casefold() for x in value}) != len(value):
            raise ValueError("Los niveles territoriales deben ser distintos")
        return value


class InstitutionView(InstitutionInput):
    model_config = ConfigDict(from_attributes=True)
    has_logo: bool


class LogoInput(Strict):
    content_type: Literal["image/png", "image/jpeg"]
    base64_data: str = Field(min_length=8, max_length=700000)


class CatalogInput(Strict):
    category: Category
    code: Code
    label: Annotated[str, StringConstraints(strip_whitespace=True, min_length=2, max_length=140)]
    description: str = Field(max_length=3000)
    active: bool = True
    sort_order: int = Field(ge=0, le=10000)


class CatalogEdit(Strict):
    label: Annotated[str, StringConstraints(strip_whitespace=True, min_length=2, max_length=140)]
    description: str = Field(max_length=3000)
    active: bool
    sort_order: int = Field(ge=0, le=10000)


class CatalogView(CatalogInput):
    model_config = ConfigDict(from_attributes=True)
    id: str


class AuditView(BaseModel):
    model_config = ConfigDict(from_attributes=True)
    id: str
    occurred_at: datetime
    occurred_at_local: str = ""
    timezone: str = ""
    actor_id: str | None
    actor_role: str
    actor_name: str | None = None
    source: str = ""
    action: str
    entity: str
    entity_id: str
    reason: str | None
    before: dict | None
    after: dict | None
