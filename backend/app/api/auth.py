"""Authentication and admin-only operator management."""

from __future__ import annotations

from fastapi import APIRouter, Depends, HTTPException, status
from pydantic import BaseModel, Field

from app.api.deps import current_user, require_admin
from app.core.database import connect
from app.core.security import (
    create_access_token,
    dummy_password_hash,
    verify_password,
)
from app.services import audit, users


router = APIRouter(prefix="/auth", tags=["authentication"])


class LoginRequest(BaseModel):
    username: str = Field(min_length=1, max_length=100)
    password: str = Field(min_length=1, max_length=1024)


class OperatorCreate(BaseModel):
    username: str = Field(min_length=3, max_length=100, pattern=r"^[A-Za-z0-9_.-]+$")
    password: str = Field(min_length=8, max_length=1024)
    display_name: str = Field(min_length=1, max_length=200)


class OperatorStatusUpdate(BaseModel):
    is_active: bool


@router.post("/token")
def login(payload: LoginRequest) -> dict[str, str]:
    with connect() as connection:
        row = users.get_by_username(connection, payload.username)

    password_hash = row["password_hash"] if row else dummy_password_hash()
    password_ok = verify_password(payload.password, password_hash)
    if row is None or not row["is_active"] or not password_ok:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Incorrect username or password",
            headers={"WWW-Authenticate": "Bearer"},
        )

    if row["role"] == "registry_admin":
        with connect() as connection:
            audit.record(
                connection,
                {"id": row["id"], "username": row["username"]},
                "auth.admin_login",
                "user",
                row["id"],
                {"surface": "api"},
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


@router.get("/admin/operators")
def list_operators(user: dict = Depends(require_admin)) -> list[dict]:
    with connect() as connection:
        return users.list_operators(connection)


@router.post("/admin/operators", status_code=status.HTTP_201_CREATED)
def create_operator(
    payload: OperatorCreate, user: dict = Depends(require_admin)
) -> dict[str, str | int]:
    with connect() as connection:
        return users.create_operator(
            connection,
            username=payload.username,
            password=payload.password,
            display_name=payload.display_name,
            actor=user,
        )


@router.patch("/admin/operators/{user_id}")
def set_operator_status(
    user_id: str,
    payload: OperatorStatusUpdate,
    user: dict = Depends(require_admin),
) -> dict[str, str | int]:
    with connect() as connection:
        return users.set_operator_status(
            connection, user_id, payload.is_active, actor=user
        )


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

    with connect() as connection:
        users.ensure_bootstrap_admin(
            connection,
            username=username,
            password=password,
            display_name=settings.bootstrap_admin_display_name or "Administrator",
        )