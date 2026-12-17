"""Authentication, profile and JWT tests (isolated temporary SQLite DB)."""

from datetime import datetime, timedelta, timezone

import jwt
import pytest
from sqlalchemy import select

from app.core.security import ROLE_USER, verify_password
from app.db.models.farming_type import FarmingType
from app.db.models.user import User
from tests.conftest import (
    DEFAULT_PASSWORD,
    bearer,
    register_and_get_token,
    register_payload,
)

FARMING_TYPES_URL = "/api/v1/farming-types"
REGISTER_URL = "/api/v1/auth/register"
LOGIN_URL = "/api/v1/auth/login"
AUTH_ME_URL = "/api/v1/auth/me"
USERS_ME_URL = "/api/v1/users/me"


def assert_error(response, status_code: int, code: str):
    assert response.status_code == status_code, response.text
    body = response.json()
    assert body["success"] is False
    assert body["error"]["code"] == code
    assert body["error"]["message"]
    return body


# --- Registration ----------------------------------------------------------


def test_register_success_returns_token_and_safe_profile(db_client):
    response = db_client.post(REGISTER_URL, json=register_payload())
    assert response.status_code == 201, response.text
    body = response.json()
    assert body["success"] is True
    data = body["data"]
    assert data["token_type"] == "bearer"
    assert data["access_token"]
    assert data["expires_in"] > 0
    assert data["expires_at"]
    user = data["user"]
    assert user["id"] == 1
    assert user["principal_type"] == "user"
    assert user["full_name"] == "Test Farmer"
    assert user["email"] == "farmer@example.com"
    assert user["farming_type"] == "mixed_crops"
    assert user["farming_type_label"] == "Mixed Crops (محاصيل متنوعة)"
    assert user["is_active"] is True
    assert user["created_at"] and user["updated_at"]
    # No sensitive fields in the response.
    assert "hashed_password" not in body["data"]["user"]
    assert "hashed_password" not in response.text
    assert DEFAULT_PASSWORD not in response.text


def test_register_hashes_password_with_argon2id(db_client):
    register_and_get_token(db_client)
    with db_client.app.state.db_session_factory() as db:
        user = db.scalar(select(User).where(User.email == "farmer@example.com"))
        assert user is not None
        assert user.hashed_password != DEFAULT_PASSWORD
        assert DEFAULT_PASSWORD not in user.hashed_password
        assert user.hashed_password.startswith("$argon2id$")
        assert verify_password(DEFAULT_PASSWORD, user.hashed_password) is True
        assert user.farming_type == "mixed_crops"
        assert user.is_active is True


def test_register_defaults_farming_type_when_omitted(db_client):
    payload = register_payload()
    payload.pop("farming_type")
    response = db_client.post(REGISTER_URL, json=payload)
    assert response.status_code == 201
    user = response.json()["data"]["user"]
    assert user["farming_type"] == "mixed_crops"
    assert user["farming_type_label"] == "Mixed Crops (محاصيل متنوعة)"


def test_register_accepts_farming_type_label_and_normalizes_code(db_client):
    response = db_client.post(
        REGISTER_URL,
        json=register_payload(farming_type="Mixed Crops (محاصيل متنوعة)"),
    )
    assert response.status_code == 201, response.text
    assert response.json()["data"]["user"]["farming_type"] == "mixed_crops"


def test_register_duplicate_email_case_insensitive(db_client):
    register_and_get_token(db_client, email="Farmer@Example.com")
    duplicate = db_client.post(
        REGISTER_URL,
        json=register_payload(email="  farmer@example.COM "),
    )
    assert_error(duplicate, 409, "EMAIL_ALREADY_REGISTERED")
    with db_client.app.state.db_session_factory() as db:
        users = db.scalars(select(User)).all()
        assert len(users) == 1
        assert users[0].email == "farmer@example.com"


@pytest.mark.parametrize(
    "overrides",
    [
        {"email": "not-an-email"},
        {"email": ""},
        {"full_name": ""},
        {"full_name": "   "},
        {"full_name": "A"},
        {"password": "short", "confirm_password": "short"},
        {"confirm_password": "DifferentPass123!"},
        {"unknown_field": "rejected"},
    ],
)
def test_register_validation_errors(db_client, overrides):
    response = db_client.post(REGISTER_URL, json=register_payload(**overrides))
    body = assert_error(response, 422, "VALIDATION_ERROR")
    assert body["error"]["details"]
    assert "value" not in body["error"]["details"][0]  # never echo inputs


