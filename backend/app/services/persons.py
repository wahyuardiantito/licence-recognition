"""Owner/person persistence shared by API and web admin."""

from __future__ import annotations

import sqlite3
from uuid import uuid4

from fastapi import HTTPException

from app.services import audit


PERSON_COLUMNS = (
    "id, campus_reference, display_name, status, created_at, updated_at"
)


def get_or_404(connection: sqlite3.Connection, person_id: str) -> sqlite3.Row:
    row = connection.execute(
        f"SELECT {PERSON_COLUMNS} FROM persons WHERE id = ?", (person_id,)
    ).fetchone()
    if row is None:
        raise HTTPException(status_code=404, detail="Owner not found")
    return row


def list_persons(connection: sqlite3.Connection) -> list[dict]:
    rows = connection.execute(
        f"""SELECT {PERSON_COLUMNS} FROM persons
            ORDER BY display_name COLLATE NOCASE, campus_reference"""
    ).fetchall()
    return [dict(row) for row in rows]


def list_with_vehicle_count(connection: sqlite3.Connection) -> list[dict]:
    rows = connection.execute(
        """SELECT p.id, p.campus_reference, p.display_name, p.status,
                  COUNT(v.id) AS vehicle_count,
                  MIN(v.plate_normalized) AS plate_normalized
           FROM persons p LEFT JOIN vehicles v ON v.owner_id = p.id
           GROUP BY p.id ORDER BY p.display_name COLLATE NOCASE"""
    ).fetchall()
    return [dict(row) for row in rows]


def list_active_options(connection: sqlite3.Connection) -> list[dict]:
    rows = connection.execute(
        """SELECT id, display_name, campus_reference FROM persons
           WHERE status = 'active' ORDER BY display_name COLLATE NOCASE"""
    ).fetchall()
    return [dict(row) for row in rows]


def create_person(
    connection: sqlite3.Connection,
    *,
    campus_reference: str,
    display_name: str,
    actor: dict,
) -> dict:
    person_id = str(uuid4())
    try:
        connection.execute(
            """INSERT INTO persons (id, campus_reference, display_name)
               VALUES (?, ?, ?)""",
            (person_id, campus_reference.strip(), display_name.strip()),
        )
    except sqlite3.IntegrityError:
        raise HTTPException(status_code=409, detail="Campus reference already exists")
    audit.record(
        connection,
        actor,
        "person.create",
        "person",
        person_id,
        {"campus_reference": campus_reference.strip()},
    )
    return dict(get_or_404(connection, person_id))


def update_person(
    connection: sqlite3.Connection,
    person_id: str,
    *,
    changes: dict,
    actor: dict,
) -> dict:
    if not changes:
        raise HTTPException(status_code=422, detail="No changes supplied")
    if "campus_reference" in changes:
        changes["campus_reference"] = changes["campus_reference"].strip()
    if "display_name" in changes:
        changes["display_name"] = changes["display_name"].strip()
    assignments = ", ".join(f"{field} = ?" for field in changes)
    values = list(changes.values()) + [person_id]
    try:
        get_or_404(connection, person_id)
        connection.execute(
            f"""UPDATE persons SET {assignments},
                    updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
                WHERE id = ?""",
            values,
        )
    except sqlite3.IntegrityError:
        raise HTTPException(status_code=409, detail="Campus reference already exists")
    audit.record(connection, actor, "person.update", "person", person_id, changes)
    return dict(get_or_404(connection, person_id))


def set_status(
    connection: sqlite3.Connection, person_id: str, status: str, actor: dict
) -> None:
    get_or_404(connection, person_id)
    connection.execute(
        """UPDATE persons SET status = ?,
               updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
           WHERE id = ?""",
        (status, person_id),
    )
    audit.record(
        connection, actor, "person.status", "person", person_id, {"status": status}
    )


def count(connection: sqlite3.Connection) -> int:
    return connection.execute("SELECT COUNT(*) FROM persons").fetchone()[0]