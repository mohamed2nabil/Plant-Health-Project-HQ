"""Database migrations, constraints, health and configuration tests."""

from pathlib import Path

import pytest
from alembic import command
from alembic.config import Config
from pydantic import ValidationError
from sqlalchemy import inspect, select
from sqlalchemy.exc import IntegrityError

from app.core.config import Settings
from app.db.models.scan_record import ScanRecord
from app.db.models.user import User
from tests.conftest import bearer, make_client, make_db_client, register_and_get_token

BACKEND_DIR = Path(__file__).resolve().parents[1]


def assert_error(response, status_code: int, code: str):
    assert response.status_code == status_code, response.text
    body = response.json()
    assert body["success"] is False
    assert body["error"]["code"] == code
    assert body["error"]["message"]
    return body


def test_alembic_upgrade_and_downgrade_on_fresh_sqlite(tmp_path, monkeypatch):
    db_path = tmp_path / "migrated.db"
    url = f"sqlite:///{db_path.as_posix()}"
    monkeypatch.setenv("DATABASE_URL", url)

    cfg = Config(str(BACKEND_DIR / "alembic.ini"))
    command.upgrade(cfg, "head")
    # Running upgrade again is idempotent.
    command.upgrade(cfg, "head")

    from sqlalchemy import create_engine, text

    engine = create_engine(url)
    try:
        with engine.connect() as conn:
            tables = set(
                inspect(conn).get_table_names()
            )
            assert {
                "alembic_version",
                "farming_types",
                "users",
                "guest_sessions",
                "scan_records",
                "chat_sessions",
                "chat_messages",
            } <= tables
            version = conn.execute(
                text("SELECT version_num FROM alembic_version")
            ).scalar_one()
            assert version == "0004_scan_client_scan_id"
            seeds = conn.execute(
                text(
                    "SELECT code, name_en, name_ar, is_active FROM farming_types "
                    "ORDER BY id"
                )
            ).all()
            assert [tuple(row[:3]) for row in seeds] == [
                ("mixed_crops", "Mixed Crops", "محاصيل متنوعة"),
                ("fruits", "Fruits", "فواكه وبساتين"),
                ("vegetables", "Vegetables", "خضروات"),
                ("field_crops", "Field Crops", "محاصيل حقلية"),
            ]
            assert all(bool(row[3]) for row in seeds)

            user_indexes = {i["name"] for i in inspect(conn).get_indexes("users")}
            assert "ix_users_email" in user_indexes
            scan_checks = inspect(conn).get_check_constraints("scan_records")
            assert any(
                c["name"] == "ck_scan_records_confidence_range"
                for c in scan_checks
            )
            chat_session_indexes = {
                i["name"] for i in inspect(conn).get_indexes("chat_sessions")
            }
            assert "idx_chat_sessions_user_id" in chat_session_indexes
            chat_message_indexes = {
                i["name"] for i in inspect(conn).get_indexes("chat_messages")
            }
            assert {
                "idx_chat_messages_session_id",
                "idx_chat_messages_created_at",
            } <= chat_message_indexes
            chat_message_columns = {
                c["name"]: c
                for c in inspect(conn).get_columns("chat_messages")
            }
            assert set(chat_message_columns) == {
                "id",
                "session_id",
                "role",
                "content",
                "metadata",
                "created_at",
            }
            chat_checks = inspect(conn).get_check_constraints("chat_messages")
            assert any(c["name"] == "ck_chat_messages_role" for c in chat_checks)
            chat_session_fks = inspect(conn).get_foreign_keys("chat_sessions")
            assert any(
                fk["referred_table"] == "users"
                and fk["options"].get("ondelete") == "CASCADE"
                for fk in chat_session_fks
            )
            chat_message_fks = inspect(conn).get_foreign_keys("chat_messages")
            assert any(
                fk["referred_table"] == "chat_sessions"
                and fk["options"].get("ondelete") == "CASCADE"
                for fk in chat_message_fks
            )
    finally:
        engine.dispose()

    command.downgrade(cfg, "0002_chat_persistence")
    engine = create_engine(url)
    try:
        with engine.connect() as conn:
            downgraded_version = conn.execute(
                text("SELECT version_num FROM alembic_version")
            ).scalar_one()
            assert downgraded_version == "0002_chat_persistence"
            remaining_codes = conn.execute(
                text("SELECT code FROM farming_types ORDER BY id")
            ).scalars().all()
            assert remaining_codes == [
                "mixed_crops",
                "fruits",
                "vegetables",
                "field_crops",
            ]
    finally:
        engine.dispose()

    command.upgrade(cfg, "head")
    command.downgrade(cfg, "base")
    engine = create_engine(url)
    try:
        with engine.connect() as conn:
            tables = set(inspect(conn).get_table_names())
            assert not {
                "farming_types",
                "users",
                "guest_sessions",
                "scan_records",
                "chat_sessions",
                "chat_messages",
            } & tables
    finally:
        engine.dispose()


