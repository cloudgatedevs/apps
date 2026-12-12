from contextlib import closing
import json
from pathlib import Path
import sqlite3
import subprocess
import sys
import tempfile
import unittest

from tools.sqlite_preflight import Column, value_issue


TOOL = Path(__file__).resolve().parents[1] / "tools" / "sqlite_preflight.py"


class SqlitePreflightTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.snapshot = Path(directory.name) / "Legacy # export.sqlite"

    def create_snapshot(self, schema):
        with closing(sqlite3.connect(self.snapshot)) as db:
            db.executescript(schema)

    def run_cli(self):
        return subprocess.run(
            [sys.executable, "-B", str(TOOL), "events", str(self.snapshot)],
            capture_output=True, text=True, check=False,
        )

    def test_matching_snapshot_lists_rows_without_changing_files(self):
        self.create_snapshot("""
            CREATE TABLE SETTINGS(Id INTEGER PRIMARY KEY, Key TEXT, Value TEXT);
            INSERT INTO SETTINGS VALUES(1, 'name', 'Private value');
            CREATE TABLE entities(Id INTEGER, kind TEXT, ref TEXT, version INTEGER, data TEXT);
            INSERT INTO entities VALUES(1, 'event', 'E1', 1, '{}');
            CREATE TABLE write_guard(Id INTEGER);
        """)
        original = self.snapshot.read_bytes()
        result = self.run_cli()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertNotIn("Private value", result.stdout)
        report = json.loads(result.stdout)
        self.assertFalse(report["has_blockers"])
        self.assertEqual(report["missing_source_tables"], [])
        self.assertEqual(
            [(item["table"], item["rows"]) for item in report["tables"]],
            [("SETTINGS", 1), ("entities", 1), ("write_guard", 0)],
        )
        self.assertEqual(self.snapshot.read_bytes(), original)
        self.assertEqual(list(self.snapshot.parent.iterdir()), [self.snapshot])

    def test_report_aggregates_mapping_and_conversion_blockers(self):
        self.create_snapshot("""
            CREATE TABLE settings(Id INTEGER, key TEXT, value BLOB);
            INSERT INTO settings VALUES(2147483648, replace(hex(zeroblob(64)), '0', '😀'), x'FF');
            CREATE TABLE entities(Id INTEGER, kind TEXT, version INTEGER, data TEXT, "old ""notes");
            INSERT INTO entities VALUES(1, NULL, 'unknown', 'true', 'Private notes');
            CREATE TABLE "old ""archive"(id INTEGER);
            INSERT INTO "old ""archive" VALUES(5);
        """)
        result = self.run_cli()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertNotIn("Private notes", result.stdout)
        report = json.loads(result.stdout)
        self.assertTrue(report["has_blockers"])
        actual = {
            (table["table"], issue.get("column"), issue["kind"], issue["rows"])
            for table in report["tables"] for issue in table["issues"]
        }
        self.assertEqual(actual, {
            ("settings", "Id", "integer_out_of_range", 1),
            ("settings", "key", "text_too_long", 1),
            ("settings", "value", "incompatible_storage_type", 1),
            ("entities", "kind", "null_in_required_column", 1),
            ("entities", "version", "incompatible_storage_type", 1),
            ("entities", "ref", "missing_required_column", 1),
            ("entities", "data", "invalid_json_document", 1),
            ('entities', 'old "notes', "unmapped_source_column", 1),
            ('old "archive', None, "unmapped_source_table", 1),
        })

    def test_incomplete_export_lists_missing_tables(self):
        self.create_snapshot("CREATE TABLE entities(Id INTEGER);")
        result = self.run_cli()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertEqual(json.loads(result.stdout)["missing_source_tables"], ["settings"])

    def test_rejects_wal_and_does_not_create_a_missing_database(self):
        result = self.run_cli()
        self.assertEqual(result.returncode, 2)
        self.assertFalse(self.snapshot.exists())
        self.create_snapshot("CREATE TABLE settings(Id INTEGER);")
        sidecar = self.snapshot.with_name(self.snapshot.name + "-wal")
        sidecar.write_bytes(b"synthetic sidecar")
        result = self.run_cli()
        self.assertEqual(result.returncode, 2)
        self.assertIn("standalone backup", result.stderr)
        self.assertEqual(sidecar.read_bytes(), b"synthetic sidecar")

    def test_reports_decimal_and_timestamp_precision_loss(self):
        decimal = Column("amount", "DECIMAL(28,9)", False, False, False)
        timestamp = Column("created", "DATETIME2(3)", False, False, False)
        self.assertIsNone(value_issue(decimal, 12.345678901))
        self.assertEqual(value_issue(decimal, 0.0000000001), "decimal_precision_loss")
        self.assertEqual(value_issue(decimal, 1e19), "decimal_out_of_range")
        self.assertIsNone(value_issue(timestamp, "2026-12-12 16:27:44.1230"))
        self.assertEqual(value_issue(timestamp, "2026-12-12 16:27:44.1234"), "timestamp_precision_loss")
        self.assertEqual(value_issue(timestamp, "2026-12-12T16:27:44Z"), "timestamp_requires_conversion")
        self.assertEqual(value_issue(timestamp, "2026-02-30 16:27:44"), "invalid_timestamp")


if __name__ == "__main__":
    unittest.main()
