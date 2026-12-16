"""Cloud scan-history request/response schemas.

The Flutter app performs inference on-device and sends the resulting fields
to the backend; the backend only stores and returns those results.
"""

from __future__ import annotations

from datetime import datetime
from typing import Any

from pydantic import BaseModel, ConfigDict, Field, field_validator

from app.db.models.scan_record import ScanRecord
from app.utils.sanitize import clean_text
from app.utils.time import ensure_utc


class ScanCreateRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    crop_name: str = Field(min_length=1, max_length=80)
    disease_name: str = Field(min_length=1, max_length=120)
    confidence: float = Field(ge=0.0, le=1.0, allow_inf_nan=False)
    image_path: str | None = Field(default=None, max_length=1024)
    diagnosis_result: Any = Field(default_factory=dict, validate_default=True)

    @field_validator("crop_name", mode="after")
    @classmethod
    def _clean_crop(cls, value: str) -> str:
        cleaned = clean_text(value)
        if not cleaned:
            raise ValueError("crop_name must not be empty")
        return cleaned

    @field_validator("disease_name", mode="after")
    @classmethod
    def _clean_disease(cls, value: str) -> str:
        cleaned = clean_text(value)
        if not cleaned:
            raise ValueError("disease_name must not be empty")
        return cleaned

    @field_validator("image_path", mode="after")
    @classmethod
    def _clean_image_path(cls, value: str | None) -> str | None:
        if value is None:
            return None
        cleaned = clean_text(value)
        return cleaned or None

    @field_validator("diagnosis_result", mode="after")
    @classmethod
    def _default_diagnosis_result(cls, value: Any) -> Any:
        if value is None:
            return {}
        return value


class ScanData(BaseModel):
    model_config = ConfigDict(extra="forbid")

    id: int
    user_id: int
    crop_name: str
    disease_name: str
    confidence: float
    image_path: str | None = None
    diagnosis_result: Any
    created_at: datetime

    @field_validator("created_at", mode="after")
    @classmethod
    def _utc_created_at(cls, value: datetime) -> datetime:
        return ensure_utc(value)

    @classmethod
    def from_record(cls, record: ScanRecord) -> "ScanData":
        return cls(
            id=record.id,
            user_id=record.user_id,
            crop_name=record.crop_name,
            disease_name=record.disease_name,
            confidence=record.confidence,
            image_path=record.image_path,
            diagnosis_result=record.diagnosis_result,
            created_at=record.created_at,
        )


class ScanListData(BaseModel):
    model_config = ConfigDict(extra="forbid")

    items: list[ScanData]
    total: int
    limit: int
    offset: int


class ScanDeleteData(BaseModel):
    model_config = ConfigDict(extra="forbid")

    deleted: bool = True
    id: int