def test_register_missing_required_fields(db_client):
    response = db_client.post(REGISTER_URL, json={"email": "a@example.com"})
    assert_error(response, 422, "VALIDATION_ERROR")


def test_register_invalid_farming_type_rejected(db_client):
    response = db_client.post(
        REGISTER_URL, json=register_payload(farming_type="not_a_real_type")
    )
    assert_error(response, 422, "INVALID_FARMING_TYPE")


def test_list_farming_types_public_and_excludes_inactive(db_client):
    response = db_client.get(FARMING_TYPES_URL)
    assert response.status_code == 200, response.text
    body = response.json()
    assert body["success"] is True
    items = body["data"]["items"]
    assert [item["code"] for item in items] == [
        "mixed_crops",
        "fruits",
        "vegetables",
        "field_crops",
    ]
    assert items[0] == {
        "code": "mixed_crops",
        "name_en": "Mixed Crops",
        "name_ar": "محاصيل متنوعة",
        "label": "Mixed Crops (محاصيل متنوعة)",
        "is_active": True,
    }
    assert all(item["is_active"] is True for item in items)

    with db_client.app.state.db_session_factory() as db:
        row = db.scalar(select(FarmingType).where(FarmingType.code == "fruits"))
        row.is_active = False
        db.commit()

    filtered = db_client.get(FARMING_TYPES_URL)
    assert filtered.status_code == 200
    assert [item["code"] for item in filtered.json()["data"]["items"]] == [
        "mixed_crops",
        "vegetables",
        "field_crops",
    ]

    rejected = db_client.post(
        REGISTER_URL, json=register_payload(email="inactive@example.com", farming_type="fruits")
    )
    assert_error(rejected, 422, "INVALID_FARMING_TYPE")


@pytest.mark.parametrize(
    ("submitted", "expected_code", "expected_label"),
    [
        ("mixed_crops", "mixed_crops", "Mixed Crops (محاصيل متنوعة)"),
        ("Mixed Crops", "mixed_crops", "Mixed Crops (محاصيل متنوعة)"),
        ("fruits", "fruits", "Fruits (فواكه وبساتين)"),
        ("Fruits", "fruits", "Fruits (فواكه وبساتين)"),
        ("Fruits & Orchards", "fruits", "Fruits (فواكه وبساتين)"),
        ("فواكه وبساتين", "fruits", "Fruits (فواكه وبساتين)"),
        ("vegetables", "vegetables", "Vegetables (خضروات)"),
        ("Vegetables", "vegetables", "Vegetables (خضروات)"),
        ("خضروات", "vegetables", "Vegetables (خضروات)"),
        ("field_crops", "field_crops", "Field Crops (محاصيل حقلية)"),
        ("Field Crops", "field_crops", "Field Crops (محاصيل حقلية)"),
        ("محاصيل حقلية", "field_crops", "Field Crops (محاصيل حقلية)"),
        ("Field Crops (محاصيل حقلية)", "field_crops", "Field Crops (محاصيل حقلية)"),
    ],
)
def test_register_supports_all_flutter_farming_types(
    db_client, submitted, expected_code, expected_label
):
    response = db_client.post(
        REGISTER_URL,
        json=register_payload(
            email=f"{expected_code}.{abs(hash(submitted))}@example.com",
            farming_type=submitted,
        ),
    )
    assert response.status_code == 201, response.text
    user = response.json()["data"]["user"]
    assert user["farming_type"] == expected_code
    assert user["farming_type_label"] == expected_label


def test_register_blank_farming_type_defaults_to_mixed_crops(db_client):
    response = db_client.post(
        REGISTER_URL,
        json=register_payload(email="blankft@example.com", farming_type="   "),
    )
    assert response.status_code == 201, response.text
    assert response.json()["data"]["user"]["farming_type"] == "mixed_crops"


# --- Login -----------------------------------------------------------------


def test_login_success(db_client):
    registered = register_and_get_token(db_client, email="Login@Example.com")
    response = db_client.post(
        LOGIN_URL,
        json={"email": " login@example.com ", "password": DEFAULT_PASSWORD},
    )
    assert response.status_code == 200, response.text
    data = response.json()["data"]
    assert data["access_token"]
    assert data["user"]["id"] == registered["user"]["id"]
    assert data["user"]["email"] == "login@example.com"
    assert "hashed_password" not in response.text


