#!/usr/bin/env python3
"""Export a BabyTabs NAS SQLite database to the iOS app's backup JSON (schemaVersion 1).

Usage:
    python3 scripts/export-nas-sqlite.py <babytabs.db> -o <output.json> [--household-id <uuid>]

Standard library only (Python 3.9+). The database is opened read-only; run it against a copy
made with `sqlite3 /data/babytabs.db ".backup babytabs-backup.db"` (see docs/cloudkit-setup.md).
"""

import argparse
import json
import re
import sqlite3
import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path

try:
    from zoneinfo import ZoneInfo

    STOCKHOLM = ZoneInfo("Europe/Stockholm")
except Exception:  # no tz database: the iOS importer derives missing vitamin D dates itself
    STOCKHOLM = None

SCHEMA_VERSION = 1

# .NET DateTimeOffset.UtcTicks: 100 ns since 0001-01-01T00:00:00Z. This many ticks is the Unix epoch.
UNIX_EPOCH_TICKS = 621355968000000000
EVENT_TYPES = ("sleep", "bottle", "breast", "diaper", "weight", "vitamind")
DIAPER_SIZES = ("small", "large")  # the backend's DiaperSize enum order: 0 = Small, 1 = Large
LEAP_MARKS = {"inprogress": "inProgress", "completed": "completed"}
AVATAR_COLORS = ("sage", "peach", "blue", "lavender")
ISO_INSTANT = re.compile(
    r"^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})(?:\.(\d+))?(Z|[+-]\d{2}:\d{2})$"
)


class ExportError(Exception):
    pass


def ticks_to_iso8601(ticks):
    """UTC ticks → `YYYY-MM-DDTHH:MM:SS.mmmZ` (sub-millisecond ticks are truncated)."""
    if ticks is None:
        return None
    micros = (int(ticks) - UNIX_EPOCH_TICKS) // 10
    instant = datetime(1970, 1, 1, tzinfo=timezone.utc) + timedelta(microseconds=micros)
    return format_instant(instant)


