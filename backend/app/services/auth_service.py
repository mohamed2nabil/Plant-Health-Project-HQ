"""Authentication, guest-session and profile business logic."""

from __future__ import annotations

import uuid
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
from typing import Literal

from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.core.config import Settings
from app.core.exceptions import (
    AccountDisabledError,
    EmailAlreadyRegisteredError,
    InvalidCredentialsError,
    InvalidFarmingTypeError,
    InvalidTokenError,
    TokenExpiredError,
)
from app.core.security import (
    ROLE_GUEST,
    ROLE_USER,
    create_guest_access_token,
    create_user_access_token,
    decode_access_token,
    hash_password,
    utcnow,
    verify_dummy_password,
    verify_password,
)
from app.db.models.farming_type import FarmingType
from app.db.models.guest_session import GuestSession
from app.db.models.user import User
from app.db.seed import DEFAULT_FARMING_TYPE, ensure_default_farming_type
from app.schemas.auth import (
    AuthTokenData,
    FarmingTypeData,
    FarmingTypeListData,
    GuestMeData,
    GuestTokenData,
    LoginRequest,
    RegisterRequest,
    UserData,
    UserUpdateRequest,
)
from app.utils.sanitize import clean_text
from app.utils.time import ensure_utc

GUEST_LIMITS = [
    "Guests can keep using on-device scanning, disease guides and local scan history without an account.",
    "Guest sessions cannot access cloud scan history, profile management, or any registered user's records.",
    "Guest sessions are temporary and expire automatically; create a new guest session when needed.",
    "Registering an account unlocks optional cloud scan history and profile management.",
]


def guest_limits(settings: Settings) -> list[str]:
    limits = list(GUEST_LIMITS)
    limits[2] = (
        "Guest sessions expire after "
        f"{settings.guest_session_expire_hours} hour(s); request a new guest session when needed."
    )
    return limits


@dataclass(frozen=True)
class Principal:
    kind: Literal["user", "guest"]
    user: User | None = None
    guest: GuestSession | None = None

    @property
    def is_user(self) -> bool:
        return self.kind == "user" and self.user is not None

    @property
    def is_guest(self) -> bool:
        return self.kind == "guest" and self.guest is not None


