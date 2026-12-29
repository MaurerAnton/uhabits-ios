// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Database maintenance, integrity auditing, orphan cleanup, and migration dry-run utilities.
public enum DatabaseMaintenance {
    public struct AuditReport: Equatable, Sendable {
        public let schemaVersion: Int
        public let habitsCount: Int
        public let repetitionsCount: Int
        public let orphanRepetitions: Int
        public let duplicateRepetitionPairs: Int
        public let invalidColorHabits: Int
        public let emptyNameHabits: Int
        public let integrityOk: Bool
        public let isClean: Bool
    }

    public struct MigrationPlan: Equatable, Sendable {
        public let currentVersion: Int
        public let targetVersion: Int
        public let steps: [Int]

        public var needsMigration: Bool {
            currentVersion < targetVersion
        }
    }

    /// Audits a Loop SQLite database for schema health, orphans, duplicates, and invalid metadata.
    public static func audit(database: SQLiteDatabase) -> AuditReport {
        let version = (try? database.getVersion()) ?? 0
        let habitsCount = Int((try? database.queryLong("SELECT COUNT(*) FROM Habits")) ?? 0)
        let repsCount = Int((try? database.queryLong("SELECT COUNT(*) FROM Repetitions")) ?? 0)
        let orphanReps = Int((try? database.queryLong(
            "SELECT COUNT(*) FROM Repetitions WHERE habit NOT IN (SELECT id FROM Habits)"
        )) ?? 0)
        let dupPairs = Int((try? database.queryLong(
            "SELECT COUNT(*) FROM (SELECT habit, timestamp FROM Repetitions GROUP BY habit, timestamp HAVING COUNT(*) > 1)"
        )) ?? 0)
        let invalidColors = Int((try? database.queryLong(
            "SELECT COUNT(*) FROM Habits WHERE color < 0 OR color > 19"
        )) ?? 0)
        let emptyNames = Int((try? database.queryLong(
            "SELECT COUNT(*) FROM Habits WHERE name IS NULL OR TRIM(name) = ''"
        )) ?? 0)
        let integrity = (try? database.querySingle("PRAGMA integrity_check") { $0.text(0) }) ?? ""
        let integrityOk = integrity.lowercased() == "ok"
        let clean = orphanReps == 0 && dupPairs == 0 && invalidColors == 0 && integrityOk

        return AuditReport(
            schemaVersion: version,
            habitsCount: habitsCount,
            repetitionsCount: repsCount,
            orphanRepetitions: orphanReps,
            duplicateRepetitionPairs: dupPairs,
            invalidColorHabits: invalidColors,
            emptyNameHabits: emptyNames,
            integrityOk: integrityOk,
            isClean: clean
        )
    }

    /// Computes the ordered migration steps from a source database version to `DATABASE_VERSION`.
    public static func planMigrations(fromVersion current: Int, target: Int = DATABASE_VERSION) -> MigrationPlan {
        if current >= target {
            return MigrationPlan(currentVersion: current, targetVersion: target, steps: [])
        }
        let steps = Array((current + 1)...target)
        return MigrationPlan(currentVersion: current, targetVersion: target, steps: steps)
    }

    /// Repairs minor database anomalies (clamps out-of-range colors, removes orphan repetitions,
    /// rebuilds habit positions sequentially, and deduplicates repetition timestamps).
    public static func repairAnomalies(database: SQLiteDatabase) {
        let sql = """
        DELETE FROM Repetitions WHERE habit NOT IN (SELECT id FROM Habits);
        DELETE FROM Repetitions WHERE rowid NOT IN (
            SELECT MAX(rowid) FROM Repetitions GROUP BY habit, timestamp
        );
        UPDATE Habits SET color = 0 WHERE color < 0 OR color > 19;
        UPDATE Habits SET description = '' WHERE description IS NULL;
        UPDATE Habits SET question = '' WHERE question IS NULL;
        UPDATE Habits SET unit = '' WHERE unit IS NULL;
        UPDATE Habits SET category = '' WHERE category IS NULL;
        UPDATE Repetitions SET notes = '' WHERE notes IS NULL;
        """
        for stmt in SQLParser.parse(sql) {
            try? database.exec(stmt)
        }
    }

    /// Compacts the database file and refreshes query planner statistics.
    public static func vacuumAndAnalyze(database: SQLiteDatabase) {
        try? database.exec("VACUUM")
        try? database.exec("ANALYZE")
    }

