"""Admin-only enrollment of owner face templates.

Only embeddings are accepted; raw face images are never stored by this API.
Template values are never returned in responses.
"""

from __future__ import annotations

from fastapi import APIRouter, Depends, status
from pydantic import BaseModel, Field

from app.api.deps import require_admin
from app.core.database import connect
from app.core.face_templates import EMBEDDING_DIMENSIONS
from app.services import face_templates


router = APIRouter(prefix="/admin/persons/{person_id}/face-templates", tags=["face"])


class FaceTemplateCreate(BaseModel):
    embedding: list[float] = Field(
        min_length=EMBEDDING_DIMENSIONS, max_length=EMBEDDING_DIMENSIONS
    )
    model_version: str = Field(min_length=1, max_length=100)
    preprocessing_version: str = Field(min_length=1, max_length=100)
    consent_confirmed: bool


@router.get("")
def list_face_templates(
    person_id: str, user: dict = Depends(require_admin)
) -> list[dict]:
    with connect() as connection:
        return face_templates.list_for_person(connection, person_id)


@router.post("", status_code=status.HTTP_201_CREATED)
def create_face_template(
    person_id: str,
    payload: FaceTemplateCreate,
    user: dict = Depends(require_admin),
) -> dict:
    with connect() as connection:
        return face_templates.enroll(
            connection,
            person_id,
            embedding=payload.embedding,
            model_version=payload.model_version,
            preprocessing_version=payload.preprocessing_version,
            consent_confirmed=payload.consent_confirmed,
            actor=user,
        )


@router.delete("/{template_id}")
def deactivate_face_template(
    person_id: str, template_id: str, user: dict = Depends(require_admin)
) -> dict:
    with connect() as connection:
        return face_templates.deactivate(
            connection, person_id, template_id, actor=user
        )