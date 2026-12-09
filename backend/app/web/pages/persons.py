"""Owner pages for the server-rendered admin."""

from __future__ import annotations

from fastapi import APIRouter, Form, HTTPException, Request
from fastapi.responses import HTMLResponse

from app.core.database import connect
from app.services import checks, face_templates, persons, vehicles
from app.web.pages.common import actor_from, check_csrf, guard, redirect, render


router = APIRouter()


@router.get("/admin/persons", response_class=HTMLResponse)
def persons_page(request: Request):
    session = guard(request)
    if not isinstance(session, tuple):
        return session
    with connect() as connection:
        rows = persons.list_with_vehicle_count(connection)
    return render(
        request, "persons.html", session, active="persons", persons=rows
    )


@router.post("/admin/persons")
def create_person(
    request: Request,
    csrf: str = Form(...),
    campus_reference: str = Form(...),
    display_name: str = Form(...),
):
    session = guard(request)
    if not isinstance(session, tuple):
        return session
    check_csrf(session, csrf)
    try:
        with connect() as connection:
            persons.create_person(
                connection,
                campus_reference=campus_reference,
                display_name=display_name,
                actor=actor_from(session),
            )
    except HTTPException as error:
        if error.status_code == 409:
            return redirect("/admin/persons?error=duplicate")
        raise
    return redirect("/admin/persons?created=1")


@router.post("/admin/persons/{person_id}/status")
def toggle_person(
    request: Request,
    person_id: str,
    csrf: str = Form(...),
    status: str = Form(...),
):
    session = guard(request)
    if not isinstance(session, tuple):
        return session
    check_csrf(session, csrf)
    target = "inactive" if status == "active" else "active"
    with connect() as connection:
        persons.set_status(connection, person_id, target, actor_from(session))
    return redirect("/admin/persons")


@router.get("/admin/persons/{person_id}", response_class=HTMLResponse)
def person_detail(request: Request, person_id: str):
    session = guard(request)
    if not isinstance(session, tuple):
        return session
    with connect() as connection:
        person = persons.get_or_404(connection, person_id)
        person_vehicles = vehicles.list_for_person(connection, person_id)
        templates = face_templates.list_for_person(connection, person_id)
        recent = checks.checks_for_person(connection, person_id)
    return render(
        request,
        "person_detail.html",
        session,
        active="persons",
        person=dict(person),
        vehicles=person_vehicles,
        templates=templates,
        recent_checks=recent,
    )


@router.post("/admin/persons/{person_id}/face-templates/{template_id}/deactivate")
def deactivate_template_form(
    request: Request,
    person_id: str,
    template_id: str,
    csrf: str = Form(...),
):
    session = guard(request)
    if not isinstance(session, tuple):
        return session
    check_csrf(session, csrf)
    with connect() as connection:
        face_templates.deactivate(
            connection, person_id, template_id, actor=actor_from(session)
        )
    return redirect(f"/admin/persons/{person_id}")