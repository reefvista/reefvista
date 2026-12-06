import Foundation
import Testing
import ReefCore
@testable import ReefServerLib

/// Backups by the server and safe migrations (since 2026-11-30; invented values only).
@Suite("Backup and migration")
struct BackupTests {
    func temporaryFolder() throws -> String {
        let f = FileManager.default.temporaryDirectory.appending(path: "reefvista-backup-\(UUID().uuidString)").path
        try FileManager.default.createDirectory(atPath: f, withIntermediateDirectories: true)
        return f
    }

    @Test func backupIsOneCheckedFileAndOldOnesArePruned() async throws {
        let folder = try temporaryFolder()
        let store = try Store(pathname: folder + "/db.sqlite")
        var m = MeasurementRecord(time: 1_700_000_000); m.calcium = 431
        _ = try await store.createMeasurement(m)
        let target = folder + "/backups"
        let start = Date(timeIntervalSince1970: 1_790_000_000)
        for day in 0..<5 { try await store.backup(to: target, keep: 3, date: start.addingTimeInterval(Double(day) * 86_400)) }
        // a backup by hand with its own prefix is not pruned by the daily ones
        try "x".write(toFile: target + "/reefvista-manual-2020-01-01_0300.sqlite", atomically: true, encoding: .utf8)
        try await store.backup(to: target, keep: 3, date: start.addingTimeInterval(6 * 86_400))
        let files = try FileManager.default.contentsOfDirectory(atPath: target).sorted()
        #expect(files.filter { $0.hasPrefix("reefvista-2") }.count == 3)
        #expect(files.contains("reefvista-manual-2020-01-01_0300.sqlite"))
        #expect(!files.contains { $0.hasSuffix("-wal") || $0.hasSuffix("-shm") })
        // the copy is complete and readable on its own
        let newest = target + "/" + files.filter { $0.hasPrefix("reefvista-2") }.last!
        let copy = try SQLiteConnection(pathname: newest, readOnly: true)
        #expect(try copy.query("SELECT calcium FROM measurement").first?["calcium"]?.double == 431)
        #expect(try copy.query("PRAGMA journal_mode").first?["journal_mode"]?.string == "delete")
        // the command line way (also while the server holds the database open)
        let file = try Backup.save(database: folder + "/db.sqlite", to: folder + "/cli", prefix: "reefvista-", keep: 30)
        #expect(FileManager.default.fileExists(atPath: file))
        #expect(throws: (any Error).self) { try Backup.save(database: folder + "/missing.sqlite", to: folder + "/cli") }
    }

    @Test func olderSchemaIsCopiedBeforeTheMigration() async throws {
        let folder = try temporaryFolder()
        let path = folder + "/db.sqlite"
        do { let s = try Store(pathname: path); var m = MeasurementRecord(time: 1_700_000_000); m.kh = 8.4; _ = try await s.createMeasurement(m) }
        #expect(!FileManager.default.fileExists(atPath: folder + "/backups"))   // a new database is not copied
        do { let raw = try SQLiteConnection(pathname: path); try raw.exec("PRAGMA user_version = 17") }
        _ = try Store(pathname: path)
        let copies = try FileManager.default.contentsOfDirectory(atPath: folder + "/backups")
        #expect(copies.count == 1 && copies[0].hasPrefix("reefvista-before-v\(Store.version)-"))
        let copy = try SQLiteConnection(pathname: folder + "/backups/" + copies[0], readOnly: true)
        #expect(try copy.query("PRAGMA user_version").first?["user_version"]?.int == 17)
    }

    /// A failing step leaves the database at its old version (one transaction) instead of half migrated.
    @Test func failedMigrationIsRolledBack() async throws {
        let folder = try temporaryFolder()
        let path = folder + "/db.sqlite"
        do { _ = try Store(pathname: path) }
        do {
            let raw = try SQLiteConnection(pathname: path)
            // version 13 with an unreadable settings document: step 14 reads it as JSON and fails
            try raw.exec("PRAGMA user_version = 13; INSERT OR REPLACE INTO setting (key, value) VALUES ('app', '{broken');")
            try raw.exec("CREATE TABLE marker (x INTEGER)")
        }
        #expect(throws: (any Error).self) { _ = try Store(pathname: path, backupFolder: folder + "/copies") }
        let raw = try SQLiteConnection(pathname: path)
        #expect(try raw.query("PRAGMA user_version").first?["user_version"]?.int == 13)
        #expect(try raw.query("SELECT value FROM setting WHERE key = 'app'").first?["value"]?.string == "{broken")
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder + "/copies").count == 1)
    }
}