def test_login_wrong_password_generic_401(db_client):
    register_and_get_token(db_client)
    response = db_client.post(
        LOGIN_URL,
        json={"email": "farmer@example.com", "password": "WrongPassword123!"},
    )
    body = assert_error(response, 401, "INVALID_CREDENTIALS")
    assert body["error"]["message"] == "Invalid email or password."


def test_login_unknown_email_same_generic_401(db_client):
    register_and_get_token(db_client)
    response = db_client.post(
        LOGIN_URL,
        json={"email": "nobody@example.com", "password": DEFAULT_PASSWORD},
    )
    body = assert_error(response, 401, "INVALID_CREDENTIALS")
    assert body["error"]["message"] == "Invalid email or password."


def test_login_disabled_account_rejected(db_client):
    register_and_get_token(db_client)
    with db_client.app.state.db_session_factory() as db:
        user = db.scalar(select(User).where(User.email == "farmer@example.com"))
        user.is_active = False
        db.commit()
    response = db_client.post(
        LOGIN_URL,
        json={"email": "farmer@example.com", "password": DEFAULT_PASSWORD},
    )
    assert_error(response, 403, "ACCOUNT_DISABLED")


def test_login_invalid_payload_rejected(db_client):
    response = db_client.post(LOGIN_URL, json={"email": "bad", "password": "x"})
    assert_error(response, 422, "VALIDATION_ERROR")


# --- JWT / current user ----------------------------------------------------


def test_auth_me_returns_registered_user(db_client):
    data = register_and_get_token(db_client)
    response = db_client.get(
        AUTH_ME_URL, headers=bearer(data["access_token"])
    )
    assert response.status_code == 200, response.text
    me = response.json()["data"]
    assert me["email"] == "farmer@example.com"
    assert me["principal_type"] == "user"
    assert "hashed_password" not in response.text


def test_protected_routes_require_bearer_token(db_client):
    response = db_client.get(USERS_ME_URL)
    assert_error(response, 401, "NOT_AUTHENTICATED")
    assert response.headers.get("www-authenticate", "").lower().startswith("bearer")


def test_invalid_and_malformed_tokens_rejected(db_client):
    register_and_get_token(db_client)
    for token in ["not-a-jwt", "a.b.c", "Bearer"]:
        response = db_client.get(AUTH_ME_URL, headers=bearer(token))
        assert_error(response, 401, "INVALID_TOKEN")


def test_tampered_token_rejected(db_client):
    data = register_and_get_token(db_client)
    token = data["access_token"]
    tampered = token[:-2] + ("aa" if not token.endswith("aa") else "bb")
    response = db_client.get(AUTH_ME_URL, headers=bearer(tampered))
    assert_error(response, 401, "INVALID_TOKEN")


def test_expired_token_rejected(db_client):
    data = register_and_get_token(db_client)
    settings = db_client.app.state.settings
    now = datetime.now(timezone.utc)
    expired = jwt.encode(
        {
            "sub": str(data["user"]["id"]),
            "role": ROLE_USER,
            "type": ROLE_USER,
            "iss": settings.jwt_issuer,
            "iat": int((now - timedelta(hours=2)).timestamp()),
            "exp": int((now - timedelta(minutes=1)).timestamp()),
        },
        settings.jwt_secret_value,
        algorithm=settings.jwt_algorithm,
    )
    response = db_client.get(AUTH_ME_URL, headers=bearer(expired))
    assert_error(response, 401, "TOKEN_EXPIRED")
    assert response.headers.get("www-authenticate")


def test_token_with_wrong_secret_rejected(db_client):
    data = register_and_get_token(db_client)
    settings = db_client.app.state.settings
    now = datetime.now(timezone.utc)
    forged = jwt.encode(
        {
            "sub": str(data["user"]["id"]),
            "role": ROLE_USER,
            "iss": settings.jwt_issuer,
            "iat": int(now.timestamp()),
            "exp": int((now + timedelta(hours=1)).timestamp()),
        },
        "this-is-a-different-wrong-secret-key-not-the-server-one",
        algorithm="HS256",
    )
    response = db_client.get(AUTH_ME_URL, headers=bearer(forged))
    assert_error(response, 401, "INVALID_TOKEN")


