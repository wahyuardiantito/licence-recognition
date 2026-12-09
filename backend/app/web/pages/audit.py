"""Audit log page for the server-rendered admin."""

from __future__ import annotations

from fastapi import APIRouter, Request
from fastapi.responses import HTMLResponse

from app.core.database import connect
from app.services import audit
from app.web.pages.common import guard, render


router = APIRouter()


@router.get("/admin/audit", response_class=HTMLResponse)
def audit_page(
    request: Request,
    action: str = "",
    actor_id: str = "",
    entity_type: str = "",
):
    session = guard(request)
    if not isinstance(session, tuple):
        return session
    with connect() as connection:
        logs = audit.list_logs(
            connection,
            action=action.strip(),
            actor_id=actor_id.strip(),
            entity_type=entity_type.strip(),
            limit=200,
        )
    return render(
        request,
        "audit.html",
        session,
        active="audit",
        logs=logs,
        filters={
            "action": action,
            "actor_id": actor_id,
            "entity_type": entity_type,
        },
    )