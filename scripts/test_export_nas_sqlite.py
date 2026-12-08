"""Tests for scripts/export-nas-sqlite.py.

Run: python3 -m unittest scripts/test_export_nas_sqlite.py
Regenerate the iOS fixture: BABYTABS_UPDATE_FIXTURE=1 python3 -m unittest scripts/test_export_nas_sqlite.py
"""

import importlib.util
import io
import json
import os
import shutil
import sqlite3
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from datetime import datetime, timedelta, timezone
from pathlib import Path

HERE = Path(__file__).resolve().parent
FIXTURE = HERE.parent / "ios" / "BabyTabsTests" / "Fixtures" / "sample-backup.json"
SPEC = importlib.util.spec_from_file_location("export_nas_sqlite", HERE / "export-nas-sqlite.py")
exporter = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(exporter)

UTC = timezone.utc
FIXED_NOW = datetime(2026, 12, 7, 20, 0, tzinfo=UTC)

# The tables the export reads, as EF Core's InitialSqlite + AddDevelopmentLeaps +
# RenameTrackLeapsToTrackDevelopment migrations create them (AppDbContextModelSnapshot.cs).
SCHEMA = """
CREATE TABLE "Users" (
    "Id" TEXT NOT NULL CONSTRAINT "PK_Users" PRIMARY KEY,
    "Email" TEXT NOT NULL, "Name" TEXT NULL, "Language" TEXT NOT NULL DEFAULT 'en',
    "CreatedAt" INTEGER NOT NULL);
CREATE TABLE "Households" (
    "Id" TEXT NOT NULL CONSTRAINT "PK_Households" PRIMARY KEY,
    "InviteCode" TEXT NOT NULL, "CreatedAt" INTEGER NOT NULL,
    "TrackSleep" INTEGER NOT NULL DEFAULT 1, "TrackFeed" INTEGER NOT NULL DEFAULT 1,
    "TrackDiaper" INTEGER NOT NULL DEFAULT 1, "TrackVitaminD" INTEGER NOT NULL DEFAULT 1,
    "VitaminDWarningEnabled" INTEGER NOT NULL DEFAULT 1, "VitaminDWarningHour" INTEGER NOT NULL DEFAULT 14,
    "TrackDevelopment" INTEGER NOT NULL DEFAULT 1);
CREATE TABLE "Babies" (
    "Id" TEXT NOT NULL CONSTRAINT "PK_Babies" PRIMARY KEY,
    "HouseholdId" TEXT NOT NULL, "Name" TEXT NOT NULL, "BirthDate" TEXT NOT NULL,
    "AvatarColor" TEXT NOT NULL, "CreatedAt" INTEGER NOT NULL, "DueDate" TEXT NULL,
    CONSTRAINT "FK_Babies_Households_HouseholdId" FOREIGN KEY ("HouseholdId") REFERENCES "Households" ("Id") ON DELETE CASCADE);
CREATE TABLE "Events" (
    "Id" TEXT NOT NULL CONSTRAINT "PK_Events" PRIMARY KEY,
    "BabyId" TEXT NOT NULL, "Type" TEXT NOT NULL, "StartTime" INTEGER NOT NULL, "EndTime" INTEGER NULL,
    "Data" TEXT NOT NULL, "Notes" TEXT NULL, "CreatedByUserId" TEXT NOT NULL,
    "CreatedAt" INTEGER NOT NULL, "UpdatedAt" INTEGER NOT NULL, "DeletedAt" INTEGER NULL,
    "EventDate" TEXT NULL,
    CONSTRAINT "CK_Events_Data_Valid" CHECK (json_valid("Data") = 1),
    CONSTRAINT "FK_Events_Babies_BabyId" FOREIGN KEY ("BabyId") REFERENCES "Babies" ("Id") ON DELETE CASCADE);
CREATE UNIQUE INDEX "IX_Events_BabyId_ActiveSleep" ON "Events" ("BabyId")
    WHERE "Type" = 'sleep' AND "EndTime" IS NULL AND "DeletedAt" IS NULL;
CREATE TABLE "BabyLeapMarks" (
    "Id" TEXT NOT NULL CONSTRAINT "PK_BabyLeapMarks" PRIMARY KEY,
    "BabyId" TEXT NOT NULL, "LeapNumber" INTEGER NOT NULL, "Mark" TEXT NOT NULL,
    "MarkedAt" INTEGER NOT NULL, "MarkedByUserId" TEXT NOT NULL,
    CONSTRAINT "FK_BabyLeapMarks_Babies_BabyId" FOREIGN KEY ("BabyId") REFERENCES "Babies" ("Id") ON DELETE CASCADE);
CREATE UNIQUE INDEX "IX_BabyLeapMarks_BabyId_LeapNumber" ON "BabyLeapMarks" ("BabyId", "LeapNumber");
"""

