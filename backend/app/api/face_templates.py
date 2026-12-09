"""Admin-only enrollment of owner face templates.

Only embeddings are accepted; raw face images are never stored by this API.
Template values are never returned in responses.
"""

from __future__ import annotations

from datetime import datetime, timezone
from uuid import uuid4

from fastapi import APIRouter, Depends, HTTPException, status
from pydantic import BaseModel, Field

from app.api.auth import require_admin
from app.api.registration import _person_row
from app.core.database import connect
from app.core.face_templates import (
    EMBEDDING_DIMENSIONS,
    InvalidEmbedding,
    encode_embedding,
)


router = APIRouter(prefix="/admin/persons/{person_id}/face-templates", tags=["face"])


class FaceTemplateCreate(BaseModel):
    embedding: list[float] = Field(min_length=EMBEDDING_DIMENSIONS, max_length=EMBEDDING_DIMENSIONS)
    model_version: str = Field(min_length=1, max_length=100)
    preprocessing_version: str = Field(min_length=1, max_length=100)
    consent_confirmed: bool


def _public_template(row) -> dict:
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


@router.get("")
def list_face_templates(
    person_id: str, _: dict = Depends(require_admin)
) -> list[dict]:
    with connect() as connection:
        _person_row(connection, person_id)
        rows = connection.execute(
            """SELECT id, person_id, dimensions, model_version,
                      preprocessing_version, is_active, consent_at,
                      created_at, deactivated_at
               FROM face_templates WHERE person_id = ?
               ORDER BY created_at DESC""",
            (person_id,),
        ).fetchall()
    return [_public_template(row) for row in rows]


@router.post("", status_code=status.HTTP_201_CREATED)
def create_face_template(
    person_id: str, payload: FaceTemplateCreate, _: dict = Depends(require_admin)
) -> dict:
    if not payload.consent_confirmed:
        raise HTTPException(
            status_code=422,
            detail="Owner consent must be confirmed before enrollment",
        )
    try:
        encoded = encode_embedding(payload.embedding)
    except InvalidEmbedding as error:
        raise HTTPException(status_code=422, detail=str(error))

    template_id = str(uuid4())
    consent_at = datetime.now(timezone.utc).isoformat()
    with connect() as connection:
        _person_row(connection, person_id)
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
                payload.model_version.strip(),
                payload.preprocessing_version.strip(),
                consent_at,
            ),
        )
        row = connection.execute(
            """SELECT id, person_id, dimensions, model_version,
                      preprocessing_version, is_active, consent_at,
                      created_at, deactivated_at
               FROM face_templates WHERE id = ?""",
            (template_id,),
        ).fetchone()
    return _public_template(row)


@router.delete("/{template_id}")
def deactivate_face_template(
    person_id: str, template_id: str, _: dict = Depends(require_admin)
) -> dict:
    with connect() as connection:
        _person_row(connection, person_id)
        cursor = connection.execute(
            """UPDATE face_templates
               SET is_active = 0,
                   deactivated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
               WHERE id = ? AND person_id = ? AND is_active = 1""",
            (template_id, person_id),
        )
        if cursor.rowcount == 0:
            raise HTTPException(status_code=404, detail="Active template not found")
        row = connection.execute(
            """SELECT id, person_id, dimensions, model_version,
                      preprocessing_version, is_active, consent_at,
                      created_at, deactivated_at
               FROM face_templates WHERE id = ?""",
            (template_id,),
        ).fetchone()
    return _public_template(row)