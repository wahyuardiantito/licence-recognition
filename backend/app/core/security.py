"""Password hashing and signed access-token helpers."""

from datetime import datetime, timedelta, timezone
from uuid import uuid4

import jwt
from pwdlib import PasswordHash



_password_hash = PasswordHash.recommended()
_DUMMY_HASH = _password_hash.hash("not-a-real-user-password")
ALGORITHM = "HS256"


def hash_password(password: str) -> str:
    return _password_hash.hash(password)


def verify_password(password: str, password_hash: str) -> bool:
    try:
        return _password_hash.verify(password, password_hash)
    except (ValueError, TypeError):
        return False


def dummy_password_hash() -> str:
    """Use for a missing username to reduce login timing discrepancies."""
    return _DUMMY_HASH


def create_access_token(user_id: str, role: str) -> str:
    from app.core.config import settings

    now = datetime.now(timezone.utc)
    expires = now + timedelta(minutes=settings.jwt_access_token_minutes)
    return jwt.encode(
        {"sub": user_id, "role": role, "iat": now, "exp": expires, "jti": str(uuid4())},
        settings.jwt_secret_key,
        algorithm=ALGORITHM,
    )


def decode_access_token(token: str) -> dict:
    from app.core.config import settings

    return jwt.decode(token, settings.jwt_secret_key, algorithms=[ALGORITHM])