def format_instant(instant):
    return instant.strftime("%Y-%m-%dT%H:%M:%S.") + "%03dZ" % (instant.microsecond // 1000)


def normalize_iso8601(value):
    """A System.Text.Json DateTimeOffset (7 fraction digits, `+00:00`) → the export's UTC format."""
    match = ISO_INSTANT.match(value) if isinstance(value, str) else None
    if not match:
        return None
    year, month, day, hour, minute, second, fraction, offset = match.groups()
    micros = int((fraction or "0")[:6].ljust(6, "0"))
    try:
        instant = datetime(int(year), int(month), int(day), int(hour), int(minute), int(second), micros)
    except ValueError:  # e.g. 2026-02-30
        return None
    if offset != "Z":
        sign = 1 if offset[0] == "+" else -1
        instant -= sign * timedelta(hours=int(offset[1:3]), minutes=int(offset[4:6]))
    return format_instant(instant.replace(tzinfo=timezone.utc))


def stockholm_date(ticks):
    if STOCKHOLM is None:
        return None
    micros = (int(ticks) - UNIX_EPOCH_TICKS) // 10
    instant = datetime(1970, 1, 1, tzinfo=timezone.utc) + timedelta(microseconds=micros)
    return instant.astimezone(STOCKHOLM).strftime("%Y-%m-%d")


def open_readonly(db_path):
    """Opens the database so no statement can write to it.

    A `.backup` copy of the NAS database keeps WAL mode, and SQLite can't open a read-only WAL
    database without a `-wal` file next to it. With no `-wal` there is nothing un-checkpointed,
    so `immutable=1` reads the same data; with one, plain `mode=ro` is used so it is read too.
    """
    path = Path(db_path).resolve()
    if not path.is_file():
        raise ExportError("Database not found: %s" % db_path)
    uri = path.as_uri() + "?mode=ro"
    conn = sqlite3.connect(uri, uri=True)
    try:
        conn.execute("SELECT count(*) FROM sqlite_master").fetchone()
    except sqlite3.OperationalError:
        conn.close()
        if Path(str(path) + "-wal").exists():
            raise
        conn = sqlite3.connect(uri + "&immutable=1", uri=True)
    conn.row_factory = sqlite3.Row
    return conn


def lower_keys(data):
    return {str(key).lower(): value for key, value in data.items()} if isinstance(data, dict) else None


def int_field(data, key):
    value = data.get(key)
    if isinstance(value, bool):
        return None
    if isinstance(value, int):
        return value
    if isinstance(value, str) and re.fullmatch(r"-?\d+", value.strip()):
        return int(value)
    return None


def normalize_data(event_type, raw, warn):
    """Returns the event's `data` in the iOS app's payload shape (camelCase, enums as strings)."""
    try:
        parsed = lower_keys(json.loads(raw)) if raw else {}
    except ValueError:
        parsed = None
    if parsed is None:
        warn("malformed Data JSON")
        parsed = {}

    if event_type == "sleep":
        return {}
    if event_type == "bottle":
        amount = int_field(parsed, "amountml")
        if amount is None:
            warn("bottle without amountMl")
            return None
        return {"amountMl": amount}
    if event_type == "weight":
        grams = int_field(parsed, "grams")
        if grams is None:
            warn("weight without grams")
            return None
        return {"grams": grams}
    if event_type == "vitamind":
        drops = int_field(parsed, "drops")
        return {"drops": 5 if drops is None else drops}
    if event_type == "diaper":
        pee, poop = parsed.get("pee") is True, parsed.get("poop") is True
        data = {"pee": pee, "poop": poop}
        if pee or poop:
            # EfEventService.ResolveDiaperSize: a non-empty diaper without a size is small.
            size = parsed.get("size")
            if isinstance(size, int) and not isinstance(size, bool) and 0 <= size < len(DIAPER_SIZES):
                data["size"] = DIAPER_SIZES[size]
            elif isinstance(size, str) and size.strip().lower() in DIAPER_SIZES:
                data["size"] = size.strip().lower()
            else:
                if size is not None:
                    warn("diaper with unknown size %r, using small" % (size,))
                data["size"] = "small"
        return data
    # breast
    segments = []
    raw_segments = parsed.get("segments")
    if not isinstance(raw_segments, list):
        warn("breastfeed without segments")
        raw_segments = []
    for index, raw_segment in enumerate(raw_segments):
        segment = lower_keys(raw_segment) or {}
        side = segment.get("side")
        side = side.strip().lower() if isinstance(side, str) else None
        started = normalize_iso8601(segment.get("startedat"))
        ended_raw = segment.get("endedat")
        ended = normalize_iso8601(ended_raw) if ended_raw is not None else None
        if side not in ("left", "right") or started is None or (ended_raw is not None and ended is None):
            warn("dropped malformed breastfeed segment #%d" % index)
            continue
        segments.append({"side": side, "startedAt": started, "endedAt": ended})
    data = {"segments": segments}
    recommended = parsed.get("recommendedstartside")
    if isinstance(recommended, str) and recommended.strip().lower() in ("left", "right"):
        data["recommendedStartSide"] = recommended.strip().lower()
    return data


def guid(value):
    return str(value).lower() if value is not None else None


def select_household(conn, household_id):
    rows = conn.execute("SELECT * FROM Households ORDER BY CreatedAt").fetchall()
    if household_id:
        match = [row for row in rows if guid(row["Id"]) == household_id.lower()]
        if not match:
            raise ExportError("Household %s not found." % household_id)
        return match[0]
    if len(rows) == 1:
        return rows[0]
    if not rows:
        raise ExportError("The database has no household.")
    lines = ["The database has %d households; pass --household-id <uuid>:" % len(rows)]
    for row in rows:
        names = [baby["Name"] for baby in conn.execute(
            "SELECT Name FROM Babies WHERE HouseholdId = ? ORDER BY CreatedAt", (row["Id"],))]
        lines.append("  %s  created %s  babies: %s" % (
            guid(row["Id"]), ticks_to_iso8601(row["CreatedAt"]), ", ".join(names) or "-"))
    raise ExportError("\n".join(lines))


def export(conn, household_id=None, now=None):
    """Builds the backup document. Returns (document, report)."""
    household = select_household(conn, household_id)
    warnings = []
    babies = [
        {
            "id": guid(row["Id"]),
            "name": row["Name"],
            "birthDate": row["BirthDate"],
            "dueDate": row["DueDate"],
            "avatarColor": (row["AvatarColor"] or "").lower()
            if (row["AvatarColor"] or "").lower() in AVATAR_COLORS else "sage",
            "createdAt": ticks_to_iso8601(row["CreatedAt"]),
        }
        for row in conn.execute(
            "SELECT * FROM Babies WHERE HouseholdId = ? ORDER BY CreatedAt", (household["Id"],))
    ]

    rows = conn.execute(
        """SELECT e.*, u.Name AS LoggedByName FROM Events e
           JOIN Babies b ON b.Id = e.BabyId
           LEFT JOIN Users u ON u.Id = e.CreatedByUserId
           WHERE b.HouseholdId = ? ORDER BY e.StartTime, e.Id""",
        (household["Id"],),
    ).fetchall()
    events, skipped_deleted, seen_vitamin_d = [], 0, set()
    for row in rows:
        if row["DeletedAt"] is not None:
            skipped_deleted += 1
            continue
        event_id = guid(row["Id"])
        event_type = (row["Type"] or "").lower()
        if event_type not in EVENT_TYPES:
            warnings.append("event %s: unknown type %r, skipped" % (event_id, row["Type"]))
            continue

        def warn(message, event_id=event_id):
            warnings.append("event %s: %s" % (event_id, message))

        data = normalize_data(event_type, row["Data"], warn)
        if data is None:
            warn("skipped")
            continue
        event_date = row["EventDate"]
        if event_type == "vitamind":
            event_date = event_date or stockholm_date(row["StartTime"])
            key = (guid(row["BabyId"]), event_date)
            if event_date and key in seen_vitamin_d:
                warn("duplicate vitamin D dose on %s, skipped" % event_date)
                continue
            seen_vitamin_d.add(key)
        events.append({
            "id": event_id,
            "babyId": guid(row["BabyId"]),
            "type": event_type,
            "startTime": ticks_to_iso8601(row["StartTime"]),
            "endTime": ticks_to_iso8601(row["EndTime"]),
            "createdAt": ticks_to_iso8601(row["CreatedAt"]),
            "updatedAt": ticks_to_iso8601(row["UpdatedAt"]),
            "notes": row["Notes"],
            "loggedByName": row["LoggedByName"],
            "eventDate": event_date,
            "data": data,
        })

    leap_marks = []
    for row in conn.execute(
        """SELECT m.*, u.Name AS MarkedByName FROM BabyLeapMarks m
           JOIN Babies b ON b.Id = m.BabyId
           LEFT JOIN Users u ON u.Id = m.MarkedByUserId
           WHERE b.HouseholdId = ? ORDER BY m.BabyId, m.LeapNumber""",
        (household["Id"],),
    ):
        mark = LEAP_MARKS.get((row["Mark"] or "").lower())
        if mark is None:
            warnings.append("leap mark %s: unknown mark %r, skipped" % (guid(row["Id"]), row["Mark"]))
            continue
        leap_marks.append({
            "id": guid(row["Id"]),
            "babyId": guid(row["BabyId"]),
            "leapNumber": row["LeapNumber"],
            "mark": mark,
            "markedAt": ticks_to_iso8601(row["MarkedAt"]),
            "markedByName": row["MarkedByName"],
        })

    document = {
        "schemaVersion": SCHEMA_VERSION,
        "exportedAt": format_instant(now or datetime.now(timezone.utc)),
        "household": {
            "id": guid(household["Id"]),
            "createdAt": ticks_to_iso8601(household["CreatedAt"]),
            "preferences": {
                "trackSleep": bool(household["TrackSleep"]),
                "trackFeed": bool(household["TrackFeed"]),
                "trackDiaper": bool(household["TrackDiaper"]),
                "trackVitaminD": bool(household["TrackVitaminD"]),
                "trackDevelopment": bool(household["TrackDevelopment"]),
                "vitaminDWarningEnabled": bool(household["VitaminDWarningEnabled"]),
                "vitaminDWarningHour": int(household["VitaminDWarningHour"]),
            },
        },
        "babies": babies,
        "events": events,
        "leapMarks": leap_marks,
    }
    report = {"skippedDeleted": skipped_deleted, "warnings": warnings}
    return document, report


def summary(document, report):
    counts = {event_type: 0 for event_type in EVENT_TYPES}
    for event in document["events"]:
        counts[event["type"]] += 1
    starts = [event["startTime"] for event in document["events"]]
    lines = [
        "Household      %s" % document["household"]["id"],
        "Babies         %d" % len(document["babies"]),
    ]
    lines += ["  - %s (born %s)" % (baby["name"], baby["birthDate"]) for baby in document["babies"]]
    lines += ["%-14s %d" % (event_type, count) for event_type, count in counts.items()]
    lines += [
        "%-14s %d" % ("leap marks", len(document["leapMarks"])),
        "%-14s %d" % ("events total", len(document["events"])),
        "%-14s %s" % ("earliest", min(starts) if starts else "-"),
        "%-14s %s" % ("latest", max(starts) if starts else "-"),
        "%-14s %d" % ("soft-deleted", report["skippedDeleted"]) + " (not exported)",
        "Warnings       %d" % len(report["warnings"]),
    ]
    lines += ["  ! %s" % warning for warning in report["warnings"]]
    return "\n".join(lines)


def main(argv=None):
    parser = argparse.ArgumentParser(description="Export a BabyTabs SQLite database to backup JSON.")
    parser.add_argument("database", help="path to a copy of babytabs.db")
    parser.add_argument("-o", "--output", required=True, help="where to write the JSON")
    parser.add_argument("--household-id", help="household to export when the database has several")
    args = parser.parse_args(argv)
    try:
        conn = open_readonly(args.database)
        try:
            document, report = export(conn, args.household_id)
        finally:
            conn.close()
    except (ExportError, sqlite3.Error) as error:
        print("error: %s" % error, file=sys.stderr)
        return 1
    with open(args.output, "w", encoding="utf-8") as handle:
        json.dump(document, handle, ensure_ascii=False, indent=2)
        handle.write("\n")
    print(summary(document, report))
    print("Wrote %s" % args.output)
    return 0


if __name__ == "__main__":
    sys.exit(main())
