#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import Foundation
import Hummingbird
import ReefCore

// Calendar over CalDAV (since 2026-12-16, decisions of the maintainer): the user connects an account (address, user, app password)
// and chooses one of their calendars or makes a new one. The web app's „Add to calendar“ then sends its entries here instead of
// downloading a file: the water change as a series per tank (its interval follows the settings; the tank deleted or dissolved
// removes it) and the days of a correction (a new correction of the same value replaces the old one). The server keeps the entries
// and writes the difference: changed events are written again (overwriting changes made in the calendar), events no longer wanted
// are deleted. Past corrections are dropped from the list but stay in the calendar.
//
// The password is stored encrypted (AES-GCM) with a key in its own file next to the database (`caldav.key`, owner only), so copies
// of the database and backups hold only the cipher; it is never sent back, never logged, and the backup download drops the account.

/// One calendar entry as the app builds it (same fields as `CalendarFile.entries`); `uid` without „@reefvista“.
public struct CalDAVEntry: Codable, Sendable, Equatable {
    public var uid: String
    public var title: String
    public var lastTitle: String?
    public var notes: String?
    /// „2026-12-18T16:00“, local time
    public var start: String
    public var days: Int?
    public var every: Int?
    public var alarm: Bool?
    /// Start day („20261218“) in the names of the events of a correction, set by the server: a later correction of the same value gets
    /// events of its own instead of overwriting the days of a finished one (code review 2026-12-24). nil: entries made before, and series.
    var stamp: String?
    var eventBase: String { stamp.map { "\(uid)-\($0)" } ?? uid }

    /// The tank of a water change series („water-change-2“).
    var waterChangeTank: Int? { uid.hasPrefix("water-change-") ? Int(uid.dropFirst("water-change-".count)) : nil }

    var query: [String: String] {
        var q = ["uid": eventBase, "title": title, "start": start, "alarm": alarm == true ? "1" : "0", "days": String(days ?? 1)]
        q["lastTitle"] = lastTitle; q["notes"] = notes; q["every"] = every.map(String.init)
        return q
    }
}

/// Stored in `setting` 'caldav'.
struct CalDAVSettings: Codable, Sendable {
    struct Event: Codable, Sendable, Equatable { var href: String; var hash: String }
    var url: String?
    var user: String?
    /// The password, AES-GCM sealed (base64) with the key in `caldav.key`.
    var secret: String?
    var calendar: CalDAVCalendar?
    var entries: [CalDAVEntry] = []
    /// Written events by UID: where they are and a hash of what was written.
    var events: [String: Event] = [:]
    /// Last failure (`CalDAVState.error`), nil after a successful run.
    var failure: String?
    var syncedAt: Double?
    /// Events the user deleted in the calendar (by UID): not written again; an entry whose events are all deleted leaves the list.
    var deleted: [String]?

    var connected: Bool { url != nil && user != nil && secret != nil && calendar != nil }
}

/// Answer of `GET /api/caldav` – never with the password.
public struct CalDAVState: Codable, Sendable, ResponseEncodable {
    public struct Entry: Codable, Sendable {
        public var uid, title, start: String
        public var days, every: Int?
        /// Next appointment (series) or the day of a correction that is today or ahead, local time; nil when all are past.
        public var next: String?
        /// Number of that day in a correction.
        public var day: Int?
    }
    public var connected: Bool
    public var url: String?
    public var user: String?
    public var calendar: String?
    public var entries: [Entry]
    /// Events still to be written or deleted.
    public var pending: Int
    /// unauthorized, badAddress, notCalDAV, password (key file lost: enter it again) or failed
    public var error: String?
    public var syncedAt: Double?
}

/// The password at rest. The key lives outside the database, so a copy of the database alone cannot be decrypted.
enum CalDAVSecret {
    static func keyFile(database: String) -> URL { URL(fileURLWithPath: database).deletingLastPathComponent().appending(path: "caldav.key") }

