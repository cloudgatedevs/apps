"""Inventory a legacy SQLite snapshot against an app's fresh SQL Server schema."""

import argparse
from collections import Counter
from contextlib import closing
from dataclasses import dataclass
from datetime import datetime
from decimal import Decimal
import json
from pathlib import Path
import re
import sqlite3
import sys


APPS = ("shop", "pos", "booking", "jobs", "courses", "events")
ROOT = Path(__file__).resolve().parents[1]
TABLE = re.compile(r"^CREATE TABLE \[([^\]]+)\] \(\n(.*?)^\);$", re.MULTILINE | re.DOTALL)
COLUMN = re.compile(r"\s*\[([^\]]+)\]\s+(\w+(?:\([\w,]+\))?)\s*(.*)")
SUPPORTED_TYPE = re.compile(r"INT|BIGINT|NVARCHAR\((?:MAX|\d+)\)|DECIMAL\(\d+,\d+\)|DATETIME2\(\d+\)")
TIMESTAMP = re.compile(r"[0-9]{4}-[0-9]{2}-[0-9]{2}[ T][0-9]{2}:[0-9]{2}:[0-9]{2}(?:\.([0-9]+))?")


@dataclass(frozen=True)
class Column:
    name: str
    sql_type: str
    nullable: bool
    has_default: bool
    json_document: bool


def load_schema(app):
    schema = (ROOT / app / ".template" / "schema.sql").read_text(encoding="utf-8-sig")
    tables = {}
    for name, body in TABLE.findall(schema):
        columns = {}
        for line in body.splitlines():
            match = COLUMN.fullmatch(line)
            if not match or not SUPPORTED_TYPE.fullmatch(match[2]):
                raise ValueError(f"Unsupported SQL Server column declaration in {name}")
            column, sql_type, constraints = match.groups()
            json_check = f"ALTER TABLE [{name}] ADD CONSTRAINT "
            document = any(
                json_check in statement and f"CHECK (ISJSON([{column}])=1)" in statement
                for statement in schema.splitlines()
            )
            columns[column.lower()] = Column(column, sql_type, "NOT NULL" not in constraints, "DEFAULT" in constraints, document)
        tables[name.lower()] = (name, columns)
    if not tables or len(tables) != len(re.findall(r"^\s*CREATE\s+TABLE\b", schema, re.MULTILINE | re.IGNORECASE)):
        raise ValueError("Unsupported SQL Server table declaration")
    return tables


def quote_identifier(name):
    return '"' + name.replace('"', '""') + '"'


def reject_json_constant(value):
    raise ValueError("Nonfinite JSON number")


def value_issue(column, value):
    sql_type = column.sql_type
    if value is None:
        return None if column.nullable else "null_in_required_column"
    if sql_type in {"INT", "BIGINT"}:
        if not isinstance(value, int):
            return "incompatible_storage_type"
        if sql_type == "INT" and not -(2**31) <= value < 2**31:
            return "integer_out_of_range"
        return None
    if sql_type.startswith("DECIMAL"):
        if not isinstance(value, (int, float)):
            return "incompatible_storage_type"
        precision, scale = map(int, sql_type.removeprefix("DECIMAL(").removesuffix(")").split(","))
        number = Decimal(str(value))
        if not number.is_finite() or abs(number) >= 10 ** (precision - scale):
            return "decimal_out_of_range"
        if number.normalize().as_tuple().exponent < -scale:
            return "decimal_precision_loss"
        return None
    if not isinstance(value, str):
        return "incompatible_storage_type"
    if sql_type.startswith("DATETIME2"):
        match = TIMESTAMP.fullmatch(value)
        if not match:
            return "timestamp_requires_conversion"
        try:
            datetime.fromisoformat(value)
        except ValueError:
            return "invalid_timestamp"
        scale = int(sql_type.removeprefix("DATETIME2(").removesuffix(")"))
        if len((match[1] or "").rstrip("0")) > scale:
            return "timestamp_precision_loss"
        return None
    width = sql_type.removeprefix("NVARCHAR(").removesuffix(")")
    try:
        units = len(value.encode("utf-16-le")) // 2
    except UnicodeEncodeError:
        return "invalid_unicode"
    if width != "MAX" and units > int(width):
        return "text_too_long"
    if column.json_document:
        try:
            if not isinstance(json.loads(value, parse_constant=reject_json_constant), (dict, list)):
                return "invalid_json_document"
        except (ValueError, RecursionError):
            return "invalid_json_document"
    return None


