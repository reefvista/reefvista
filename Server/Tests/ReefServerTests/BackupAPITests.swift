import Foundation
import Hummingbird
import HummingbirdTesting
import ReefCore
import Testing
@testable import ReefServerLib

/// Backup card in the settings (since 2026-12-04): permissions, list, back up now, download without login data. Invented values only.
@Suite("Backup card")
struct BackupAPITests {
    func temporaryFolder() throws -> String {
        let f = FileManager.default.temporaryDirectory.appending(path: "reefvista-backupapi-\(UUID().uuidString)").path
        try FileManager.default.createDirectory(atPath: f, withIntermediateDirectories: true)
        return f
    }

    func mode(_ path: String) throws -> Int {
        try #require(FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? NSNumber).intValue
    }

    @Test func backupsAndDatabaseOnlyForTheOwner() async throws {
        let folder = try temporaryFolder()
        let store = try Store(pathname: folder + "/db.sqlite")
        #expect(try mode(folder + "/db.sqlite") == 0o600)
        let file = try await store.backup(to: folder + "/new/backups")
        #expect(try mode(file) == 0o600)
        #expect(try mode(folder + "/new/backups") == 0o700)
    }

    @Test func onlyBackupNamesAreListed() {
        #expect(Backup.kind(of: "reefvista-2026-12-04_0300.sqlite") == "daily")
        #expect(Backup.kind(of: "reefvista-2026-12-04_0300-2.sqlite") == "daily")
        #expect(Backup.kind(of: "reefvista-manual-2026-12-04_1340.sqlite") == "manual")
        #expect(Backup.kind(of: "reefvista-before-v19-2026-12-04_1340.sqlite") == "update")
        for other in ["reefvista.sqlite", "reefvista-2026-12-04_0300.sqlite-wal", "reefvista-manual-x.sqlite", "../reefvista-2026-12-04_0300.sqlite",
                      "reefvista-before-v-2026-12-04_1340.sqlite", "reefvista-2026-12-04_0300-.sqlite", ".reefvista-abc.partial"] {
            #expect(Backup.kind(of: other) == nil, "\(other)")
        }
    }