    static func key(database: String, create: Bool) throws -> SymmetricKey? {
        let file = keyFile(database: database)
        if let d = try? Data(contentsOf: file), d.count == 32 { return SymmetricKey(data: d) }
        guard create else { return nil }
        let k = SymmetricKey(size: .bits256)
        let raw = k.withUnsafeBytes { Data($0) }
        guard FileManager.default.createFile(atPath: file.path, contents: raw, attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        return k
    }

    static func seal(_ password: String, database: String) throws -> String {
        guard let k = try key(database: database, create: true), let box = try AES.GCM.seal(Data(password.utf8), using: k).combined else {
            throw CocoaError(.fileWriteUnknown)
        }
        return box.base64EncodedString()
    }

    static func open(_ secret: String, database: String) -> String? {
        guard let k = try? key(database: database, create: false), let d = Data(base64Encoded: secret),
              let box = try? AES.GCM.SealedBox(combined: d), let plain = try? AES.GCM.open(box, using: k) else { return nil }
        return String(data: plain, encoding: .utf8)
    }
}

extension Store {
    func calDAVSettings() throws -> CalDAVSettings { try readSetting("caldav", as: CalDAVSettings.self) ?? CalDAVSettings() }
    func saveCalDAV(_ s: CalDAVSettings) throws { try saveSetting("caldav", s) }
    func changeCalDAV(_ change: (inout CalDAVSettings) -> Void) throws {
        var s = try calDAVSettings(); change(&s); try saveCalDAV(s)
    }

