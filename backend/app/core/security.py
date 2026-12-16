"""Password hashing (Argon2id) and JWT token helpers.

Secrets and expiry values come from :class:`app.core.config.Settings` only.
Hashes, passwords and tokens are never logged by this module.
"""

from __future__ import annotations

import uuid
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone

import jwt
from argon2 import PasswordHasher
from argon2.exceptions import InvalidHashError, VerificationError, VerifyMismatchError

from app.core.config import Settings
from app.core.exceptions import InvalidTokenError, TokenExpiredError
from app.utils.time import ensure_utc, utcnow

# Argon2id with explicit parameters (still well above interactive minimums,
# while keeping registration/test latency reasonable on local machines).
_password_hasher = PasswordHasher(time_cost=2, memory_cost=65_536, parallelism=2)

# Used to equalize timing when an email is not found during login.
_DUMMY_HASH = _password_hasher.hash("plant-health-dummy-password-not-real")

ROLE_USER = "user"
ROLE_GUEST = "guest"


def hash_password(password: str) -> str:
    return _password_hasher.hash(password)


def verify_password(password: str, hashed_password: str) -> bool:
    try:
        return _password_hasher.verify(hashed_password, password)
    except (VerifyMismatchError, VerificationError, InvalidHashError):
        return False


def verify_dummy_password(password: str) -> None:
    """Burn comparable time for unknown-email login attempts."""
    verify_password(password, _DUMMY_HASH)


@dataclass(frozen=True)
class IssuedToken:
    access_token: str
    expires_at: datetime
    expires_in: int
    role: str


@dataclass(frozen=True)
class TokenPayload:
    subject: str
    role: str
    expires_at: datetime

    @property
    def user_id(self) -> int:
        try:
            return int(self.subject)
        except (TypeError, ValueError) as exc:
            raise InvalidTokenError() from exc


def _encode_token(
    *,
    subject: str,
    role: str,
    expires_at: datetime,
    settings: Settings,
) -> str:
    now = utcnow()
    payload = {
        "sub": subject,
        "role": role,
        "type": role,
        "iss": settings.jwt_issuer,
        "iat": int(now.timestamp()),
        "exp": int(expires_at.timestamp()),
        "jti": uuid.uuid4().hex,
    }
    return jwt.encode(
        payload,
        settings.jwt_secret_value,
        algorithm=settings.jwt_algorithm,
    )


def create_user_access_token(
    user_id: int, settings: Settings
) -> IssuedToken:
    expires_at = utcnow() + timedelta(
        minutes=settings.jwt_access_token_expire_minutes
    )
    token = _encode_token(
        subject=str(user_id),
        role=ROLE_USER,
        expires_at=expires_at,
        settings=settings,
    )
    return IssuedToken(
        access_token=token,
        expires_at=expires_at,
        expires_in=int((expires_at - utcnow()).total_seconds()),
        role=ROLE_USER,
    )


def create_guest_access_token(
    session_id: str,
    settings: Settings,
    *,
    expires_at: datetime | None = None,
) -> IssuedToken:
    expires_at = expires_at or (
        utcnow() + timedelta(hours=settings.guest_session_expire_hours)
    )
    token = _encode_token(
        subject=session_id,
        role=ROLE_GUEST,
        expires_at=expires_at,
        settings=settings,
    )
    return IssuedToken(
        access_token=token,
        expires_at=expires_at,
        expires_in=max(0, int((expires_at - utcnow()).total_seconds())),
        role=ROLE_GUEST,
    )


def decode_access_token(token: str, settings: Settings) -> TokenPayload:
    try:
        payload = jwt.decode(
            token,
            settings.jwt_secret_value,
            algorithms=[settings.jwt_algorithm],
            issuer=settings.jwt_issuer,
            options={"require": ["exp", "iat", "sub", "iss"]},
        )
    except jwt.ExpiredSignatureError as exc:
        raise TokenExpiredError() from exc
    except jwt.InvalidTokenError as exc:
        raise InvalidTokenError() from exc

    subject = payload.get("sub")
    role = payload.get("role") or payload.get("type")
    role_valid = role in {ROLE_USER, ROLE_GUEST}
    # The token's role claim must be internally consistent and from the
    # allow-list; mismatched claims are rejected.
    if (
        not isinstance(subject, str)
        or not subject.strip()
        or not role_valid
        or payload.get("type") not in (None, role)
        or not isinstance(payload.get("exp"), (int, float))
    ):
        raise InvalidTokenError()

    return TokenPayload(
        subject=subject,
        role=role,
        expires_at=datetime.fromtimestamp(payload["exp"], tz=timezone.utc),
    )
