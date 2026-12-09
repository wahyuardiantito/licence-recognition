"""Environment-backed configuration for local development."""

from __future__ import annotations

import os
from dataclasses import dataclass
from pathlib import Path


BACKEND_ROOT = Path(__file__).resolve().parents[2]


def _load_dotenv(path: Path) -> None:
    """Load simple KEY=VALUE entries without overriding process environment."""
    if not path.is_file():
        return
    for raw_line in path.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        os.environ.setdefault(key.strip(), value.strip().strip("\"'"))


@dataclass(frozen=True)
class Settings:
    host: str
    port: int
    database_path: Path
    jwt_secret_key: str
    jwt_access_token_minutes: int
    bootstrap_admin_username: str
    bootstrap_admin_password: str
    bootstrap_admin_display_name: str
    face_match_threshold: float
    face_model_validated: bool

    def resolved_database_path(self) -> Path:
        path = self.database_path
        return path if path.is_absolute() else BACKEND_ROOT / path


def load_settings() -> Settings:
    _load_dotenv(BACKEND_ROOT / ".env")
    return Settings(
        host=os.getenv("BACKEND_HOST", "0.0.0.0"),
        port=int(os.getenv("BACKEND_PORT", "8000")),
        database_path=Path(os.getenv("DATABASE_PATH", "data/system.db")),
        jwt_secret_key=os.getenv("JWT_SECRET_KEY", ""),
        jwt_access_token_minutes=int(os.getenv("JWT_ACCESS_TOKEN_MINUTES", "60")),
        bootstrap_admin_username=os.getenv("BOOTSTRAP_ADMIN_USERNAME", "").strip(),
        bootstrap_admin_password=os.getenv("BOOTSTRAP_ADMIN_PASSWORD", ""),
        bootstrap_admin_display_name=os.getenv(
            "BOOTSTRAP_ADMIN_DISPLAY_NAME", "Administrator"
        ).strip(),
        face_match_threshold=float(os.getenv("FACE_MATCH_THRESHOLD", "0.70")),
        face_model_validated=os.getenv("FACE_MODEL_VALIDATED", "true").lower()
        in {"1", "true", "yes"},
    )


settings = load_settings()
