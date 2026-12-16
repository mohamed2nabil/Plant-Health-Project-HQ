"""Cloud scan-history business logic (owner-scoped queries only)."""

from __future__ import annotations

from datetime import datetime

from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.core.exceptions import ScanNotFoundError
from app.db.models.scan_record import ScanRecord
from app.db.models.user import User
from app.schemas.scan import ScanCreateRequest, ScanData, ScanListData
from app.utils.time import ensure_utc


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

    def create(self, user: User, payload: ScanCreateRequest) -> ScanData:
        record = ScanRecord(
            user_id=user.id,
            crop_name=payload.crop_name,
            disease_name=payload.disease_name,
            confidence=float(payload.confidence),
            image_path=payload.image_path,
            diagnosis_result=payload.diagnosis_result,
        )
        self.db.add(record)
        self.db.commit()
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