def test_token_for_missing_or_inactive_user_rejected(db_client):
    data = register_and_get_token(db_client)
    with db_client.app.state.db_session_factory() as db:
        user = db.scalar(select(User).where(User.email == "farmer@example.com"))
        user.is_active = False
        db.commit()
    response = db_client.get(
        AUTH_ME_URL, headers=bearer(data["access_token"])
    )
    assert_error(response, 403, "ACCOUNT_DISABLED")


# --- Profile ---------------------------------------------------------------


def test_get_and_update_my_profile(db_client):
    data = register_and_get_token(db_client)
    headers = bearer(data["access_token"])

    # Add an extra farming type to verify the lookup is extensible beyond seeded rows.
    with db_client.app.state.db_session_factory() as db:
        db.add(
            FarmingType(
                code="greenhouse",
                name_en="Greenhouse Farming",
                name_ar="الزراعة المحمية",
                is_active=True,
            )
        )
        db.commit()

    get_response = db_client.get(USERS_ME_URL, headers=headers)
    assert get_response.status_code == 200
    assert get_response.json()["data"]["full_name"] == "Test Farmer"
    assert "hashed_password" not in get_response.text

    put_response = db_client.put(
        USERS_ME_URL,
        headers=headers,
        json={"full_name": "Updated Farmer", "farming_type": "greenhouse"},
    )
    assert put_response.status_code == 200, put_response.text
    updated = put_response.json()["data"]
    assert updated["full_name"] == "Updated Farmer"
    assert updated["farming_type"] == "greenhouse"
    assert updated["farming_type_label"] == "Greenhouse Farming (الزراعة المحمية)"

    with db_client.app.state.db_session_factory() as db:
        user = db.scalar(select(User).where(User.email == "farmer@example.com"))
        assert user.full_name == "Updated Farmer"
        assert user.farming_type == "greenhouse"

    # Also verify updating to one of the newly seeded Flutter farming types.
    seeded_update = db_client.put(
        USERS_ME_URL,
        headers=headers,
        json={"farming_type": "field_crops"},
    )
    assert seeded_update.status_code == 200, seeded_update.text
    assert seeded_update.json()["data"]["farming_type"] == "field_crops"
    assert seeded_update.json()["data"]["farming_type_label"] == "Field Crops (محاصيل حقلية)"


def test_update_profile_validation_errors(db_client):
    data = register_and_get_token(db_client)
    headers = bearer(data["access_token"])
    assert_error(
        db_client.put(USERS_ME_URL, headers=headers, json={"full_name": "A"}),
        422,
        "VALIDATION_ERROR",
    )
    assert_error(
        db_client.put(
            USERS_ME_URL, headers=headers, json={"farming_type": "unknown_type"}
        ),
        422,
        "INVALID_FARMING_TYPE",
    )
    assert_error(
        db_client.put(
            USERS_ME_URL, headers=headers, json={"password": "newpassword123"}
        ),
        422,
        "VALIDATION_ERROR",
    )

    # Email can be changed; uniqueness is enforced case-insensitively.
    email_update = db_client.put(
        USERS_ME_URL, headers=headers, json={"email": "NewFarmer@Example.com"}
    )
    assert email_update.status_code == 200, email_update.text
    assert email_update.json()["data"]["email"] == "newfarmer@example.com"
    second = register_and_get_token(
        db_client, email="second@example.com", full_name="Second Farmer"
    )
    conflict = db_client.put(
        USERS_ME_URL,
        headers=headers,
        json={"email": second["user"]["email"].upper()},
    )
    assert_error(conflict, 409, "EMAIL_ALREADY_REGISTERED")


def test_user_without_profile_token_cannot_be_forged_from_guest_role(db_client):
    data = register_and_get_token(db_client)
    settings = db_client.app.state.settings
    now = datetime.now(timezone.utc)
    # A token claiming guest role for a user id must not be treated as a user.
    token = jwt.encode(
        {
            "sub": str(data["user"]["id"]),
            "role": "guest",
            "type": "guest",
            "iss": settings.jwt_issuer,
            "iat": int(now.timestamp()),
            "exp": int((now + timedelta(hours=1)).timestamp()),
        },
        settings.jwt_secret_value,
        algorithm=settings.jwt_algorithm,
    )
    response = db_client.get(AUTH_ME_URL, headers=bearer(token))
    assert_error(response, 401, "INVALID_TOKEN")