    /// Water change interval of every tank; 0 for a dissolved tank (its series pauses and comes back when it is in use again).
    func waterChangeIntervals() throws -> [Int: Int] {
        var r: [Int: Int] = [:]
        for t in try tanks() {
            let s = try settings(tank: t.id)
            r[t.id] = s.dissolvedOn == nil ? Int(AppSettings.interval(s.waterChangeIntervalDays).rounded()) : 0
        }
        return r
    }
}

/// Writes the difference between the entries and the calendar; one run at a time, also for connecting and disconnecting.
public actor CalDAVSync {
    let transport: CalDAVTransport
    private var last: Task<Void, Never>?

    /// Last run, so that showing the state looks at the calendar at most every 30 seconds.
    private var lastLook: Date?
    private var lastRefused: Date?   // last time the service refused the password

    public init(transport: @escaping CalDAVTransport = CalDAVClient.urlSession) { self.transport = transport }

    /// A run before showing the state, at most every 30 seconds (events deleted in the calendar leave the list).
    func look(_ store: Store) async {
        if let t = lastLook, Date().timeIntervalSince(t) < 30 { return }
        lastLook = Date()
        await run(store, retryRefusedAfter: 3600)   // a look, no change: a refused password is not tried again each time
    }

    /// Runs `op` after everything queued before it.
    func serial<T: Sendable>(_ op: @escaping @Sendable () async throws -> T) async throws -> T {
        let previous = last
        let task = Task { await previous?.value; return try await op() }
        last = Task { _ = try? await task.value }
        return try await task.value
    }

    func client(_ s: CalDAVSettings, database: String) throws -> CalDAVClient {
        guard let u = s.url.flatMap(URL.init(string:)), let user = s.user else { throw CalDAVError.badAddress }
        guard let password = s.secret.flatMap({ CalDAVSecret.open($0, database: database) }) else { throw CalDAVSync.PasswordLost() }
        return try CalDAVClient(base: u, user: user, password: password, transport: transport)
    }

    struct PasswordLost: Error {}

    /// The events wanted now, by UID, as single VCALENDARs; brings the water change series up to date with the tanks first.
    static func wanted(_ s: inout CalDAVSettings, intervals: [Int: Int], today: Date = Date()) -> [String: String] {
        s.entries = s.entries.compactMap { e in
            var e = e
            if let tank = e.waterChangeTank {
                guard let every = intervals[tank] else { return nil }   // the tank is deleted: so is its series
                e.every = every >= 1 ? every : nil   // dissolved or no interval: no events until there is one again
            } else if Self.isOver(e, today: today) {
                Self.forget(e, &s)
                return nil
            }
            // deleted in the calendar, every event of it: the entry leaves the list too
            let names = Self.names(e), deleted = Set(s.deleted ?? [])
            if !names.isEmpty, names.allSatisfy(deleted.contains) {
                s.deleted?.removeAll { names.contains($0) }
                return nil
            }
            return e
        }
        let deleted = Set(s.deleted ?? [])
        var out: [String: String] = [:]
        for e in s.entries where e.waterChangeTank == nil || e.every != nil {
            guard let r = CalendarFile.entries(e.query) else { continue }
            for x in r.entries {
                let name = String(x.uid.dropLast("@reefvista".count))
                guard !deleted.contains(name) else { continue }
                out[name] = CalendarFile.ics([x], alarm: r.alarm, now: Date(timeIntervalSince1970: 0), publish: false)
            }
        }
        return out
    }

    /// A correction whose last day is past.
    static func isOver(_ e: CalDAVEntry, today: Date = Date()) -> Bool {
        let cal = Calendar(identifier: .gregorian)
        guard e.waterChangeTank == nil, let start = CalendarFile.localTime(e.start).flatMap(cal.date(from:)),
              let end = cal.date(byAdding: .day, value: (e.days ?? 1) + 1, to: start) else { return false }
        return end < today
    }
    /// A correction that is over: dropped from the list, its events stay in the calendar.
    static func forget(_ e: CalDAVEntry, _ s: inout CalDAVSettings) {
        for name in names(e) { s.events[name] = nil; s.deleted?.removeAll { $0 == name } }
    }

    /// Names (UIDs without „@reefvista“) of an entry's events.
    static func names(_ e: CalDAVEntry) -> [String] {
        let n = max(1, e.days ?? 1)
        return n == 1 ? [e.eventBase] : (1...n).map { "\(e.eventBase)-\($0)" }
    }

    /// Events written earlier that are no longer in the calendar (the user deleted them there): forgotten and marked deleted.
    /// Only when the calendar could be listed; a failure leaves everything as it is.
    static func notice(_ s: inout CalDAVSettings, present: Set<String>) {
        for (name, e) in s.events where !present.contains(Self.path(e.href)) {
            s.events[name] = nil
            if !(s.deleted ?? []).contains(name) { s.deleted = (s.deleted ?? []) + [name] }
        }
    }

    static func path(_ href: String) -> String {
        (URL(string: href)?.path ?? href).removingPercentEncoding ?? href
    }

    static func hash(_ s: String) -> String { SHA256.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined() }

    /// One run: write new and changed events, delete the ones no longer wanted. Stops at the first failure and keeps it for the state.
    /// - Parameter hourly: the hourly look mostly leaves a refused password alone (it would only be refused again, and a service may lock
    ///   the account); the next change in the app tries again.
    public func run(_ store: Store, hourly: Bool = false) async { await run(store, retryRefusedAfter: hourly ? 86_400 : 0) }

    /// A refused password is tried again after `retryRefusedAfter` seconds at the earliest: a single 401 of a service must not stop the
    /// calendar for good, and a wrong password must not be sent every hour.
    func run(_ store: Store, retryRefusedAfter pause: TimeInterval) async {
        _ = try? await serial { [self] in await self.runNow(store, retryRefusedAfter: pause) }
    }

    func runNow(_ store: Store, retryRefusedAfter pause: TimeInterval) async {
        guard var s = try? await store.calDAVSettings(), s.connected, let calendar = s.calendar,
              let intervals = try? await store.waterChangeIntervals() else { return }
        let refused = ["unauthorized", "password"].contains(s.failure)
        if refused, let t = lastRefused, Date().timeIntervalSince(t) < pause { return }
        // what the user deleted in the calendar is not written again (one PROPFIND of the calendar)
        var answered = false
        if !s.events.isEmpty || refused, let client = try? client(s, database: store.pathname) {
            do { Self.notice(&s, present: try await client.events(in: calendar.href)); answered = true }
            catch CalDAVError.unauthorized {
                // a password revoked while nothing is left to write: said in the app, and not tried every hour (code review 2026-12-24)
                try? await store.changeCalDAV { if $0.calendar == calendar { $0.failure = "unauthorized" } }
                lastLook = Date(); lastRefused = Date()
                return
            } catch {}
        }
        lastLook = Date()
        let want = Self.wanted(&s, intervals: intervals)
        try? await store.changeCalDAV { $0.entries = s.entries; $0.events = s.events; $0.deleted = s.deleted }
        let changed = want.filter { s.events[$0.key]?.hash != Self.hash($0.value) }
        let gone = s.events.filter { want[$0.key] == nil }
        guard !changed.isEmpty || !gone.isEmpty || (s.failure != nil && (answered || !refused)) else { return }
        var failure: String?
        do {
            let client = try client(s, database: store.pathname)
            for (uid, ics) in changed.sorted(by: { $0.key < $1.key }) {
                let stamped = ics.replacingOccurrences(of: "DTSTAMP:19700101T000000Z", with: "DTSTAMP:" + Self.stamp(Date()))
                let href = try await client.put(calendar: calendar.href, name: uid, ics: stamped)
                try await store.changeCalDAV { if $0.calendar == calendar { $0.events[uid] = .init(href: href, hash: Self.hash(ics)) } }
            }
            for (uid, e) in gone {
                try await client.delete(e.href)
                try await store.changeCalDAV { if $0.calendar == calendar { $0.events[uid] = nil } }
            }
        } catch { failure = Self.code(error) }
        if ["unauthorized", "password"].contains(failure) { lastRefused = Date() }
        try? await store.changeCalDAV {
            guard $0.calendar == calendar else { return }
            $0.failure = failure
            if failure == nil { $0.syncedAt = Date().timeIntervalSince1970 }
        }
    }

    static func code(_ e: Error) -> String {
        switch e {
        case CalDAVError.unauthorized: "unauthorized"
        case CalDAVError.readOnly: "readOnly"
        case CalDAVError.badAddress: "badAddress"
        case CalDAVError.notCalDAV: "notCalDAV"
        case is PasswordLost: "password"
        default: "failed"
        }
    }

    static func stamp(_ d: Date) -> String {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!
        let x = c.dateComponents([.year, .month, .day, .hour, .minute, .second], from: d)
        return String(format: "%04d%02d%02dT%02d%02d%02dZ", x.year ?? 2000, x.month ?? 1, x.day ?? 1, x.hour ?? 0, x.minute ?? 0, x.second ?? 0)
    }

    /// A renamed tank: the title of its water change series ends with the new name („💦Wasserwechsel – Keller“), then a run writes it.
    /// Only the name at the end of the title, as the apps build it („… – {tank}“), so a name inside other words stays untouched.
    func renameTank(_ store: Store, tank: Int, from: String, to: String) async {
        _ = try? await serial {
            try await store.changeCalDAV { s in
                for i in s.entries.indices where s.entries[i].waterChangeTank == tank && s.entries[i].title.hasSuffix(" – " + from) {
                    s.entries[i].title = String(s.entries[i].title.dropLast(from.count)) + to
                }
            }
        }
        await run(store)
    }

    /// Deletes all written events (disconnecting or moving to another calendar); what fails stays in the calendar.
    func removeAll(_ s: CalDAVSettings, store: Store) async {
        guard let client = try? client(s, database: store.pathname) else { return }
        for e in s.events.values {
            do { try await client.delete(e.href) }
            catch CalDAVError.unauthorized { return } catch is CalDAVError { continue }   // this event stays, the others may go
            catch { return }   // no answer at all: each further one would wait 30 seconds (code review 2026-12-24)
        }
    }

    /// Looks every hour whether something is left to write (a failure, a correction that ended, a server that was away).
    public func startHourly(store: Store) {
        Task.detached { [self] in
            try? await Task.sleep(for: .seconds(60))
            while true {
                await self.run(store, hourly: true)
                try? await Task.sleep(for: .seconds(3600))
            }
        }
    }
}