def inspect_table(db, name, target):
    source = {
        row[0].lower(): row[0]
        for row in db.execute("SELECT name FROM pragma_table_xinfo(?, 'main') WHERE hidden <> 1", (name,))
    }
    target_name, columns = target
    names = list(source.values())
    issues = Counter()
    row_count = 0
    checks = [(source[key], columns.get(key)) for key in source]
    selection = ", ".join(quote_identifier(field) for field in names)
    for row in db.execute(f"SELECT {selection} FROM main.{quote_identifier(name)}"):
        row_count += 1
        for (source_name, column), value in zip(checks, row):
            if column is None:
                if value is not None:
                    issues[("unmapped_source_column", source_name, "")] += 1
            elif problem := value_issue(column, value):
                issues[(problem, column.name, column.sql_type)] += 1
    if row_count:
        for key, column in columns.items():
            if key not in source and not column.nullable and not column.has_default:
                issues[("missing_required_column", column.name, column.sql_type)] = row_count
    return {"table": name, "target_table": target_name, "rows": row_count, "issues": [
        {"kind": kind, "column": column, "target_type": sql_type or None, "rows": count}
        for (kind, column, sql_type), count in sorted(issues.items())
    ]}


def preflight(app, snapshot):
    snapshot = snapshot.resolve(strict=True)
    for suffix in ("-wal", "-shm", "-journal"):
        if snapshot.with_name(snapshot.name + suffix).exists():
            raise ValueError(f"SQLite snapshot has a {suffix} sidecar. Use a standalone backup.")
    target = load_schema(app)
    inventory = []
    with closing(sqlite3.connect(snapshot.as_uri() + "?mode=ro&immutable=1", uri=True)) as db:
        db.execute("PRAGMA query_only=ON")
        db.execute("PRAGMA trusted_schema=OFF")
        db.text_factory = lambda value: value.decode("utf-8", errors="surrogateescape")
        tables = db.execute("""
            SELECT name, type FROM pragma_table_list
            WHERE schema = 'main' AND type <> 'view' AND name NOT GLOB 'sqlite_*'
            ORDER BY name
        """)
        for name, table_type in tables:
            destination = target.get(name.lower())
            if table_type != "table":
                inventory.append({"table": name, "target_table": None, "rows": None,
                                  "issues": [{"kind": "unsupported_source_table_type"}]})
            elif destination:
                inventory.append(inspect_table(db, name, destination))
            else:
                count = db.execute(f"SELECT count(*) FROM main.{quote_identifier(name)}").fetchone()[0]
                inventory.append({"table": name, "target_table": None, "rows": count,
                                  "issues": [{"kind": "unmapped_source_table", "rows": count}] if count else []})
    mapped = {item["target_table"] for item in inventory}
    missing = sorted(name for name, _ in target.values() if name not in mapped)
    return {"app": app, "tables": inventory, "missing_source_tables": missing,
            "has_blockers": bool(missing or any(item["issues"] for item in inventory))}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", choices=APPS)
    parser.add_argument("snapshot", type=Path, help="Standalone, offline SQLite backup")
    args = parser.parse_args()
    try:
        report = preflight(args.app, args.snapshot)
    except (OSError, ValueError, sqlite3.Error) as error:
        # SQLite decoding errors can include raw values. Keep database errors private.
        message = "Could not read the SQLite snapshot." if isinstance(error, sqlite3.Error) else str(error)
        print(message, file=sys.stderr)
        return 2
    print(json.dumps(report, indent=2))
    return int(report["has_blockers"])


if __name__ == "__main__":
    sys.exit(main())
