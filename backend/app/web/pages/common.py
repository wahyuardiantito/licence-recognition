"""Shared helpers for server-rendered admin pages."""

from __future__ import annotations

import hmac

from fastapi import HTTPException, Request
from fastapi.responses import RedirectResponse

from app.web.pages import templates
from app.web.session import COOKIE_NAME, load_session_user


def session_user(request: Request) -> tuple[dict, str] | None:
    token = request.cookies.get(COOKIE_NAME)
    return load_session_user(token) if token else None


def redirect(path: str) -> RedirectResponse:
    return RedirectResponse(path, status_code=303)


def render(request: Request, name: str, session: tuple[dict, str], **context):
    user, csrf = session
    return templates.TemplateResponse(
        request,
        name,
        {"request": request, "user": user, "csrf": csrf, **context},
    )


def guard(request: Request) -> tuple[dict, str] | RedirectResponse:
    session = session_user(request)
    return session if session is not None else redirect("/admin/login")


def check_csrf(session: tuple[dict, str], submitted: str) -> None:
    if not hmac.compare_digest(session[1], submitted):
        raise HTTPException(status_code=403, detail="Invalid CSRF token")


def actor_from(session: tuple[dict, str]) -> dict:
    return session[0]