HOUSEHOLD = "6F1D2C3B-0000-4000-8000-000000000001"
JUNIPER = "6F1D2C3B-0000-4000-8000-0000000000B1"
ROWAN = "6F1D2C3B-0000-4000-8000-0000000000B2"
PARENT_A = "6F1D2C3B-0000-4000-8000-0000000000A1"
PARENT_B = "6F1D2C3B-0000-4000-8000-0000000000A2"  # Name NULL
GONE_USER = "6F1D2C3B-0000-4000-8000-0000000000A9"  # no Users row


def ticks(instant):
    """DateTimeOffset.UtcTicks, counted from 0001-01-01 independently of the script's epoch constant."""
    delta = instant - datetime(1, 1, 1, tzinfo=UTC)
    return (delta.days * 86400 + delta.seconds) * 10_000_000 + delta.microseconds * 10


def at(day, hour, minute=0):
    """A UTC instant on December `day`, 2026 (Stockholm is UTC+1 in December)."""
    return datetime(2026, 12, day, hour, minute, tzinfo=UTC)


def dto_json(instant):
    """How System.Text.Json writes a UTC DateTimeOffset: 7 fraction digits and `+00:00`."""
    return instant.strftime("%Y-%m-%dT%H:%M:%S.") + "%07d+00:00" % (instant.microsecond * 10)


class SampleDb:
    def __init__(self, conn):
        self.conn = conn
        self.counter = 0

    def event(self, baby, type_, start, end=None, data="{}", notes=None, user=PARENT_A,
              deleted=False, event_date=None):
        self.counter += 1
        event_id = "6F1D2C3B-0000-4000-8000-%012X" % (0xE00 + self.counter)
        self.conn.execute(
            'INSERT INTO "Events" VALUES (?,?,?,?,?,?,?,?,?,?,?,?)',
            (event_id, baby, type_, ticks(start), ticks(end) if end else None, data, notes, user,
             ticks(start), ticks(end or start), ticks(at(7, 19)) if deleted else None, event_date),
        )
        return event_id.lower()


