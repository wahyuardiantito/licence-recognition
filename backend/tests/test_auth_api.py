import tempfile
import unittest
from dataclasses import replace
from pathlib import Path
from unittest.mock import patch
from uuid import uuid4

from fastapi.testclient import TestClient

import app.core.config as config
from app.core.database import connect, initialize_database
from app.core.security import hash_password
from app.main import app


class AuthApiTests(unittest.TestCase):
    def setUp(self) -> None:
        self.original_settings = config.settings
        self.temp_dir = tempfile.TemporaryDirectory()
        self.database_path = Path(self.temp_dir.name) / "auth.db"
        config.settings = replace(
            config.settings,
            database_path=self.database_path,
            jwt_secret_key="test-signing-secret-with-at-least-32-chars",
            bootstrap_admin_username="",
            bootstrap_admin_password="",
        )
        initialize_database(self.database_path)
        with connect(self.database_path) as connection:
            connection.execute(
                """INSERT INTO users (id, username, password_hash, display_name, role)
                   VALUES (?, ?, ?, ?, ?)""",
                (
                    str(uuid4()),
                    "testadmin",
                    hash_password("test-admin-password-long"),
                    "Test Admin",
                    "registry_admin",
                ),
            )
            connection.execute(
                """INSERT INTO users (id, username, password_hash, display_name, role)
                   VALUES (?, ?, ?, ?, ?)""",
                (
                    str(uuid4()),
                    "testoperator",
                    hash_password("test-operator-password-long"),
                    "Test Operator",
                    "operator",
                ),
            )
        self.client = TestClient(app)
        self.client.__enter__()

    def tearDown(self) -> None:
        self.client.__exit__(None, None, None)
        config.settings = self.original_settings
        self.temp_dir.cleanup()

    def login(self, username: str, password: str) -> str:
        response = self.client.post(
            "/api/v1/auth/token", json={"username": username, "password": password}
        )
        self.assertEqual(response.status_code, 200, response.text)
        return response.json()["access_token"]

    def test_login_and_current_user(self) -> None:
        token = self.login("testadmin", "test-admin-password-long")
        response = self.client.get(
            "/api/v1/auth/me", headers={"Authorization": f"Bearer {token}"}
        )
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()["role"], "registry_admin")

    def test_bad_password_and_missing_token_are_rejected(self) -> None:
        bad_login = self.client.post(
            "/api/v1/auth/token",
            json={"username": "testadmin", "password": "wrong-password"},
        )
        no_token = self.client.get("/api/v1/auth/me")
        self.assertEqual(bad_login.status_code, 401)
        self.assertEqual(no_token.status_code, 401)

    def test_admin_can_create_operator_but_operator_cannot(self) -> None:
        admin_token = self.login("testadmin", "test-admin-password-long")
        payload = {
            "username": "new.operator",
            "password": "new-operator-password-long",
            "display_name": "New Operator",
        }
        created = self.client.post(
            "/api/v1/auth/admin/operators",
            json=payload,
            headers={"Authorization": f"Bearer {admin_token}"},
        )
        self.assertEqual(created.status_code, 201, created.text)
        self.assertEqual(created.json()["role"], "operator")

        operator_token = self.login("testoperator", "test-operator-password-long")
        forbidden = self.client.get(
            "/api/v1/auth/admin/operators",
            headers={"Authorization": f"Bearer {operator_token}"},
        )
        self.assertEqual(forbidden.status_code, 403)


if __name__ == "__main__":
    unittest.main()
