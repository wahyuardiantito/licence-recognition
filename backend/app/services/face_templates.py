"""Face-template enrollment persistence. Embeddings are never exposed."""

from __future__ import annotations

import sqlite3
from datetime import datetime, timezone
from uuid import uuid4

from fastapi import HTTPException

from app.core.face_templates import (
    EMBEDDING_DIMENSIONS,
    InvalidEmbedding,
    encode_embedding,
)
from app.services import audit
from app.services.persons import get_or_404 as get_person_or_404


PUBLIC_COLUMNS = """id, person_id, dimensions, model_version,
                    preprocessing_version, is_active, consent_at,
                    created_at, deactivated_at"""


def public_template(row: sqlite3.Row) -> dict:
    return {
        "id": row["id"],
        "person_id": row["person_id"],
        "dimensions": row["dimensions"],
        "model_version": row["model_version"],
        "preprocessing_version": row["preprocessing_version"],
        "is_active": bool(row["is_active"]),
        "consent_at": row["consent_at"],
        "created_at": row["created_at"],
        "deactivated_at": row["deactivated_at"],
    }


def list_for_person(connection: sqlite3.Connection, person_id: str) -> list[dict]:
    get_person_or_404(connection, person_id)
    rows = connection.execute(
        f"""SELECT {PUBLIC_COLUMNS} FROM face_templates
            WHERE person_id = ? ORDER BY created_at DESC""",
        (person_id,),
    ).fetchall()
    return [public_template(row) for row in rows]


def enroll(
    connection: sqlite3.Connection,
    person_id: str,
    *,
    embedding: list[float],
    model_version: str,
    preprocessing_version: str,
    consent_confirmed: bool,
    actor: dict,
) -> dict:
    if not consent_confirmed:
        raise HTTPException(
            status_code=422,
            detail="Owner consent must be confirmed before enrollment",
        )
    try:
        encoded = encode_embedding(embedding)
    except InvalidEmbedding as error:
        raise HTTPException(status_code=422, detail=str(error))

    get_person_or_404(connection, person_id)
    template_id = str(uuid4())
    consent_at = datetime.now(timezone.utc).isoformat()
    connection.execute(
        """INSERT INTO face_templates
               (id, person_id, embedding, dimensions, model_version,
                preprocessing_version, consent_at)
           VALUES (?, ?, ?, ?, ?, ?, ?)""",
        (
            template_id,
            person_id,
            encoded,
            EMBEDDING_DIMENSIONS,
            model_version.strip(),
            preprocessing_version.strip(),
            consent_at,
        ),
    )
    audit.record(
        connection,
        actor,
        "face.enroll",
        "face_template",
        template_id,
        {"person_id": person_id, "model_version": model_version.strip()},
    )
    row = connection.execute(
        f"SELECT {PUBLIC_COLUMNS} FROM face_templates WHERE id = ?",
        (template_id,),
    ).fetchone()
    return public_template(row)


def deactivate(
    connection: sqlite3.Connection,
    person_id: str,
    template_id: str,
    *,
    actor: dict,
) -> dict:
    get_person_or_404(connection, person_id)
    cursor = connection.execute(
        """UPDATE face_templates
           SET is_active = 0,
               deactivated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
           WHERE id = ? AND person_id = ? AND is_active = 1""",
        (template_id, person_id),
    )
    if cursor.rowcount == 0:
        raise HTTPException(status_code=404, detail="Active template not found")
    audit.record(
        connection,
        actor,
        "face.deactivate",
        "face_template",
        template_id,
        {"person_id": person_id},
    )
    row = connection.execute(
        f"SELECT {PUBLIC_COLUMNS} FROM face_templates WHERE id = ?",
        (template_id,),
    ).fetchone()
    return public_template(row)


def count_active(connection: sqlite3.Connection) -> int:
    return connection.execute(
        "SELECT COUNT(*) FROM face_templates WHERE is_active = 1"
    ).fetchone()[0]