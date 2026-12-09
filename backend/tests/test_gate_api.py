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


MODEL = "facenet-512-v1"
PREPROCESSING = "prewhiten-v1"
EMBEDDING = [0.0] * 511 + [1.0]


class GateApiTests(unittest.TestCase):
    def setUp(self) -> None:
        self.original_settings = config.settings
        self.temp_dir = tempfile.TemporaryDirectory()
        self.database_path = Path(self.temp_dir.name) / "gate.db"
        config.settings = replace(
            config.settings,
            database_path=self.database_path,
            jwt_secret_key="test-signing-secret-with-at-least-32-chars",
            bootstrap_admin_username="",
            bootstrap_admin_password="",
            face_match_threshold=0.70,
            face_model_validated=True,
        )
        initialize_database(self.database_path)
        with connect(self.database_path) as connection:
            connection.execute(
                """INSERT INTO users (id, username, password_hash, display_name, role)
                   VALUES (?, ?, ?, ?, 'registry_admin')""",
                (
                    str(uuid4()),
                    "testadmin",
                    hash_password("test-admin-password-long"),
                    "Test Admin",
                ),
            )
            connection.execute(
                """INSERT INTO users (id, username, password_hash, display_name, role)
                   VALUES (?, ?, ?, ?, 'operator')""",
                (
                    str(uuid4()),
                    "testoperator",
                    hash_password("test-operator-password-long"),
                    "Test Operator",
                ),
            )
        self.client = TestClient(app)
        self.client.__enter__()
        self.admin_headers = self.auth_headers(
            "testadmin", "test-admin-password-long"
        )
        self.operator_headers = self.auth_headers(
            "testoperator", "test-operator-password-long"
        )
        person = self.client.post(
            "/api/v1/admin/persons",
            json={"campus_reference": "NIM-999", "display_name": "Pemilik Gerbang"},
            headers=self.admin_headers,
        ).json()
        self.person_id = person["id"]
        vehicle = self.client.post(
            "/api/v1/admin/vehicles",
            json={"plate_number": "B 1234 XYZ", "owner_id": self.person_id},
            headers=self.admin_headers,
        ).json()
        self.vehicle_id = vehicle["id"]

    def tearDown(self) -> None:
        self.client.__exit__(None, None, None)
        config.settings = self.original_settings
        self.temp_dir.cleanup()

    def auth_headers(self, username: str, password: str) -> dict:
        token = self.client.post(
            "/api/v1/auth/token", json={"username": username, "password": password}
        ).json()["access_token"]
        return {"Authorization": f"Bearer {token}"}

    def seed_template(self, embedding: list[float] = EMBEDDING) -> None:
        response = self.client.post(
            f"/api/v1/admin/persons/{self.person_id}/face-templates",
            json={
                "embedding": embedding,
                "model_version": MODEL,
                "preprocessing_version": PREPROCESSING,
                "consent_confirmed": True,
            },
            headers=self.admin_headers,
        )
        self.assertEqual(response.status_code, 201, response.text)

    def create_check(self, plate: str = "B 1234 XYZ") -> dict:
        response = self.client.post(
            "/api/v1/gate/checks",
            json={
                "client_check_id": str(uuid4()),
                "gate_id": "GATE-DEMO-01",
                "plate_number": plate,
                "ocr_confidence": 0.91,
            },
            headers=self.operator_headers,
        )
        self.assertEqual(response.status_code, 201, response.text)
        return response.json()

    def match(self, check_id: str, embedding: list[float] = EMBEDDING) -> dict:
        response = self.client.post(
            f"/api/v1/gate/checks/{check_id}/face-match",
            json={
                "embedding": embedding,
                "model_version": MODEL,
                "preprocessing_version": PREPROCESSING,
            },
            headers=self.operator_headers,
        )
        self.assertEqual(response.status_code, 200, response.text)
        return response.json()

    def test_registered_plate_starts_as_review_before_face_match(self) -> None:
        result = self.create_check()
        self.assertEqual(result["registration_status"], "active")
        self.assertEqual(result["owner_name"], "Pemilik Gerbang")
        self.assertEqual(result["recommendation"], "review")
        self.assertEqual(result["reason_code"], "face_not_checked")

    def test_face_match_produces_allow_and_plate_aliases(self) -> None:
        self.seed_template()
        check = self.create_check("b1234xyz")
        result = self.match(check["check_id"])
        self.assertEqual(result["recommendation"], "allow")
        self.assertEqual(result["face_match_status"], "match")
        self.assertGreaterEqual(result["face_similarity"], 0.70)
        self.assertEqual(result["plate_normalized"], "B 1234 XYZ")
        self.assertEqual(result["overall_status"], "match")

    def test_face_mismatch_requires_review_and_reason_for_allow(self) -> None:
        self.seed_template([1.0] + [0.0] * 511)
        check = self.create_check()
        result = self.match(check["check_id"])
        self.assertEqual(result["recommendation"], "review")
        self.assertEqual(result["face_match_status"], "no_match")

        blocked = self.client.post(
            f"/api/v1/gate/checks/{check['check_id']}/decision",
            json={"decision": "allow", "reason": ""},
            headers=self.operator_headers,
        )
        self.assertEqual(blocked.status_code, 422)
        self.assertEqual(blocked.json()["detail"]["code"], "review_reason_required")

        allowed = self.client.post(
            f"/api/v1/gate/checks/{check['check_id']}/decision",
            json={"decision": "allow", "reason": "Peminjam kendaraan terverifikasi"},
            headers=self.operator_headers,
        )
        self.assertEqual(allowed.status_code, 200, allowed.text)
        self.assertEqual(allowed.json()["manual_decision"], "allow")

    def test_allow_recommendation_does_not_require_reason(self) -> None:
        self.seed_template()
        check = self.create_check()
        self.match(check["check_id"])
        response = self.client.post(
            f"/api/v1/gate/checks/{check['check_id']}/decision",
            json={"decision": "allow", "reason": ""},
            headers=self.operator_headers,
        )
        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual(response.json()["manual_decision_reason"], "")

    def test_unknown_plate_and_missing_template(self) -> None:
        unknown = self.create_check("D 9999 ZZ")
        self.assertEqual(unknown["registration_status"], "not_registered")
        self.assertEqual(unknown["recommendation"], "review")

        no_template = self.create_check()
        result = self.match(no_template["check_id"])
        self.assertEqual(result["face_match_status"], "no_template")
        self.assertEqual(result["reason_code"], "face_template_missing")

        missing_owner_check = self.client.post(
            f"/api/v1/gate/checks/{no_template['check_id']}/face-match",
            json={
                "embedding": EMBEDDING,
                "model_version": MODEL,
                "preprocessing_version": PREPROCESSING,
            },
            headers=self.operator_headers,
        )
        self.assertEqual(missing_owner_check.status_code, 200)

    def test_inactive_vehicle_and_model_validation_controls(self) -> None:
        self.client.patch(
            f"/api/v1/admin/vehicles/{self.vehicle_id}",
            json={"registration_status": "inactive"},
            headers=self.admin_headers,
        )
        check = self.create_check()
        self.assertEqual(check["registration_status"], "inactive")
        self.assertEqual(check["reason_code"], "vehicle_inactive")

        config.settings = replace(config.settings, face_model_validated=False)
        self.seed_template()
        active_vehicle = self.client.post(
            "/api/v1/admin/vehicles",
            json={"plate_number": "BK 55 Q", "owner_id": self.person_id},
            headers=self.admin_headers,
        ).json()
        self.assertEqual(active_vehicle["registration_status"], "active")
        second = self.create_check("BK 55 Q")
        matched = self.match(second["check_id"])
        self.assertEqual(matched["face_match_status"], "match")
        self.assertEqual(matched["recommendation"], "review")
        self.assertEqual(matched["reason_code"], "face_model_unvalidated")

    def test_duplicate_client_check_and_operator_isolation(self) -> None:
        payload = {
            "client_check_id": "same-client-id",
            "gate_id": "GATE-DEMO-01",
            "plate_number": "B 1234 XYZ",
        }
        first = self.client.post(
            "/api/v1/gate/checks", json=payload, headers=self.operator_headers
        )
        second = self.client.post(
            "/api/v1/gate/checks", json=payload, headers=self.operator_headers
        )
        self.assertEqual(first.status_code, 201)
        self.assertEqual(second.status_code, 201)
        self.assertEqual(first.json()["check_id"], second.json()["check_id"])

        other = self.client.get(
            f"/api/v1/gate/checks/{first.json()['check_id']}",
            headers=self.admin_headers,
        )
        self.assertEqual(other.status_code, 200)


if __name__ == "__main__":
    unittest.main()