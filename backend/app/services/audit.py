"""Append-only audit trail for administrative activity."""

from __future__ import annotations

import json
import sqlite3
from uuid import uuid4


# Never put passwords, tokens, or face embeddings into audit metadata.
def record(
    connection: sqlite3.Connection,
    actor: dict,
    action: str,
    entity_type: str,
    entity_id: str | None = None,
    metadata: dict | None = None,
) -> None:
    clean = {
        key: value
        for key, value in (metadata or {}).items()
        if key not in {"password", "token", "embedding", "access_token"}
    }
    connection.execute(
        """INSERT INTO audit_logs
               (id, actor_user_id, actor_username, action, entity_type,
                entity_id, metadata)
           VALUES (?, ?, ?, ?, ?, ?, ?)""",
        (
            str(uuid4()),
            actor.get("id"),
            actor.get("username", "unknown"),
            action,
            entity_type,
            entity_id,
            json.dumps(clean, ensure_ascii=False, sort_keys=True),
        ),
    )


def list_logs(
    connection: sqlite3.Connection,
    *,
    action: str = "",
    actor_id: str = "",
    entity_type: str = "",
    limit: int = 100,
    offset: int = 0,
) -> list[dict]:
    clauses: list[str] = []
    parameters: list[object] = []
    if action:
        clauses.append("action = ?")
        parameters.append(action)
    if actor_id:
        clauses.append("actor_user_id = ?")
        parameters.append(actor_id)
    if entity_type:
        clauses.append("entity_type = ?")
        parameters.append(entity_type)
    where = f"WHERE {' AND '.join(clauses)}" if clauses else ""
    rows = connection.execute(
        f"""SELECT id, actor_user_id, actor_username, action, entity_type,
                   entity_id, metadata, created_at
            FROM audit_logs {where}
            ORDER BY created_at DESC, rowid DESC
            LIMIT ? OFFSET ?""",
        [*parameters, limit, offset],
    ).fetchall()
    return [dict(row) for row in rows]