def build_sample_db(conn, extra_household=False):
    """Two made-up babies, a week of every event type, and the legacy rows the export normalizes."""
    conn.executescript(SCHEMA)
    created = ticks(datetime(2026, 9, 20, 8, 0, tzinfo=UTC))
    conn.executemany('INSERT INTO "Users" VALUES (?,?,?,?,?)', [
        (PARENT_A, "parent.a@example.com", "Parent A", "en", created),
        (PARENT_B, "parent.b@example.com", None, "sv", created),
    ])
    conn.execute(
        'INSERT INTO "Households" VALUES (?,?,?,?,?,?,?,?,?,?)',
        (HOUSEHOLD, "ABCD-EFGH", created, 1, 1, 1, 1, 1, 15, 1),
    )
    conn.executemany('INSERT INTO "Babies" VALUES (?,?,?,?,?,?,?)', [
        (JUNIPER, HOUSEHOLD, "Juniper", "2026-09-20", "Sage", created, "2026-10-01"),
        (ROWAN, HOUSEHOLD, "Rowan", "2026-09-20", "Lavender", created + 1, None),
    ])
    if extra_household:
        conn.execute(
            'INSERT INTO "Households" ("Id","InviteCode","CreatedAt") VALUES (?,?,?)',
            ("6F1D2C3B-0000-4000-8000-000000000002", "WXYZ-1234", created + 5),
        )

    db = SampleDb(conn)
    for day in range(1, 8):
        # Night sleep across Stockholm midnight, a nap, a two-side breastfeed with a pause,
        # a bottle, diapers and the daily vitamin D dose.
        db.event(JUNIPER, "sleep", at(day - 1, 21) if day > 1 else at(1, 0), at(day, 5, 30))
        db.event(JUNIPER, "sleep", at(day, 10), at(day, 11, 15), notes="Nap in the pram" if day == 7 else None)
        segments = [
            {"side": "left", "startedAt": dto_json(at(day, 6)), "endedAt": dto_json(at(day, 6, 12))},
            {"side": "right", "startedAt": dto_json(at(day, 6, 20)), "endedAt": dto_json(at(day, 6, 31))},
        ]
        db.event(JUNIPER, "breast", at(day, 6), at(day, 6, 31),
                 data=json.dumps({"segments": segments, "recommendedStartSide": "left"}),
                 user=PARENT_B)
        db.event(JUNIPER, "bottle", at(day, 14), at(day, 14), data=json.dumps({"amountMl": 90 + day * 10}))
        db.event(JUNIPER, "diaper", at(day, 7), at(day, 7), data=json.dumps({"pee": True, "poop": False, "size": 0}))
        db.event(JUNIPER, "diaper", at(day, 15), at(day, 15), data=json.dumps({"pee": True, "poop": True, "size": 1}))
        db.event(JUNIPER, "vitamind", at(day, 8), at(day, 8), data=json.dumps({"drops": 5}),
                 event_date=None if day == 3 else "2026-12-%02d" % day)

    # A legacy diaper without size logged by a deleted user, and an empty diaper by a nameless one.
    db.event(JUNIPER, "diaper", at(7, 17), at(7, 17), data=json.dumps({"pee": False, "poop": True}),
             user=GONE_USER, notes="Before the size picker existed")
    db.event(JUNIPER, "diaper", at(7, 18), at(7, 18), data=json.dumps({"pee": False, "poop": False}), user=PARENT_B)
    for day, grams in ((1, 4100), (4, 4250), (7, 4420)):
        db.event(JUNIPER, "weight", at(day, 9), at(day, 9), data=json.dumps({"grams": grams}))
    db.event(ROWAN, "bottle", at(7, 12), at(7, 12), data=json.dumps({"amountMl": 60}))
    # Soft-deleted rows of several kinds: never exported.
    for type_, data in (("sleep", "{}"), ("bottle", '{"amountMl":30}'), ("vitamind", '{"drops":5}')):
        db.event(JUNIPER, type_, at(6, 22), at(6, 22, 30), data=data, deleted=True, event_date="2026-12-06")

    conn.executemany('INSERT INTO "BabyLeapMarks" VALUES (?,?,?,?,?,?)', [
        ("6F1D2C3B-0000-4000-8000-0000000000C1", JUNIPER, 1, "Completed", ticks(at(2, 9)), PARENT_A),
        ("6F1D2C3B-0000-4000-8000-0000000000C2", JUNIPER, 2, "InProgress", ticks(at(6, 9)), GONE_USER),
    ])
    conn.commit()


