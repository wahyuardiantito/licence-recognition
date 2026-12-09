"""Vehicle persistence shared by API and web admin."""

from __future__ import annotations

import sqlite3
from uuid import uuid4

from fastapi import HTTPException

from app.core.plates import normalize_plate
from app.services import audit
from app.services.persons import get_or_404 as get_person_or_404


VEHICLE_SELECT = """SELECT v.id, v.plate_normalized, v.vehicle_type, v.vehicle_model,
                           v.owner_id, p.display_name AS owner_name,
                           v.registration_status, v.created_at, v.updated_at
                    FROM vehicles v JOIN persons p ON p.id = v.owner_id"""


def plate_or_422(value: str) -> str:
    plate = normalize_plate(value)
    if plate is None:
        raise HTTPException(status_code=422, detail="Invalid plate number")
    return plate


def get_or_404(connection: sqlite3.Connection, vehicle_id: str) -> sqlite3.Row:
    row = connection.execute(
        f"{VEHICLE_SELECT} WHERE v.id = ?", (vehicle_id,)
    ).fetchone()
    if row is None:
        raise HTTPException(status_code=404, detail="Vehicle not found")
    return row


def list_vehicles(connection: sqlite3.Connection) -> list[dict]:
    rows = connection.execute(
        f"{VEHICLE_SELECT} ORDER BY v.plate_normalized"
    ).fetchall()
    return [dict(row) for row in rows]


def list_for_person(connection: sqlite3.Connection, person_id: str) -> list[dict]:
    rows = connection.execute(
        """SELECT id, plate_normalized, vehicle_type, vehicle_model,
                  registration_status
           FROM vehicles WHERE owner_id = ? ORDER BY plate_normalized""",
        (person_id,),
    ).fetchall()
    return [dict(row) for row in rows]


def create_vehicle(
    connection: sqlite3.Connection,
    *,
    plate_number: str,
    owner_id: str,
    vehicle_type: str | None = None,
    vehicle_model: str | None = None,
    actor: dict,
) -> dict:
    plate = plate_or_422(plate_number)
    get_person_or_404(connection, owner_id)
    vehicle_id = str(uuid4())
    try:
        connection.execute(
            """INSERT INTO vehicles
                   (id, plate_normalized, vehicle_type, vehicle_model, owner_id)
               VALUES (?, ?, ?, ?, ?)""",
            (
                vehicle_id,
                plate,
                (vehicle_type or "").strip() or None,
                (vehicle_model or "").strip() or None,
                owner_id,
            ),
        )
    except sqlite3.IntegrityError as error:
        if "vehicles.plate_normalized" in str(error):
            raise HTTPException(status_code=409, detail="Plate number already exists")
        raise
    audit.record(
        connection,
        actor,
        "vehicle.create",
        "vehicle",
        vehicle_id,
        {"plate": plate, "owner_id": owner_id},
    )
    return dict(get_or_404(connection, vehicle_id))


def update_vehicle(
    connection: sqlite3.Connection,
    vehicle_id: str,
    *,
    changes: dict,
    actor: dict,
) -> dict:
    if not changes:
        raise HTTPException(status_code=422, detail="No changes supplied")
    if "plate_number" in changes:
        changes["plate_normalized"] = plate_or_422(changes.pop("plate_number"))
    get_or_404(connection, vehicle_id)
    if "owner_id" in changes:
        get_person_or_404(connection, changes["owner_id"])
    assignments = ", ".join(f"{field} = ?" for field in changes)
    values = list(changes.values()) + [vehicle_id]
    try:
        connection.execute(
            f"""UPDATE vehicles SET {assignments},
                    updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
                WHERE id = ?""",
            values,
        )
    except sqlite3.IntegrityError as error:
        if "vehicles.plate_normalized" in str(error):
            raise HTTPException(status_code=409, detail="Plate number already exists")
        raise
    audit.record(connection, actor, "vehicle.update", "vehicle", vehicle_id, changes)
    return dict(get_or_404(connection, vehicle_id))


def set_status(
    connection: sqlite3.Connection, vehicle_id: str, status: str, actor: dict
) -> None:
    get_or_404(connection, vehicle_id)
    connection.execute(
        """UPDATE vehicles SET registration_status = ?,
               updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
           WHERE id = ?""",
        (status, vehicle_id),
    )
    audit.record(
        connection, actor, "vehicle.status", "vehicle", vehicle_id, {"status": status}
    )


def count(connection: sqlite3.Connection) -> int:
    return connection.execute("SELECT COUNT(*) FROM vehicles").fetchone()[0]