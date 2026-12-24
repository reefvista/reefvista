import Foundation
import Hummingbird

/// Backups of the database by the server itself (since 2026-11-30), so that Docker and Linux need no backup script of their own:
/// `reefserver backup`, a daily backup in `reefserver serve` (`--backup-dir`) and the copy before a schema migration.
/// Files `<prefix>YYYY-MM-DD_HHMM.sqlite` (one file each, rollback journal, checked); each prefix is pruned on its own.
public enum Backup {
    /// Daily backups kept by default (as the backup script of the macOS deployment).
    public static let keepDaily = 30
    /// Copies before a schema migration kept.
    public static let keepBeforeMigration = 10
    /// Backups by hand kept (as the backup script of the macOS deployment).
    public static let keepManual = 20
    /// Counts chosen in the app (since 2026-12-10, maintainer decision): at least a week stays, because lowering the count removes older
    /// backups at the next backup and whoever holds a session must not be able to remove the backups (lower counts only with --backup-keep).
    public static let keepMinimumInApp = 7
    public static let keepDailyMaximum = 3650
    public static let keepManualMaximum = 100
    public static let dailyPrefix = "reefvista-"
    public static let manualPrefix = "reefvista-manual-"

    /// Folder `backups` next to the database.
    public static func defaultFolder(database: String) -> String {
        ((database as NSString).deletingLastPathComponent as NSString).appendingPathComponent("backups")
    }

    static func fileName(prefix: String, date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd_HHmm"
        return prefix + f.string(from: date) + ".sqlite"
    }

    /// Copies the database into `folder` and removes the oldest copies with the same prefix beyond `keep`. Returns the path.
    @discardableResult
    static func save(_ db: SQLiteConnection, to folder: String, prefix: String, keep: Int, date: Date = Date()) throws -> String {
        // only for the owner (since 2026-12-04): the copy holds all data and the password hash
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // written under a unique name first, then moved to a free name: two backups in the same minute never share a file.
        // The unfinished copy sits in a folder only the owner can enter (SQLite creates it with the umask, often 0644).
        let work = (folder as NSString).appendingPathComponent(".reefvista-\(UUID().uuidString)")
        try FileManager.default.createDirectory(atPath: work, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(atPath: work) }
        let partial = (work as NSString).appendingPathComponent("backup.partial")
        try db.backup(to: partial)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: partial)
        let base = (fileName(prefix: prefix, date: date) as NSString).deletingPathExtension
        for n in 1...100 {
            let file = (folder as NSString).appendingPathComponent(n == 1 ? base + ".sqlite" : "\(base)-\(n).sqlite")
            do { try FileManager.default.moveItem(atPath: partial, toPath: file) } catch {
                // taken (also if a parallel backup pruned it again in the meantime): next name
                if (error as? CocoaError)?.code == .fileWriteFileExists || FileManager.default.fileExists(atPath: file) { continue }
                throw error
            }
            try prune(folder: folder, prefix: prefix, keep: keep)
            return file
        }
        throw SQLiteError.exec("no free file name", sql: "backup to \(folder)")
    }

    /// Backup of a database file, also while a server writes to it (`reefserver backup`); does not migrate.
    public static func save(database: String, to folder: String, prefix: String = dailyPrefix, keep: Int = keepDaily) throws -> String {
        guard FileManager.default.fileExists(atPath: database) else {
            throw SQLiteError.openFailed("\(database): no database")
        }
        return try save(SQLiteConnection(pathname: database), to: folder, prefix: prefix, keep: keep)
    }

    /// Removes the oldest files `<prefix><digit>…sqlite` beyond `keep` (names sort by date). A prefix does not catch longer ones:
    /// „reefvista-“ leaves „reefvista-manual-…“ alone because a digit must follow.
    static func prune(folder: String, prefix: String, keep: Int) throws {
        let names = try FileManager.default.contentsOfDirectory(atPath: folder).filter { n in
            n.hasPrefix(prefix) && n.hasSuffix(".sqlite") && n.dropFirst(prefix.count).first?.isASCIIDigit == true
        }.sorted(by: >)
        for old in names.dropFirst(max(0, keep)) {
            for suffix in ["", "-wal", "-shm", "-journal"] {
                try? FileManager.default.removeItem(atPath: (folder as NSString).appendingPathComponent(old + suffix))
            }
        }
    }
}

extension Store {
    /// Counts of backups chosen in the app (nil fields: the start option or the default). A stored value outside the limits (only
    /// possible by editing the database) counts as not set, so a backup never prunes below a week.
    public func backupKeep() throws -> BackupKeep {
        let k = try readSetting("backupKeep", as: BackupKeep.self) ?? BackupKeep()
        return BackupKeep(daily: k.daily.flatMap { (Backup.keepMinimumInApp...Backup.keepDailyMaximum).contains($0) ? $0 : nil },
                          manual: k.manual.flatMap { (Backup.keepMinimumInApp...Backup.keepManualMaximum).contains($0) ? $0 : nil })
    }
    /// Changes the given counts in one step on the actor, so two changes sent at once do not overwrite each other.
    func changeBackupKeep(daily: Int?, manual: Int?) throws {
        var k = try backupKeep()
        if let daily { k.daily = daily }
        if let manual { k.manual = manual }
        try saveSetting("backupKeep", k)
    }