def test_0003_farming_types_non_destructive_with_custom_rows_and_users(
    tmp_path, monkeypatch
):
    db_path = tmp_path / "custom_ft.db"
    url = f"sqlite:///{db_path.as_posix()}"
    monkeypatch.setenv("DATABASE_URL", url)

    cfg = Config(str(BACKEND_DIR / "alembic.ini"))
    command.upgrade(cfg, "0002_chat_persistence")

    from sqlalchemy import create_engine, text

    engine = create_engine(url)
    try:
        with engine.begin() as conn:
            # Pre-existing custom row sharing code 'vegetables' plus a distinct custom type.
            conn.execute(
                text(
                    "INSERT INTO farming_types (code, name_en, name_ar, is_active) "
                    "VALUES ('vegetables', 'Vegetable Farming', 'زراعة الخضروات', 1)"
                )
            )
            conn.execute(
                text(
                    "INSERT INTO farming_types (code, name_en, name_ar, is_active) "
                    "VALUES ('hydroponics', 'Hydroponics', 'زراعة مائية', 1)"
                )
            )
    finally:
        engine.dispose()

    command.upgrade(cfg, "head")

    engine = create_engine(url)
    try:
        with engine.begin() as conn:
            conn.execute(
                text(
                    "INSERT INTO users (full_name, email, hashed_password, farming_type) "
                    "VALUES ('Custom Farmer', 'custom@example.com', 'hash', 'fruits')"
                )
            )
            rows = conn.execute(
                text("SELECT code, name_en, name_ar FROM farming_types ORDER BY code")
            ).all()
            by_code = {row[0]: (row[1], row[2]) for row in rows}
            assert by_code["vegetables"] == ("Vegetable Farming", "زراعة الخضروات")
            assert by_code["hydroponics"] == ("Hydroponics", "زراعة مائية")
            assert by_code["fruits"] == ("Fruits", "فواكه وبساتين")
            assert by_code["field_crops"] == ("Field Crops", "محاصيل حقلية")
    finally:
        engine.dispose()

    # Downgrade to 0002 must preserve custom rows, seeded rows, and user FK references.
    command.downgrade(cfg, "0002_chat_persistence")
    engine = create_engine(url)
    try:
        with engine.connect() as conn:
            assert (
                conn.execute(text("SELECT version_num FROM alembic_version")).scalar_one()
                == "0002_chat_persistence"
            )
            rows = conn.execute(
                text("SELECT code, name_en FROM farming_types ORDER BY code")
            ).all()
            by_code = {row[0]: row[1] for row in rows}
            assert by_code["vegetables"] == "Vegetable Farming"
            assert by_code["hydroponics"] == "Hydroponics"
            assert by_code["fruits"] == "Fruits"
            user_ft = conn.execute(
                text("SELECT farming_type FROM users WHERE email = 'custom@example.com'")
            ).scalar_one()
            assert user_ft == "fruits"
    finally:
        engine.dispose()

    # Re-upgrading to head remains idempotent with existing user and custom rows.
    command.upgrade(cfg, "head")
    engine = create_engine(url)
    try:
        with engine.connect() as conn:
            assert (
                conn.execute(text("SELECT version_num FROM alembic_version")).scalar_one()
                == "0004_scan_client_scan_id"
            )
    finally:
        engine.dispose()


def test_database_not_configured_returns_safe_503():
    with make_client() as client:
        guest = client.post("/api/v1/auth/guest")
        assert_error(guest, 503, "DATABASE_NOT_CONFIGURED")
        login = client.post(
            "/api/v1/auth/login",
            json={"email": "a@example.com", "password": "password123"},
        )
        assert_error(login, 503, "DATABASE_NOT_CONFIGURED")
        assert_error(
            client.get("/api/v1/farming-types"),
            503,
            "DATABASE_NOT_CONFIGURED",
        )
        # Health remains available; online assistant chat now needs a DB/auth.
        assert client.get("/api/v1/health/live").status_code == 200
        assert_error(
            client.post("/api/v1/assistant/chat", json={"message": "Hello"}),
            503,
            "DATABASE_NOT_CONFIGURED",
        )


