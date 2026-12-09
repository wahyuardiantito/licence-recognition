from contextlib import asynccontextmanager
from pathlib import Path

from fastapi import FastAPI
from fastapi.staticfiles import StaticFiles

from app.api.admin import router as admin_router
from app.api.auth import bootstrap_admin
from app.api.auth import router as auth_router
from app.api.face_templates import router as face_templates_router
from app.api.gate import router as gate_router
from app.api.health import router as health_router
from app.api.registration import router as registration_router
from app.core.database import initialize_database
from app.web.routes import router as web_router


@asynccontextmanager
async def lifespan(_: FastAPI):
    from app.core.config import settings

    if len(settings.jwt_secret_key) < 32:
        raise RuntimeError("JWT_SECRET_KEY must be set to at least 32 characters.")
    if not 0 < settings.face_match_threshold < 1:
        raise RuntimeError("FACE_MATCH_THRESHOLD must be between 0 and 1 (exclusive).")
    initialize_database()
    bootstrap_admin()
    yield


app = FastAPI(
    title="Sistem Identifikasi Kendaraan API",
    version="0.1.0",
    description="Backend lokal untuk pengembangan sistem pemeriksaan gerbang.",
    lifespan=lifespan,
)
app.include_router(health_router, prefix="/api/v1")
app.include_router(auth_router, prefix="/api/v1")
app.include_router(registration_router, prefix="/api/v1")
app.include_router(face_templates_router, prefix="/api/v1")
app.include_router(admin_router, prefix="/api/v1")
app.include_router(gate_router, prefix="/api/v1")
app.mount(
    "/admin/static",
    StaticFiles(directory=str(Path(__file__).parent / "web" / "static")),
    name="admin-static",
)
app.include_router(web_router)


if __name__ == "__main__":
    import uvicorn

    from app.core.config import settings

    uvicorn.run("app.main:app", host=settings.host, port=settings.port, reload=True)