    /// Backup through the open connection of the server (daily backup in `reefserver serve`).
    @discardableResult
    public func backup(to folder: String, prefix: String = Backup.dailyPrefix, keep: Int = Backup.keepDaily, date: Date = Date()) throws -> String {
        try Backup.save(db, to: folder, prefix: prefix, keep: keep, date: date)
    }
}

/// How the running server backs up, shown in the app (Settings → Data, since 2026-12-04).
public struct BackupSettings: Sendable {
    /// Folder of the daily backups, the backups by hand and the copies before a migration.
    public var folder: String
    /// Daily backup by the server (`--backup-dir`).
    public var daily: Bool
    public var at: String
    public var keep: Int
    public init(folder: String, daily: Bool, at: String = "03:00", keep: Int = Backup.keepDaily) {
        self.folder = folder; self.daily = daily; self.at = at; self.keep = keep
    }
}

public struct BackupFile: Codable, Sendable, ResponseEncodable {
    public var name: String
    public var time: Double
    public var size: Int
    /// daily | manual | update (copy before a migration)
    public var kind: String
}

public struct BackupOverview: Codable, Sendable, ResponseEncodable {
    public var folder: String
    public var daily: Bool
    public var at: String?
    public var keep: Int?
    public var keepManual: Int
    /// Limits of the counts that can be set in the app (since 2026-12-10)
    public var keepMinimum: Int = Backup.keepMinimumInApp
    public var keepMaximum: Int = Backup.keepDailyMaximum
    public var keepManualMaximum: Int = Backup.keepManualMaximum
    public var backups: [BackupFile]
}

/// Counts of backups kept, chosen in the app (setting 'backupKeep', since 2026-12-10); nil = the start option or the default.
/// Stored in the database, so they stay through updates of the server.
public struct BackupKeep: Codable, Sendable, Equatable {
    public var daily: Int?
    public var manual: Int?
    public init(daily: Int? = nil, manual: Int? = nil) { self.daily = daily; self.manual = manual }
}

extension Backup {
    /// Backup files in `folder`, newest first. Only names the server writes itself, so a download never reaches another file.
    static func list(folder: String) -> [BackupFile] {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: folder) else { return [] }
        return names.compactMap { name -> BackupFile? in
            guard let kind = kind(of: name),
                  let a = try? fm.attributesOfItem(atPath: (folder as NSString).appendingPathComponent(name)),
                  a[.type] as? FileAttributeType == .typeRegular else { return nil }
            return BackupFile(name: name, time: (a[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0,
                              size: (a[.size] as? NSNumber)?.intValue ?? 0, kind: kind)
        }.sorted { $0.time > $1.time }
    }

    /// Kind of a backup file name, nil for any other file: reefvista-[manual-|before-vN-]YYYY-MM-DD_HHMM[-n].sqlite
    static func kind(of name: String) -> String? {
        guard name.hasPrefix(dailyPrefix), name.hasSuffix(".sqlite") else { return nil }
        var rest = Substring(name.dropFirst(dailyPrefix.count).dropLast(".sqlite".count))
        var kind = "daily"
        if rest.hasPrefix("manual-") { kind = "manual"; rest = rest.dropFirst("manual-".count) }
        else if rest.hasPrefix("before-v") {
            rest = rest.dropFirst("before-v".count)
            let digits = rest.prefix { $0.isASCIIDigit }
            guard !digits.isEmpty, rest.dropFirst(digits.count).first == "-" else { return nil }
            kind = "update"; rest = rest.dropFirst(digits.count + 1)
        }
        // YYYY-MM-DD_HHMM, optionally -n
        let pattern = Array("dddd-dd-dd_dddd")
        guard rest.count >= pattern.count else { return nil }
        for (c, p) in zip(rest, pattern) where p == "d" ? !c.isASCIIDigit : c != p { return nil }
        let tail = rest.dropFirst(pattern.count)
        guard tail.isEmpty || (tail.first == "-" && tail.count > 1 && tail.dropFirst().allSatisfy(\.isASCIIDigit)) else { return nil }
        return kind
    }

    /// Downloads are prepared one after the other on their own queue: copying and VACUUM of a large database block for a
    /// while and must not hold the threads that answer the other requests (code review 2026-12-06).
    private static let downloadQueue = DispatchQueue(label: "reefvista.backup-download", qos: .utility)

    static func preparingDownload<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { c in downloadQueue.async { c.resume(with: Result { try work() }) } }
    }

