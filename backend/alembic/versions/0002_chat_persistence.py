"""chat persistence schema

Revision ID: 0002_chat_persistence
Revises: 0001_initial
Create Date: 2026-12-17 17:00:00.000000
"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa
from sqlalchemy.dialects import postgresql


# revision identifiers, used by Alembic.
revision: str = "0002_chat_persistence"
down_revision: Union[str, None] = "0001_initial"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def _is_postgresql() -> bool:
    return op.get_bind().dialect.name == "postgresql"


def upgrade() -> None:
    is_pg = _is_postgresql()
    uuid_default = sa.text("gen_random_uuid()") if is_pg else None
    metadata_type = (
        postgresql.JSONB(astext_type=sa.Text()) if is_pg else sa.JSON()
    )
    metadata_default = sa.text("'{}'::jsonb") if is_pg else sa.text("'{}'")

    op.create_table(
        "chat_sessions",
        sa.Column(
            "id",
            sa.Uuid(),
            primary_key=True,
            nullable=False,
            server_default=uuid_default,
        ),
        sa.Column("user_id", sa.Integer(), nullable=False),
        sa.Column("title", sa.Text(), nullable=True),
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
            ["user_id"],
            ["users.id"],
            name="fk_chat_sessions_user_id",
            ondelete="CASCADE",
        ),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index(
        "idx_chat_sessions_user_id",
        "chat_sessions",
        ["user_id"],
        unique=False,
    )

    op.create_table(
        "chat_messages",
        sa.Column(
            "id",
            sa.Uuid(),
            primary_key=True,
            nullable=False,
            server_default=uuid_default,
        ),
        sa.Column("session_id", sa.Uuid(), nullable=False),
        sa.Column("role", sa.Text(), nullable=False),
        sa.Column("content", sa.Text(), nullable=False),
        sa.Column(
            "metadata",
            metadata_type,
            server_default=metadata_default,
            nullable=False,
        ),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("CURRENT_TIMESTAMP"),
            nullable=False,
        ),
        sa.CheckConstraint(
            "role IN ('user', 'assistant')",
            name="ck_chat_messages_role",
        ),
        sa.ForeignKeyConstraint(
            ["session_id"],
            ["chat_sessions.id"],
            name="fk_chat_messages_session_id",
            ondelete="CASCADE",
        ),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index(
        "idx_chat_messages_session_id",
        "chat_messages",
        ["session_id"],
        unique=False,
    )
    op.create_index(
        "idx_chat_messages_created_at",
        "chat_messages",
        ["created_at"],
        unique=False,
    )

    if is_pg:
        # Keep session.updated_at current when a message is inserted directly
        # through SQL as well as through the application service.
        op.execute(
            """
            CREATE OR REPLACE FUNCTION public.update_chat_session_timestamp()
            RETURNS TRIGGER AS $$
            BEGIN
                UPDATE public.chat_sessions
                SET updated_at = NOW()
                WHERE id = NEW.session_id;
                RETURN NEW;
            END;
            $$ LANGUAGE plpgsql
            """
        )
        op.execute(
            "DROP TRIGGER IF EXISTS trg_update_chat_session_timestamp "
            "ON public.chat_messages"
        )
        op.execute(
            """
            CREATE TRIGGER trg_update_chat_session_timestamp
            AFTER INSERT ON public.chat_messages
            FOR EACH ROW
            EXECUTE FUNCTION public.update_chat_session_timestamp()
            """
        )

        # Backend-only database security, matching the existing Supabase
        # baseline: enable RLS with no policies and remove Data API access.
        op.execute("ALTER TABLE public.chat_sessions ENABLE ROW LEVEL SECURITY")
        op.execute("ALTER TABLE public.chat_messages ENABLE ROW LEVEL SECURITY")
        op.execute(
            "REVOKE ALL ON TABLE public.chat_sessions, public.chat_messages FROM PUBLIC"
        )
        op.execute(
            "REVOKE ALL ON FUNCTION public.update_chat_session_timestamp() FROM PUBLIC"
        )
        op.execute(
            """
            DO $$
            DECLARE
                role_name text;
            BEGIN
                FOREACH role_name IN ARRAY ARRAY['anon', 'authenticated', 'service_role']
                LOOP
                    IF EXISTS (
                        SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = role_name
                    ) THEN
                        EXECUTE format(
                            'REVOKE ALL ON TABLE public.chat_sessions, public.chat_messages FROM %I',
                            role_name
                        );
                        EXECUTE format(
                            'REVOKE ALL ON FUNCTION public.update_chat_session_timestamp() FROM %I',
                            role_name
                        );
                        EXECUTE format(
                            'ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE ALL ON TABLES FROM %I',
                            role_name
                        );
                    END IF;
                END LOOP;
            END
            $$
            """
        )
        op.execute(
            """
            DO $$
            BEGIN
                IF EXISTS (
                    SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = 'postgres'
                ) THEN
                    GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE
                        public.chat_sessions, public.chat_messages TO postgres;
                    GRANT EXECUTE ON FUNCTION
                        public.update_chat_session_timestamp() TO postgres;
                END IF;
            END
            $$
            """
        )


def downgrade() -> None:
    is_pg = _is_postgresql()

    if is_pg:
        op.execute(
            "DROP TRIGGER IF EXISTS trg_update_chat_session_timestamp "
            "ON public.chat_messages"
        )
        op.execute(
            "DROP FUNCTION IF EXISTS public.update_chat_session_timestamp()"
        )

    op.drop_index("idx_chat_messages_created_at", table_name="chat_messages")
    op.drop_index("idx_chat_messages_session_id", table_name="chat_messages")
    op.drop_table("chat_messages")
    op.drop_index("idx_chat_sessions_user_id", table_name="chat_sessions")
    op.drop_table("chat_sessions")