    @Test func listBackUpNowAndDownloadWithoutLoginData() async throws {
        let folder = try temporaryFolder()
        let store = try Store(pathname: folder + "/db.sqlite")
        var m = MeasurementRecord(time: 1_700_000_000); m.calcium = 437
        _ = try await store.createMeasurement(m)
        #expect(try await store.createFirstUser(name: "tester", passwordText: "invented-password-1"))
        _ = try await store.createMCPToken(name: "agent")
        try await store.setUsageStats(enabled: true, language: "de")
        let settings = BackupSettings(folder: folder + "/backups", daily: true, at: "04:30", keep: 12)
        try "not a backup".write(toFile: folder + "/backups-other.txt", atomically: true, encoding: .utf8)
        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin, backups: settings))
        try await app.test(.router) { client in
            try await client.execute(uri: "/api/backups", method: .get) { r in
                let o = try JSONDecoder().decode(BackupOverview.self, from: Data(buffer: r.body))
                #expect(o.daily && o.at == "04:30" && o.keep == 12 && o.keepManual == 20 && o.backups.isEmpty)
            }
            let name = try await client.execute(uri: "/api/backups", method: .post) { r in
                #expect(r.status == .created)
                let f = try JSONDecoder().decode(BackupFile.self, from: Data(buffer: r.body))
                #expect(f.kind == "manual" && f.size > 0)
                return f.name
            }
            // a second backup by hand right away is refused, so clicks do not push out older backups
            try await client.execute(uri: "/api/backups", method: .post) { r in #expect(r.status == .tooManyRequests) }
            try await client.execute(uri: "/api/backups", method: .get) { r in
                let o = try JSONDecoder().decode(BackupOverview.self, from: Data(buffer: r.body))
                #expect(o.backups.map(\.name) == [name])
            }
            try await client.execute(uri: "/api/backups/\(name)", method: .get) { r in
                #expect(r.status == .ok)
                #expect(r.headers[.contentDisposition]?.contains(name) == true)
                let copy = folder + "/download.sqlite"
                try Data(buffer: r.body).write(to: URL(fileURLWithPath: copy))
                let c = try SQLiteConnection(pathname: copy, readOnly: true)
                #expect(try c.query("SELECT calcium FROM measurement").first?["calcium"]?.double == 437)
                #expect(try c.query("SELECT COUNT(*) AS n FROM user").first?["n"]?.int == 0)
                #expect(try c.query("SELECT COUNT(*) AS n FROM session").first?["n"]?.int == 0)
                #expect(try c.query("SELECT value FROM setting WHERE key = 'mcpTokens'").isEmpty)
                #expect(try c.query("SELECT value FROM setting WHERE key = 'usageStats'").isEmpty)
                // nothing of the hash remains in free pages either
                #expect(try Data(contentsOf: URL(fileURLWithPath: copy)).range(of: Data("tester".utf8)) == nil)
            }
            // the backup on the server keeps its login data
            let kept = try SQLiteConnection(pathname: settings.folder + "/" + name, readOnly: true)
            #expect(try kept.query("SELECT COUNT(*) AS n FROM user").first?["n"]?.int == 1)
            for wrong in ["reefvista.sqlite", "..%2Fdb.sqlite", "backups-other.txt", "reefvista-2020-01-01_0300.sqlite"] {
                try await client.execute(uri: "/api/backups/\(wrong)", method: .get) { r in #expect(r.status == .notFound, "\(wrong)") }
            }
        }
    }

    /// Counts set in the app (since 2026-12-10): at least 7, stored in the database, used by the next backup by hand; nothing is
    /// removed when the count is changed.
    @Test func countsSetInTheAppKeepAtLeastAWeek() async throws {
        let folder = try temporaryFolder()
        let store = try Store(pathname: folder + "/db.sqlite")
        let settings = BackupSettings(folder: folder + "/backups", daily: true, at: "03:00", keep: 30)
        for day in 1...9 {   // nine older backups by hand (dated back, so "back up now" is not refused as too soon)
            let date = Date(timeIntervalSince1970: 1_700_000_000 + Double(day) * 86_400)
            let path = try await store.backup(to: settings.folder, prefix: Backup.manualPrefix, keep: 100, date: date)
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: path)
        }
        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin, backups: settings))
        try await app.test(.router) { client in
            func put(_ body: String) async throws -> HTTPResponse.Status {
                try await client.execute(uri: "/api/backups", method: .put, headers: [.contentType: "application/json"],
                                         body: ByteBuffer(string: body)) { $0.status }
            }
            #expect(try await put(#"{"daily": 6}"#) == .badRequest)
            #expect(try await put(#"{"manual": 0}"#) == .badRequest)
            #expect(try await put(#"{"manual": 101}"#) == .badRequest)
            #expect(try await put(#"{"daily": 3651}"#) == .badRequest)
            #expect(try await put(#"{"daily": 7, "manual": 7}"#) == .ok)
            try await client.execute(uri: "/api/backups", method: .get) { r in
                let o = try JSONDecoder().decode(BackupOverview.self, from: Data(buffer: r.body))
                #expect(o.keep == 7 && o.keepManual == 7 && o.keepMinimum == 7)
                #expect(o.backups.count == 9)   // changing the count removes nothing
            }
            try await client.execute(uri: "/api/backups", method: .post) { r in #expect(r.status == .created) }
            try await client.execute(uri: "/api/backups", method: .get) { r in
                let o = try JSONDecoder().decode(BackupOverview.self, from: Data(buffer: r.body))
                #expect(o.backups.filter { $0.kind == "manual" }.count == 7)
            }
        }
        #expect(try await store.backupKeep() == BackupKeep(daily: 7, manual: 7))
    }

    /// Without --backup-dir the card shows no daily backup and lists the folder next to the database.
    @Test func withoutDailyBackup() async throws {
        let folder = try temporaryFolder()
        let store = try Store(pathname: folder + "/db.sqlite")
        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin))
        try await app.test(.router) { client in
            try await client.execute(uri: "/api/backups", method: .get) { r in
                let o = try JSONDecoder().decode(BackupOverview.self, from: Data(buffer: r.body))
                #expect(!o.daily && o.at == nil && o.keep == nil && o.folder.hasSuffix("/backups"))
            }
        }
    }
}
