"""Owner + vehicle registration orchestration in a single transaction.

``persons`` and ``vehicles`` stay separate tables; this module only composes
their services so one request writes both rows or none at all. Any
``HTTPException`` raised by a child service propagates, and ``connect()``
rolls the whole transaction back.
"""

from __future__ import annotations

import sqlite3

from fastapi import HTTPException

from app.services import persons, vehicles


def get_registration(connection: sqlite3.Connection, person_id: str) -> dict:
    """Return one owner together with every vehicle they own."""
    person = persons.get_or_404(connection, person_id)
    return {
        "person": dict(person),
        "vehicles": vehicles.list_for_person(connection, person_id),
    }


def create_registration(
    connection: sqlite3.Connection,
    *,
    campus_reference: str,
    display_name: str,
    plate_number: str | None = None,
    vehicle_type: str | None = None,
    vehicle_model: str | None = None,
    actor: dict,
) -> dict:
    """Create an owner and, when a plate is given, their first vehicle."""
    person = persons.create_person(
        connection,
        campus_reference=campus_reference,
        display_name=display_name,
        actor=actor,
    )
    if plate_number:
        vehicles.create_vehicle(
            connection,
            plate_number=plate_number,
            owner_id=person["id"],
            vehicle_type=vehicle_type,
            vehicle_model=vehicle_model,
            actor=actor,
        )
    return get_registration(connection, person["id"])


def update_registration(
    connection: sqlite3.Connection,
    person_id: str,
    *,
    person_changes: dict,
    vehicle_id: str | None = None,
    vehicle_changes: dict | None = None,
    actor: dict,
) -> dict:
    """Update an owner and, optionally, one of their vehicles."""
    persons.get_or_404(connection, person_id)
    vehicle_changes = dict(vehicle_changes or {})

    if not person_changes and not vehicle_changes:
        raise HTTPException(status_code=422, detail="No changes supplied")

    if person_changes:
        persons.update_person(
            connection, person_id, changes=dict(person_changes), actor=actor
        )

    if vehicle_changes:
        _clean_optional_text(vehicle_changes)
        if vehicle_id:
            owned = vehicles.get_or_404(connection, vehicle_id)
            if owned["owner_id"] != person_id:
                raise HTTPException(status_code=404, detail="Vehicle not found")
            vehicles.update_vehicle(
                connection, vehicle_id, changes=vehicle_changes, actor=actor
            )
        elif vehicle_changes.get("plate_number"):
            vehicles.create_vehicle(
                connection,
                plate_number=vehicle_changes["plate_number"],
                owner_id=person_id,
                vehicle_type=vehicle_changes.get("vehicle_type"),
                vehicle_model=vehicle_changes.get("vehicle_model"),
                actor=actor,
            )
        else:
            raise HTTPException(
                status_code=422,
                detail="Vehicle changes require plate_number or vehicle_id",
            )

    return get_registration(connection, person_id)


def _clean_optional_text(changes: dict) -> None:
    """Treat blank vehicle type/model as "not set"."""
    for field in ("vehicle_type", "vehicle_model"):
        value = changes.get(field)
        if isinstance(value, str) and not value.strip():
            changes[field] = None
