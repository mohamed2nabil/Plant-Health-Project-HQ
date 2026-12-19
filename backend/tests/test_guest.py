"""Guest-mode tests: temporary identity, limits and isolation from users."""

from datetime import datetime, timedelta, timezone

from sqlalchemy import func, select

from app.db.models.guest_session import GuestSession
from app.db.models.user import User
from tests.conftest import bearer, register_and_get_token

GUEST_URL = "/api/v1/auth/guest"
AUTH_ME_URL = "/api/v1/auth/me"
USERS_ME_URL = "/api/v1/users/me"
SCANS_URL = "/api/v1/scans"


def assert_error(response, status_code: int, code: str):
    assert response.status_code == status_code, response.text
    body = response.json()
    assert body["success"] is False
    assert body["error"]["code"] == code
    assert body["error"]["message"]
    return body


def create_guest(client) -> dict:
    response = client.post(GUEST_URL)
    assert response.status_code == 201, response.text
    body = response.json()
    assert body["success"] is True
    return body["data"]


def test_guest_session_created_without_registration(db_client):
    data = create_guest(db_client)
    assert data["principal_type"] == "guest"
    assert data["token_type"] == "bearer"
    assert data["access_token"]
    assert data["session_id"]
    assert data["expires_in"] > 0
    assert data["expires_at"]
    assert data["limits"]
    assert any("local" in limit.lower() for limit in data["limits"])
    assert "hashed_password" not in str(data)
    assert "password" not in data

    with db_client.app.state.db_session_factory() as db:
        sessions = db.scalars(select(GuestSession)).all()
        assert len(sessions) == 1
        assert sessions[0].session_id == data["session_id"]
        assert db.scalar(select(func.count()).select_from(User)) == 0


def test_guest_me_returns_guest_identity_and_limits(db_client):
    data = create_guest(db_client)
    response = db_client.get(
        AUTH_ME_URL, headers=bearer(data["access_token"])
    )
    assert response.status_code == 200, response.text
    me = response.json()["data"]
    assert me["principal_type"] == "guest"
    assert me["session_id"] == data["session_id"]
    assert me["created_at"]
    assert me["expires_at"]
    assert me["limits"]
    assert "email" not in me
    assert "full_name" not in me


def test_guest_cannot_access_profile_endpoints(db_client):
    data = create_guest(db_client)
    headers = bearer(data["access_token"])
    assert_error(db_client.get(USERS_ME_URL, headers=headers), 403, "REGISTERED_ACCOUNT_REQUIRED")
    assert_error(
        db_client.put(USERS_ME_URL, headers=headers, json={"full_name": "Guest"}),
        403,
        "REGISTERED_ACCOUNT_REQUIRED",
    )


def test_guest_cannot_create_list_or_delete_scans(db_client):
    guest = create_guest(db_client)
    headers = bearer(guest["access_token"])

    assert_error(
        db_client.post(
            SCANS_URL,
            headers=headers,
            json={
                "crop_name": "Tomato",
                "disease_name": "Early Blight",
                "confidence": 0.84,
                "diagnosis_result": {"disease_id": "tomato_early_blight"},
            },
        ),
        403,
        "REGISTERED_ACCOUNT_REQUIRED",
    )
    assert_error(db_client.get(SCANS_URL, headers=headers), 403, "REGISTERED_ACCOUNT_REQUIRED")
    assert_error(db_client.get(f"{SCANS_URL}/1", headers=headers), 403, "REGISTERED_ACCOUNT_REQUIRED")
    assert_error(db_client.delete(f"{SCANS_URL}/1", headers=headers), 403, "REGISTERED_ACCOUNT_REQUIRED")


def test_guest_cannot_access_registered_users_scan(db_client):
    user_data = register_and_get_token(db_client)
    created = db_client.post(
        SCANS_URL,
        headers=bearer(user_data["access_token"]),
        json={
            "crop_name": "Tomato",
            "disease_name": "Early Blight",
            "confidence": 0.84,
            "diagnosis_result": {"disease_id": "tomato_early_blight"},
        },
    )
    assert created.status_code == 201, created.text
    scan_id = created.json()["data"]["id"]

    guest = create_guest(db_client)
    guest_headers = bearer(guest["access_token"])
    assert_error(
        db_client.get(f"{SCANS_URL}/{scan_id}", headers=guest_headers),
        403,
        "REGISTERED_ACCOUNT_REQUIRED",
    )
    assert_error(
        db_client.delete(f"{SCANS_URL}/{scan_id}", headers=guest_headers),
        403,
        "REGISTERED_ACCOUNT_REQUIRED",
    )

    # The owner's record is untouched.
    owner_get = db_client.get(
        f"{SCANS_URL}/{scan_id}", headers=bearer(user_data["access_token"])
    )
    assert owner_get.status_code == 200


def test_expired_guest_session_rejected(db_client):
    data = create_guest(db_client)
    with db_client.app.state.db_session_factory() as db:
        session = db.scalar(
            select(GuestSession).where(
                GuestSession.session_id == data["session_id"]
            )
        )
        session.expires_at = datetime.now(timezone.utc) - timedelta(minutes=1)
        db.commit()
    response = db_client.get(
        AUTH_ME_URL, headers=bearer(data["access_token"])
    )
    assert_error(response, 401, "TOKEN_EXPIRED")


def test_missing_guest_session_rejected(db_client):
    data = create_guest(db_client)
    with db_client.app.state.db_session_factory() as db:
        session = db.scalar(
            select(GuestSession).where(
                GuestSession.session_id == data["session_id"]
            )
        )
        db.delete(session)
        db.commit()
    response = db_client.get(
        AUTH_ME_URL, headers=bearer(data["access_token"])
    )
    assert_error(response, 401, "INVALID_TOKEN")


def test_guest_cannot_impersonate_registered_user(db_client):
    user_data = register_and_get_token(db_client)
    # Sending a guest session header to a registered-only route is rejected,
    # even when a valid user token exists in the same test.
    guest = create_guest(db_client)
    assert_error(
        db_client.get(
            USERS_ME_URL, headers=bearer(guest["access_token"])
        ),
        403,
        "REGISTERED_ACCOUNT_REQUIRED",
    )
    # And the valid user token works independently.
    assert (
        db_client.get(
            USERS_ME_URL, headers=bearer(user_data["access_token"])
        ).status_code
        == 200
    )
