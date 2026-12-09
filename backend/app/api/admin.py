"""Administrative read models for the mobile app."""

from __future__ import annotations

from fastapi import APIRouter, Depends, HTTPException

from app.api.deps import require_admin
from app.core.database import connect
from app.services import checks as check_service


router = APIRouter(prefix="/admin", tags=["admin"])


@router.get("/stats")
def stats(_: dict = Depends(require_admin)) -> dict:
    with connect() as connection:
        return {
            "stats": check_service.summary(connection),
            "recent_checks": check_service.recent_checks(connection, limit=25),
        }


@router.get("/checks")
def list_checks(
    plate: str = "",
    recommendation: str = "",
    decision: str = "",
    limit: int = 100,
    offset: int = 0,
    _: dict = Depends(require_admin),
) -> list[dict]:
    with connect() as connection:
        return check_service.list_checks(
            connection,
            plate=plate,
            recommendation=recommendation,
            decision=decision,
            limit=max(1, min(limit, 200)),
            offset=max(0, offset),
        )


@router.get("/checks/{check_id}")
def read_check(check_id: str, _: dict = Depends(require_admin)) -> dict:
    with connect() as connection:
        check = check_service.get_check(connection, check_id)
    if check is None:
        raise HTTPException(status_code=404, detail="Check not found")
    return check


@router.get("/audit-logs")
def audit_logs(
    action: str = "",
    actor_id: str = "",
    entity_type: str = "",
    limit: int = 100,
    offset: int = 0,
    _: dict = Depends(require_admin),
) -> list[dict]:
    with connect() as connection:
        return check_service.audit_logs(
            connection,
            action=action,
            actor_id=actor_id,
            entity_type=entity_type,
            limit=max(1, min(limit, 200)),
            offset=max(0, offset),
        )