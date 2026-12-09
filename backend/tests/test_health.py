import tempfile
import unittest
from dataclasses import replace
from pathlib import Path

from fastapi.testclient import TestClient

import app.core.config as config
from app.core.database import initialize_database
from app.main import app


class HealthTests(unittest.TestCase):
    def setUp(self) -> None:
        self.original_settings = config.settings
        self.temp_dir = tempfile.TemporaryDirectory()
        config.settings = replace(
            config.settings,
            database_path=Path(self.temp_dir.name) / "health.db",
            jwt_secret_key="test-signing-secret-with-at-least-32-chars",
            bootstrap_admin_username="",
            bootstrap_admin_password="",
        )
        initialize_database(config.settings.database_path)
        self.client = TestClient(app)
        self.client.__enter__()

    def tearDown(self) -> None:
        self.client.__exit__(None, None, None)
        config.settings = self.original_settings
        self.temp_dir.cleanup()

    def test_health_ok(self) -> None:
        response = self.client.get("/api/v1/health")
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json(), {"status": "ok", "database": "ok"})

    def test_root_health_is_not_exposed(self) -> None:
        response = self.client.get("/health")
        self.assertEqual(response.status_code, 404)


if __name__ == "__main__":
    unittest.main()