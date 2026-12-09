"""Authentication pages for the server-rendered admin."""

from __future__ import annotations

from fastapi import APIRouter, Form, Request
from fastapi.responses import HTMLResponse

from app.core.database import connect
from app.core.security import verify_password
from app.services import audit
from app.web.pages import templates
from app.web.pages.common import redirect, session_user
from app.web.session import COOKIE_NAME, create_session


router = APIRouter()


@router.get("/admin/login", response_class=HTMLResponse)
def login_page(request: Request, error: str | None = None):
    if session_user(request) is not None:
        return redirect("/admin")
    return templates.TemplateResponse(
        request,
        "login.html",
        {"request": request, "error": error},
    )


@router.post("/admin/login")
def login_submit(username: str = Form(...), password: str = Form(...)):
    from app.core.config import settings

    with connect() as connection:
        row = connection.execute(
            """SELECT id, username, password_hash, role, is_active
               FROM users WHERE username = ?""",
            (username.strip(),),
        ).fetchone()
    if (
        row is None
        or not row["is_active"]
        or row["role"] != "registry_admin"
        or not verify_password(password, row["password_hash"])
    ):
        return redirect("/admin/login?error=1")

    token, _ = create_session(row["id"], row["role"])
    with connect() as connection:
        audit.record(
            connection,
            {"id": row["id"], "username": row["username"]},
            "auth.admin_login",
            "user",
            row["id"],
            {"surface": "web"},
        )
    response = redirect("/admin")
    response.set_cookie(
        COOKIE_NAME,
        token,
        httponly=True,
        samesite="strict",
        max_age=60 * settings.jwt_access_token_minutes,
        path="/admin",
    )
    return response


@router.post("/admin/logout")
def logout():
    response = redirect("/admin/login")
    response.delete_cookie(COOKIE_NAME, path="/admin")
    return response