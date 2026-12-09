"""Server-rendered admin web UI for local operations."""

from __future__ import annotations

import hmac
import sqlite3
from datetime import datetime, timedelta, timezone
from pathlib import Path
from uuid import uuid4

from fastapi import APIRouter, Form, HTTPException, Request
from fastapi.responses import HTMLResponse, RedirectResponse
from fastapi.templating import Jinja2Templates

from app.core.database import connect
from app.core.plates import normalize_plate
from app.core.security import hash_password, verify_password
from app.web.session import COOKIE_NAME, create_session, load_session_user


LOCAL_TZ = timezone(timedelta(hours=7))


router = APIRouter(include_in_schema=False)
templates = Jinja2Templates(directory=str(Path(__file__).parent / "templates"))


def _format_time(value: object) -> str:
    if not value:
        return "—"
    try:
        text = str(value).replace("Z", "+00:00")
        moment = datetime.fromisoformat(text)
        moment = moment.astimezone(LOCAL_TZ)
    except ValueError:
        return str(value)
    return moment.strftime("%d %b %Y %H:%M")


templates.env.filters["localtime"] = _format_time


def _session(request: Request) -> tuple[dict, str] | None:
    token = request.cookies.get(COOKIE_NAME)
    return load_session_user(token) if token else None


def _redirect(path: str) -> RedirectResponse:
    return RedirectResponse(path, status_code=303)


def _render(request: Request, name: str, session: tuple[dict, str], **context):
    user, csrf = session
    return templates.TemplateResponse(
        request,
        name,
        {"request": request, "user": user, "csrf": csrf, **context},
    )


def _guard(request: Request) -> tuple[dict, str] | RedirectResponse:
    session = _session(request)
    return session if session is not None else _redirect("/admin/login")


def _check_csrf(session: tuple[dict, str], submitted: str) -> None:
    if not hmac.compare_digest(session[1], submitted):
        raise HTTPException(status_code=403, detail="Invalid CSRF token")


@router.get("/admin/login", response_class=HTMLResponse)
def login_page(request: Request, error: str | None = None):
    if _session(request) is not None:
        return _redirect("/admin")
    return templates.TemplateResponse(
        request,
        "login.html",
        {"request": request, "error": error},
    )


@router.post("/admin/login")
def login_submit(
    username: str = Form(...),
    password: str = Form(...),
):
    from app.core.config import settings

    with connect() as connection:
        row = connection.execute(
            """SELECT id, password_hash, role, is_active
               FROM users WHERE username = ?""",
            (username.strip(),),
        ).fetchone()
    if (
        row is None
        or not row["is_active"]
        or row["role"] != "registry_admin"
        or not verify_password(password, row["password_hash"])
    ):
        return _redirect("/admin/login?error=1")

    token, _ = create_session(row["id"], row["role"])
    response = _redirect("/admin")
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
    response = _redirect("/admin/login")
    response.delete_cookie(COOKIE_NAME, path="/admin")
    return response


@router.get("/admin", response_class=HTMLResponse)
def dashboard(request: Request):
    session = _guard(request)
    if isinstance(session, RedirectResponse):
        return session
    with connect() as connection:
        stats = {
            "persons": connection.execute("SELECT COUNT(*) FROM persons").fetchone()[0],
            "vehicles": connection.execute("SELECT COUNT(*) FROM vehicles").fetchone()[0],
            "templates": connection.execute(
                "SELECT COUNT(*) FROM face_templates WHERE is_active = 1"
            ).fetchone()[0],
            "checks": connection.execute("SELECT COUNT(*) FROM gate_checks").fetchone()[0],
        }
        checks = connection.execute(
            """SELECT c.id, c.plate_normalized, c.recommendation, c.reason_code,
                      c.created_at, c.registration_status, c.face_status,
                      c.face_similarity, u.display_name AS operator,
                      p.display_name AS owner_name,
                      d.decision AS decision
               FROM gate_checks c
               JOIN users u ON u.id = c.operator_id
               LEFT JOIN persons p ON p.id = c.person_id
               LEFT JOIN gate_decisions d ON d.check_id = c.id
               ORDER BY c.created_at DESC, c.rowid DESC LIMIT 25"""
        ).fetchall()
    return _render(
        request,
        "dashboard.html",
        session,
        active="dashboard",
        stats=stats,
        checks=[dict(row) for row in checks],
    )


