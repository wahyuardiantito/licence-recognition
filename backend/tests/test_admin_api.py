import json
import tempfile
import unittest
from dataclasses import replace
from pathlib import Path
from uuid import uuid4

from fastapi.testclient import TestClient

import app.core.config as config
from app.core.database import connect, initialize_database
from app.core.security import hash_password
from app.main import app


class AdminApiTests(unittest.TestCase):
    def setUp(self) -> None:
        self.original_settings = config.settings
        self.temp_dir = tempfile.TemporaryDirectory()
        self.database_path = Path(self.temp_dir.name) / "admin.db"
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
                   VALUES (?, ?, ?, ?, 'registry_admin')""",
                (
                    str(uuid4()),
                    "admin",
                    hash_password("admin-password-long"),
                    "Admin Uji",
                ),
            )
            connection.execute(
                """INSERT INTO users (id, username, password_hash, display_name, role)
                   VALUES (?, ?, ?, ?, 'operator')""",
                (
                    str(uuid4()),
                    "operator",
                    hash_password("operator-password-long"),
                    "Operator Uji",
                ),
            )
        self.client = TestClient(app)
        self.client.__enter__()
        self.admin_headers = self.headers("admin", "admin-password-long")
        self.operator_headers = self.headers("operator", "operator-password-long")

    def tearDown(self) -> None:
        self.client.__exit__(None, None, None)
        config.settings = self.original_settings
        self.temp_dir.cleanup()

    def headers(self, username: str, password: str) -> dict:
        response = self.client.post(
            "/api/v1/auth/token",
            json={"username": username, "password": password},
        )
        self.assertEqual(response.status_code, 200, response.text)
        return {"Authorization": f"Bearer {response.json()['access_token']}"}

    def test_stats_checks_and_audit_log_share_admin_actions(self) -> None:
        person_response = self.client.post(
            "/api/v1/admin/persons",
            json={"campus_reference": "NIM-100", "display_name": "Pemilik Audit"},
            headers=self.admin_headers,
        )
        self.assertEqual(person_response.status_code, 201, person_response.text)
        person = person_response.json()

        vehicle_response = self.client.post(
            "/api/v1/admin/vehicles",
            json={"plate_number": "b100aud", "owner_id": person["id"]},
            headers=self.admin_headers,
        )
        self.assertEqual(vehicle_response.status_code, 201, vehicle_response.text)
        vehicle = vehicle_response.json()
        self.assertEqual(vehicle["plate_normalized"], "B 100 AUD")

        stats = self.client.get("/api/v1/admin/stats", headers=self.admin_headers)
        self.assertEqual(stats.status_code, 200, stats.text)
        self.assertEqual(stats.json()["stats"]["persons"], 1)
        self.assertEqual(stats.json()["stats"]["vehicles"], 1)
        self.assertEqual(stats.json()["stats"]["operators"], 1)

        with connect(self.database_path) as connection:
            operator_id = connection.execute(
                "SELECT id FROM users WHERE username = 'operator'"
            ).fetchone()["id"]
            check_id = str(uuid4())
            connection.execute(
                """INSERT INTO gate_checks
                       (id, client_check_id, gate_id, operator_id, plate_submitted,
                        plate_normalized, vehicle_id, person_id, registration_status,
                        face_status, recommendation, reason_code)
                   VALUES (?, ?, 'GATE-1', ?, 'B 100 AUD', 'B 100 AUD', ?, ?,
                           'active', 'match', 'allow', 'ok')""",
                (check_id, str(uuid4()), operator_id, vehicle["id"], person["id"]),
            )

        checks = self.client.get(
            "/api/v1/admin/checks",
            params={"plate": "b100aud", "recommendation": "allow"},
            headers=self.admin_headers,
        )
        self.assertEqual(checks.status_code, 200, checks.text)
        self.assertEqual(len(checks.json()), 1)
        self.assertEqual(checks.json()[0]["id"], check_id)

        detail = self.client.get(
            f"/api/v1/admin/checks/{check_id}", headers=self.admin_headers
        )
        self.assertEqual(detail.status_code, 200, detail.text)
        self.assertEqual(detail.json()["owner_name"], "Pemilik Audit")
        self.assertIsNone(detail.json()["decision"])

        logs = self.client.get(
            "/api/v1/admin/audit-logs", headers=self.admin_headers
        )
        self.assertEqual(logs.status_code, 200, logs.text)
        actions = [entry["action"] for entry in logs.json()]
        self.assertIn("auth.admin_login", actions)
        self.assertIn("person.create", actions)
        self.assertIn("vehicle.create", actions)
        for entry in logs.json():
            json.loads(entry["metadata"])
            self.assertNotIn("password", entry["metadata"])
            self.assertNotIn("embedding", entry["metadata"])

        filtered = self.client.get(
            "/api/v1/admin/audit-logs",
            params={"action": "person.create", "entity_type": "person"},
            headers=self.admin_headers,
        )
        self.assertEqual(len(filtered.json()), 1)
        self.assertEqual(filtered.json()[0]["actor_username"], "admin")

    def test_operator_cannot_use_admin_endpoints(self) -> None:
        for path in (
            "/api/v1/admin/stats",
            "/api/v1/admin/checks",
            "/api/v1/admin/audit-logs",
        ):
            response = self.client.get(path, headers=self.operator_headers)
            self.assertEqual(response.status_code, 403, path)


if __name__ == "__main__":
    unittest.main()