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


class RegistrationApiTests(unittest.TestCase):
    def setUp(self) -> None:
        self.original_settings = config.settings
        self.temp_dir = tempfile.TemporaryDirectory()
        self.database_path = Path(self.temp_dir.name) / "registration.db"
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
                    "testadmin",
                    hash_password("test-admin-password-long"),
                    "Test Admin",
                ),
            )
        self.client = TestClient(app)
        self.client.__enter__()
        token = self.client.post(
            "/api/v1/auth/token",
            json={"username": "testadmin", "password": "test-admin-password-long"},
        ).json()["access_token"]
        self.headers = {"Authorization": f"Bearer {token}"}

    def tearDown(self) -> None:
        self.client.__exit__(None, None, None)
        config.settings = self.original_settings
        self.temp_dir.cleanup()

    def create_person(self, reference: str = "NIM-001") -> dict:
        response = self.client.post(
            "/api/v1/admin/persons",
            json={"campus_reference": reference, "display_name": "Pemilik Uji"},
            headers=self.headers,
        )
        self.assertEqual(response.status_code, 201, response.text)
        return response.json()

    def create_vehicle(self, owner_id: str, plate: str = "B 1234 XYZ") -> dict:
        response = self.client.post(
            "/api/v1/admin/vehicles",
            json={
                "plate_number": plate,
                "owner_id": owner_id,
                "vehicle_type": "Motor",
                "vehicle_model": "Vario",
            },
            headers=self.headers,
        )
        self.assertEqual(response.status_code, 201, response.text)
        return response.json()

    def test_create_and_update_person(self) -> None:
        person = self.create_person()
        self.assertEqual(person["status"], "active")

        updated = self.client.patch(
            f"/api/v1/admin/persons/{person['id']}",
            json={"display_name": "Nama Baru"},
            headers=self.headers,
        )
        self.assertEqual(updated.status_code, 200, updated.text)
        self.assertEqual(updated.json()["display_name"], "Nama Baru")

    def test_duplicate_campus_reference_is_rejected(self) -> None:
        self.create_person()
        duplicate = self.client.post(
            "/api/v1/admin/persons",
            json={"campus_reference": "NIM-001", "display_name": "Orang Lain"},
            headers=self.headers,
        )
        self.assertEqual(duplicate.status_code, 409)

    def test_vehicle_normalizes_plate_and_requires_existing_owner(self) -> None:
        person = self.create_person()
        vehicle = self.create_vehicle(person["id"], "b1234xyz")
        self.assertEqual(vehicle["plate_normalized"], "B 1234 XYZ")
        self.assertEqual(vehicle["owner_id"], person["id"])
        self.assertEqual(vehicle["owner_name"], "Pemilik Uji")

        missing_owner = self.client.post(
            "/api/v1/admin/vehicles",
            json={"plate_number": "D 77 AA", "owner_id": str(uuid4())},
            headers=self.headers,
        )
        self.assertEqual(missing_owner.status_code, 404)

    def test_duplicate_plate_and_invalid_plate_are_rejected(self) -> None:
        person = self.create_person()
        self.create_vehicle(person["id"])
        duplicate = self.client.post(
            "/api/v1/admin/vehicles",
            json={"plate_number": "B1234XYZ", "owner_id": person["id"]},
            headers=self.headers,
        )
        invalid = self.client.post(
            "/api/v1/admin/vehicles",
            json={"plate_number": "kendaraan", "owner_id": person["id"]},
            headers=self.headers,
        )
        self.assertEqual(duplicate.status_code, 409)
        self.assertEqual(invalid.status_code, 422)

    def test_operator_cannot_access_registration_admin(self) -> None:
        with connect(self.database_path) as connection:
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
        token = self.client.post(
            "/api/v1/auth/token",
            json={
                "username": "testoperator",
                "password": "test-operator-password-long",
            },
        ).json()["access_token"]
        response = self.client.get(
            "/api/v1/admin/persons",
            headers={"Authorization": f"Bearer {token}"},
        )
        self.assertEqual(response.status_code, 403)


if __name__ == "__main__":
    unittest.main()