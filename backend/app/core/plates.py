"""Indonesian plate-number normalization shared with the mobile app rules."""

from __future__ import annotations

import re

_PLATE_PATTERN = re.compile(
    r"(?:^|[^A-Z0-9])([A-Z]{1,2})\s*(\d{1,4})(?!\s*\d)(?:\s*([A-Z]{1,3}))?(?![A-Z0-9])"
)


def normalize_plate(value: str) -> str | None:
    """Return a canonical plate such as ``B 1234 XYZ`` or ``None`` if invalid."""
    normalized = re.sub(r"[^A-Z0-9]+", " ", value.upper()).strip()
    if not normalized:
        return None

    match = _PLATE_PATTERN.search(normalized)
    if match is None:
        return None

    region, number, suffix = match.groups()
    return f"{region} {number}" if suffix is None else f"{region} {number} {suffix}"