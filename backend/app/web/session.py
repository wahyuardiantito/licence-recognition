"""Web admin session cookie helpers."""

from __future__ import annotations

import secrets
from datetime import datetime, timedelta, timezone

import jwt

from app.core.database import connect
from app.core.security import ALGORITHM


COOKIE_NAME = "admin_session"
SESSION_SCOPE = "web-admin"


def create_session(user_id: str, role: str) -> tuple[str, str]:
    """Return a signed session token and its CSRF token."""
    from app.core.config import settings

    csrf = secrets.token_urlsafe(32)
    now = datetime.now(timezone.utc)
    token = jwt.encode(
        {
            "sub": user_id,
            "role": role,
            "scope": SESSION_SCOPE,
            "csrf": csrf,
            "iat": now,
            "exp": now + timedelta(minutes=settings.jwt_access_token_minutes),
        },
        settings.jwt_secret_key,
        algorithm=ALGORITHM,
    )
    return token, csrf


def decode_session(token: str) -> dict | None:
    from app.core.config import settings

    try:
        claims = jwt.decode(
            token, settings.jwt_secret_key, algorithms=[ALGORITHM]
        )
    except (jwt.InvalidTokenError, ValueError):
        return None
    if claims.get("scope") != SESSION_SCOPE:
        return None
    return claims


def load_session_user(token: str) -> tuple[dict, str] | None:
    claims = decode_session(token)
    if claims is None:
        return None
    with connect() as connection:
        row = connection.execute(
            """SELECT id, username, display_name, role, is_active
               FROM users WHERE id = ?""",
            (claims.get("sub"),),
        ).fetchone()
    if row is None or not row["is_active"] or row["role"] != "registry_admin":
        return None
    return dict(row), str(claims.get("csrf", ""))