"""seed Flutter-aligned farming types

Revision ID: 0003_farming_types
Revises: 0002_chat_persistence
Create Date: 2026-12-17 22:20:00.000000
"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


# revision identifiers, used by Alembic.
revision: str = "0003_farming_types"
down_revision: Union[str, None] = "0002_chat_persistence"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None

_SEEDED_FARMING_TYPES = (
    ("mixed_crops", "Mixed Crops", "محاصيل متنوعة"),
    ("fruits", "Fruits", "فواكه وبساتين"),
    ("vegetables", "Vegetables", "خضروات"),
    ("field_crops", "Field Crops", "محاصيل حقلية"),
)


def _sql_literal(value: str) -> str:
    return "'" + value.replace("'", "''") + "'"


def upgrade() -> None:
    for code, name_en, name_ar in _SEEDED_FARMING_TYPES:
        op.execute(
            sa.text(
                "INSERT INTO farming_types (code, name_en, name_ar, is_active) "
                f"SELECT {_sql_literal(code)}, {_sql_literal(name_en)}, "
                f"{_sql_literal(name_ar)}, TRUE "
                "WHERE NOT EXISTS ("
                f"SELECT 1 FROM farming_types WHERE code = {_sql_literal(code)}"
                ")"
            )
        )


def downgrade() -> None:
    """Keep seeded and pre-existing farming types on revision downgrade.

    Because upgrade() skips codes that already existed before this revision,
    deleting by code on downgrade could remove pre-existing custom rows or
    break user foreign-key references. Downgrading to 0002_chat_persistence is
    therefore intentionally non-destructive; downgrading all the way to base
    still drops the farming_types table in 0001_initial.
    """
    pass
