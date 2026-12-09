import unittest

from app.core.gate_policy import ALLOW, REVIEW, evaluate_recommendation


class GatePolicyTests(unittest.TestCase):
    def test_allow_requires_every_condition(self) -> None:
        recommendation, reason = evaluate_recommendation(
            plate_valid=True,
            registration_status="active",
            face_status="match",
            model_validated=True,
        )
        self.assertEqual((recommendation, reason), (ALLOW, "ok"))

    def test_unvalidated_model_forces_review(self) -> None:
        recommendation, reason = evaluate_recommendation(
            plate_valid=True,
            registration_status="active",
            face_status="match",
            model_validated=False,
        )
        self.assertEqual(recommendation, REVIEW)
        self.assertEqual(reason, "face_model_unvalidated")

    def test_invalid_plate_shape(self) -> None:
        recommendation, reason = evaluate_recommendation(
            plate_valid=False,
            registration_status="invalid",
            face_status="not_checked",
            model_validated=True,
            registration_reason="plate_invalid",
        )
        self.assertEqual((recommendation, reason), (REVIEW, "plate_invalid"))

    def test_registration_reason_is_preserved(self) -> None:
        cases = {
            "not_registered": "plate_not_registered",
            "inactive": "vehicle_inactive",
            "owner_inactive": "owner_inactive",
        }
        for status, expected in cases.items():
            with self.subTest(status=status):
                recommendation, reason = evaluate_recommendation(
                    plate_valid=True,
                    registration_status=status,
                    face_status="not_checked",
                    model_validated=True,
                    registration_reason=expected,
                )
                self.assertEqual(recommendation, REVIEW)
                self.assertEqual(reason, expected)

    def test_face_states_force_review(self) -> None:
        cases = {
            "not_checked": "face_not_checked",
            "no_template": "face_template_missing",
            "no_compatible_template": "face_template_version_mismatch",
            "no_match": "face_no_match",
        }
        for status, expected in cases.items():
            with self.subTest(status=status):
                recommendation, reason = evaluate_recommendation(
                    plate_valid=True,
                    registration_status="active",
                    face_status=status,
                    model_validated=True,
                )
                self.assertEqual(recommendation, REVIEW)
                self.assertEqual(reason, expected)


if __name__ == "__main__":
    unittest.main()