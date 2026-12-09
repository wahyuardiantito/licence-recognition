"""Operator/user persistence shared by API and web admin."""

from __future__ import annotations

import sqlite3
from uuid import uuid4

from fastapi import HTTPException

from app.core.security import hash_password
from app.services import audit


PUBLIC_COLUMNS = "id, username, display_name, role, is_active, created_at"


def list_operators(connection: sqlite3.Connection) -> list[dict]:
    rows = connection.execute(
        f"""SELECT {PUBLIC_COLUMNS} FROM users
            WHERE role = 'operator' ORDER BY username COLLATE NOCASE"""
    ).fetchall()
    return [dict(row) for row in rows]


def get_by_username(connection: sqlite3.Connection, username: str) -> sqlite3.Row | None:
    return connection.execute(
        "SELECT * FROM users WHERE username = ?", (username.strip(),)
    ).fetchone()


def get_or_404(connection: sqlite3.Connection, user_id: str) -> sqlite3.Row:
    row = connection.execute(
        f"SELECT {PUBLIC_COLUMNS} FROM users WHERE id = ?", (user_id,)
    ).fetchone()
    if row is None:
        raise HTTPException(status_code=404, detail="User not found")
    return row


def create_operator(
    connection: sqlite3.Connection,
    *,
    username: str,
    password: str,
    display_name: str,
    actor: dict,
) -> dict:
    if len(password) < 8:
        raise HTTPException(
            status_code=422, detail="Password must be at least 8 characters"
        )
    user_id = str(uuid4())
    try:
        connection.execute(
            """INSERT INTO users
                   (id, username, password_hash, display_name, role)
               VALUES (?, ?, ?, ?, 'operator')""",
            (user_id, username.strip(), hash_password(password), display_name.strip()),
        )
    except sqlite3.IntegrityError:
        raise HTTPException(status_code=409, detail="Username already exists")
    audit.record(
        connection,
        actor,
        "operator.create",
        "user",
        user_id,
        {"username": username.strip()},
    )
    return dict(get_or_404(connection, user_id))


def set_operator_status(
    connection: sqlite3.Connection, user_id: str, is_active: bool, actor: dict
) -> dict:
    cursor = connection.execute(
        """UPDATE users SET is_active = ?,
               updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
           WHERE id = ? AND role = 'operator'""",
        (int(is_active), user_id),
    )
    if cursor.rowcount == 0:
        raise HTTPException(status_code=404, detail="Operator not found")
    audit.record(
        connection,
        actor,
        "operator.status",
        "user",
        user_id,
        {"is_active": bool(is_active)},
    )
    return dict(get_or_404(connection, user_id))


def count_active_operators(connection: sqlite3.Connection) -> int:
    return connection.execute(
        "SELECT COUNT(*) FROM users WHERE role = 'operator' AND is_active = 1"
    ).fetchone()[0]


def ensure_bootstrap_admin(
    connection: sqlite3.Connection,
    *,
    username: str,
    password: str,
    display_name: str,
) -> None:
    existing = connection.execute(
        "SELECT 1 FROM users WHERE role = 'registry_admin' LIMIT 1"
    ).fetchone()
    if existing:
        return
    connection.execute(
        """INSERT INTO users
               (id, username, password_hash, display_name, role)
           VALUES (?, ?, ?, ?, 'registry_admin')""",
        (str(uuid4()), username, hash_password(password), display_name),
    )