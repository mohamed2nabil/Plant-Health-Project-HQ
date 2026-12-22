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

DEFAULT_FARMING_TYPES = (
    DEFAULT_FARMING_TYPE,
    {
        "code": "fruits",
        "name_en": "Fruits",
        "name_ar": "فواكه وبساتين",
        "is_active": True,
    },
    {
        "code": "vegetables",
        "name_en": "Vegetables",
        "name_ar": "خضروات",
        "is_active": True,
    },
    {
        "code": "field_crops",
        "name_en": "Field Crops",
        "name_ar": "محاصيل حقلية",
        "is_active": True,
    },
)

FARMING_TYPE_LABELS: dict[str, str] = {
    item["code"]: f"{item['name_en']} ({item['name_ar']})"
    for item in DEFAULT_FARMING_TYPES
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


def ensure_default_farming_types(db: Session) -> list[FarmingType]:
    """Idempotently ensure all built-in farming types exist in the database."""
    existing_by_code = {
        row.code: row
        for row in db.scalars(
            select(FarmingType).where(
                FarmingType.code.in_([item["code"] for item in DEFAULT_FARMING_TYPES])
            )
        ).all()
    }
    rows: list[FarmingType] = []
    added = False
    for item in DEFAULT_FARMING_TYPES:
        existing = existing_by_code.get(item["code"])
        if existing is not None:
            rows.append(existing)
            continue
        farming_type = FarmingType(**item)
        db.add(farming_type)
        rows.append(farming_type)
        added = True
    if added:
        db.flush()
    return rows


def seed_default_farming_types(db: Session) -> None:
    ensure_default_farming_types(db)
    db.commit()
