"""Server-rendered admin web UI.

Page implementations live in :mod:`app.web.pages`; this module only
assembles their routers so route registration stays in one place.
"""

from __future__ import annotations

from fastapi import APIRouter

from app.web.pages import audit, auth, checks, dashboard, operators, persons, vehicles
from app.web.pages.common import redirect


router = APIRouter(include_in_schema=False)


@router.get("/")
def root():
    """Send visitors to the admin UI instead of a bare 404."""
    return redirect("/admin")


for page in (auth, dashboard, persons, vehicles, operators, checks, audit):
    router.include_router(page.router)