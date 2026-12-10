"""Owner pages for the server-rendered admin."""

from __future__ import annotations

from fastapi import APIRouter, Form, HTTPException, Request
from fastapi.responses import HTMLResponse

from app.core.database import connect
from app.services import checks, face_templates, persons, registrations, vehicles
from app.web.pages.common import actor_from, check_csrf, guard, redirect, render


router = APIRouter()


def _blank_to_none(value: str | None) -> str | None:
    """Empty form fields mean "not provided", not an empty string."""
    if value is None:
        return None
    return value.strip() or None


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


@router.post("/admin/registrations")
def create_registration(
    request: Request,
    csrf: str = Form(...),
    campus_reference: str = Form(...),
    display_name: str = Form(...),
    plate_number: str = Form(""),
    vehicle_type: str = Form(""),
    vehicle_model: str = Form(""),
):
    """Create an owner and an optional vehicle in one transaction."""
    session = guard(request)
    if not isinstance(session, tuple):
        return session
    check_csrf(session, csrf)
    try:
        with connect() as connection:
            registrations.create_registration(
                connection,
                campus_reference=campus_reference,
                display_name=display_name,
                plate_number=_blank_to_none(plate_number),
                vehicle_type=_blank_to_none(vehicle_type),
                vehicle_model=_blank_to_none(vehicle_model),
                actor=actor_from(session),
            )
    except HTTPException as error:
        if error.status_code == 409:
            if "plate" in error.detail.lower():
                return redirect("/admin/persons?error=plate-duplicate")
            return redirect("/admin/persons?error=duplicate")
        if error.status_code == 422:
            return redirect("/admin/persons?error=plate")
        if error.status_code == 404:
            return redirect("/admin/persons?error=owner")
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


@router.post("/admin/persons/{person_id}/edit")
def edit_person(
    request: Request,
    person_id: str,
    csrf: str = Form(...),
    campus_reference: str = Form(""),
    display_name: str = Form(""),
    status: str = Form(""),
    vehicle_id: str = Form(""),
    plate_number: str = Form(""),
    vehicle_type: str = Form(""),
    vehicle_model: str = Form(""),
):
    """Update the owner and/or one vehicle (selected by ``vehicle_id``).

    The person form sends only owner fields; each vehicle row sends only
    ``vehicle_id`` plus vehicle fields, so every field is optional here.
    """
    session = guard(request)
    if not isinstance(session, tuple):
        return session
    check_csrf(session, csrf)

    person_changes: dict = {}
    if campus_reference.strip():
        person_changes["campus_reference"] = campus_reference.strip()
    if display_name.strip():
        person_changes["display_name"] = display_name.strip()
    if status:
        person_changes["status"] = status

    # Blank vehicle fields mean "leave unchanged", except in the per-vehicle
    # form (vehicle_id present) where blank clears the optional columns.
    vehicle_changes: dict = {}
    plate = _blank_to_none(plate_number)
    if plate:
        vehicle_changes["plate_number"] = plate
    if vehicle_id:
        vehicle_changes["vehicle_type"] = _blank_to_none(vehicle_type)
        vehicle_changes["vehicle_model"] = _blank_to_none(vehicle_model)
    else:
        if vehicle_type.strip():
            vehicle_changes["vehicle_type"] = vehicle_type.strip()
        if vehicle_model.strip():
            vehicle_changes["vehicle_model"] = vehicle_model.strip()

    if not person_changes and not vehicle_changes:
        return redirect(f"/admin/persons/{person_id}?error=empty")
    try:
        with connect() as connection:
            registrations.update_registration(
                connection,
                person_id,
                person_changes=person_changes,
                vehicle_id=vehicle_id or None,
                vehicle_changes=vehicle_changes,
                actor=actor_from(session),
            )
    except HTTPException as error:
        if error.status_code == 409:
            if "plate" in error.detail.lower():
                return redirect(f"/admin/persons/{person_id}?error=plate-duplicate")
            return redirect(f"/admin/persons/{person_id}?error=duplicate")
        if error.status_code == 422:
            return redirect(f"/admin/persons/{person_id}?error=plate")
        if error.status_code == 404:
            return redirect(f"/admin/persons/{person_id}?error=owner")
        raise
    return redirect(f"/admin/persons/{person_id}?updated=1")


@router.post("/admin/persons/{person_id}/vehicles")
def add_person_vehicle(
    request: Request,
    person_id: str,
    csrf: str = Form(...),
    plate_number: str = Form(...),
    vehicle_type: str = Form(""),
    vehicle_model: str = Form(""),
):
    """Add another vehicle for an existing owner."""
    session = guard(request)
    if not isinstance(session, tuple):
        return session
    check_csrf(session, csrf)
    try:
        with connect() as connection:
            vehicles.create_vehicle(
                connection,
                plate_number=plate_number,
                owner_id=person_id,
                vehicle_type=vehicle_type,
                vehicle_model=vehicle_model,
                actor=actor_from(session),
            )
    except HTTPException as error:
        if error.status_code == 422:
            return redirect(f"/admin/persons/{person_id}?error=plate")
        if error.status_code == 404:
            return redirect(f"/admin/persons/{person_id}?error=owner")
        if error.status_code == 409:
            return redirect(f"/admin/persons/{person_id}?error=plate-duplicate")
        raise
    return redirect(f"/admin/persons/{person_id}?updated=1")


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
