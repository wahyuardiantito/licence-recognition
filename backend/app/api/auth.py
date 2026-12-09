import sqlite3
from uuid import uuid4

import jwt
from fastapi import APIRouter, Depends, HTTPException, status
from fastapi.security import OAuth2PasswordBearer
from pydantic import BaseModel, Field

from app.core.database import connect
from app.core.security import (
    create_access_token,
    decode_access_token,
    dummy_password_hash,
    verify_password,
)


router = APIRouter(prefix="/auth", tags=["authentication"])
oauth2_scheme = OAuth2PasswordBearer(tokenUrl="/api/v1/auth/token")


class LoginRequest(BaseModel):
    username: str = Field(min_length=1, max_length=100)
    password: str = Field(min_length=1, max_length=1024)


class OperatorCreate(BaseModel):
    username: str = Field(min_length=3, max_length=100, pattern=r"^[A-Za-z0-9_.-]+$")
    password: str = Field(min_length=12, max_length=1024)
    display_name: str = Field(min_length=1, max_length=200)


class OperatorStatusUpdate(BaseModel):
    is_active: bool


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


@router.post("/token")
def login(payload: LoginRequest) -> dict[str, str]:
    with connect() as connection:
        row = connection.execute(
            "SELECT id, password_hash, role, is_active FROM users WHERE username = ?",
            (payload.username.strip(),),
        ).fetchone()

    password_hash = row["password_hash"] if row else dummy_password_hash()
    password_ok = verify_password(payload.password, password_hash)
    if row is None or not row["is_active"] or not password_ok:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Incorrect username or password",
            headers={"WWW-Authenticate": "Bearer"},
        )

    return {
        "access_token": create_access_token(row["id"], row["role"]),
        "token_type": "bearer",
    }


@router.get("/me")
def read_current_user(user: dict = Depends(current_user)) -> dict[str, str]:
    return {
        "id": user["id"],
        "username": user["username"],
        "display_name": user["display_name"],
        "role": user["role"],
    }


def require_admin(user: dict = Depends(current_user)) -> dict:
    if user["role"] != "registry_admin":
        raise HTTPException(status_code=403, detail="Administrator role required")
    return user


@router.get("/admin/operators")
def list_operators(_: dict = Depends(require_admin)) -> list[dict]:
    with connect() as connection:
        rows = connection.execute(
            """SELECT id, username, display_name, role, is_active, created_at
               FROM users WHERE role = 'operator' ORDER BY username"""
        ).fetchall()
    return [dict(row) for row in rows]


@router.post("/admin/operators", status_code=status.HTTP_201_CREATED)
def create_operator(
    payload: OperatorCreate, _: dict = Depends(require_admin)
) -> dict[str, str | int]:
    from app.core.security import hash_password

    user_id = str(uuid4())
    try:
        with connect() as connection:
            connection.execute(
                """INSERT INTO users (id, username, password_hash, display_name, role)
                   VALUES (?, ?, ?, ?, 'operator')""",
                (
                    user_id,
                    payload.username,
                    hash_password(payload.password),
                    payload.display_name.strip(),
                ),
            )
            row = connection.execute(
                """SELECT id, username, display_name, role, is_active, created_at
                   FROM users WHERE id = ?""",
                (user_id,),
            ).fetchone()
    except sqlite3.IntegrityError as error:
        # Do not expose database details such as SQL or file paths to API clients.
        if "UNIQUE constraint failed: users.username" in str(error):
            raise HTTPException(status_code=409, detail="Username already exists")
        raise
    return dict(row)


@router.patch("/admin/operators/{user_id}")
def set_operator_status(
    user_id: str,
    payload: OperatorStatusUpdate,
    _: dict = Depends(require_admin),
) -> dict[str, str | int]:
    with connect() as connection:
        cursor = connection.execute(
            """UPDATE users SET is_active = ?,
                      updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
               WHERE id = ? AND role = 'operator'""",
            (int(payload.is_active), user_id),
        )
        if cursor.rowcount == 0:
            raise HTTPException(status_code=404, detail="Operator not found")
        row = connection.execute(
            """SELECT id, username, display_name, role, is_active, created_at
               FROM users WHERE id = ?""",
            (user_id,),
        ).fetchone()
    return dict(row)


def bootstrap_admin() -> None:
    """Create the first admin only when credentials are explicitly configured."""
    from app.core.config import settings

    username = settings.bootstrap_admin_username
    password = settings.bootstrap_admin_password
    if not username and not password:
        return
    if not username or not password:
        raise RuntimeError(
            "Set both BOOTSTRAP_ADMIN_USERNAME and BOOTSTRAP_ADMIN_PASSWORD, "
            "or leave both empty."
        )
    if len(password) < 8:
        raise RuntimeError("Bootstrap admin password must be at least 8 characters.")

    from app.core.security import hash_password

    with connect() as connection:
        existing_admin = connection.execute(
            "SELECT 1 FROM users WHERE role = 'registry_admin' LIMIT 1"
        ).fetchone()
        if existing_admin:
            return
        connection.execute(
            """INSERT INTO users (id, username, password_hash, display_name, role)
               VALUES (?, ?, ?, ?, 'registry_admin')""",
            (
                str(uuid4()),
                username,
                hash_password(password),
                settings.bootstrap_admin_display_name or "Administrator",
            ),
        )
