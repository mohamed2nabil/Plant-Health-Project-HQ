"""Cloud scan-history request/response schemas.

The Flutter app performs inference on-device and sends the resulting fields
to the backend; the backend only stores and returns those results.
"""

from __future__ import annotations

from datetime import datetime
from typing import Any

from pydantic import BaseModel, ConfigDict, Field, field_validator, model_validator

from app.db.models.scan_record import ScanRecord
from app.utils.sanitize import clean_text
from app.utils.time import ensure_utc

_MAX_CLIENT_SCAN_ID_LENGTH = 255


def _validate_client_scan_id(value: Any) -> str | None:
    """Validate and normalize a client_scan_id value.

    Returns None when the identifier is absent (not supplied).
    Raises ValueError for empty, whitespace-only, non-string, or oversized
    values. Existing diagnosis_result metadata is never modified.
    """
    if value is None:
        return None
    if not isinstance(value, str):
        raise ValueError("client_scan_id must be a string")
    cleaned = clean_text(value)
    if not cleaned:
        raise ValueError("client_scan_id must not be empty")
    if len(cleaned) > _MAX_CLIENT_SCAN_ID_LENGTH:
        raise ValueError(
            f"client_scan_id must not exceed {_MAX_CLIENT_SCAN_ID_LENGTH} characters"
        )
    return cleaned


class ScanCreateRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    crop_name: str = Field(min_length=1, max_length=80)
    disease_name: str = Field(min_length=1, max_length=120)
    confidence: float = Field(ge=0.0, le=1.0, allow_inf_nan=False)
    image_path: str | None = Field(default=None, max_length=1024)
    client_scan_id: str | None = Field(default=None, max_length=_MAX_CLIENT_SCAN_ID_LENGTH)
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

    @field_validator("client_scan_id", mode="after")
    @classmethod
    def _validate_client_scan_id_field(cls, value: str | None) -> str | None:
        return _validate_client_scan_id(value)

    @field_validator("diagnosis_result", mode="after")
    @classmethod
    def _default_diagnosis_result(cls, value: Any) -> Any:
        if value is None:
            return {}
        return value

    @model_validator(mode="after")
    def _normalize_and_match_client_scan_id(self) -> "ScanCreateRequest":
        """Normalize client_scan_id between top-level and diagnosis_result.

        - If supplied only at top-level, also store it inside diagnosis_result
          so the response envelope is consistent regardless of client version.
        - If supplied only inside diagnosis_result, promote it to top-level
          (the idempotency key used by the storage column).
        - If supplied in both places, they must match.
        - Existing diagnosis_result metadata is otherwise preserved.
        """
        top_level = self.client_scan_id
        diagnosis = self.diagnosis_result
        nested_id = None
        if isinstance(diagnosis, dict):
            nested_raw = diagnosis.get("client_scan_id")
            nested_id = _validate_client_scan_id(nested_raw)

        if top_level is not None and nested_id is not None and top_level != nested_id:
            raise ValueError(
                "top-level client_scan_id and diagnosis_result.client_scan_id must match"
            )

        resolved_id = top_level or nested_id
        if resolved_id is not None:
            self.client_scan_id = resolved_id
            if isinstance(diagnosis, dict):
                # Work on a copy so the original input dict is not mutated.
                new_diagnosis = dict(diagnosis)
                new_diagnosis["client_scan_id"] = resolved_id
                self.diagnosis_result = new_diagnosis

        return self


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
