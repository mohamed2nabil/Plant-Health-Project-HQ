"""initial schema

Revision ID: 0001_initial
Revises:
Create Date: 2026-12-16 19:06:08.110770
"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


# revision identifiers, used by Alembic.
revision: str = "0001_initial"
down_revision: Union[str, None] = None
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.create_table(
        "farming_types",
        sa.Column("id", sa.Integer(), autoincrement=True, nullable=False),
        sa.Column("code", sa.String(length=64), nullable=False),
        sa.Column("name_en", sa.String(length=120), nullable=False),
        sa.Column("name_ar", sa.String(length=120), nullable=False),
        sa.Column(
            "is_active",
            sa.Boolean(),
            server_default=sa.true(),
            nullable=False,
        ),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("CURRENT_TIMESTAMP"),
            nullable=False,
        ),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("code", name="uq_farming_types_code"),
    )

    # Seed the extensible default: "Mixed Crops (محاصيل متنوعة)".
    farming_types_table = sa.table(
        "farming_types",
        sa.column("code", sa.String),
        sa.column("name_en", sa.String),
        sa.column("name_ar", sa.String),
        sa.column("is_active", sa.Boolean),
    )
    op.bulk_insert(
        farming_types_table,
        [
            {
                "code": "mixed_crops",
                "name_en": "Mixed Crops",
                "name_ar": "محاصيل متنوعة",
                "is_active": True,
            }
        ],
    )

    op.create_table(
        "guest_sessions",
        sa.Column("id", sa.Integer(), autoincrement=True, nullable=False),
        sa.Column("session_id", sa.String(length=36), nullable=False),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("CURRENT_TIMESTAMP"),
            nullable=False,
        ),
        sa.Column("expires_at", sa.DateTime(timezone=True), nullable=False),
        sa.PrimaryKeyConstraint("id"),
    )
    with op.batch_alter_table("guest_sessions", schema=None) as batch_op:
        batch_op.create_index(
            batch_op.f("ix_guest_sessions_expires_at"),
            ["expires_at"],
            unique=False,
        )
        batch_op.create_index(
            batch_op.f("ix_guest_sessions_session_id"),
            ["session_id"],
            unique=True,
        )

    op.create_table(
        "users",
        sa.Column("id", sa.Integer(), autoincrement=True, nullable=False),
        sa.Column("full_name", sa.String(length=120), nullable=False),
        sa.Column("email", sa.String(length=320), nullable=False),
        sa.Column("hashed_password", sa.String(length=255), nullable=False),
        sa.Column(
            "farming_type",
            sa.String(length=64),
            server_default="mixed_crops",
            nullable=False,
        ),
        sa.Column(
            "is_active",
            sa.Boolean(),
            server_default=sa.true(),
            nullable=False,
        ),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("CURRENT_TIMESTAMP"),
            nullable=False,
        ),
        sa.Column(
            "updated_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("CURRENT_TIMESTAMP"),
            nullable=False,
        ),
        sa.ForeignKeyConstraint(
            ["farming_type"],
            ["farming_types.code"],
            name="fk_users_farming_type",
            onupdate="CASCADE",
            ondelete="RESTRICT",
        ),
        sa.PrimaryKeyConstraint("id"),
    )
    with op.batch_alter_table("users", schema=None) as batch_op:
        batch_op.create_index(
            batch_op.f("ix_users_email"), ["email"], unique=True
        )
        batch_op.create_index(
            batch_op.f("ix_users_farming_type"),
            ["farming_type"],
            unique=False,
        )

    op.create_table(
        "scan_records",
        sa.Column("id", sa.Integer(), autoincrement=True, nullable=False),
        sa.Column("user_id", sa.Integer(), nullable=False),
        sa.Column("crop_name", sa.String(length=80), nullable=False),
        sa.Column("disease_name", sa.String(length=120), nullable=False),
        sa.Column("confidence", sa.Float(), nullable=False),
        sa.Column("image_path", sa.String(length=1024), nullable=True),
        sa.Column("diagnosis_result", sa.JSON(), nullable=False),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("CURRENT_TIMESTAMP"),
            nullable=False,
        ),
        sa.CheckConstraint(
            "confidence >= 0.0 AND confidence <= 1.0",
            name="ck_scan_records_confidence_range",
        ),
        sa.ForeignKeyConstraint(
            ["user_id"],
            ["users.id"],
            name="fk_scan_records_user_id",
            ondelete="CASCADE",
        ),
        sa.PrimaryKeyConstraint("id"),
    )
    with op.batch_alter_table("scan_records", schema=None) as batch_op:
        batch_op.create_index(
            batch_op.f("ix_scan_records_created_at"),
            ["created_at"],
            unique=False,
        )
        batch_op.create_index(
            "ix_scan_records_user_created_at",
            ["user_id", "created_at"],
            unique=False,
        )
        batch_op.create_index(
            "ix_scan_records_user_crop",
            ["user_id", "crop_name"],
            unique=False,
        )
        batch_op.create_index(
            batch_op.f("ix_scan_records_user_id"),
            ["user_id"],
            unique=False,
        )


def downgrade() -> None:
    with op.batch_alter_table("scan_records", schema=None) as batch_op:
        batch_op.drop_index(batch_op.f("ix_scan_records_user_id"))
        batch_op.drop_index("ix_scan_records_user_crop")
        batch_op.drop_index("ix_scan_records_user_created_at")
        batch_op.drop_index(batch_op.f("ix_scan_records_created_at"))

    op.drop_table("scan_records")
    with op.batch_alter_table("users", schema=None) as batch_op:
        batch_op.drop_index(batch_op.f("ix_users_farming_type"))
        batch_op.drop_index(batch_op.f("ix_users_email"))

    op.drop_table("users")
    with op.batch_alter_table("guest_sessions", schema=None) as batch_op:
        batch_op.drop_index(batch_op.f("ix_guest_sessions_session_id"))
        batch_op.drop_index(batch_op.f("ix_guest_sessions_expires_at"))

    op.drop_table("guest_sessions")
    op.drop_table("farming_types")
