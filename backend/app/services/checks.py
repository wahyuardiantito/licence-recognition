"""Gate-check queries and summary metrics shared by API and web."""

from __future__ import annotations

import sqlite3

from app.core.plates import normalize_plate
from app.services import audit, face_templates, persons, users, vehicles


CHECK_LIST_SELECT = """SELECT c.id, c.plate_normalized, c.recommendation,
                              c.reason_code, c.created_at, c.registration_status,
                              c.face_status, c.face_similarity,
                              u.display_name AS operator,
                              p.display_name AS owner_name,
                              d.decision AS decision
                       FROM gate_checks c
                       JOIN users u ON u.id = c.operator_id
                       LEFT JOIN persons p ON p.id = c.person_id
                       LEFT JOIN gate_decisions d ON d.check_id = c.id"""


def recent_checks(connection: sqlite3.Connection, limit: int = 25) -> list[dict]:
    rows = connection.execute(
        f"{CHECK_LIST_SELECT} ORDER BY c.created_at DESC, c.rowid DESC LIMIT ?",
        (limit,),
    ).fetchall()
    return [dict(row) for row in rows]


def list_checks(
    connection: sqlite3.Connection,
    *,
    plate: str = "",
    recommendation: str = "",
    decision: str = "",
    limit: int = 100,
    offset: int = 0,
) -> list[dict]:
    clauses: list[str] = []
    parameters: list[object] = []
    plate_query = plate.strip()
    if plate_query:
        normalized = normalize_plate(plate_query) or plate_query.upper()
        clauses.append("(c.plate_normalized LIKE ? OR c.plate_submitted LIKE ?)")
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
    rows = connection.execute(
        f"""{CHECK_LIST_SELECT} {where}
            ORDER BY c.created_at DESC, c.rowid DESC LIMIT ? OFFSET ?""",
        [*parameters, limit, offset],
    ).fetchall()
    return [dict(row) for row in rows]


def get_check(connection: sqlite3.Connection, check_id: str) -> dict | None:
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
    return dict(row) if row else None


def checks_for_person(connection: sqlite3.Connection, person_id: str) -> list[dict]:
    rows = connection.execute(
        """SELECT c.id, c.plate_normalized, c.recommendation, c.created_at,
                  d.decision AS decision
           FROM gate_checks c
           LEFT JOIN gate_decisions d ON d.check_id = c.id
           WHERE c.person_id = ?
           ORDER BY c.created_at DESC, c.rowid DESC LIMIT 10""",
        (person_id,),
    ).fetchall()
    return [dict(row) for row in rows]


def summary(connection: sqlite3.Connection) -> dict:
    return {
        "persons": persons.count(connection),
        "vehicles": vehicles.count(connection),
        "operators": users.count_active_operators(connection),
        "templates": face_templates.count_active(connection),
        "checks": connection.execute("SELECT COUNT(*) FROM gate_checks").fetchone()[0],
    }


def audit_logs(connection: sqlite3.Connection, **filters) -> list[dict]:
    return audit.list_logs(connection, **filters)