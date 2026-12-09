import unittest
from dataclasses import replace
from unittest.mock import patch

import app.core.config as config
from app.core.security import (
    create_access_token,
    decode_access_token,
    hash_password,
    verify_password,
)


class SecurityTests(unittest.TestCase):
    def test_password_hash_verification(self) -> None:
        encoded = hash_password("long-test-password")
        self.assertNotEqual(encoded, "long-test-password")
        self.assertTrue(verify_password("long-test-password", encoded))
        self.assertFalse(verify_password("wrong-password", encoded))

    def test_access_token_contains_subject_and_role(self) -> None:
        test_settings = replace(config.settings, jwt_secret_key="x" * 48)
        with patch("app.core.config.settings", test_settings):
            token = create_access_token("user-1", "operator")
            claims = decode_access_token(token)
        self.assertEqual(claims["sub"], "user-1")
        self.assertEqual(claims["role"], "operator")


if __name__ == "__main__":
    unittest.main()
