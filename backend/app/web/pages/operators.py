"""Operator pages for the server-rendered admin."""

from __future__ import annotations

from fastapi import APIRouter, Form, HTTPException, Request
from fastapi.responses import HTMLResponse

from app.core.database import connect
from app.services import users
from app.web.pages.common import actor_from, check_csrf, guard, redirect, render


router = APIRouter()


@router.get("/admin/operators", response_class=HTMLResponse)
def operators_page(request: Request):
    session = guard(request)
    if not isinstance(session, tuple):
        return session
    with connect() as connection:
        rows = users.list_operators(connection)
    return render(
        request, "operators.html", session, active="operators", operators=rows
    )


@router.post("/admin/operators")
def create_operator_form(
    request: Request,
    csrf: str = Form(...),
    username: str = Form(...),
    password: str = Form(...),
    display_name: str = Form(...),
):
    session = guard(request)
    if not isinstance(session, tuple):
        return session
    check_csrf(session, csrf)
    try:
        with connect() as connection:
            users.create_operator(
                connection,
                username=username,
                password=password,
                display_name=display_name,
                actor=actor_from(session),
            )
    except HTTPException as error:
        if error.status_code == 422:
            return redirect("/admin/operators?error=password")
        if error.status_code == 409:
            return redirect("/admin/operators?error=duplicate")
        raise
    return redirect("/admin/operators?created=1")


@router.post("/admin/operators/{user_id}/status")
def toggle_operator(
    request: Request,
    user_id: str,
    csrf: str = Form(...),
    status: str = Form(...),
):
    session = guard(request)
    if not isinstance(session, tuple):
        return session
    check_csrf(session, csrf)
    with connect() as connection:
        users.set_operator_status(
            connection, user_id, is_active=status != "active",
            actor=actor_from(session),
        )
    return redirect("/admin/operators")