class AuthService:
    def __init__(self, db: Session, settings: Settings) -> None:
        self.db = db
        self.settings = settings

    # -- helpers ------------------------------------------------------------

    @staticmethod
    def normalize_email(email: str) -> str:
        return email.strip().lower()

    def _resolve_farming_type(self, requested: str | None) -> FarmingType:
        if requested is None or not str(requested).strip():
            farming_type = self.db.scalar(
                select(FarmingType).where(
                    FarmingType.code == DEFAULT_FARMING_TYPE["code"]
                )
            )
            if farming_type is None:
                farming_type = ensure_default_farming_type(self.db)
            if not farming_type.is_active:
                raise InvalidFarmingTypeError()
            return farming_type

        wanted = clean_text(str(requested))
        wanted_lower = wanted.lower()
        alias_map = {
            "fruits & orchards": "fruits",
            "fruits and orchards": "fruits",
        }
        lookup_code = alias_map.get(wanted_lower, wanted_lower)

        # Exact code match first (case-insensitive, plus UI label aliases).
        by_code = self.db.scalar(
            select(FarmingType).where(FarmingType.code == lookup_code)
        )
        if by_code is not None and by_code.is_active:
            return by_code

        # Accept the human-readable names/labels as a convenience for clients.
        active_types = self.db.scalars(
            select(FarmingType).where(FarmingType.is_active.is_(True))
        ).all()
        for farming_type in active_types:
            candidates = {
                farming_type.code.lower(),
                farming_type.name_en.lower(),
                farming_type.name_ar.lower(),
                farming_type.display_name.lower(),
            }
            if wanted_lower in candidates:
                return farming_type

        # If the database was created without the seed, create the default
        # only when the requested value is clearly the default label.
        default_candidates = {
            DEFAULT_FARMING_TYPE["code"],
            DEFAULT_FARMING_TYPE["name_en"].lower(),
            DEFAULT_FARMING_TYPE["name_ar"].lower(),
            "mixed crops (محاصيل متنوعة)",
        }
        if wanted_lower in default_candidates:
            farming_type = ensure_default_farming_type(self.db)
            return farming_type

        raise InvalidFarmingTypeError()

    def _issue_user_token(self, user: User) -> AuthTokenData:
        token = create_user_access_token(user.id, self.settings)
        return AuthTokenData(
            access_token=token.access_token,
            token_type="bearer",
            expires_in=token.expires_in,
            expires_at=token.expires_at,
            user=UserData.from_user(user),
        )

    # -- operations ---------------------------------------------------------

    def register(self, payload: RegisterRequest) -> AuthTokenData:
        email = self.normalize_email(str(payload.email))
        existing = self.db.scalar(select(User).where(User.email == email))
        if existing is not None:
            raise EmailAlreadyRegisteredError()

        farming_type = self._resolve_farming_type(payload.farming_type)
        user = User(
            full_name=payload.full_name,
            email=email,
            hashed_password=hash_password(payload.password),
            farming_type=farming_type.code,
            is_active=True,
        )
        user.farming_type_record = farming_type
        self.db.add(user)
        try:
            self.db.commit()
        except IntegrityError:
            # Handles concurrent duplicate registration safely.
            self.db.rollback()
            raise EmailAlreadyRegisteredError() from None
        self.db.refresh(user)
        return self._issue_user_token(user)

    def login(self, payload: LoginRequest) -> AuthTokenData:
        email = self.normalize_email(str(payload.email))
        user = self.db.scalar(select(User).where(User.email == email))
        if user is None:
            verify_dummy_password(payload.password)
            raise InvalidCredentialsError()
        if not verify_password(payload.password, user.hashed_password):
            raise InvalidCredentialsError()
        if not user.is_active:
            raise AccountDisabledError()
        return self._issue_user_token(user)

    def create_guest(self) -> GuestTokenData:
        now = utcnow()
        expires_at = now + timedelta(hours=self.settings.guest_session_expire_hours)
        session_id = str(uuid.uuid4())
        session = GuestSession(
            session_id=session_id,
            created_at=now,
            expires_at=expires_at,
        )
        self.db.add(session)
        self.db.commit()
        self.db.refresh(session)
        token = create_guest_access_token(
            session_id,
            self.settings,
            expires_at=ensure_utc(session.expires_at),
        )
        return GuestTokenData(
            access_token=token.access_token,
            token_type="bearer",
            expires_in=token.expires_in,
            expires_at=ensure_utc(session.expires_at),
            session_id=session.session_id,
            limits=guest_limits(self.settings),
        )

    def authenticate_token(self, token: str) -> Principal:
        payload = decode_access_token(token, self.settings)
        if payload.role == ROLE_USER:
            user = self.db.get(User, payload.user_id)
            if user is None:
                raise InvalidTokenError()
            if not user.is_active:
                raise AccountDisabledError()
            return Principal(kind="user", user=user)

        if payload.role == ROLE_GUEST:
            session = self.db.scalar(
                select(GuestSession).where(
                    GuestSession.session_id == payload.subject
                )
            )
            if session is None:
                raise InvalidTokenError()
            if ensure_utc(session.expires_at) <= utcnow():
                raise TokenExpiredError()
            return Principal(kind="guest", guest=session)

        raise InvalidTokenError()

    def update_profile(
        self, user: User, payload: UserUpdateRequest
    ) -> UserData:
        if payload.full_name is not None:
            user.full_name = payload.full_name
        if payload.email is not None:
            new_email = self.normalize_email(str(payload.email))
            if new_email != user.email:
                existing = self.db.scalar(
                    select(User).where(
                        User.email == new_email, User.id != user.id
                    )
                )
                if existing is not None:
                    raise EmailAlreadyRegisteredError()
                user.email = new_email
        if payload.farming_type is not None:
            farming_type = self._resolve_farming_type(payload.farming_type)
            user.farming_type = farming_type.code
            user.farming_type_record = farming_type
        try:
            self.db.commit()
        except IntegrityError:
            self.db.rollback()
            raise EmailAlreadyRegisteredError() from None
        self.db.refresh(user)
        return UserData.from_user(user)

    def guest_profile(self, guest: GuestSession) -> GuestMeData:
        return GuestMeData(
            session_id=guest.session_id,
            created_at=ensure_utc(guest.created_at),
            expires_at=ensure_utc(guest.expires_at),
            limits=guest_limits(self.settings),
        )

    @staticmethod
    def list_active_farming_types(db: Session) -> FarmingTypeListData:
        rows = db.scalars(
            select(FarmingType)
            .where(FarmingType.is_active.is_(True))
            .order_by(FarmingType.id.asc())
        ).all()
        return FarmingTypeListData(
            items=[FarmingTypeData.from_model(row) for row in rows]
        )
