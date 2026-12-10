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

    def test_create_registration_with_vehicle_is_atomic(self) -> None:
        response = self.client.post(
            "/api/v1/admin/registrations",
            json={
                "campus_reference": "NIM-REG-1",
                "display_name": "Pemilik Satu Transaksi",
                "plate_number": "b1234xyz",
                "vehicle_type": "Motor",
                "vehicle_model": "Vario",
            },
            headers=self.headers,
        )
        self.assertEqual(response.status_code, 201, response.text)
        body = response.json()
        self.assertTrue(body["person"]["id"])
        self.assertEqual(len(body["vehicles"]), 1)
        self.assertEqual(body["vehicles"][0]["plate_normalized"], "B 1234 XYZ")
        self.assertEqual(body["vehicles"][0]["vehicle_model"], "Vario")

    def test_create_registration_without_vehicle(self) -> None:
        response = self.client.post(
            "/api/v1/admin/registrations",
            json={"campus_reference": "NIM-REG-2", "display_name": "Tanpa Kendaraan"},
            headers=self.headers,
        )
        self.assertEqual(response.status_code, 201, response.text)
        self.assertEqual(response.json()["vehicles"], [])

    def test_create_registration_rolls_back_on_duplicate_plate(self) -> None:
        person = self.create_person("NIM-REG-3")
        self.create_vehicle(person["id"])
        response = self.client.post(
            "/api/v1/admin/registrations",
            json={
                "campus_reference": "NIM-REG-4",
                "display_name": "Pemilik Batal",
                "plate_number": "B 1234 XYZ",
            },
            headers=self.headers,
        )
        self.assertEqual(response.status_code, 409, response.text)
        listed = self.client.get("/api/v1/admin/persons", headers=self.headers).json()
        self.assertNotIn("NIM-REG-4", [item["campus_reference"] for item in listed])

    def test_create_registration_rolls_back_on_invalid_plate(self) -> None:
        response = self.client.post(
            "/api/v1/admin/registrations",
            json={
                "campus_reference": "NIM-REG-5",
                "display_name": "Pemilik Plat Salah",
                "plate_number": "kendaraan",
            },
            headers=self.headers,
        )
        self.assertEqual(response.status_code, 422, response.text)
        listed = self.client.get("/api/v1/admin/persons", headers=self.headers).json()
        self.assertNotIn("NIM-REG-5", [item["campus_reference"] for item in listed])

    def test_update_registration_adds_and_edits_vehicle(self) -> None:
        created = self.client.post(
            "/api/v1/admin/registrations",
            json={"campus_reference": "NIM-REG-6", "display_name": "Pemilik Ubah"},
            headers=self.headers,
        ).json()
        person_id = created["person"]["id"]

        added = self.client.patch(
            f"/api/v1/admin/registrations/{person_id}",
            json={"plate_number": "B 5555 REG", "vehicle_type": "Motor"},
            headers=self.headers,
        )
        self.assertEqual(added.status_code, 200, added.text)
        self.assertEqual(len(added.json()["vehicles"]), 1)
        vehicle_id = added.json()["vehicles"][0]["id"]

        edited = self.client.patch(
            f"/api/v1/admin/registrations/{person_id}",
            json={"vehicle_id": vehicle_id, "vehicle_model": "NMAX"},
            headers=self.headers,
        )
        self.assertEqual(edited.status_code, 200, edited.text)
        self.assertEqual(edited.json()["vehicles"][0]["vehicle_model"], "NMAX")
        self.assertEqual(edited.json()["vehicles"][0]["plate_normalized"], "B 5555 REG")

    def test_person_detail_endpoint(self) -> None:
        person = self.create_person("NIM-REG-7")
        self.create_vehicle(person["id"])
        response = self.client.get(
            f"/api/v1/admin/persons/{person['id']}", headers=self.headers
        )
        self.assertEqual(response.status_code, 200, response.text)
        body = response.json()
        self.assertEqual(body["person"]["campus_reference"], "NIM-REG-7")
        self.assertEqual(body["vehicles"][0]["plate_normalized"], "B 1234 XYZ")

        missing = self.client.get(
            f"/api/v1/admin/persons/{uuid4()}", headers=self.headers
        )
        self.assertEqual(missing.status_code, 404)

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