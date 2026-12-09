"""Check history pages for the server-rendered admin."""

from __future__ import annotations

from fastapi import APIRouter, HTTPException, Request
from fastapi.responses import HTMLResponse

from app.core.database import connect
from app.services import checks
from app.web.pages.common import guard, render


router = APIRouter()


@router.get("/admin/checks", response_class=HTMLResponse)
def checks_page(
    request: Request,
    plate: str = "",
    recommendation: str = "",
    decision: str = "",
):
    session = guard(request)
    if not isinstance(session, tuple):
        return session
    with connect() as connection:
        rows = checks.list_checks(
            connection,
            plate=plate,
            recommendation=recommendation,
            decision=decision,
            limit=200,
        )
    return render(
        request,
        "checks.html",
        session,
        active="checks",
        checks=rows,
        filters={
            "plate": plate,
            "recommendation": recommendation,
            "decision": decision,
        },
    )


@router.get("/admin/checks/{check_id}", response_class=HTMLResponse)
def check_detail(request: Request, check_id: str):
    session = guard(request)
    if not isinstance(session, tuple):
        return session
    with connect() as connection:
        check = checks.get_check(connection, check_id)
    if check is None:
        raise HTTPException(status_code=404, detail="Check not found")
    return render(
        request, "check_detail.html", session, active="checks", check=check
    )