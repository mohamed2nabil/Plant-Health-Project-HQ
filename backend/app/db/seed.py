"""Default seed data for the extensible farming-types lookup."""

from __future__ import annotations

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.db.models.farming_type import FarmingType

DEFAULT_FARMING_TYPE = {
    "code": "mixed_crops",
    "name_en": "Mixed Crops",
    "name_ar": "محاصيل متنوعة",
    "is_active": True,
}


def ensure_default_farming_type(db: Session) -> FarmingType:
    """Return the default farming type, creating it if a DB lacks the seed."""
    existing = db.scalar(
        select(FarmingType).where(FarmingType.code == DEFAULT_FARMING_TYPE["code"])
    )
    if existing is not None:
        return existing
    farming_type = FarmingType(**DEFAULT_FARMING_TYPE)
    db.add(farming_type)
    db.flush()
    return farming_type


def seed_default_farming_types(db: Session) -> None:
    ensure_default_farming_type(db)
    db.commit()
