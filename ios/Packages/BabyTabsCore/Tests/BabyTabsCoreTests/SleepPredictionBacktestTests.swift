import Foundation
import SQLite3
import Testing

@testable import BabyTabsCore

/// One baby's sleeps read from a backup, for the walk-forward backtest.
nonisolated struct BacktestBaby {
    let name: String
    let birthDate: String
    let dueDate: String?
    let sleeps: [SleepInterval]
}

/// Reads real history for the opt-in backtest. Read-only: nothing here writes to the source.
nonisolated enum BacktestSource {
    struct SQLiteError: Error, CustomStringConvertible { let description: String }

    /// What the backtest needs from an archived `schemaVersion: 1` JSON export.
    private struct Export: Decodable {
        struct Baby: Decodable {
            let id: UUID
            let name: String
            let birthDate: String
            let dueDate: String?
        }
        struct Event: Decodable {
            let babyId: UUID
            let type: String
            let startTime: Date
            let endTime: Date?
        }
        let babies: [Baby]
        let events: [Event]
    }

    /// An archived JSON export (deleted rows already dropped).
    static func json(at url: URL) throws -> [BacktestBaby] {
        let document = try LocalEventJSON.makeDecoder().decode(Export.self, from: Data(contentsOf: url))
        return document.babies.map { baby in
            BacktestBaby(
                name: baby.name, birthDate: baby.birthDate, dueDate: baby.dueDate,
                sleeps: document.events
                    .filter { $0.babyId == baby.id && $0.type == "sleep" }
                    .map { SleepInterval(start: $0.startTime, end: $0.endTime) }
            )
        }
    }

    /// The NAS SQLite database (or a `.backup` copy), opened read-only. `immutable` reports whether
    /// the WAL-without-sidecar fallback was needed.
    static func sqlite(at url: URL) throws -> (babies: [BacktestBaby], immutable: Bool) {
        var immutable = false
        var db = try open(url, immutable: false)
        if sqlite3_exec(db, "SELECT count(*) FROM sqlite_master", nil, nil, nil) != SQLITE_OK {
            // A WAL database with no -wal file can't be opened with mode=ro; with no -wal there is
            // nothing un-checkpointed, so immutable=1 reads the same data (AGENTS.md).
            sqlite3_close(db)
            guard !FileManager.default.fileExists(atPath: url.path + "-wal") else {
                throw SQLiteError(description: "Cannot open \(url.lastPathComponent) read-only")
            }
            db = try open(url, immutable: true)
            immutable = true
        }
        defer { sqlite3_close(db) }

        var babies: [BacktestBaby] = []
        for row in try rows(db, "SELECT Id, Name, BirthDate, DueDate FROM Babies") {
            let sleeps = try rows(
                db,
                """
                SELECT StartTime, EndTime FROM Events
                WHERE BabyId = ? AND lower(Type) = 'sleep' AND DeletedAt IS NULL ORDER BY StartTime
                """, binding: row[0] ?? ""
            ).compactMap { r -> SleepInterval? in
                guard let start = r[0].flatMap(Int64.init) else { return nil }
                return SleepInterval(start: date(ticks: start), end: r[1].flatMap(Int64.init).map(date(ticks:)))
            }
            babies.append(BacktestBaby(name: row[1] ?? "", birthDate: row[2] ?? "", dueDate: row[3], sleeps: sleeps))
        }
        return (babies, immutable)
    }

    /// .NET UTC ticks: 100 ns since 0001-01-01; this many is the Unix epoch.
    static func date(ticks: Int64) -> Date {
        Date(timeIntervalSince1970: Double(ticks - 621_355_968_000_000_000) / 10_000_000)
    }

    private static func open(_ url: URL, immutable: Bool) throws -> OpaquePointer? {
        var db: OpaquePointer?
        let uri = url.absoluteString + "?mode=ro" + (immutable ? "&immutable=1" : "")
        guard sqlite3_open_v2(uri, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK else {
            sqlite3_close(db)
            throw SQLiteError(description: "Cannot open \(url.lastPathComponent)")
        }
        return db
    }

    private static func rows(_ db: OpaquePointer?, _ sql: String, binding value: String? = nil) throws -> [[String?]] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw SQLiteError(description: String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(statement) }
        // SQLITE_TRANSIENT: SQLite copies the string before this call returns.
        if let value { sqlite3_bind_text(statement, 1, value, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
        var out: [[String?]] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            out.append(
                (0..<sqlite3_column_count(statement)).map { i in
                    sqlite3_column_text(statement, i).map { String(cString: $0) }
                })
        }
        return out
    }
}

@Suite(.serialized) struct SleepPredictionBacktestTests {
    private static let jsonPath = ProcessInfo.processInfo.environment["BABYTABS_BACKTEST_JSON"]
    private static let sqlitePath = ProcessInfo.processInfo.environment["BABYTABS_BACKTEST_SQLITE"]

    private static func report(_ babies: [BacktestBaby], source: String) {
        print("Backtest (\(source)): walk-forward nap-start MAE, last 30 days, refit per prediction")
        for baby in babies {
            guard let last = baby.sleeps.compactMap(\.end).max() else { continue }
            let r = NapBacktest.run(
                sleeps: baby.sleeps, birthDate: baby.birthDate, dueDate: baby.dueDate, now: last.addingTimeInterval(60))
            print(
                String(
                    format: "  %@ · n=%d · two-process %.1f min · slot-EWMA %.1f min · static prior %.1f min",
                    baby.name, r.count, r.engine, r.slotEWMA, r.staticPrior))
        }
    }

    // MARK: Opt-in runs on real data (skipped unless the variable is set)

    @Test("backtest on BABYTABS_BACKTEST_JSON", .enabled(if: jsonPath != nil))
    func realJSON() throws {
        Self.report(try BacktestSource.json(at: URL(fileURLWithPath: Self.jsonPath!)), source: "JSON")
    }

    @Test("backtest on BABYTABS_BACKTEST_SQLITE", .enabled(if: sqlitePath != nil))
    func realSQLite() throws {
        Self.report(try BacktestSource.sqlite(at: URL(fileURLWithPath: Self.sqlitePath!)).babies, source: "SQLite")
    }

    // MARK: Loaders, on synthetic fixtures

    private static let lastDay = "2026-11-20"
    private static let synthetic = SyntheticBaby.generate(
        .init(seed: 5, firstWake: (120, 140)), lastDay: lastDay, days: 40)

    private func tempURL(_ ext: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("backtest-\(UUID().uuidString).\(ext)")
    }

    @Test("reads only sleeps from a JSON export")
    func jsonFixture() throws {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let babyId = "00000000-0000-4000-8000-0000000000b1"
        var events: [[String: Any]] = Self.synthetic.map { s in
            [
                "id": UUID().uuidString.lowercased(), "babyId": babyId, "type": "sleep",
                "startTime": iso.string(from: s.start), "endTime": iso.string(from: s.end!),
                "createdAt": iso.string(from: s.start), "updatedAt": iso.string(from: s.end!),
                "data": [:] as [String: Any],
            ]
        }
        events.append([
            "id": UUID().uuidString.lowercased(), "babyId": babyId, "type": "bottle",
            "startTime": iso.string(from: Self.synthetic[0].start),
            "createdAt": iso.string(from: Self.synthetic[0].start),
            "updatedAt": iso.string(from: Self.synthetic[0].start), "data": ["amountMl": 90],
        ])
        let document: [String: Any] = [
            "schemaVersion": 1,
            "household": [
                "id": "00000000-0000-4000-8000-000000000001", "createdAt": "2026-06-01T08:00:00.000Z",
                "preferences": [
                    "trackSleep": true, "trackFeed": true, "trackDiaper": true, "trackVitaminD": true,
                    "trackDevelopment": true, "vitaminDWarningEnabled": true, "vitaminDWarningHour": 14,
                ],
            ],
            "babies": [
                [
                    "id": babyId, "name": "Testbaby", "birthDate": "2026-06-01", "dueDate": "2026-06-10",
                    "avatarColor": "sage", "createdAt": "2026-06-01T08:00:00.000Z",
                ]
            ],
            "events": events,
            "leapMarks": [] as [Any],
        ]
        let url = tempURL("json")
        defer { try? FileManager.default.removeItem(at: url) }
        try JSONSerialization.data(withJSONObject: document).write(to: url)

        let babies = try BacktestSource.json(at: url)
        #expect(babies.count == 1)
        #expect(babies.first?.dueDate == "2026-06-10")
        #expect(babies.first?.sleeps.count == Self.synthetic.count)
        Self.report(babies, source: "JSON fixture")
    }

    @Test("reads a WAL-mode SQLite backup with no -wal sidecar read-only, skipping deleted rows")
    func sqliteFixture() throws {
        let url = tempURL("db")
        defer { for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: url.path + suffix) } }
        var db: OpaquePointer?
        #expect(sqlite3_open(url.path, &db) == SQLITE_OK)
        func exec(_ sql: String) { #expect(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK, "\(sql)") }
        exec("PRAGMA journal_mode=WAL")
        exec(
            """
            CREATE TABLE Babies (Id TEXT PRIMARY KEY, Name TEXT NOT NULL, BirthDate TEXT NOT NULL, DueDate TEXT NULL);
            CREATE TABLE Events (Id TEXT PRIMARY KEY, BabyId TEXT NOT NULL, Type TEXT NOT NULL, StartTime INTEGER NOT NULL,
                                 EndTime INTEGER NULL, DeletedAt INTEGER NULL);
            INSERT INTO Babies VALUES ('B1', 'Testbaby', '2026-06-01', NULL);
            """)
        func ticks(_ date: Date) -> Int64 {
            621_355_968_000_000_000 + Int64((date.timeIntervalSince1970 * 10_000_000).rounded())
        }
        for (i, s) in Self.synthetic.enumerated() {
            // The backend wrote "Sleep"; match it case-insensitively.
            exec(
                "INSERT INTO Events VALUES ('E\(i)', 'B1', '\(i.isMultiple(of: 2) ? "Sleep" : "sleep")', \(ticks(s.start)), \(ticks(s.end!)), NULL)"
            )
        }
        let first = Self.synthetic[0].start
        exec(
            "INSERT INTO Events VALUES ('D1', 'B1', 'sleep', \(ticks(first)), \(ticks(first.addingTimeInterval(600))), \(ticks(first)))"
        )
        exec("INSERT INTO Events VALUES ('X1', 'B1', 'bottle', \(ticks(first)), NULL, NULL)")
        exec("PRAGMA wal_checkpoint(TRUNCATE)")
        sqlite3_close(db)
        // A `.backup` copy arrives without sidecars; Apple's SQLite keeps an empty -wal, so drop it.
        for suffix in ["-wal", "-shm"] { try? FileManager.default.removeItem(atPath: url.path + suffix) }

        let (babies, immutable) = try BacktestSource.sqlite(at: url)
        #expect(immutable)
        let baby = try #require(babies.first)
        #expect(baby.sleeps.count == Self.synthetic.count)
        #expect(abs(baby.sleeps[0].start.timeIntervalSince(first)) < 0.001)
        Self.report(babies, source: "SQLite fixture")
    }
}
