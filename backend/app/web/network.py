"""Local network helpers for the admin UI.

The backend usually runs on a laptop while the phone connects over the same
Wi-Fi. This module reports the port and the LAN addresses people can paste
into their phone once the server is up.
"""

from __future__ import annotations

import ipaddress
import socket

from app.core.config import settings

LOOPBACK = {"127.0.0.1", "0.0.0.0", "::1", "::"}
WILDCARD_HOSTS = {"0.0.0.0", "::"}


def _primary_ip() -> str | None:
    """Best-effort LAN IP; the UDP connect sends no packets."""
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        sock.connect(("8.8.8.8", 80))
        return sock.getsockname()[0]
    except OSError:
        return None
    finally:
        sock.close()


def _host_ips() -> list[str]:
    try:
        return socket.gethostbyname_ex(socket.gethostname())[2]
    except OSError:
        return []


def _is_lan(ip: str) -> bool:
    try:
        address = ipaddress.ip_address(ip)
    except ValueError:
        return False
    return address.version == 4 and address.is_private and ip not in LOOPBACK


def access_info() -> dict:
    """Port plus copy-paste URLs for the phone."""
    port = settings.port
    admits_lan = settings.host in WILDCARD_HOSTS
    ips: list[str] = []
    if admits_lan:
        for ip in (_primary_ip(), *_host_ips()):
            if ip and _is_lan(ip) and ip not in ips:
                ips.append(ip)
    return {
        "port": port,
        "host": settings.host,
        "admits_lan": admits_lan,
        "local_url": f"http://localhost:{port}/admin",
        "lan_urls": [f"http://{ip}:{port}/admin" for ip in ips],
    }