class ExportTests(unittest.TestCase):
    def setUp(self):
        self.dir = Path(tempfile.mkdtemp())
        self.db_path = self.dir / "sample.db"
        conn = sqlite3.connect(self.db_path)
        build_sample_db(conn)
        conn.close()

    def tearDown(self):
        shutil.rmtree(self.dir)

    def run_export(self, db_path=None, household_id=None):
        conn = exporter.open_readonly(db_path or self.db_path)
        try:
            return exporter.export(conn, household_id, now=FIXED_NOW)
        finally:
            conn.close()

    def events(self, document, type_):
        return [event for event in document["events"] if event["type"] == type_]

    # Ticks

    def test_ticks_match_known_dotnet_values(self):
        # new DateTimeOffset(2024, 1, 1, 0, 0, 0, TimeSpan.Zero).UtcTicks and DateTime.UnixEpoch.Ticks
        self.assertEqual(exporter.ticks_to_iso8601(638396640000000000), "2024-01-01T00:00:00.000Z")
        self.assertEqual(exporter.ticks_to_iso8601(621355968000000000), "1970-01-01T00:00:00.000Z")
        self.assertEqual(exporter.ticks_to_iso8601(638396640000000000 + 1_234_567), "2024-01-01T00:00:00.123Z")
        self.assertIsNone(exporter.ticks_to_iso8601(None))

    def test_ticks_round_trip_across_dst(self):
        for instant in (
            datetime(2026, 3, 29, 0, 59, 59, 999000, tzinfo=UTC),  # just before Stockholm's spring-forward
            datetime(2026, 3, 29, 1, 0, tzinfo=UTC),
            datetime(2026, 7, 1, 10, 0, 0, 5000, tzinfo=UTC),  # summer time, 5 ms
            datetime(2026, 10, 25, 0, 30, tzinfo=UTC),  # inside the autumn fall-back hour
        ):
            expected = instant.strftime("%Y-%m-%dT%H:%M:%S.") + "%03dZ" % (instant.microsecond // 1000)
            self.assertEqual(exporter.ticks_to_iso8601(ticks(instant)), expected)

    def test_normalizes_system_text_json_offsets(self):
        self.assertEqual(exporter.normalize_iso8601("2026-12-01T06:00:00.1234567+00:00"), "2026-12-01T06:00:00.123Z")
        self.assertEqual(exporter.normalize_iso8601("2026-12-01T07:00:00+01:00"), "2026-12-01T06:00:00.000Z")
        self.assertIsNone(exporter.normalize_iso8601("yesterday"))
        self.assertIsNone(exporter.normalize_iso8601("2026-02-30T06:00:00+00:00"))

    # Document

    def test_exports_household_preferences_and_babies(self):
        document, _ = self.run_export()
        self.assertEqual(document["schemaVersion"], 1)
        self.assertEqual(document["exportedAt"], "2026-12-07T20:00:00.000Z")
        self.assertEqual(document["household"]["id"], HOUSEHOLD.lower())
        self.assertEqual(document["household"]["preferences"], {
            "trackSleep": True, "trackFeed": True, "trackDiaper": True, "trackVitaminD": True,
            "trackDevelopment": True, "vitaminDWarningEnabled": True, "vitaminDWarningHour": 15,
        })
        self.assertEqual(document["babies"], [
            {"id": JUNIPER.lower(), "name": "Juniper", "birthDate": "2026-09-20", "dueDate": "2026-10-01",
             "avatarColor": "sage", "createdAt": "2026-09-20T08:00:00.000Z"},
            {"id": ROWAN.lower(), "name": "Rowan", "birthDate": "2026-09-20", "dueDate": None,
             "avatarColor": "lavender", "createdAt": "2026-09-20T08:00:00.000Z"},
        ])

    def test_exports_every_event_type_and_skips_soft_deleted(self):
        document, report = self.run_export()
        counts = {type_: len(self.events(document, type_)) for type_ in exporter.EVENT_TYPES}
        self.assertEqual(counts, {"sleep": 14, "bottle": 8, "breast": 7, "diaper": 16, "weight": 3, "vitamind": 7})
        self.assertEqual(report["skippedDeleted"], 3)
        self.assertEqual(report["warnings"], [])
        self.assertTrue(all(event["startTime"].endswith("Z") for event in document["events"]))

    def test_event_fields_and_payloads(self):
        document, _ = self.run_export()
        bottle = self.events(document, "bottle")[0]
        self.assertEqual(bottle["data"], {"amountMl": 100})
        self.assertEqual(bottle["startTime"], "2026-12-01T14:00:00.000Z")
        self.assertEqual(bottle["loggedByName"], "Parent A")
        self.assertEqual(self.events(document, "weight")[-1]["data"], {"grams": 4420})
        nap = [event for event in self.events(document, "sleep") if event["notes"]]
        self.assertEqual([event["notes"] for event in nap], ["Nap in the pram"])
        self.assertEqual(self.events(document, "sleep")[0]["data"], {})

    def test_breastfeed_segments_are_kept(self):
        document, _ = self.run_export()
        feed = self.events(document, "breast")[0]
        self.assertEqual(feed["data"], {
            "segments": [
                {"side": "left", "startedAt": "2026-12-01T06:00:00.000Z", "endedAt": "2026-12-01T06:12:00.000Z"},
                {"side": "right", "startedAt": "2026-12-01T06:20:00.000Z", "endedAt": "2026-12-01T06:31:00.000Z"},
            ],
            "recommendedStartSide": "left",
        })
        self.assertIsNone(feed["loggedByName"])  # Users.Name is NULL

    def test_diaper_sizes_normalized(self):
        document, _ = self.run_export()
        diapers = self.events(document, "diaper")
        self.assertEqual(diapers[0]["data"], {"pee": True, "poop": False, "size": "small"})
        self.assertEqual(diapers[1]["data"], {"pee": True, "poop": True, "size": "large"})
        legacy, empty = diapers[-2], diapers[-1]
        self.assertEqual(legacy["data"], {"pee": False, "poop": True, "size": "small"})
        self.assertIsNone(legacy["loggedByName"])  # CreatedByUserId has no Users row
        self.assertEqual(empty["data"], {"pee": False, "poop": False})

    def test_vitamin_d_event_date_derived_when_missing(self):
        document, _ = self.run_export()
        dates = [event["eventDate"] for event in self.events(document, "vitamind")]
        self.assertEqual(dates, ["2026-12-%02d" % day for day in range(1, 8)])

    def test_leap_marks(self):
        document, _ = self.run_export()
        self.assertEqual(document["leapMarks"], [
            {"id": "6f1d2c3b-0000-4000-8000-0000000000c1", "babyId": JUNIPER.lower(), "leapNumber": 1,
             "mark": "completed", "markedAt": "2026-12-02T09:00:00.000Z", "markedByName": "Parent A"},
            {"id": "6f1d2c3b-0000-4000-8000-0000000000c2", "babyId": JUNIPER.lower(), "leapNumber": 2,
             "mark": "inProgress", "markedAt": "2026-12-06T09:00:00.000Z", "markedByName": None},
        ])

    # Malformed legacy rows

    def test_warns_and_normalizes_malformed_rows(self):
        conn = sqlite3.connect(self.db_path)
        db = SampleDb(conn)
        db.counter = 0x100
        bad_segments = json.dumps({"segments": [
            {"side": "middle", "startedAt": dto_json(at(5, 3))},
            {"side": "left", "startedAt": "not a date"},
            {"side": "right", "startedAt": dto_json(at(5, 3)), "endedAt": dto_json(at(5, 3, 9))},
        ]})
        broken = db.event(JUNIPER, "breast", at(5, 3), at(5, 3, 9), data=bad_segments)
        no_segments = db.event(JUNIPER, "breast", at(5, 4), at(5, 4, 9), data='{"Segments": null}')
        db.event(JUNIPER, "bottle", at(5, 4), at(5, 4), data='{"oops": 1}')
        duplicate = db.event(JUNIPER, "vitamind", at(5, 20), at(5, 20), data='{"drops":5}', event_date="2026-12-05")
        conn.commit()
        conn.close()

        document, report = self.run_export()
        by_id = {event["id"]: event for event in document["events"]}
        self.assertEqual([segment["side"] for segment in by_id[broken]["data"]["segments"]], ["right"])
        self.assertEqual(by_id[no_segments]["data"], {"segments": []})
        self.assertNotIn(duplicate, by_id)
        self.assertEqual(len(self.events(document, "bottle")), 8)
        self.assertEqual(len(report["warnings"]), 6)
        self.assertTrue(any("duplicate vitamin D" in warning for warning in report["warnings"]))

    # Households

    def test_multiple_households_need_an_id(self):
        conn = sqlite3.connect(self.db_path)
        conn.execute('INSERT INTO "Households" ("Id","InviteCode","CreatedAt") VALUES (?,?,?)',
                     ("6F1D2C3B-0000-4000-8000-000000000002", "WXYZ-1234", 1))
        conn.commit()
        conn.close()
        with self.assertRaises(exporter.ExportError) as error:
            self.run_export()
        self.assertIn("pass --household-id", str(error.exception))
        self.assertIn("Juniper, Rowan", str(error.exception))
        document, _ = self.run_export(household_id=HOUSEHOLD.lower())
        self.assertEqual(len(document["babies"]), 2)
        other, _ = self.run_export(household_id="6f1d2c3b-0000-4000-8000-000000000002")
        self.assertEqual((other["babies"], other["events"]), ([], []))

    # Read-only

    def test_connection_is_read_only_and_file_untouched(self):
        before = self.db_path.read_bytes()
        conn = exporter.open_readonly(self.db_path)
        with self.assertRaises(sqlite3.OperationalError):
            conn.execute('DELETE FROM "Events"')
        conn.close()
        self.run_export()
        self.assertEqual(self.db_path.read_bytes(), before)

    def test_opens_wal_backup_without_sidecars(self):
        source = sqlite3.connect(self.db_path)
        source.execute("PRAGMA journal_mode=WAL")
        backup_path = self.dir / "backup.db"
        backup = sqlite3.connect(backup_path)
        source.backup(backup)
        backup.close()
        source.close()
        self.assertFalse((self.dir / "backup.db-wal").exists())
        document, _ = self.run_export(backup_path)
        self.assertEqual(len(document["events"]), 55)

    # CLI

    def test_cli_writes_json_and_summary(self):
        output = self.dir / "out.json"
        stdout = io.StringIO()
        with redirect_stdout(stdout):
            code = exporter.main([str(self.db_path), "-o", str(output)])
        self.assertEqual(code, 0)
        self.assertEqual(json.loads(output.read_text(encoding="utf-8"))["schemaVersion"], 1)
        text = stdout.getvalue()
        self.assertIn("diaper         16", text)
        self.assertIn("soft-deleted   3", text)
        self.assertIn("earliest       2026-12-01T00:00:00.000Z", text)

    def test_cli_fails_on_missing_database(self):
        stderr = io.StringIO()
        with redirect_stderr(stderr):
            code = exporter.main([str(self.dir / "missing.db"), "-o", str(self.dir / "out.json")])
        self.assertEqual(code, 1)
        self.assertIn("Database not found", stderr.getvalue())

    # The iOS round-trip fixture is this script's output for the sample database.

    def test_ios_fixture_is_current(self):
        document, _ = self.run_export()
        text = json.dumps(document, ensure_ascii=False, indent=2) + "\n"
        if os.environ.get("BABYTABS_UPDATE_FIXTURE"):
            FIXTURE.parent.mkdir(parents=True, exist_ok=True)
            FIXTURE.write_text(text, encoding="utf-8")
        self.assertEqual(FIXTURE.read_text(encoding="utf-8"), text,
                         "Regenerate with BABYTABS_UPDATE_FIXTURE=1 python3 -m unittest scripts/test_export_nas_sqlite.py")


if __name__ == "__main__":
    unittest.main()
