"""Authentication, user profile and guest-session schemas."""

from __future__ import annotations

from datetime import datetime
from typing import Literal

from pydantic import (
    BaseModel,
    ConfigDict,
    EmailStr,
    Field,
    field_validator,
    model_validator,
)

from app.db.models.farming_type import FarmingType
from app.db.models.user import User
from app.db.seed import FARMING_TYPE_LABELS
from app.utils.sanitize import clean_text
from app.utils.time import ensure_utc


class UserData(BaseModel):
    """Public user profile — never includes ``hashed_password``."""

    model_config = ConfigDict(extra="forbid")

    id: int
    principal_type: Literal["user"] = "user"
    full_name: str
    email: str
    farming_type: str
    farming_type_label: str
    is_active: bool
    created_at: datetime
    updated_at: datetime

    @field_validator("created_at", "updated_at", mode="after")
    @classmethod
    def _utc_timestamps(cls, value: datetime) -> datetime:
        return ensure_utc(value)

    @classmethod
    def from_user(cls, user: User) -> "UserData":
        farming_type = getattr(user, "farming_type_record", None)
        label = farming_type.display_name if farming_type is not None else None
        if not label:
            code = user.farming_type or "mixed_crops"
            label = FARMING_TYPE_LABELS.get(code, code)
        return cls(
            id=user.id,
            full_name=user.full_name,
            email=user.email,
            farming_type=user.farming_type,
            farming_type_label=label,
            is_active=bool(user.is_active),
            created_at=user.created_at,
            updated_at=user.updated_at,
        )


class RegisterRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    full_name: str = Field(min_length=1, max_length=120)
    email: EmailStr
    farming_type: str | None = Field(default=None, max_length=120)
    password: str = Field(min_length=8, max_length=128)
    confirm_password: str = Field(min_length=1, max_length=128)

    @field_validator("email", mode="before")
    @classmethod
    def _strip_email(cls, value: object) -> object:
        if isinstance(value, str):
            return value.strip()
        return value

    @field_validator("full_name", mode="after")
    @classmethod
    def _clean_full_name(cls, value: str) -> str:
        cleaned = clean_text(value)
        if len(cleaned) < 2:
            raise ValueError("full_name must be at least 2 characters")
        return cleaned

    @field_validator("farming_type", mode="after")
    @classmethod
    def _clean_farming_type(cls, value: str | None) -> str | None:
        if value is None:
            return None
        cleaned = clean_text(value)
        return cleaned or None

    @model_validator(mode="after")
    def _passwords_match(self) -> "RegisterRequest":
        if self.password != self.confirm_password:
            raise ValueError("Passwords do not match.")
        return self


class LoginRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    email: EmailStr
    password: str = Field(min_length=1, max_length=128)

    @field_validator("email", mode="before")
    @classmethod
    def _strip_email(cls, value: object) -> object:
        if isinstance(value, str):
            return value.strip()
        return value


class UserUpdateRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    full_name: str | None = Field(default=None, max_length=120)
    email: EmailStr | None = None
    farming_type: str | None = Field(default=None, max_length=120)

    @field_validator("email", mode="before")
    @classmethod
    def _strip_email(cls, value: object) -> object:
        if isinstance(value, str):
            return value.strip()
        return value

    @field_validator("full_name", mode="after")
    @classmethod
    def _clean_full_name(cls, value: str | None) -> str | None:
        if value is None:
            return None
        cleaned = clean_text(value)
        if len(cleaned) < 2:
            raise ValueError("full_name must be at least 2 characters")
        return cleaned

    @field_validator("farming_type", mode="after")
    @classmethod
    def _clean_farming_type(cls, value: str | None) -> str | None:
        if value is None:
            return None
        cleaned = clean_text(value)
        if not cleaned:
            raise ValueError("farming_type must not be empty")
        return cleaned


class AuthTokenData(BaseModel):
    model_config = ConfigDict(extra="forbid")

    access_token: str
    token_type: str = "bearer"
    expires_in: int
    expires_at: datetime
    user: UserData

    @field_validator("expires_at", mode="after")
    @classmethod
    def _utc_expiry(cls, value: datetime) -> datetime:
        return ensure_utc(value)


class GuestTokenData(BaseModel):
    model_config = ConfigDict(extra="forbid")

    principal_type: Literal["guest"] = "guest"
    access_token: str
    token_type: str = "bearer"
    expires_in: int
    expires_at: datetime
    session_id: str
    limits: list[str]

    @field_validator("expires_at", mode="after")
    @classmethod
    def _utc_expiry(cls, value: datetime) -> datetime:
        return ensure_utc(value)


class GuestMeData(BaseModel):
    model_config = ConfigDict(extra="forbid")

    principal_type: Literal["guest"] = "guest"
    session_id: str
    created_at: datetime
    expires_at: datetime
    limits: list[str]

    @field_validator("created_at", "expires_at", mode="after")
    @classmethod
    def _utc_times(cls, value: datetime) -> datetime:
        return ensure_utc(value)


class FarmingTypeData(BaseModel):
    """Public farming-type option for registration and profile forms."""

    model_config = ConfigDict(extra="forbid")

    code: str
    name_en: str
    name_ar: str
    label: str
    is_active: bool

    @classmethod
    def from_model(cls, farming_type: FarmingType) -> "FarmingTypeData":
        return cls(
            code=farming_type.code,
            name_en=farming_type.name_en,
            name_ar=farming_type.name_ar,
            label=farming_type.display_name,
            is_active=bool(farming_type.is_active),
        )


class FarmingTypeListData(BaseModel):
    model_config = ConfigDict(extra="forbid")

    items: list[FarmingTypeData]
