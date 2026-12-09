"""Gate checks: plate lookup, face matching, recommendation, and decisions."""

from __future__ import annotations

import sqlite3
from uuid import uuid4

from fastapi import APIRouter, Depends, HTTPException, status
from pydantic import BaseModel, Field

from app.api.auth import current_user
from app.core.database import connect
from app.core.face_templates import (
    EMBEDDING_DIMENSIONS,
    InvalidEmbedding,
    cosine_similarity,
    decode_embedding,
    encode_embedding,
)
from app.core.gate_policy import ALLOW, REASON_TEXT, REVIEW, evaluate_recommendation
from app.core.plates import normalize_plate
from app.services import audit


router = APIRouter(prefix="/gate", tags=["gate"])


class CheckCreate(BaseModel):
    client_check_id: str = Field(min_length=1, max_length=100)
    gate_id: str = Field(min_length=1, max_length=100)
    plate_number: str | None = Field(default=None, max_length=30)
    ocr_confidence: float | None = Field(default=None, ge=0, le=1)


class FaceMatchRequest(BaseModel):
    embedding: list[float] = Field(
        min_length=EMBEDDING_DIMENSIONS, max_length=EMBEDDING_DIMENSIONS
    )
    model_version: str = Field(min_length=1, max_length=100)
    preprocessing_version: str = Field(min_length=1, max_length=100)


class DecisionCreate(BaseModel):
    decision: str = Field(pattern=r"^(allow|review)$")
    reason: str = Field(default="", max_length=1000)


def _actor_can_access(user: dict, row: sqlite3.Row) -> bool:
    return user["role"] == "registry_admin" or row["operator_id"] == user["id"]


def _check_row(connection: sqlite3.Connection, check_id: str) -> sqlite3.Row:
    row = connection.execute(
        """SELECT c.*, u.username AS operator_username,
                  u.display_name AS operator_name,
                  v.vehicle_type, v.vehicle_model,
                  p.display_name AS owner_name
           FROM gate_checks c
           JOIN users u ON u.id = c.operator_id
           LEFT JOIN vehicles v ON v.id = c.vehicle_id
           LEFT JOIN persons p ON p.id = c.person_id
           WHERE c.id = ?""",
        (check_id,),
    ).fetchone()
    if row is None:
        raise HTTPException(status_code=404, detail="Check not found")
    return row


def _serialize(connection: sqlite3.Connection, row: sqlite3.Row) -> dict:
    decision = connection.execute(
        """SELECT decision, reason FROM gate_decisions WHERE check_id = ?""",
        (row["id"],),
    ).fetchone()
    overall_status = {
        "not_registered": "not_registered",
        ALLOW: "match",
    }.get(row["recommendation"], "needs_review")
    if row["registration_status"] == "not_registered":
        overall_status = "not_registered"
    return {
        "check_id": row["id"],
        "gate_id": row["gate_id"],
        "plate_normalized": row["plate_normalized"],
        "ocr_confidence": row["ocr_confidence"],
        "registration_status": row["registration_status"],
        "face_match_status": row["face_status"],
        "overall_status": overall_status,
        "decision_reason": REASON_TEXT.get(row["reason_code"], "Perlu tinjauan petugas"),
        "owner_name": row["owner_name"],
        "vehicle_type": row["vehicle_type"],
        "vehicle_model": row["vehicle_model"],
        "recommendation": row["recommendation"],
        "reason_code": row["reason_code"],
        "face_similarity": row["face_similarity"],
        "match_threshold": row["match_threshold"],
        "model_version": row["model_version"],
        "preprocessing_version": row["preprocessing_version"],
        "operator_username": row["operator_username"],
        "created_at": row["created_at"],
        "manual_decision": decision["decision"] if decision else None,
        "manual_decision_reason": decision["reason"] if decision else None,
    }


def _lookup_vehicle(
    connection: sqlite3.Connection, plate: str
) -> tuple[sqlite3.Row | None, str, str]:
    row = connection.execute(
        """SELECT v.id AS vehicle_id, v.registration_status AS vehicle_status,
                  v.vehicle_type, v.vehicle_model,
                  p.id AS person_id, p.display_name AS owner_name,
                  p.status AS owner_status
           FROM vehicles v JOIN persons p ON p.id = v.owner_id
           WHERE v.plate_normalized = ?""",
        (plate,),
    ).fetchone()
    if row is None:
        return None, "not_registered", "plate_not_registered"
    if row["vehicle_status"] != "active":
        return row, "inactive", "vehicle_inactive"
    if row["owner_status"] != "active":
        return row, "inactive", "owner_inactive"
    return row, "active", "ok"


@router.post("/checks", status_code=status.HTTP_201_CREATED)
def create_check(payload: CheckCreate, user: dict = Depends(current_user)) -> dict:
    from app.core.config import settings

    with connect() as connection:
        existing = connection.execute(
            "SELECT id FROM gate_checks WHERE client_check_id = ?",
            (payload.client_check_id,),
        ).fetchone()
        if existing is not None:
            row = _check_row(connection, existing["id"])
            if not _actor_can_access(user, row):
                raise HTTPException(status_code=409, detail="client_check_id in use")
            return _serialize(connection, row)

        plate = normalize_plate(payload.plate_number or "")
        vehicle = None
        if plate is None:
            registration_status, reason_code = "invalid", "plate_invalid"
        else:
            vehicle, registration_status, reason_code = _lookup_vehicle(
                connection, plate
            )

        recommendation, policy_reason = evaluate_recommendation(
            plate_valid=plate is not None,
            registration_status=registration_status,
            registration_reason=reason_code,
            face_status="not_checked",
            model_validated=settings.face_model_validated,
        )
        check_id = str(uuid4())
        connection.execute(
            """INSERT INTO gate_checks
                   (id, client_check_id, gate_id, operator_id, plate_submitted,
                    plate_normalized, ocr_confidence, vehicle_id, person_id,
                    registration_status, recommendation, reason_code,
                    match_threshold)
               VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)""",
            (
                check_id,
                payload.client_check_id,
                payload.gate_id,
                user["id"],
                payload.plate_number,
                plate,
                payload.ocr_confidence,
                vehicle["vehicle_id"] if vehicle else None,
                vehicle["person_id"] if vehicle else None,
                registration_status,
                recommendation,
                reason_code if recommendation == REVIEW and reason_code != "ok" else policy_reason,
                settings.face_match_threshold,
            ),
        )
        row = _check_row(connection, check_id)
        return _serialize(connection, row)


