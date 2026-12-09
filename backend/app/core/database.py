"""SQLite connection and initial schema management."""

from __future__ import annotations

import sqlite3
from contextlib import contextmanager
from pathlib import Path
from typing import Iterator

from app.core.plates import normalize_plate


@contextmanager
def connect(database_path: Path | None = None) -> Iterator[sqlite3.Connection]:
    if database_path is None:
        from app.core.config import settings

        path = settings.resolved_database_path()
    else:
        path = database_path
    if path is not None:
        path.parent.mkdir(parents=True, exist_ok=True)
    connection = sqlite3.connect(
        str(path) if path is not None else ":memory:", timeout=10
    )
    connection.row_factory = sqlite3.Row
    connection.execute("PRAGMA foreign_keys = ON")
    try:
        with connection:
            yield connection
    finally:
        connection.close()


def initialize_database(database_path: Path | None = None) -> None:
    """Create migration bookkeeping and apply the registration schema."""
    with connect(database_path) as connection:
        connection.execute("PRAGMA journal_mode = WAL")
        connection.execute(
            """
            CREATE TABLE IF NOT EXISTS schema_migrations (
                version INTEGER PRIMARY KEY,
                applied_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
            )
            """
        )
        connection.execute(
            """
            CREATE TABLE IF NOT EXISTS users (
                id TEXT PRIMARY KEY,
                username TEXT NOT NULL COLLATE NOCASE UNIQUE,
                password_hash TEXT NOT NULL,
                display_name TEXT NOT NULL,
                role TEXT NOT NULL CHECK (role IN ('registry_admin', 'operator')),
                is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1)),
                created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
                updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
            )
            """
        )
        connection.execute(
            """
            CREATE TABLE IF NOT EXISTS persons (
                id TEXT PRIMARY KEY,
                campus_reference TEXT NOT NULL COLLATE NOCASE UNIQUE,
                display_name TEXT NOT NULL,
                status TEXT NOT NULL DEFAULT 'active'
                    CHECK (status IN ('active', 'inactive')),
                created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
                updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
            )
            """
        )
        connection.execute(
            """
            CREATE TABLE IF NOT EXISTS vehicles (
                id TEXT PRIMARY KEY,
                plate_normalized TEXT NOT NULL UNIQUE,
                vehicle_type TEXT,
                vehicle_model TEXT,
                owner_id TEXT NOT NULL REFERENCES persons(id),
                registration_status TEXT NOT NULL DEFAULT 'active'
                    CHECK (registration_status IN ('active', 'inactive')),
                created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
                updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
            )
            """
        )
        connection.execute(
            "CREATE INDEX IF NOT EXISTS vehicles_owner_id_idx ON vehicles(owner_id)"
        )
        connection.execute(
            """
            CREATE TABLE IF NOT EXISTS face_templates (
                id TEXT PRIMARY KEY,
                person_id TEXT NOT NULL REFERENCES persons(id),
                embedding BLOB NOT NULL,
                dimensions INTEGER NOT NULL CHECK (dimensions = 512),
                model_version TEXT NOT NULL,
                preprocessing_version TEXT NOT NULL,
                is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1)),
                consent_at TEXT NOT NULL,
                created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
                deactivated_at TEXT
            )
            """
        )
        connection.execute(
            "CREATE INDEX IF NOT EXISTS face_templates_person_id_idx "
            "ON face_templates(person_id)"
        )
        connection.execute(
            """
            CREATE TABLE IF NOT EXISTS gate_checks (
                id TEXT PRIMARY KEY,
                client_check_id TEXT NOT NULL UNIQUE,
                gate_id TEXT NOT NULL,
                operator_id TEXT NOT NULL REFERENCES users(id),
                plate_submitted TEXT,
                plate_normalized TEXT,
                ocr_confidence REAL,
                vehicle_id TEXT REFERENCES vehicles(id),
                person_id TEXT REFERENCES persons(id),
                registration_status TEXT NOT NULL,
                face_status TEXT NOT NULL DEFAULT 'not_checked',
                face_similarity REAL,
                face_template_id TEXT REFERENCES face_templates(id),
                model_version TEXT,
                preprocessing_version TEXT,
                match_threshold REAL,
                recommendation TEXT NOT NULL,
                reason_code TEXT NOT NULL,
                created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
                updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
            )
            """
        )
        connection.execute(
            """
            CREATE TABLE IF NOT EXISTS gate_decisions (
                id TEXT PRIMARY KEY,
                check_id TEXT NOT NULL UNIQUE REFERENCES gate_checks(id),
                operator_id TEXT NOT NULL REFERENCES users(id),
                decision TEXT NOT NULL CHECK (decision IN ('allow', 'review')),
                reason TEXT NOT NULL DEFAULT '',
                created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
            )
            """
        )
        connection.execute("INSERT OR IGNORE INTO schema_migrations (version) VALUES (2)")
        connection.execute("INSERT OR IGNORE INTO schema_migrations (version) VALUES (3)")
        connection.execute("INSERT OR IGNORE INTO schema_migrations (version) VALUES (4)")
        connection.execute("INSERT OR IGNORE INTO schema_migrations (version) VALUES (5)")
        connection.execute(
            """
            CREATE TABLE IF NOT EXISTS audit_logs (
                id TEXT PRIMARY KEY,
                actor_user_id TEXT REFERENCES users(id),
                actor_username TEXT NOT NULL,
                action TEXT NOT NULL,
                entity_type TEXT NOT NULL,
                entity_id TEXT,
                metadata TEXT NOT NULL DEFAULT '{}',
                created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
            )
            """
        )
        connection.execute(
            "CREATE INDEX IF NOT EXISTS audit_logs_created_at_idx "
            "ON audit_logs(created_at DESC)"
        )
        connection.execute(
            "CREATE INDEX IF NOT EXISTS audit_logs_actor_idx "
            "ON audit_logs(actor_user_id)"
        )
        connection.execute("INSERT OR IGNORE INTO schema_migrations (version) VALUES (6)")


def check_database(database_path: Path | None = None) -> bool:
    try:
        with connect(database_path) as connection:
            return connection.execute("SELECT 1").fetchone()[0] == 1
    except sqlite3.Error:
        return False
