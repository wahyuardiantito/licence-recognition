import unittest

from app.core.plates import normalize_plate


class PlateNormalizationTests(unittest.TestCase):
    def test_known_formats(self) -> None:
        cases = {
            "b 1234 xyz": "B 1234 XYZ",
            "B1234XYZ": "B 1234 XYZ",
            "  BK 4321 A ": "BK 4321 A",
            "plat: B 99 Z": "B 99 Z",
        }
        for raw, expected in cases.items():
            with self.subTest(raw=raw):
                self.assertEqual(normalize_plate(raw), expected)

    def test_rejects_non_plate_text(self) -> None:
        for raw in ["", "   ", "kendaraan", "1234", "XYZ 1234"]:
            with self.subTest(raw=raw):
                self.assertIsNone(normalize_plate(raw))

    def test_rejects_trailing_digits(self) -> None:
        self.assertIsNone(normalize_plate("B 1234 5"))


if __name__ == "__main__":
    unittest.main()