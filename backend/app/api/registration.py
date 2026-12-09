"""Administrative registration endpoints for owners and their vehicles."""

from __future__ import annotations

import sqlite3
from uuid import uuid4

from fastapi import APIRouter, Depends, HTTPException, status
from pydantic import BaseModel, Field

from app.api.auth import require_admin
from app.core.database import connect
from app.core.plates import normalize_plate


router = APIRouter(prefix="/admin", tags=["registration"])


class PersonCreate(BaseModel):
    campus_reference: str = Field(min_length=1, max_length=100)
    display_name: str = Field(min_length=1, max_length=200)


class PersonUpdate(BaseModel):
    campus_reference: str | None = Field(default=None, min_length=1, max_length=100)
    display_name: str | None = Field(default=None, min_length=1, max_length=200)
    status: str | None = Field(default=None, pattern=r"^(active|inactive)$")


class VehicleCreate(BaseModel):
    plate_number: str = Field(min_length=1, max_length=30)
    owner_id: str = Field(min_length=1, max_length=64)
    vehicle_type: str | None = Field(default=None, max_length=100)
    vehicle_model: str | None = Field(default=None, max_length=100)


class VehicleUpdate(BaseModel):
    plate_number: str | None = Field(default=None, min_length=1, max_length=30)
    owner_id: str | None = Field(default=None, min_length=1, max_length=64)
    vehicle_type: str | None = Field(default=None, max_length=100)
    vehicle_model: str | None = Field(default=None, max_length=100)
    registration_status: str | None = Field(
        default=None, pattern=r"^(active|inactive)$"
    )


def _person_row(connection: sqlite3.Connection, person_id: str) -> sqlite3.Row:
    row = connection.execute(
        """SELECT id, campus_reference, display_name, status, created_at, updated_at
           FROM persons WHERE id = ?""",
        (person_id,),
    ).fetchone()
    if row is None:
        raise HTTPException(status_code=404, detail="Owner not found")
    return row


def _vehicle_row(connection: sqlite3.Connection, vehicle_id: str) -> sqlite3.Row:
    row = connection.execute(
        """SELECT v.id, v.plate_normalized, v.vehicle_type, v.vehicle_model,
                  v.owner_id, p.display_name AS owner_name,
                  v.registration_status, v.created_at, v.updated_at
           FROM vehicles v JOIN persons p ON p.id = v.owner_id
           WHERE v.id = ?""",
        (vehicle_id,),
    ).fetchone()
    if row is None:
        raise HTTPException(status_code=404, detail="Vehicle not found")
    return row


def _plate_or_400(value: str) -> str:
    plate = normalize_plate(value)
    if plate is None:
        raise HTTPException(status_code=422, detail="Invalid plate number")
    return plate


@router.get("/persons")
def list_persons(_: dict = Depends(require_admin)) -> list[dict]:
    with connect() as connection:
        rows = connection.execute(
            """SELECT id, campus_reference, display_name, status, created_at, updated_at
               FROM persons ORDER BY display_name COLLATE NOCASE, campus_reference"""
        ).fetchall()
    return [dict(row) for row in rows]


@router.post("/persons", status_code=status.HTTP_201_CREATED)
def create_person(payload: PersonCreate, _: dict = Depends(require_admin)) -> dict:
    person_id = str(uuid4())
    try:
        with connect() as connection:
            connection.execute(
                """INSERT INTO persons (id, campus_reference, display_name)
                   VALUES (?, ?, ?)""",
                (
                    person_id,
                    payload.campus_reference.strip(),
                    payload.display_name.strip(),
                ),
            )
            row = _person_row(connection, person_id)
    except sqlite3.IntegrityError:
        raise HTTPException(status_code=409, detail="Campus reference already exists")
    return dict(row)


@router.patch("/persons/{person_id}")
def update_person(
    person_id: str, payload: PersonUpdate, _: dict = Depends(require_admin)
) -> dict:
    changes = payload.model_dump(exclude_unset=True)
    if not changes:
        raise HTTPException(status_code=422, detail="No changes supplied")
    if "campus_reference" in changes:
        changes["campus_reference"] = changes["campus_reference"].strip()
    if "display_name" in changes:
        changes["display_name"] = changes["display_name"].strip()

    assignments = ", ".join(f"{field} = ?" for field in changes)
    values = list(changes.values()) + [person_id]
    try:
        with connect() as connection:
            _person_row(connection, person_id)
            connection.execute(
                f"""UPDATE persons SET {assignments},
                        updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
                    WHERE id = ?""",
                values,
            )
            row = _person_row(connection, person_id)
    except sqlite3.IntegrityError:
        raise HTTPException(status_code=409, detail="Campus reference already exists")
    return dict(row)


@router.get("/vehicles")
def list_vehicles(_: dict = Depends(require_admin)) -> list[dict]:
    with connect() as connection:
        rows = connection.execute(
            """SELECT v.id, v.plate_normalized, v.vehicle_type, v.vehicle_model,
                      v.owner_id, p.display_name AS owner_name,
                      v.registration_status, v.created_at, v.updated_at
               FROM vehicles v JOIN persons p ON p.id = v.owner_id
               ORDER BY v.plate_normalized"""
        ).fetchall()
    return [dict(row) for row in rows]


@router.post("/vehicles", status_code=status.HTTP_201_CREATED)
def create_vehicle(payload: VehicleCreate, _: dict = Depends(require_admin)) -> dict:
    vehicle_id = str(uuid4())
    plate = _plate_or_400(payload.plate_number)
    try:
        with connect() as connection:
            _person_row(connection, payload.owner_id)
            connection.execute(
                """INSERT INTO vehicles
                       (id, plate_normalized, vehicle_type, vehicle_model, owner_id)
                   VALUES (?, ?, ?, ?, ?)""",
                (
                    vehicle_id,
                    plate,
                    payload.vehicle_type,
                    payload.vehicle_model,
                    payload.owner_id,
                ),
            )
            row = _vehicle_row(connection, vehicle_id)
    except sqlite3.IntegrityError as error:
        if "vehicles.plate_normalized" in str(error):
            raise HTTPException(status_code=409, detail="Plate number already exists")
        raise
    return dict(row)


@router.patch("/vehicles/{vehicle_id}")
def update_vehicle(
    vehicle_id: str, payload: VehicleUpdate, _: dict = Depends(require_admin)
) -> dict:
    changes = payload.model_dump(exclude_unset=True)
    if not changes:
        raise HTTPException(status_code=422, detail="No changes supplied")
    if "plate_number" in changes:
        changes["plate_normalized"] = _plate_or_400(changes.pop("plate_number"))

    assignments = ", ".join(f"{field} = ?" for field in changes)
    values = list(changes.values()) + [vehicle_id]
    try:
        with connect() as connection:
            _vehicle_row(connection, vehicle_id)
            if "owner_id" in changes:
                _person_row(connection, changes["owner_id"])
            connection.execute(
                f"""UPDATE vehicles SET {assignments},
                        updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
                    WHERE id = ?""",
                values,
            )
            row = _vehicle_row(connection, vehicle_id)
    except sqlite3.IntegrityError as error:
        if "vehicles.plate_normalized" in str(error):
            raise HTTPException(status_code=409, detail="Plate number already exists")
        raise
    return dict(row)