@router.get("/admin/persons", response_class=HTMLResponse)
def persons_page(request: Request):
    session = _guard(request)
    if isinstance(session, RedirectResponse):
        return session
    with connect() as connection:
        persons = connection.execute(
            """SELECT p.id, p.campus_reference, p.display_name, p.status,
                      COUNT(v.id) AS vehicle_count
               FROM persons p LEFT JOIN vehicles v ON v.owner_id = p.id
               GROUP BY p.id ORDER BY p.display_name COLLATE NOCASE"""
        ).fetchall()
    return _render(
        request,
        "persons.html",
        session,
        active="persons",
        persons=[dict(row) for row in persons],
    )


@router.post("/admin/persons")
def create_person(
    request: Request,
    csrf: str = Form(...),
    campus_reference: str = Form(...),
    display_name: str = Form(...),
):
    session = _guard(request)
    if isinstance(session, RedirectResponse):
        return session
    _check_csrf(session, csrf)
    try:
        with connect() as connection:
            connection.execute(
                """INSERT INTO persons (id, campus_reference, display_name)
                   VALUES (?, ?, ?)""",
                (str(uuid4()), campus_reference.strip(), display_name.strip()),
            )
    except sqlite3.IntegrityError:
        return _redirect("/admin/persons?error=duplicate")
    return _redirect("/admin/persons?created=1")


@router.post("/admin/persons/{person_id}/status")
def toggle_person(
    request: Request,
    person_id: str,
    csrf: str = Form(...),
    status: str = Form(...),
):
    session = _guard(request)
    if isinstance(session, RedirectResponse):
        return session
    _check_csrf(session, csrf)
    target = "inactive" if status == "active" else "active"
    with connect() as connection:
        connection.execute(
            """UPDATE persons SET status = ?,
                      updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
               WHERE id = ?""",
            (target, person_id),
        )
    return _redirect("/admin/persons")


