"""Pure rules for turning check data into a recommendation."""

from __future__ import annotations


ALLOW = "allow"
REVIEW = "review"


def evaluate_recommendation(
    *,
    plate_valid: bool,
    registration_status: str,
    face_status: str,
    model_validated: bool,
    registration_reason: str = "ok",
) -> tuple[str, str]:
    """Return ``(recommendation, reason_code)``.

    ``allow`` requires a valid plate, an active registration, a face match that
    passed the configured threshold, and an explicitly validated face model.
    Everything else requires operator review.
    """
    if not plate_valid:
        return REVIEW, "plate_invalid"
    if registration_status != "active":
        return REVIEW, registration_reason if registration_reason != "ok" else "vehicle_inactive"
    if face_status == "not_checked":
        return REVIEW, "face_not_checked"
    if face_status == "no_template":
        return REVIEW, "face_template_missing"
    if face_status == "no_compatible_template":
        return REVIEW, "face_template_version_mismatch"
    if face_status == "no_match":
        return REVIEW, "face_no_match"
    if face_status != "match":
        return REVIEW, "face_not_checked"
    if not model_validated:
        return REVIEW, "face_model_unvalidated"
    return ALLOW, "ok"


REASON_TEXT = {
    "ok": "Plat, pemilik, dan wajah cocok",
    "plate_invalid": "Nomor plat tidak dapat dibaca atau tidak valid",
    "plate_not_registered": "Plat tidak terdaftar",
    "vehicle_inactive": "Registrasi kendaraan tidak aktif",
    "owner_inactive": "Status pemilik tidak aktif",
    "face_not_checked": "Pencocokan wajah belum dilakukan",
    "face_template_missing": "Template wajah pemilik belum tersedia",
    "face_template_version_mismatch": "Template wajah memakai versi model yang berbeda",
    "face_no_match": "Wajah tidak cocok dengan template pemilik",
    "face_model_unvalidated": "Model wajah belum dikalibrasi/divalidasi",
}