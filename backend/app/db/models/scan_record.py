"""Cloud scan-history record (stores on-device prediction results only)."""

from __future__ import annotations

from datetime import datetime
from typing import TYPE_CHECKING, Any

from sqlalchemy import (
    JSON,
    CheckConstraint,
    DateTime,
    Float,
    ForeignKey,
    Index,
    Integer,
    String,
    UniqueConstraint,
    func,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db.base import Base
from app.utils.time import utcnow

if TYPE_CHECKING:  # pragma: no cover
    from app.db.models.user import User


class ScanRecord(Base):
    __tablename__ = "scan_records"
    __table_args__ = (
        CheckConstraint(
            "confidence >= 0.0 AND confidence <= 1.0",
            name="ck_scan_records_confidence_range",
        ),
        UniqueConstraint(
            "user_id",
            "client_scan_id",
            name="uq_scan_records_user_client_scan_id",
        ),
        Index("ix_scan_records_user_created_at", "user_id", "created_at"),
        Index("ix_scan_records_user_crop", "user_id", "crop_name"),
    )

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    user_id: Mapped[int] = mapped_column(
        Integer,
        ForeignKey("users.id", ondelete="CASCADE", name="fk_scan_records_user_id"),
        nullable=False,
        index=True,
    )
    crop_name: Mapped[str] = mapped_column(String(80), nullable=False)
    disease_name: Mapped[str] = mapped_column(String(120), nullable=False)
    confidence: Mapped[float] = mapped_column(Float, nullable=False)
    image_path: Mapped[str | None] = mapped_column(String(1024), nullable=True)
    client_scan_id: Mapped[str | None] = mapped_column(
        String(255), nullable=True
    )
    diagnosis_result: Mapped[Any] = mapped_column(
        JSON, nullable=False, default=dict
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
        default=utcnow,
        server_default=func.now(),
        index=True,
    )

    user: Mapped["User"] = relationship(back_populates="scans")
