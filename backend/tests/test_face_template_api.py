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


EMBEDDING = [0.0] * 511 + [1.0]


class FaceTemplateApiTests(unittest.TestCase):
    def setUp(self) -> None:
        self.original_settings = config.settings
        self.temp_dir = tempfile.TemporaryDirectory()
        self.database_path = Path(self.temp_dir.name) / "faces.db"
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
        token = self.login("testadmin", "test-admin-password-long")
        self.headers = {"Authorization": f"Bearer {token}"}
        person = self.client.post(
            "/api/v1/admin/persons",
            json={"campus_reference": "NIM-777", "display_name": "Pemilik Wajah"},
            headers=self.headers,
        ).json()
        self.person_id = person["id"]
        self.base_url = f"/api/v1/admin/persons/{self.person_id}/face-templates"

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

    def enroll(self, embedding: list[float] = EMBEDDING) -> dict:
        response = self.client.post(
            self.base_url,
            json={
                "embedding": embedding,
                "model_version": "facenet-512-v1",
                "preprocessing_version": "prewhiten-v1",
                "consent_confirmed": True,
            },
            headers=self.headers,
        )
        self.assertEqual(response.status_code, 201, response.text)
        return response.json()

    def test_multiple_templates_per_owner_without_leaking_embedding(self) -> None:
        first = self.enroll()
        second = self.enroll([0.5] * 511 + [0.5])
        self.assertNotEqual(first["id"], second["id"])

        listed = self.client.get(self.base_url, headers=self.headers)
        self.assertEqual(listed.status_code, 200)
        body = listed.json()
        self.assertEqual(len(body), 2)
        for template in body:
            self.assertNotIn("embedding", template)
            self.assertEqual(template["dimensions"], 512)
        self.assertNotIn("embedding", first)

    def test_consent_and_embedding_validation(self) -> None:
        no_consent = self.client.post(
            self.base_url,
            json={
                "embedding": EMBEDDING,
                "model_version": "m",
                "preprocessing_version": "p",
                "consent_confirmed": False,
            },
            headers=self.headers,
        )
        wrong_size = self.client.post(
            self.base_url,
            json={
                "embedding": [1.0] * 10,
                "model_version": "m",
                "preprocessing_version": "p",
                "consent_confirmed": True,
            },
            headers=self.headers,
        )
        zero_vector = self.client.post(
            self.base_url,
            json={
                "embedding": [0.0] * 512,
                "model_version": "m",
                "preprocessing_version": "p",
                "consent_confirmed": True,
            },
            headers=self.headers,
        )
        self.assertEqual(no_consent.status_code, 422)
        self.assertEqual(wrong_size.status_code, 422)
        self.assertEqual(zero_vector.status_code, 422)

    def test_deactivate_template_and_unknown_person(self) -> None:
        template = self.enroll()
        deleted = self.client.delete(
            f"{self.base_url}/{template['id']}", headers=self.headers
        )
        self.assertEqual(deleted.status_code, 200, deleted.text)
        self.assertFalse(deleted.json()["is_active"])

        listed = self.client.get(self.base_url, headers=self.headers).json()
        self.assertEqual(len(listed), 1)
        self.assertFalse(listed[0]["is_active"])

        second_delete = self.client.delete(
            f"{self.base_url}/{template['id']}", headers=self.headers
        )
        self.assertEqual(second_delete.status_code, 404)

        unknown = self.client.get(
            f"/api/v1/admin/persons/{uuid4()}/face-templates",
            headers=self.headers,
        )
        self.assertEqual(unknown.status_code, 404)


if __name__ == "__main__":
    unittest.main()