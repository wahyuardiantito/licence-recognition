"""Manual smoke test against a running server.

Usage:
    python -m uvicorn app.main:app --port 8080
    python smoke_admin_web.py http://127.0.0.1:8080 <admin-username> <admin-password>
"""

from __future__ import annotations

import re
import sys
import urllib.error
import urllib.parse
import urllib.request
from http.cookiejar import CookieJar


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


class Client:
    def __init__(self, base_url: str) -> None:
        self.base_url = base_url.rstrip("/")
        self.jar = CookieJar()
        self.opener = urllib.request.build_opener(
            urllib.request.HTTPCookieProcessor(self.jar),
            NoRedirect(),
        )

    def post(self, path: str, data: dict[str, str]):
        body = urllib.parse.urlencode(data).encode()
        return self._send(
            urllib.request.Request(
                self.base_url + path,
                data=body,
                headers={"Content-Type": "application/x-www-form-urlencoded"},
            )
        )

    def get(self, path: str):
        return self._send(urllib.request.Request(self.base_url + path))

    def _send(self, request):
        try:
            response = self.opener.open(request, timeout=10)
            return response.status, response.headers, response.read().decode()
        except urllib.error.HTTPError as error:
            return error.code, error.headers, error.read().decode()


def main(argv: list[str]) -> int:
    if len(argv) != 4:
        print(__doc__)
        return 2

    base_url, username, password = argv[1], argv[2], argv[3]
    client = Client(base_url)

    status, headers, _ = client.post(
        "/admin/login", {"username": username, "password": password}
    )
    assert status == 303, f"login status {status}"
    assert headers["Location"] == "/admin", headers["Location"]
    print("login ok")

    for path, marker in (
        ("/admin", "Ringkasan"),
        ("/admin/checks", "Pemeriksaan"),
        ("/admin/persons", "Pemilik"),
        ("/admin/vehicles", "Kendaraan"),
        ("/admin/operators", "Petugas"),
    ):
        status, _, body = client.get(path)
        assert status == 200, f"{path} status {status}"
        assert marker in body, f"{path} missing {marker!r}"
        print(f"{path} ok")

    status, _, body = client.get("/admin/persons")
    csrf = re.search(r'name="csrf" value="([^"]+)"', body).group(1)

    status, headers, _ = client.post(
        "/admin/persons",
        {"csrf": csrf, "campus_reference": "NIM-SMOKE", "display_name": "Pemilik Smoke"},
    )
    assert headers["Location"] in {
        "/admin/persons?created=1",
        "/admin/persons?error=duplicate",
    }, headers["Location"]
    print("create person ok")

    status, _, body = client.get("/admin/vehicles")
    match = re.search(r'<option value="([^"]+)">Pemilik Smoke', body)
    if match:
        status, headers, _ = client.post(
            "/admin/vehicles",
            {
                "csrf": csrf,
                "plate_number": "B 1234 SMK",
                "owner_id": match.group(1),
                "vehicle_type": "Motor",
                "vehicle_model": "Vario",
            },
        )
        assert headers["Location"] in {
            "/admin/vehicles?created=1",
            "/admin/vehicles?error=duplicate",
        }, headers["Location"]
        status, _, body = client.get(f"/admin/persons/{match.group(1)}")
        assert status == 200 and "B 1234 SMK" in body
        print("create vehicle + person detail ok")

    status, _, body = client.get("/admin/static/admin.css")
    assert status == 200 and len(body) > 1000
    print("static css ok")

    status, headers, _ = client.post(
        "/admin/operators",
        {
            "csrf": "wrong",
            "username": "csrfprobe",
            "password": "SI_SECRET_PASSWORD_CSRF12",
            "display_name": "CSRF Probe",
        },
    )
    assert status == 403, f"csrf guard status {status}"
    print("csrf guard ok")

    print("SMOKE OK")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
