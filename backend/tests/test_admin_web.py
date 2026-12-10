import re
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


class AdminWebTests(unittest.TestCase):
    def setUp(self) -> None:
        self.original_settings = config.settings
        self.temp_dir = tempfile.TemporaryDirectory()
        database_path = Path(self.temp_dir.name) / "web.db"
        config.settings = replace(
            config.settings,
            database_path=database_path,
            jwt_secret_key="test-signing-secret-with-at-least-32-chars",
            bootstrap_admin_username="",
            bootstrap_admin_password="",
        )
        initialize_database(database_path)
        with connect(database_path) as connection:
            connection.execute(
                """INSERT INTO users (id, username, password_hash, display_name, role)
                   VALUES (?, ?, ?, ?, 'registry_admin')""",
                (
                    str(uuid4()),
                    "webadmin",
                    hash_password("web-admin-password-long"),
                    "Web Admin",
                ),
            )
            connection.execute(
                """INSERT INTO users (id, username, password_hash, display_name, role)
                   VALUES (?, ?, ?, ?, 'operator')""",
                (
                    str(uuid4()),
                    "weboperator",
                    hash_password("web-operator-password-long"),
                    "Web Operator",
                ),
            )
        self.client = TestClient(app)
        self.client.__enter__()

    def tearDown(self) -> None:
        self.client.__exit__(None, None, None)
        config.settings = self.original_settings
        self.temp_dir.cleanup()

    def login(self, username: str = "webadmin", password: str = "web-admin-password-long"):
        return self.client.post(
            "/admin/login",
            data={"username": username, "password": password},
            follow_redirects=False,
        )

    def csrf_from(self, path: str = "/admin/persons") -> str:
        response = self.client.get(path)
        self.assertEqual(response.status_code, 200, response.text)
        match = re.search(r'name="csrf" value="([^"]+)"', response.text)
        self.assertIsNotNone(match, "csrf token not found in page")
        return match.group(1)

    def test_dashboard_requires_login(self) -> None:
        response = self.client.get("/admin", follow_redirects=False)
        self.assertEqual(response.status_code, 303)
        self.assertEqual(response.headers["location"], "/admin/login")

    def test_login_rejects_bad_and_operator_credentials(self) -> None:
        bad = self.login(password="wrong-password-value")
        self.assertEqual(bad.headers["location"], "/admin/login?error=1")

        operator = self.login("weboperator", "web-operator-password-long")
        self.assertEqual(operator.headers["location"], "/admin/login?error=1")
        self.assertNotIn("admin_session", self.client.cookies)

    def test_admin_login_and_dashboard_render(self) -> None:
        response = self.login()
        self.assertEqual(response.status_code, 303)
        self.assertEqual(response.headers["location"], "/admin")
        self.assertIn("admin_session", self.client.cookies)

        dashboard = self.client.get("/admin")
        self.assertEqual(dashboard.status_code, 200)
        self.assertIn("Ringkasan", dashboard.text)
        self.assertIn("Web Admin", dashboard.text)

    def test_person_vehicle_and_operator_forms(self) -> None:
        self.login()
        csrf = self.csrf_from()

        created_person = self.client.post(
            "/admin/persons",
            data={"csrf": csrf, "campus_reference": "NIM-77", "display_name": "Pemilik Web"},
            follow_redirects=False,
        )
        self.assertEqual(created_person.headers["location"], "/admin/persons?created=1")

        created_vehicle = self.client.post(
            "/admin/vehicles",
            data={
                "csrf": csrf,
                "plate_number": "b1234xyz",
                "owner_id": self.person_id("NIM-77"),
                "vehicle_type": "Motor",
                "vehicle_model": "Vario",
            },
            follow_redirects=False,
        )
        self.assertEqual(created_vehicle.headers["location"], "/admin/vehicles?created=1")

        vehicles = self.client.get("/admin/vehicles")
        self.assertIn("B 1234 XYZ", vehicles.text)

        created_operator = self.client.post(
            "/admin/operators",
            data={
                "csrf": csrf,
                "username": "petugasweb",
                "password": "petugas-web-password",
                "display_name": "Petugas Web",
            },
            follow_redirects=False,
        )
        self.assertEqual(
            created_operator.headers["location"], "/admin/operators?created=1"
        )

        short_password = self.client.post(
            "/admin/operators",
            data={
                "csrf": csrf,
                "username": "pendek",
                "password": "short",
                "display_name": "Pendek",
            },
            follow_redirects=False,
        )
        self.assertEqual(
            short_password.headers["location"], "/admin/operators?error=password"
        )

    def test_csrf_mismatch_and_invalid_plate_are_rejected(self) -> None:
        self.login()
        bad_csrf = self.client.post(
            "/admin/persons",
            data={"csrf": "not-the-token", "campus_reference": "X", "display_name": "X"},
            follow_redirects=False,
        )
        self.assertEqual(bad_csrf.status_code, 403)

        csrf = self.csrf_from()
        invalid_plate = self.client.post(
            "/admin/vehicles",
            data={"csrf": csrf, "plate_number": "bukan plat", "owner_id": "missing"},
            follow_redirects=False,
        )
        self.assertEqual(invalid_plate.headers["location"], "/admin/vehicles?error=plate")

    def test_check_detail_page_and_unknown_check(self) -> None:
        self.login()
        person = self.person_id("NIM-80", create="Pemilik Detail")
        with connect() as connection:
            vehicle_id = str(uuid4())
            connection.execute(
                """INSERT INTO vehicles (id, plate_normalized, owner_id)
                   VALUES (?, ?, ?)""",
                (vehicle_id, "B 3333 DTL", person),
            )
            admin_id = connection.execute(
                "SELECT id FROM users WHERE username = 'webadmin'"
            ).fetchone()["id"]
            check_id = str(uuid4())
            connection.execute(
                """INSERT INTO gate_checks
                       (id, client_check_id, gate_id, operator_id, plate_submitted,
                        plate_normalized, vehicle_id, person_id, registration_status,
                        face_status, face_similarity, recommendation, reason_code)
                   VALUES (?, ?, 'GATE-1', ?, 'B 3333 DTL', 'B 3333 DTL', ?, ?,
                           'active', 'match', 0.912, 'allow', 'ok')""",
                (check_id, str(uuid4()), admin_id, vehicle_id, person),
            )
        detail = self.client.get(f"/admin/checks/{check_id}")
        self.assertEqual(detail.status_code, 200)
        self.assertIn("B 3333 DTL", detail.text)
        self.assertIn("Pemilik Detail", detail.text)

        missing = self.client.get(f"/admin/checks/{uuid4()}")
        self.assertEqual(missing.status_code, 404)

    def test_person_detail_with_templates_and_checks(self) -> None:
        self.login()
        person = self.person_id("NIM-88", create="Pemilik Cek")
        with connect() as connection:
            vehicle_id = str(uuid4())
            connection.execute(
                """INSERT INTO vehicles (id, plate_normalized, owner_id)
                   VALUES (?, ?, ?)""",
                (vehicle_id, "B 4321 AAA", person),
            )
            admin_id = connection.execute(
                "SELECT id FROM users WHERE username = 'webadmin'"
            ).fetchone()["id"]
            check_id = str(uuid4())
            connection.execute(
                """INSERT INTO gate_checks
                       (id, client_check_id, gate_id, operator_id, plate_submitted,
                        plate_normalized, vehicle_id, person_id, registration_status,
                        face_status, face_similarity, recommendation, reason_code)
                   VALUES (?, ?, 'GATE-1', ?, 'B 4321 AAA', 'B 4321 AAA', ?, ?,
                           'active', 'match', 0.912, 'allow', 'ok')""",
                (check_id, str(uuid4()), admin_id, vehicle_id, person),
            )
            template_id = str(uuid4())
            connection.execute(
                """INSERT INTO face_templates
                       (id, person_id, embedding, dimensions, model_version,
                        preprocessing_version, consent_at)
                   VALUES (?, ?, ?, 512, 'facenet-512-v1', 'prewhiten-v1', '2026-01-01')""",
                (template_id, person, b"embedding"),
            )

        detail = self.client.get(f"/admin/persons/{person}")
        self.assertEqual(detail.status_code, 200)
        self.assertIn("Pemilik Cek", detail.text)
        self.assertIn("B 4321 AAA", detail.text)
        self.assertIn("facenet-512-v1", detail.text)

        missing_person = self.client.get(f"/admin/persons/{uuid4()}")
        self.assertEqual(missing_person.status_code, 404)

        csrf = self.csrf_from(f"/admin/persons/{person}")
        deactivated = self.client.post(
            f"/admin/persons/{person}/face-templates/{template_id}/deactivate",
            data={"csrf": csrf},
            follow_redirects=False,
        )
        self.assertEqual(deactivated.headers["location"], f"/admin/persons/{person}")
        with connect() as connection:
            row = connection.execute(
                "SELECT is_active FROM face_templates WHERE id = ?", (template_id,)
            ).fetchone()
        self.assertEqual(row["is_active"], 0)

    def test_registration_form_creates_owner_and_vehicle(self) -> None:
        self.login()
        csrf = self.csrf_from()

        with_vehicle = self.client.post(
            "/admin/registrations",
            data={
                "csrf": csrf,
                "campus_reference": "NIM-100",
                "display_name": "Pemilik Registrasi",
                "plate_number": "b8888reg",
                "vehicle_type": "Motor",
                "vehicle_model": "Beat",
            },
            follow_redirects=False,
        )
        self.assertEqual(with_vehicle.headers["location"], "/admin/persons?created=1")
        person = self.person_id("NIM-100")
        detail = self.client.get(f"/admin/persons/{person}")
        self.assertIn("B 8888 REG", detail.text)

        without_vehicle = self.client.post(
            "/admin/registrations",
            data={
                "csrf": csrf,
                "campus_reference": "NIM-101",
                "display_name": "Pemilik Tanpa Plat",
                "plate_number": "",
                "vehicle_type": "",
                "vehicle_model": "",
            },
            follow_redirects=False,
        )
        self.assertEqual(without_vehicle.headers["location"], "/admin/persons?created=1")
        empty_detail = self.client.get(f"/admin/persons/{self.person_id('NIM-101')}")
        self.assertIn("Belum ada kendaraan", empty_detail.text)

    def test_registration_form_rolls_back_on_duplicate_plate(self) -> None:
        self.login()
        csrf = self.csrf_from()
        self.client.post(
            "/admin/registrations",
            data={
                "csrf": csrf,
                "campus_reference": "NIM-102",
                "display_name": "Pemilik Awal",
                "plate_number": "B 1212 DUP",
            },
            follow_redirects=False,
        )
        duplicate = self.client.post(
            "/admin/registrations",
            data={
                "csrf": csrf,
                "campus_reference": "NIM-103",
                "display_name": "Pemilik Duplikat",
                "plate_number": "b1212dup",
            },
            follow_redirects=False,
        )
        self.assertEqual(
            duplicate.headers["location"], "/admin/persons?error=plate-duplicate"
        )
        listed = self.client.get("/admin/persons")
        self.assertNotIn("NIM-103", listed.text)

        invalid = self.client.post(
            "/admin/registrations",
            data={
                "csrf": csrf,
                "campus_reference": "NIM-104",
                "display_name": "Pemilik Plat Salah",
                "plate_number": "kendaraan",
            },
            follow_redirects=False,
        )
        self.assertEqual(invalid.headers["location"], "/admin/persons?error=plate")
        self.assertNotIn("NIM-104", self.client.get("/admin/persons").text)

    def test_person_edit_form_updates_name_and_plate(self) -> None:
        self.login()
        csrf = self.csrf_from()
        self.client.post(
            "/admin/registrations",
            data={
                "csrf": csrf,
                "campus_reference": "NIM-105",
                "display_name": "Nama Awal",
                "plate_number": "B 3434 EDI",
            },
            follow_redirects=False,
        )
        person = self.person_id("NIM-105")
        with connect() as connection:
            vehicle_id = connection.execute(
                "SELECT id FROM vehicles WHERE owner_id = ?", (person,)
            ).fetchone()["id"]

        detail_csrf = self.csrf_from(f"/admin/persons/{person}")
        updated_person = self.client.post(
            f"/admin/persons/{person}/edit",
            data={
                "csrf": detail_csrf,
                "campus_reference": "NIM-105",
                "display_name": "Nama Baru",
                "status": "active",
            },
            follow_redirects=False,
        )
        self.assertEqual(
            updated_person.headers["location"], f"/admin/persons/{person}?updated=1"
        )

        updated_vehicle = self.client.post(
            f"/admin/persons/{person}/edit",
            data={
                "csrf": detail_csrf,
                "vehicle_id": vehicle_id,
                "plate_number": "B 3535 EDI",
                "vehicle_type": "Mobil",
                "vehicle_model": "Avanza",
            },
            follow_redirects=False,
        )
        self.assertEqual(
            updated_vehicle.headers["location"], f"/admin/persons/{person}?updated=1"
        )
        detail = self.client.get(f"/admin/persons/{person}")
        self.assertIn("Nama Baru", detail.text)
        self.assertIn("B 3535 EDI", detail.text)
        self.assertIn("Avanza", detail.text)

    def test_person_detail_can_add_vehicle(self) -> None:
        self.login()
        csrf = self.csrf_from()
        self.client.post(
            "/admin/registrations",
            data={
                "csrf": csrf,
                "campus_reference": "NIM-106",
                "display_name": "Pemilik Tambah",
            },
            follow_redirects=False,
        )
        person = self.person_id("NIM-106")
        added = self.client.post(
            f"/admin/persons/{person}/vehicles",
            data={"csrf": csrf, "plate_number": "B 9090 ADD", "vehicle_type": "Motor"},
            follow_redirects=False,
        )
        self.assertEqual(added.headers["location"], f"/admin/persons/{person}?updated=1")
        self.assertIn("B 9090 ADD", self.client.get(f"/admin/persons/{person}").text)

    def test_checks_page_filters(self) -> None:
        self.login()
        person = self.person_id("NIM-99", create="Pemilik Filter")
        with connect() as connection:
            vehicle_id = str(uuid4())
            connection.execute(
                """INSERT INTO vehicles (id, plate_normalized, owner_id)
                   VALUES (?, ?, ?)""",
                (vehicle_id, "B 7777 FLT", person),
            )
            admin_id = connection.execute(
                "SELECT id FROM users WHERE username = 'webadmin'"
            ).fetchone()["id"]
            allowed_check = str(uuid4())
            pending_check = str(uuid4())
            for check_id, recommendation, reason in (
                (allowed_check, "allow", "ok"),
                (pending_check, "review", "face_no_match"),
            ):
                connection.execute(
                    """INSERT INTO gate_checks
                           (id, client_check_id, gate_id, operator_id, plate_submitted,
                            plate_normalized, vehicle_id, person_id,
                            registration_status, face_status, recommendation,
                            reason_code)
                       VALUES (?, ?, 'GATE-1', ?, 'B 7777 FLT', 'B 7777 FLT', ?, ?,
                               'active', 'match', ?, ?)""",
                    (
                        check_id,
                        str(uuid4()),
                        admin_id,
                        vehicle_id,
                        person,
                        recommendation,
                        reason,
                    ),
                )
            connection.execute(
                """INSERT INTO gate_decisions (id, check_id, operator_id, decision, reason)
                   VALUES (?, ?, ?, 'allow', 'ok')""",
                (str(uuid4()), allowed_check, admin_id),
            )

        all_checks = self.client.get("/admin/checks")
        self.assertEqual(all_checks.status_code, 200)
        self.assertIn("B 7777 FLT", all_checks.text)

        by_plate = self.client.get("/admin/checks", params={"plate": "b7777flt"})
        self.assertIn("B 7777 FLT", by_plate.text)

        only_review = self.client.get("/admin/checks", params={"recommendation": "review"})
        self.assertIn("B 7777 FLT", only_review.text)
        self.assertNotIn(f"/admin/checks/{allowed_check}", only_review.text)

        only_pending = self.client.get("/admin/checks", params={"decision": "pending"})
        self.assertIn(f"/admin/checks/{pending_check}", only_pending.text)
        self.assertNotIn(f"/admin/checks/{allowed_check}", only_pending.text)

        no_match = self.client.get("/admin/checks", params={"plate": "ZZZZ"})
        self.assertIn("Tidak ada pemeriksaan", no_match.text)

    def test_status_toggles(self) -> None:
        self.login()
        csrf = self.csrf_from()

        person = self.person_id("NIM-66", create="Pemilik Toggle")
        with connect() as connection:
            vehicle_id = str(uuid4())
            connection.execute(
                """INSERT INTO vehicles (id, plate_normalized, owner_id)
                   VALUES (?, ?, ?)""",
                (vehicle_id, "B 6666 TGL", person),
            )
            operator_id = connection.execute(
                "SELECT id FROM users WHERE username = 'weboperator'"
            ).fetchone()["id"]

        self.client.post(
            f"/admin/persons/{person}/status",
            data={"csrf": csrf, "status": "active"},
            follow_redirects=False,
        )
        self.client.post(
            f"/admin/vehicles/{vehicle_id}/status",
            data={"csrf": csrf, "status": "active"},
            follow_redirects=False,
        )
        self.client.post(
            f"/admin/operators/{operator_id}/status",
            data={"csrf": csrf, "status": "active"},
            follow_redirects=False,
        )

        with connect() as connection:
            self.assertEqual(
                connection.execute(
                    "SELECT status FROM persons WHERE id = ?", (person,)
                ).fetchone()["status"],
                "inactive",
            )
            self.assertEqual(
                connection.execute(
                    "SELECT registration_status FROM vehicles WHERE id = ?",
                    (vehicle_id,),
                ).fetchone()["registration_status"],
                "inactive",
            )
            self.assertEqual(
                connection.execute(
                    "SELECT is_active FROM users WHERE id = ?", (operator_id,)
                ).fetchone()["is_active"],
                0,
            )

        # A deactivated operator can no longer sign in to the web admin.
        other = TestClient(app)
        other.__enter__()
        try:
            denied = other.post(
                "/admin/login",
                data={"username": "weboperator", "password": "web-operator-password-long"},
                follow_redirects=False,
            )
            self.assertEqual(denied.headers["location"], "/admin/login?error=1")
        finally:
            other.__exit__(None, None, None)

    def person_id(self, campus_reference: str, create: str | None = None) -> str:
        if create is not None:
            with connect() as connection:
                person_id = str(uuid4())
                connection.execute(
                    """INSERT INTO persons (id, campus_reference, display_name)
                       VALUES (?, ?, ?)""",
                    (person_id, campus_reference, create),
                )
            return person_id
        with connect() as connection:
            row = connection.execute(
                "SELECT id FROM persons WHERE campus_reference = ?",
                (campus_reference,),
            ).fetchone()
        self.assertIsNotNone(row)
        return row["id"]


if __name__ == "__main__":
    unittest.main()