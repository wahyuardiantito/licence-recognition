"""Shared API authentication and authorization dependencies."""

from __future__ import annotations

import jwt
from fastapi import Depends, HTTPException, status
from fastapi.security import OAuth2PasswordBearer

from app.core.database import connect
from app.core.security import decode_access_token


oauth2_scheme = OAuth2PasswordBearer(tokenUrl="/api/v1/auth/token")


def current_user(token: str = Depends(oauth2_scheme)) -> dict:
    credentials_error = HTTPException(
        status_code=status.HTTP_401_UNAUTHORIZED,
        detail="Invalid or expired access token",
        headers={"WWW-Authenticate": "Bearer"},
    )
    try:
        claims = decode_access_token(token)
    except (jwt.InvalidTokenError, ValueError):
        raise credentials_error

    user_id = claims.get("sub")
    if not isinstance(user_id, str):
        raise credentials_error
    with connect() as connection:
        row = connection.execute(
            "SELECT id, username, display_name, role, is_active "
            "FROM users WHERE id = ?",
            (user_id,),
        ).fetchone()
    if row is None or not row["is_active"]:
        raise credentials_error
    return dict(row)


def require_admin(user: dict = Depends(current_user)) -> dict:
    if user["role"] != "registry_admin":
        raise HTTPException(status_code=403, detail="Administrator role required")
    return user