@router.get("/admin/vehicles", response_class=HTMLResponse)
def vehicles_page(request: Request):
    session = _guard(request)
    if isinstance(session, RedirectResponse):
        return session
    with connect() as connection:
        vehicles = connection.execute(
            """SELECT v.id, v.plate_normalized, v.vehicle_type, v.vehicle_model,
                      v.registration_status, p.display_name AS owner_name
               FROM vehicles v JOIN persons p ON p.id = v.owner_id
               ORDER BY v.plate_normalized"""
        ).fetchall()
        persons = connection.execute(
            """SELECT id, display_name, campus_reference FROM persons
               WHERE status = 'active'
               ORDER BY display_name COLLATE NOCASE"""
        ).fetchall()
    return _render(
        request,
        "vehicles.html",
        session,
        active="vehicles",
        vehicles=[dict(row) for row in vehicles],
        persons=[dict(row) for row in persons],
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
    session = _guard(request)
    if isinstance(session, RedirectResponse):
        return session
    _check_csrf(session, csrf)
    plate = normalize_plate(plate_number)
    if plate is None:
        return _redirect("/admin/vehicles?error=plate")
    try:
        with connect() as connection:
            owner = connection.execute(
                "SELECT 1 FROM persons WHERE id = ?", (owner_id,)
            ).fetchone()
            if owner is None:
                return _redirect("/admin/vehicles?error=owner")
            connection.execute(
                """INSERT INTO vehicles
                       (id, plate_normalized, vehicle_type, vehicle_model, owner_id)
                   VALUES (?, ?, ?, ?, ?)""",
                (
                    str(uuid4()),
                    plate,
                    vehicle_type.strip() or None,
                    vehicle_model.strip() or None,
                    owner_id,
                ),
            )
    except sqlite3.IntegrityError:
        return _redirect("/admin/vehicles?error=duplicate")
    return _redirect("/admin/vehicles?created=1")


@router.post("/admin/vehicles/{vehicle_id}/status")
def toggle_vehicle(
    request: Request,
    vehicle_id: str,
    csrf: str = Form(...),
    status: str = Form(...),
):
    session = _guard(request)
    if isinstance(session, RedirectResponse):
        return session
    _check_csrf(session, csrf)
    target = "inactive" if status == "active" else "active"
    with connect() as connection:
        connection.execute(
            """UPDATE vehicles SET registration_status = ?,
                      updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
               WHERE id = ?""",
            (target, vehicle_id),
        )
    return _redirect("/admin/vehicles")


@router.get("/admin/operators", response_class=HTMLResponse)
def operators_page(request: Request):
    session = _guard(request)
    if isinstance(session, RedirectResponse):
        return session
    with connect() as connection:
        operators = connection.execute(
            """SELECT id, username, display_name, is_active, created_at
               FROM users WHERE role = 'operator'
               ORDER BY username COLLATE NOCASE"""
        ).fetchall()
    return _render(
        request,
        "operators.html",
        session,
        active="operators",
        operators=[dict(row) for row in operators],
    )


@router.post("/admin/operators")
def create_operator_form(
    request: Request,
    csrf: str = Form(...),
    username: str = Form(...),
    password: str = Form(...),
    display_name: str = Form(...),
):
    session = _guard(request)
    if isinstance(session, RedirectResponse):
        return session
    _check_csrf(session, csrf)
    if len(password) < 12:
        return _redirect("/admin/operators?error=password")
    try:
        with connect() as connection:
            connection.execute(
                """INSERT INTO users (id, username, password_hash, display_name, role)
                   VALUES (?, ?, ?, ?, 'operator')""",
                (
                    str(uuid4()),
                    username.strip(),
                    hash_password(password),
                    display_name.strip(),
                ),
            )
    except sqlite3.IntegrityError:
        return _redirect("/admin/operators?error=duplicate")
    return _redirect("/admin/operators?created=1")


@router.post("/admin/operators/{user_id}/status")
def toggle_operator(
    request: Request,
    user_id: str,
    csrf: str = Form(...),
    status: str = Form(...),
):
    session = _guard(request)
    if isinstance(session, RedirectResponse):
        return session
    _check_csrf(session, csrf)
    target = 0 if status == "active" else 1
    with connect() as connection:
        connection.execute(
            """UPDATE users SET is_active = ?,
                      updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
               WHERE id = ? AND role = 'operator'""",
            (target, user_id),
        )
    return _redirect("/admin/operators")


@router.get("/admin/checks", response_class=HTMLResponse)
def checks_page(
    request: Request,
    plate: str = "",
    recommendation: str = "",
    decision: str = "",
):
    session = _guard(request)
    if isinstance(session, RedirectResponse):
        return session

    clauses = []
    parameters: list[object] = []
    plate_query = plate.strip()
    if plate_query:
        normalized = normalize_plate(plate_query) or plate_query.upper()
        clauses.append(
            "(c.plate_normalized LIKE ? OR c.plate_submitted LIKE ?)"
        )
        parameters.extend([f"%{normalized}%", f"%{plate_query}%"])
    if recommendation in {"allow", "review"}:
        clauses.append("c.recommendation = ?")
        parameters.append(recommendation)
    if decision == "pending":
        clauses.append("d.decision IS NULL")
    elif decision in {"allow", "review"}:
        clauses.append("d.decision = ?")
        parameters.append(decision)

    where = f"WHERE {' AND '.join(clauses)}" if clauses else ""
    with connect() as connection:
        rows = connection.execute(
            f"""SELECT c.id, c.plate_normalized, c.recommendation, c.reason_code,
                       c.created_at, c.registration_status, c.face_status,
                       c.face_similarity, u.display_name AS operator,
                       p.display_name AS owner_name, d.decision AS decision
                FROM gate_checks c
                JOIN users u ON u.id = c.operator_id
                LEFT JOIN persons p ON p.id = c.person_id
                LEFT JOIN gate_decisions d ON d.check_id = c.id
                {where}
                ORDER BY c.created_at DESC, c.rowid DESC LIMIT 200""",
            parameters,
        ).fetchall()
    return _render(
        request,
        "checks.html",
        session,
        active="checks",
        checks=[dict(row) for row in rows],
        filters={
            "plate": plate,
            "recommendation": recommendation,
            "decision": decision,
        },
    )


@router.get("/admin/persons/{person_id}", response_class=HTMLResponse)
def person_detail(request: Request, person_id: str):
    session = _guard(request)
    if isinstance(session, RedirectResponse):
        return session
    with connect() as connection:
        person = connection.execute(
            """SELECT id, campus_reference, display_name, status, created_at
               FROM persons WHERE id = ?""",
            (person_id,),
        ).fetchone()
        if person is None:
            raise HTTPException(status_code=404, detail="Person not found")
        vehicles = connection.execute(
            """SELECT id, plate_normalized, vehicle_type, vehicle_model,
                      registration_status
               FROM vehicles WHERE owner_id = ? ORDER BY plate_normalized""",
            (person_id,),
        ).fetchall()
        templates = connection.execute(
            """SELECT id, dimensions, model_version, preprocessing_version,
                      is_active, consent_at, created_at, deactivated_at
               FROM face_templates WHERE person_id = ?
               ORDER BY created_at DESC""",
            (person_id,),
        ).fetchall()
        recent = connection.execute(
            """SELECT c.id, c.plate_normalized, c.recommendation, c.created_at,
                      d.decision AS decision
               FROM gate_checks c
               LEFT JOIN gate_decisions d ON d.check_id = c.id
               WHERE c.person_id = ?
               ORDER BY c.created_at DESC, c.rowid DESC LIMIT 10""",
            (person_id,),
        ).fetchall()
    return _render(
        request,
        "person_detail.html",
        session,
        active="persons",
        person=dict(person),
        vehicles=[dict(row) for row in vehicles],
        templates=[dict(row) for row in templates],
        recent_checks=[dict(row) for row in recent],
    )


@router.post("/admin/persons/{person_id}/face-templates/{template_id}/deactivate")
def deactivate_template_form(
    request: Request,
    person_id: str,
    template_id: str,
    csrf: str = Form(...),
):
    session = _guard(request)
    if isinstance(session, RedirectResponse):
        return session
    _check_csrf(session, csrf)
    with connect() as connection:
        cursor = connection.execute(
            """UPDATE face_templates
               SET is_active = 0,
                   deactivated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
               WHERE id = ? AND person_id = ? AND is_active = 1""",
            (template_id, person_id),
        )
        if cursor.rowcount == 0:
            raise HTTPException(status_code=404, detail="Active template not found")
    return _redirect(f"/admin/persons/{person_id}")


@router.get("/admin/checks/{check_id}", response_class=HTMLResponse)
def check_detail(request: Request, check_id: str):
    session = _guard(request)
    if isinstance(session, RedirectResponse):
        return session
    with connect() as connection:
        row = connection.execute(
            """SELECT c.*, u.display_name AS operator_name,
                      p.display_name AS owner_name, p.campus_reference,
                      v.vehicle_type, v.vehicle_model,
                      d.decision, d.reason AS decision_reason,
                      d.created_at AS decision_at
               FROM gate_checks c
               JOIN users u ON u.id = c.operator_id
               LEFT JOIN persons p ON p.id = c.person_id
               LEFT JOIN vehicles v ON v.id = c.vehicle_id
               LEFT JOIN gate_decisions d ON d.check_id = c.id
               WHERE c.id = ?""",
            (check_id,),
        ).fetchone()
    if row is None:
        raise HTTPException(status_code=404, detail="Check not found")
    return _render(
        request,
        "check_detail.html",
        session,
        active="dashboard",
        check=dict(row),
    )