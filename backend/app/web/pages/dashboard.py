"""Dashboard page for the server-rendered admin."""

from __future__ import annotations

from fastapi import APIRouter, Request
from fastapi.responses import HTMLResponse

from app.core.database import connect
from app.services import checks
from app.web.network import access_info
from app.web.pages.common import guard, render


router = APIRouter()


@router.get("/admin", response_class=HTMLResponse)
def dashboard(request: Request):
    session = guard(request)
    if not isinstance(session, tuple):
        return session
    with connect() as connection:
        return render(
            request,
            "dashboard.html",
            session,
            active="dashboard",
            stats=checks.summary(connection),
            checks=checks.recent_checks(connection, limit=25),
            access=access_info(),
        )