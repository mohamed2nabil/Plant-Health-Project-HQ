"""Cloud scan-history business logic (owner-scoped queries only)."""

from __future__ import annotations

from datetime import datetime
from typing import Any

from sqlalchemy import func, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.core.exceptions import ScanConflictError, ScanNotFoundError
from app.db.models.scan_record import ScanRecord
from app.db.models.user import User
from app.schemas.scan import ScanCreateRequest, ScanData, ScanListData
from app.utils.sanitize import clean_text
from app.utils.time import ensure_utc

# Fields compared when determining whether two requests describe the same
# logical scan. client_scan_id is intentionally excluded: it is the
# idempotency key, not part of the logical payload, and it may appear either
# at the top level or nested inside diagnosis_result depending on client
# version.
_LOGICAL_PAYLOAD_FIELDS = (
    "crop_name",
    "disease_name",
    "confidence",
    "image_path",
    "diagnosis_result",
)


class ScanService:
    def __init__(self, db: Session) -> None:
        self.db = db

    def _bind_datetime(self, value: datetime) -> datetime:
        utc_value = ensure_utc(value)
        bind = self.db.get_bind()
        if bind is not None and bind.dialect.name == "sqlite":
            # SQLite stores datetimes without timezone information; values are
            # always written as UTC, so compare against naive UTC.
            return utc_value.replace(tzinfo=None)
        return utc_value

    @staticmethod
    def _normalize_diagnosis_result(value: Any) -> Any:
        """Return a copy of diagnosis_result with client_scan_id removed.

        Used only for payload-equality comparison. The stored diagnosis_result
        is never modified, preserving existing metadata.
        """
        if not isinstance(value, dict):
            return value
        normalized = dict(value)
        normalized.pop("client_scan_id", None)
        return normalized

    def _payloads_match(
        self, existing: ScanRecord, payload: ScanCreateRequest
    ) -> bool:
        """Compare the logical payload of an existing record against a new request.

        client_scan_id is normalized out of diagnosis_result on BOTH sides so
        that equivalent requests (identifier at top level vs nested) do not
        produce false conflicts.
        """
        for field in _LOGICAL_PAYLOAD_FIELDS:
            existing_value = getattr(existing, field)
            if field == "diagnosis_result":
                existing_value = self._normalize_diagnosis_result(existing_value)
                new_value = self._normalize_diagnosis_result(payload.diagnosis_result)
            else:
                new_value = getattr(payload, field)
            if existing_value != new_value:
                return False
        return True

    def create(self, user: User, payload: ScanCreateRequest) -> ScanData:
        """Create a scan record, or return the existing one on idempotent replay.

        Idempotency is enforced by the database-level unique constraint on
        (user_id, client_scan_id). On a constraint violation:

        - Same user + same identifier + same logical payload -> return the
          existing record (replay, no duplicate).
        - Same user + same identifier + conflicting payload -> raise
          ScanConflictError (HTTP 409) without modifying the existing record.
        - Different users may use the same identifier independently.
        - Unrelated IntegrityError values are re-raised.

        Records without a client_scan_id behave exactly as before (no
        uniqueness restriction beyond existing columns).
        """
        client_scan_id = payload.client_scan_id

        record = ScanRecord(
            user_id=user.id,
            crop_name=payload.crop_name,
            disease_name=payload.disease_name,
            confidence=float(payload.confidence),
            image_path=payload.image_path,
            client_scan_id=client_scan_id,
            diagnosis_result=payload.diagnosis_result,
        )
        self.db.add(record)
        try:
            self.db.commit()
        except IntegrityError:
            self.db.rollback()
            if client_scan_id is None:
                # No idempotency key: re-raise; this IntegrityError is unrelated
                # to the client_scan_id uniqueness constraint.
                raise
            existing = self.db.scalar(
                select(ScanRecord).where(
                    ScanRecord.user_id == user.id,
                    ScanRecord.client_scan_id == client_scan_id,
                )
            )
            if existing is not None:
                if self._payloads_match(existing, payload):
                    # Idempotent replay: return the original record.
                    return ScanData.from_record(existing)
                # Conflicting payload: do not modify the existing record.
                raise ScanConflictError()
            # The constraint violation did not involve our identifier or user;
            # re-raise so it is not silently swallowed.
            raise
        self.db.refresh(record)
        return ScanData.from_record(record)

    def list_scans(
        self,
        *,
        user_id: int,
        crop: str | None = None,
        date_from: datetime | None = None,
        date_to: datetime | None = None,
        limit: int = 20,
        offset: int = 0,
    ) -> ScanListData:
        filters = [ScanRecord.user_id == user_id]
        if crop is not None and crop.strip():
            filters.append(
                func.lower(ScanRecord.crop_name) == crop.strip().lower()
            )
        if date_from is not None:
            filters.append(
                ScanRecord.created_at >= self._bind_datetime(date_from)
            )
        if date_to is not None:
            filters.append(ScanRecord.created_at <= self._bind_datetime(date_to))

        total = (
            self.db.scalar(
                select(func.count()).select_from(ScanRecord).where(*filters)
            )
            or 0
        )
        rows = self.db.scalars(
            select(ScanRecord)
            .where(*filters)
            .order_by(ScanRecord.created_at.desc(), ScanRecord.id.desc())
            .limit(limit)
            .offset(offset)
        ).all()
        return ScanListData(
            items=[ScanData.from_record(row) for row in rows],
            total=int(total),
            limit=limit,
            offset=offset,
        )

    def _get_owned(self, user_id: int, scan_id: int) -> ScanRecord:
        record = self.db.scalar(
            select(ScanRecord).where(
                ScanRecord.id == scan_id,
                ScanRecord.user_id == user_id,
            )
        )
        if record is None:
            # Deliberately the same response for missing and foreign records,
            # so another user's scan IDs cannot be enumerated.
            raise ScanNotFoundError()
        return record

    def get(self, *, user_id: int, scan_id: int) -> ScanData:
        return ScanData.from_record(self._get_owned(user_id, scan_id))

    def delete(self, *, user_id: int, scan_id: int) -> ScanData:
        record = self._get_owned(user_id, scan_id)
        data = ScanData.from_record(record)
        self.db.delete(record)
        self.db.commit()
        return data