    /// Copy of a backup without login data (users, sessions, MCP keys), for the download: a server started with it asks for
    /// a user like a new installation. Deleted pages are wiped (secure_delete, VACUUM), so no hash stays in the file.
    static func withoutLoginData(_ path: String) throws -> Data {
        let tmp = FileManager.default.temporaryDirectory.appending(path: "reefvista-download-\(UUID().uuidString).sqlite").path
        defer { for suffix in ["", "-wal", "-shm", "-journal"] { try? FileManager.default.removeItem(atPath: tmp + suffix) } }
        try FileManager.default.copyItem(atPath: path, toPath: tmp)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: tmp)
        do {
            let c = try SQLiteConnection(pathname: tmp)
            try c.exec("PRAGMA secure_delete = ON")
            let tables = Set(try c.query("SELECT name FROM sqlite_master WHERE type = 'table'").compactMap { $0["name"]?.string })
            // fixed statements: user and session, before schema 10 benutzer and sitzung
            if tables.contains("user") { try c.exec("DELETE FROM user") }
            if tables.contains("session") { try c.exec("DELETE FROM session") }
            if tables.contains("benutzer") { try c.exec("DELETE FROM benutzer") }
            if tables.contains("sitzung") { try c.exec("DELETE FROM sitzung") }
            if tables.contains("setting") { try c.exec("DELETE FROM setting WHERE key = 'mcpTokens'") }
            // the usage statistics ID belongs to this installation: a server set up from the copy asks again and makes its own
            if tables.contains("setting") { try c.exec("DELETE FROM setting WHERE key = 'usageStats'") }
            // the identity by which the Mac app knows this server: a server from the copy is another one and gets its own
            if tables.contains("setting") { try c.exec("DELETE FROM setting WHERE key = 'instanceId'") }
            // the calendar account (its password is sealed with a key that stays here): a server from the copy would write twice
            if tables.contains("setting") { try c.exec("DELETE FROM setting WHERE key = 'caldav'") }
            try c.exec("VACUUM")
        }
        return try Data(contentsOf: URL(fileURLWithPath: tmp))
    }
}

/// Routes of the backup card (Settings → Data): list, back up now, download without login data. Deleting and restoring stay
/// outside the app on purpose: whoever holds a session must not be able to remove the backups as well.
enum BackupAPI {
    /// A backup by hand at most once a minute, so repeated clicks do not push out the older backups by hand.
    static let manualInterval: TimeInterval = 60

    static func add(to api: RouterGroup<ReefRequestContext>, store: Store, settings: BackupSettings) {
        @Sendable func overview() async throws -> BackupOverview {
            let k = try await store.backupKeep()
            return BackupOverview(folder: settings.folder, daily: settings.daily, at: settings.daily ? settings.at : nil,
                                  keep: settings.daily ? (k.daily ?? settings.keep) : nil, keepManual: k.manual ?? Backup.keepManual,
                                  backups: Backup.list(folder: settings.folder))
        }
        api.get("backups") { _, _ -> BackupOverview in try await overview() }
        // Counts kept (since 2026-12-10): only within the limits, so at least a week stays; nothing is removed now, older backups go
        // at the next backup of that kind
        api.put("backups") { req, ctx -> BackupOverview in
            let wanted = try await req.decode(as: BackupKeep.self, context: ctx)
            if let d = wanted.daily, !(Backup.keepMinimumInApp...Backup.keepDailyMaximum).contains(d) {
                throw HTTPError(.badRequest, message: T("backup.keepRange", ["min": "\(Backup.keepMinimumInApp)", "max": "\(Backup.keepDailyMaximum)"]))
            }
            if let m = wanted.manual, !(Backup.keepMinimumInApp...Backup.keepManualMaximum).contains(m) {
                throw HTTPError(.badRequest, message: T("backup.keepRange", ["min": "\(Backup.keepMinimumInApp)", "max": "\(Backup.keepManualMaximum)"]))
            }
            try await store.changeBackupKeep(daily: wanted.daily, manual: wanted.manual)
            return try await overview()
        }
        api.post("backups") { _, _ -> EditedResponse<BackupFile> in
            if let last = Backup.list(folder: settings.folder).first(where: { $0.kind == "manual" }),
               Date().timeIntervalSince1970 - last.time < manualInterval {
                throw HTTPError(.tooManyRequests, message: T("backup.tooSoon"))
            }
            let keep = try await store.backupKeep().manual ?? Backup.keepManual
            let path = try await store.backup(to: settings.folder, prefix: Backup.manualPrefix, keep: keep)
            let name = (path as NSString).lastPathComponent
            guard let file = Backup.list(folder: settings.folder).first(where: { $0.name == name }) else { throw HTTPError(.internalServerError) }
            return EditedResponse(status: .created, response: file)
        }
        api.get("backups/:name") { _, ctx -> Response in
            let name = try ctx.parameters.require("name")
            guard Backup.list(folder: settings.folder).contains(where: { $0.name == name }) else { throw HTTPError(.notFound) }
            let path = (settings.folder as NSString).appendingPathComponent(name)
            let data = try await Backup.preparingDownload { try Backup.withoutLoginData(path) }
            return Response(status: .ok, headers: [.contentType: "application/vnd.sqlite3", .contentDisposition: ExchangeAPI.disposition(name),
                                                   .cacheControl: "no-store"],
                            body: .init(byteBuffer: ByteBuffer(bytes: data)))
        }
    }
}
