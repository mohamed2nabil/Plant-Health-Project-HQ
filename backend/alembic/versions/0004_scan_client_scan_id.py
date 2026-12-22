"""Add client_scan_id to scan_records with user-scoped uniqueness.

Revision ID: 0004_scan_client_scan_id
Revises: 0003_farming_types
Create Date: 2026-12-19 00:00:00.000000
"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa

# revision identifiers, used by Alembic.
revision: str = "0004_scan_client_scan_id"
down_revision: Union[str, None] = "0003_farming_types"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None

_UNIQUE_CONSTRAINT_NAME = "uq_scan_records_user_client_scan_id"


def _is_postgresql() -> bool:
    return op.get_bind().dialect.name == "postgresql"


def _diagnosis_result_json_type() -> str:
    """Detect the PostgreSQL JSON column type of diagnosis_result.

    Returns 'jsonb' or 'json' for PostgreSQL, 'sqlite' otherwise.
    This ensures the correct JSON type inspection function is used
    (jsonb_typeof for JSONB, json_typeof for JSON).
    """
    if not _is_postgresql():
        return "sqlite"
    bind = op.get_bind()
    inspector = sa.inspect(bind)
    for column in inspector.get_columns("scan_records"):
        if column["name"] == "diagnosis_result":
            type_str = str(column["type"]).lower()
            if "jsonb" in type_str:
                return "jsonb"
            if "json" in type_str:
                return "json"
    # SQLAlchemy sa.JSON() defaults to JSONB on PostgreSQL.
    return "jsonb"


def _client_scan_id_expression() -> str:
    """SQL expression to extract client_scan_id from diagnosis_result JSON."""
    if _is_postgresql():
        return "diagnosis_result->>'client_scan_id'"
    return "json_extract(diagnosis_result, '$.client_scan_id')"


def _non_empty_client_scan_id_expression() -> str:
    """SQL expression true when diagnosis_result holds a non-empty string client_scan_id."""
    json_type = _diagnosis_result_json_type()
    if json_type == "jsonb":
        return (
            "jsonb_typeof(diagnosis_result->'client_scan_id') = 'string' "
            "AND (diagnosis_result->>'client_scan_id') <> ''"
        )
    if json_type == "json":
        return (
            "json_typeof(diagnosis_result->'client_scan_id') = 'string' "
            "AND (diagnosis_result->>'client_scan_id') <> ''"
        )
    return (
        "typeof(json_extract(diagnosis_result, '$.client_scan_id')) = 'text' "
        "AND json_extract(diagnosis_result, '$.client_scan_id') <> ''"
    )


def upgrade() -> None:
    is_pg = _is_postgresql()
    client_scan_id_expr = _client_scan_id_expression()
    non_empty_expr = _non_empty_client_scan_id_expression()

    # Step 1: Add nullable client_scan_id column. Existing rows get NULL.
    with op.batch_alter_table("scan_records", schema=None) as batch_op:
        batch_op.add_column(
            sa.Column("client_scan_id", sa.String(length=255), nullable=True)
        )

    # Step 2: Backfill client_scan_id from diagnosis_result JSON for historical
    # records that already carry a non-empty string identifier nested inside.
    op.execute(
        sa.text(
            f"""
            UPDATE scan_records
            SET client_scan_id = {client_scan_id_expr}
            WHERE client_scan_id IS NULL
              AND {non_empty_expr}
            """
        )
    )

    # Step 3: Detect duplicate (user_id, client_scan_id) identifiers before
    # enforcing uniqueness. Abort with a clear diagnostic instead of silently
    # deleting or merging historical records. If this raises, the migration
    # transaction is rolled back by Alembic, leaving no partially modified
    # schema (the column addition above is part of the same transaction).
    dup_query = sa.text(
        f"""
        SELECT user_id, client_scan_id, COUNT(*) AS cnt
        FROM scan_records
        WHERE client_scan_id IS NOT NULL
        GROUP BY user_id, client_scan_id
        HAVING COUNT(*) > 1
        """
    )
    result = op.get_bind().execute(dup_query)
    duplicates = result.fetchall()
    if duplicates:
        conflict_details = "; ".join(
            f"user_id={row.user_id}, client_scan_id={row.client_scan_id} "
            f"({row.cnt} records)"
            for row in duplicates
        )
        raise RuntimeError(
            "Cannot enforce uniqueness on (user_id, client_scan_id): "
            f"conflicting historical identifiers found: {conflict_details}"
        )

    # Step 4: Create the user-scoped unique constraint. Multiple NULL values
    # are permitted by both PostgreSQL and SQLite, so records without an
    # identifier are unaffected. batch_alter_table is used because SQLite does
    # not support ALTER ADD CONSTRAINT outside of batch mode.
    with op.batch_alter_table("scan_records", schema=None) as batch_op:
        batch_op.create_unique_constraint(
            _UNIQUE_CONSTRAINT_NAME,
            ["user_id", "client_scan_id"],
        )


def downgrade() -> None:
    with op.batch_alter_table("scan_records", schema=None) as batch_op:
        batch_op.drop_constraint(_UNIQUE_CONSTRAINT_NAME, type_="unique")
        batch_op.drop_column("client_scan_id")