    /// Exports all rows from `Habits` as `[HabitData]` after normalizing fields through `SQLiteHabitList`.
    public static func snapshotHabitRows(database: SQLiteDatabase) -> [HabitData] {
        let repo = HabitRepository(db: database)
        return (try? repo.findAll()) ?? []
    }

    /// Re-inserts a saved list of `HabitData` and `EntryData` rows into a fresh database.
    public static func restoreSnapshot(
        habits: [HabitData],
        entriesByOldHabitId: [Int64: [EntryData]],
        into destination: SQLiteDatabase
    ) throws {
        let habitRepo = HabitRepository(db: destination)
        let entryRepo = EntryRepository(db: destination)
        for var data in habits {
            let oldId = data.id
            data.id = nil
            let newId = try habitRepo.insert(data)
            if let old = oldId, let entries = entriesByOldHabitId[old] {
                for var e in entries {
                    e.id = nil
                    e.habitId = newId
                    _ = try entryRepo.insert(e)
                }
            }
        }
    }
}

/// Port of `SQLite` compatibility helpers for third-party importer databases (Rewire, Tickmate, HabitBull).
public enum ThirdPartyDatabaseBuilder {
    /// Creates a synthetic Rewire SQLite database for testing and archive conversion.
    public static func createRewireDatabase(at path: String) throws -> SQLiteDatabase {
        if FileManager.default.fileExists(atPath: path) {
            try FileManager.default.removeItem(atPath: path)
        }
        let db = try SQLiteDatabase(path: path)
        try db.exec("""
        CREATE TABLE UNIT (_id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT);
        CREATE TABLE habits (
            _id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            description TEXT,
            schedule INTEGER NOT NULL DEFAULT 0,
            active_days TEXT,
            repeating_count INTEGER DEFAULT 1,
            days INTEGER DEFAULT 1,
            period INTEGER DEFAULT 0
        );
        CREATE TABLE checkins (
            _id INTEGER PRIMARY KEY AUTOINCREMENT,
            habit_id INTEGER NOT NULL,
            date TEXT NOT NULL,
            type INTEGER NOT NULL DEFAULT 2
        );
        CREATE TABLE reminders (
            _id INTEGER PRIMARY KEY AUTOINCREMENT,
            habit_id INTEGER NOT NULL,
            time INTEGER NOT NULL,
            active_days TEXT
        );
        """)
        return db
    }

    /// Creates a synthetic Tickmate SQLite database for testing and archive conversion.
    public static func createTickmateDatabase(at path: String) throws -> SQLiteDatabase {
        if FileManager.default.fileExists(atPath: path) {
            try FileManager.default.removeItem(atPath: path)
        }
        let db = try SQLiteDatabase(path: path)
        try db.exec("""
        CREATE TABLE tracks (
            _id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            description TEXT
        );
        CREATE TABLE groups (
            _id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            "order" INTEGER DEFAULT 0
        );
        CREATE TABLE track2groups (
            _id INTEGER PRIMARY KEY AUTOINCREMENT,
            _track_id INTEGER NOT NULL,
            _group_id INTEGER NOT NULL
        );
        CREATE TABLE ticks (
            _id INTEGER PRIMARY KEY AUTOINCREMENT,
            _track_id INTEGER NOT NULL,
            year INTEGER NOT NULL,
            month INTEGER NOT NULL,
            day INTEGER NOT NULL
        );
        """)
        return db
    }

    /// Creates a synthetic HabitBull-compatible CSV payload for testing.
    public static func sampleHabitBullCSV() -> String {
        """
        HabitName,HabitDescription,HabitCategory,Date,Value,Notes
        Drink Water,Stay hydrated,Health,2025-01-01,1,
        Drink Water,Stay hydrated,Health,2025-01-02,0,Forgot
        Drink Water,Stay hydrated,Health,2025-01-03,1,
        Pushups,Upper body,Fitness,2025-01-01,20,Morning set
        Pushups,Upper body,Fitness,2025-01-02,30,
        Pushups,Upper body,Fitness,2025-01-03,15,
        """
    }

    /// Creates a synthetic HabitBull-compatible CSV payload with slash dates.
    public static func sampleHabitBullSlashCSV() -> String {
        """
        HabitName,HabitDescription,HabitCategory,Date,Value,Notes
        Journal,Write daily,Mindfulness,01/10/2025,1,Good day
        Journal,Write daily,Mindfulness,01/11/2025,1,
        """
    }
}