@router.post("/checks/{check_id}/face-match")
def match_face(
    check_id: str, payload: FaceMatchRequest, user: dict = Depends(current_user)
) -> dict:
    from app.core.config import settings

    try:
        probe = decode_embedding(encode_embedding(payload.embedding))
    except InvalidEmbedding as error:
        raise HTTPException(status_code=422, detail=str(error))

    with connect() as connection:
        row = _check_row(connection, check_id)
        if not _actor_can_access(user, row):
            raise HTTPException(status_code=403, detail="Check belongs to another user")
        if row["person_id"] is None:
            raise HTTPException(
                status_code=409,
                detail="Check has no registered owner to compare against",
            )

        templates = connection.execute(
            """SELECT id, embedding, model_version, preprocessing_version
               FROM face_templates
               WHERE person_id = ? AND is_active = 1 AND dimensions = 512""",
            (row["person_id"],),
        ).fetchall()
        if not templates:
            face_status, face_reason = "no_template", "face_template_missing"
            best_similarity = None
            best_template_id = None
        else:
            compatible = [
                template
                for template in templates
                if template["model_version"] == payload.model_version
                and template["preprocessing_version"] == payload.preprocessing_version
            ]
            if not compatible:
                face_status, face_reason = (
                    "no_compatible_template",
                    "face_template_version_mismatch",
                )
                best_similarity = None
                best_template_id = None
            else:
                scored = [
                    (cosine_similarity(probe, decode_embedding(t["embedding"])), t)
                    for t in compatible
                ]
                best_similarity, best_template = max(scored, key=lambda item: item[0])
                best_template_id = best_template["id"]
                face_status = (
                    "match"
                    if best_similarity >= settings.face_match_threshold
                    else "no_match"
                )
                face_reason = "ok" if face_status == "match" else "face_no_match"

        recommendation, policy_reason = evaluate_recommendation(
            plate_valid=row["plate_normalized"] is not None,
            registration_status=row["registration_status"],
            registration_reason=row["reason_code"],
            face_status=face_status,
            model_validated=settings.face_model_validated,
        )
        if recommendation == REVIEW and face_reason != "ok":
            policy_reason = face_reason
        connection.execute(
            """UPDATE gate_checks
               SET face_status = ?, face_similarity = ?, face_template_id = ?,
                   model_version = ?, preprocessing_version = ?,
                   match_threshold = ?, recommendation = ?, reason_code = ?,
                   updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
               WHERE id = ?""",
            (
                face_status,
                best_similarity,
                best_template_id,
                payload.model_version,
                payload.preprocessing_version,
                settings.face_match_threshold,
                recommendation,
                policy_reason,
                check_id,
            ),
        )
        return _serialize(connection, _check_row(connection, check_id))


@router.post("/checks/{check_id}/decision")
def record_decision(
    check_id: str, payload: DecisionCreate, user: dict = Depends(current_user)
) -> dict:
    with connect() as connection:
        row = _check_row(connection, check_id)
        if not _actor_can_access(user, row):
            raise HTTPException(status_code=403, detail="Check belongs to another user")

        existing = connection.execute(
            "SELECT decision, reason FROM gate_decisions WHERE check_id = ?",
            (check_id,),
        ).fetchone()
        if existing is not None:
            if existing["decision"] == payload.decision:
                return {
                    "check_id": check_id,
                    "manual_decision": existing["decision"],
                    "manual_decision_reason": existing["reason"],
                }
            raise HTTPException(
                status_code=409, detail="A different decision was already recorded"
            )

        reason = payload.reason.strip()
        if payload.decision == "allow" and row["recommendation"] != ALLOW and not reason:
            raise HTTPException(
                status_code=422,
                detail={
                    "code": "review_reason_required",
                    "message": "Alasan tinjau wajib diisi untuk mengizinkan kondisi ini",
                },
            )

        try:
            connection.execute(
                """INSERT INTO gate_decisions (id, check_id, operator_id, decision, reason)
                   VALUES (?, ?, ?, ?, ?)""",
                (str(uuid4()), check_id, user["id"], payload.decision, reason),
            )
        except sqlite3.IntegrityError:
            raise HTTPException(
                status_code=409, detail="A decision was already recorded"
            )
        audit.record(
            connection,
            user,
            "check.decision",
            "check",
            check_id,
            {"decision": payload.decision},
        )
        return {
            "check_id": check_id,
            "manual_decision": payload.decision,
            "manual_decision_reason": reason,
        }


@router.get("/checks/{check_id}")
def read_check(check_id: str, user: dict = Depends(current_user)) -> dict:
    with connect() as connection:
        row = _check_row(connection, check_id)
        if not _actor_can_access(user, row):
            raise HTTPException(status_code=403, detail="Check belongs to another user")
        return _serialize(connection, row)