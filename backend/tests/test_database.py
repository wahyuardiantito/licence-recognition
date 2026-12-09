import tempfile
import unittest
from pathlib import Path

from app.core.database import check_database, initialize_database


class DatabaseSetupTests(unittest.TestCase):
    def test_initialization_is_repeatable_and_database_is_usable(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            database_path = Path(directory) / "test.db"

            initialize_database(database_path)
            initialize_database(database_path)

            self.assertTrue(check_database(database_path))


if __name__ == "__main__":
    unittest.main()
