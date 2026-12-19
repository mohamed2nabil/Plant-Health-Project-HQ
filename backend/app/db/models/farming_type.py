"""Farming types lookup (extensible via rows, seeded with Mixed Crops)."""

from __future__ import annotations

from datetime import datetime
from typing import TYPE_CHECKING

from sqlalchemy import Boolean, DateTime, Integer, String, UniqueConstraint, func, true
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db.base import Base
from app.utils.time import utcnow

if TYPE_CHECKING:  # pragma: no cover
    from app.db.models.user import User


class FarmingType(Base):
    __tablename__ = "farming_types"
    __table_args__ = (
        UniqueConstraint("code", name="uq_farming_types_code"),
    )

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    code: Mapped[str] = mapped_column(String(64), nullable=False)
    name_en: Mapped[str] = mapped_column(String(120), nullable=False)
    name_ar: Mapped[str] = mapped_column(String(120), nullable=False)
    is_active: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=True, server_default=true()
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
        default=utcnow,
        server_default=func.now(),
    )

    users: Mapped[list["User"]] = relationship(
        back_populates="farming_type_record"
    )

    @property
    def display_name(self) -> str:
        return f"{self.name_en} ({self.name_ar})"