def test_health_reports_configured_database_ok(tmp_path):
    with make_db_client(tmp_path) as client:
        health = client.get("/api/v1/health")
        assert health.status_code == 200
        body = health.json()
        assert body["status"] == "ok"
        assert body["checks"]["database"]["status"] == "ok"
        assert "sqlite" not in health.text.lower()
        assert client.get("/api/v1/health/ready").status_code == 200


def test_scan_delete_cascades_when_user_deleted(db_client):
    data = register_and_get_token(db_client)
    headers = bearer(data["access_token"])
    assert db_client.post(
        "/api/v1/scans",
        headers=headers,
        json={
            "crop_name": "Tomato",
            "disease_name": "Early Blight",
            "confidence": 0.84,
        },
    ).status_code == 201

    with db_client.app.state.db_session_factory() as db:
        user = db.scalar(select(User).where(User.email == "farmer@example.com"))
        assert db.scalar(select(ScanRecord)) is not None
        db.delete(user)
        db.commit()
        assert db.scalar(select(ScanRecord)) is None


def test_scan_confidence_check_constraint_enforced(db_client):
    data = register_and_get_token(db_client)
    with db_client.app.state.db_session_factory() as db:
        user = db.scalar(select(User).where(User.email == "farmer@example.com"))
        db.add(
            ScanRecord(
                user_id=user.id,
                crop_name="Tomato",
                disease_name="Early Blight",
                confidence=1.5,
                diagnosis_result={},
            )
        )
        with pytest.raises(IntegrityError):
            db.commit()
        db.rollback()


def test_scan_foreign_key_enforced(db_client):
    with db_client.app.state.db_session_factory() as db:
        db.add(
            ScanRecord(
                user_id=999,
                crop_name="Tomato",
                disease_name="Early Blight",
                confidence=0.5,
                diagnosis_result={},
            )
        )
        with pytest.raises(IntegrityError):
            db.commit()
        db.rollback()


def test_auth_endpoints_rate_limited(tmp_path):
    with make_db_client(tmp_path, rate_limit_requests=2, rate_limit_window_seconds=60) as client:
        assert client.post("/api/v1/auth/guest").status_code == 201
        assert client.post("/api/v1/auth/guest").status_code == 201
        limited = client.post("/api/v1/auth/guest")
        assert_error(limited, 429, "RATE_LIMITED")
        assert limited.headers.get("retry-after")
        assert client.get("/api/v1/health/live").status_code == 200


def test_openapi_contains_new_routes_and_security_scheme(client):
    spec = client.get("/openapi.json").json()
    paths = spec["paths"]
    for method, path in [
        ("post", "/api/v1/auth/register"),
        ("post", "/api/v1/auth/login"),
        ("get", "/api/v1/auth/me"),
        ("post", "/api/v1/auth/guest"),
        ("get", "/api/v1/farming-types"),
        ("get", "/api/v1/users/me"),
        ("put", "/api/v1/users/me"),
        ("post", "/api/v1/scans"),
        ("get", "/api/v1/scans"),
        ("get", "/api/v1/scans/{scan_id}"),
        ("delete", "/api/v1/scans/{scan_id}"),
        ("post", "/api/v1/assistant/sessions"),
        ("get", "/api/v1/assistant/sessions"),
        ("get", "/api/v1/assistant/sessions/{session_id}"),
        ("get", "/api/v1/assistant/sessions/{session_id}/messages"),
        ("delete", "/api/v1/assistant/sessions/{session_id}"),
    ]:
        assert path in paths, path
        assert method in paths[path], (method, path)
    schemes = spec["components"]["securitySchemes"]
    assert "BearerAuth" in schemes
    assert schemes["BearerAuth"]["scheme"] == "bearer"


def test_production_rejects_weak_jwt_secret():
    with pytest.raises(ValidationError):
        Settings(
            _env_file=None,
            environment="production",
            jwt_secret_key="short-secret",
        )
    with pytest.raises(ValidationError):
        Settings(_env_file=None, environment="production")
    settings = Settings(
        _env_file=None,
        environment="production",
        jwt_secret_key="a-very-strong-production-secret-value-0123456789",
    )
    assert settings.environment == "production"


def test_default_settings_use_local_sqlite():
    settings = Settings(_env_file=None)
    assert settings.database_url == "sqlite:///./plant_health.db"
    assert settings.jwt_algorithm == "HS256"
    assert settings.jwt_access_token_expire_minutes > 0
    assert settings.guest_session_expire_hours > 0
