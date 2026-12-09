"""Vehicle pages for the server-rendered admin."""

from __future__ import annotations

from fastapi import APIRouter, Form, HTTPException, Request
from fastapi.responses import HTMLResponse

from app.core.database import connect
from app.services import persons, vehicles
from app.web.pages.common import actor_from, check_csrf, guard, redirect, render


router = APIRouter()


@router.get("/admin/vehicles", response_class=HTMLResponse)
def vehicles_page(request: Request):
    session = guard(request)
    if not isinstance(session, tuple):
        return session
    with connect() as connection:
        rows = vehicles.list_vehicles(connection)
        owner_options = persons.list_active_options(connection)
    return render(
        request,
        "vehicles.html",
        session,
        active="vehicles",
        vehicles=rows,
        persons=owner_options,
    )


@router.post("/admin/vehicles")
def create_vehicle(
    request: Request,
    csrf: str = Form(...),
    plate_number: str = Form(...),
    owner_id: str = Form(...),
    vehicle_type: str = Form(""),
    vehicle_model: str = Form(""),
):
    session = guard(request)
    if not isinstance(session, tuple):
        return session
    check_csrf(session, csrf)
    try:
        with connect() as connection:
            vehicles.create_vehicle(
                connection,
                plate_number=plate_number,
                owner_id=owner_id,
                vehicle_type=vehicle_type,
                vehicle_model=vehicle_model,
                actor=actor_from(session),
            )
    except HTTPException as error:
        if error.status_code == 422:
            return redirect("/admin/vehicles?error=plate")
        if error.status_code == 404:
            return redirect("/admin/vehicles?error=owner")
        if error.status_code == 409:
            return redirect("/admin/vehicles?error=duplicate")
        raise
    return redirect("/admin/vehicles?created=1")


@router.post("/admin/vehicles/{vehicle_id}/status")
def toggle_vehicle(
    request: Request,
    vehicle_id: str,
    csrf: str = Form(...),
    status: str = Form(...),
):
    session = guard(request)
    if not isinstance(session, tuple):
        return session
    check_csrf(session, csrf)
    target = "inactive" if status == "active" else "active"
    with connect() as connection:
        vehicles.set_status(connection, vehicle_id, target, actor_from(session))
    return redirect("/admin/vehicles")