import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking  // URLRequest on Linux
#endif
import Hummingbird
import HummingbirdTesting
import Testing
@testable import ReefServerLib

/// A small CalDAV server in memory, shaped like iCloud: the principal on dav.example.test, the calendars on p01-dav.example.test.
actor FakeCalDAV {
    var events: [String: String] = [:]
    var made: [String] = []
    var requests: [(method: String, url: String, auth: String?)] = []
    var down = false
    let password: String
    init(password: String = "app-pass") { self.password = password }

    func setDown(_ d: Bool) { down = d }
    func deleteByUser(_ path: String) { events[path] = nil }

    func handle(_ r: URLRequest) -> (status: Int, headers: [String: String], body: Data) {
        let method = r.httpMethod ?? "GET", url = r.url!.absoluteString
        requests.append((method, url, r.value(forHTTPHeaderField: "Authorization")))
        if down { return (503, [:], Data()) }
        guard r.value(forHTTPHeaderField: "Authorization") == "Basic " + Data("demo@example.test:\(password)".utf8).base64EncodedString() else {
            return (401, [:], Data())
        }
        func ms(_ s: String) -> (Int, [String: String], Data) {
            (207, [:], Data(("<?xml version=\"1.0\"?><d:multistatus xmlns:d=\"DAV:\" xmlns:c=\"urn:ietf:params:xml:ns:caldav\">" + s + "</d:multistatus>").utf8))
        }
        func ok(_ href: String, _ props: String) -> String {
            "<d:response><d:href>\(href)</d:href><d:propstat><d:prop>\(props)</d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>"
        }
        switch (method, r.url!.host!, r.url!.path) {
        case ("PROPFIND", "dav.example.test", "/.well-known/caldav"): return (301, ["location": "/"], Data())
        case ("PROPFIND", "dav.example.test", "/"):
            return ms(ok("/", "<d:current-user-principal><d:href>/123/principal/</d:href></d:current-user-principal>"))
        case ("PROPFIND", "dav.example.test", "/123/principal"), ("PROPFIND", "dav.example.test", "/123/principal/"):
            return ms(ok("/123/principal/", "<c:calendar-home-set><d:href>https://p01-dav.example.test/123/calendars/</d:href></c:calendar-home-set>"))
        case ("PROPFIND", "p01-dav.example.test", let path) where path != "/123/calendars" && path != "/123/calendars/":
            // one calendar: its events
            let dir = path.hasSuffix("/") ? path : path + "/"
            return ms(ok(dir, "<d:resourcetype><d:collection/><c:calendar/></d:resourcetype>")
                + events.keys.filter { $0.hasPrefix(dir) }.map { ok($0, "<d:getetag>\"1\"</d:getetag>") }.joined())
        case ("PROPFIND", "p01-dav.example.test", _):
            return ms(ok("/123/calendars/", "<d:resourcetype><d:collection/></d:resourcetype>")
                + ok("/123/calendars/home/", "<d:resourcetype><d:collection/><c:calendar/></d:resourcetype><d:displayname>Zuhause</d:displayname>"
                     + "<c:supported-calendar-component-set><c:comp name=\"VEVENT\"/></c:supported-calendar-component-set>")
                + ok("/123/calendars/tasks/", "<d:resourcetype><d:collection/><c:calendar/></d:resourcetype><d:displayname>Aufgaben</d:displayname>"
                     + "<c:supported-calendar-component-set><c:comp name=\"VTODO\"/></c:supported-calendar-component-set>")
                + ok("/123/calendars/birthdays/", "<d:resourcetype><d:collection/><c:calendar/></d:resourcetype><d:displayname>Geburtstage</d:displayname>"
                     + "<d:current-user-privilege-set><d:privilege><d:read/></d:privilege></d:current-user-privilege-set>")
                + ok("/123/calendars/evil/", "<d:resourcetype><d:collection/><c:calendar/></d:resourcetype><d:displayname>Fremd</d:displayname>")
                    .replacingOccurrences(of: "/123/calendars/evil/", with: "https://elsewhere.test/cal/"))
        case ("MKCALENDAR", _, let path): made.append(path); return (201, [:], Data())
        case ("PUT", _, let path): events[path] = String(decoding: r.httpBody ?? Data(), as: UTF8.self); return (201, [:], Data())
        case ("DELETE", _, let path): return events.removeValue(forKey: path) == nil ? (404, [:], Data()) : (204, [:], Data())
        default: return (404, [:], Data())
        }
    }
}

actor Calls { var urls: [String] = []; func add(_ u: String) { urls.append(u) } }

@Suite("Calendar over CalDAV")
struct CalDAVTests {
    func newStore() throws -> Store {
        let dir = FileManager.default.temporaryDirectory.appending(path: "reefvista-caldav-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return try Store(pathname: dir.appending(path: "reefvista.sqlite").path)
    }
    func json(_ s: String) -> ByteBuffer { ByteBuffer(string: s) }
    func object(_ b: ByteBuffer) throws -> [String: Any] { try #require(try JSONSerialization.jsonObject(with: Data(buffer: b)) as? [String: Any]) }
    let account = #"{"url":"dav.example.test","user":"demo@example.test","password":"app-pass""#

    /// The calendars of the account: only those for events, only on the account's own domain.
    @Test func findsTheCalendars() async throws {
        let fake = FakeCalDAV()
        let client = try CalDAVClient(base: URL(string: "https://dav.example.test")!, user: "demo@example.test", password: "app-pass") { await fake.handle($0) }
        let found = try await client.calendars()
        #expect(found == [CalDAVCalendar(href: "https://p01-dav.example.test/123/calendars/home/", name: "Zuhause")])
        let wrong = try CalDAVClient(base: URL(string: "https://dav.example.test")!, user: "demo@example.test", password: "x") { await fake.handle($0) }
        await #expect(throws: CalDAVError.unauthorized) { try await wrong.calendars() }
    }

    /// The password goes only to https addresses (http in the home network) and to hosts of the account's domain.
    @Test func addressesAndHosts() throws {
        #expect(throws: CalDAVError.badAddress) { try CalDAVClient(base: URL(string: "http://dav.example.test")!, user: "u", password: "p") }
        #expect(CalDAVClient.acceptable(URL(string: "http://192.168.1.20/remote.php/dav")!))
        #expect(CalDAVClient.acceptable(URL(string: "http://nas.local:5000/caldav")!))
        #expect(!CalDAVClient.acceptable(URL(string: "http://8.8.8.8/dav")!))
        let c = try CalDAVClient(base: URL(string: "https://caldav.icloud.com")!, user: "u", password: "p")
        #expect(c.allowed(URL(string: "https://p52-caldav.icloud.com/1/calendars/")!))
        #expect(!c.allowed(URL(string: "https://evil.test/")!) && !c.allowed(URL(string: "https://icloud.com.evil.test/")!))
        let short = try CalDAVClient(base: URL(string: "https://example.com/dav")!, user: "u", password: "p")
        #expect(!short.allowed(URL(string: "https://other.com/")!) && !short.allowed(URL(string: "https://x.example.com.au/")!))
        // not across a public suffix: „example.co.uk“ opens only itself
        let uk = try CalDAVClient(base: URL(string: "https://example.co.uk/dav")!, user: "u", password: "p")
        #expect(!uk.allowed(URL(string: "https://attacker.co.uk/")!) && uk.allowed(URL(string: "https://example.co.uk/x/")!))
        // nor to other users of a dynamic DNS domain: „abc123.myfritz.net“ opens only itself (code review 2026-12-17)
        let fritz = try CalDAVClient(base: URL(string: "https://abc123.myfritz.net/remote.php/dav")!, user: "u", password: "p")
        #expect(fritz.allowed(URL(string: "https://abc123.myfritz.net/x/")!) && !fritz.allowed(URL(string: "https://evil.myfritz.net/")!))
        let duck = try CalDAVClient(base: URL(string: "https://cloud.reef.duckdns.org/")!, user: "u", password: "p")
        #expect(!duck.allowed(URL(string: "https://other.duckdns.org/")!))
    }

    /// A 303 is not followed with the same method and body: the request ends as an HTTP error.
    @Test func seeOtherIsNotFollowed() async throws {
        let calls = Calls()
        let client = try CalDAVClient(base: URL(string: "https://dav.example.test")!, user: "u", password: "p") { r in
            await calls.add(r.url!.absoluteString)
            return (303, ["location": "https://dav.example.test/status"], Data())
        }
        await #expect(throws: CalDAVError.http(303)) { _ = try await client.put(calendar: "https://dav.example.test/cal/", name: "x", ics: "BEGIN:VCALENDAR") }
        #expect(await calls.urls == ["https://dav.example.test/cal/x.ics"])
    }

    /// A renamed tank: its water change series ends with the new name; a name inside other words is left alone.
    @Test func renamedTank() async throws {
        let store = try newStore(), fake = FakeCalDAV()
        let sync = CalDAVSync { await fake.handle($0) }
        try await store.changeCalDAV {
            $0.entries = [CalDAVEntry(uid: "water-change-1", title: "💦Wasserwechsel – Wasser", start: "2030-01-05T10:00"),
                          CalDAVEntry(uid: "water-change-2", title: "💦Wasserwechsel – Wasser", start: "2030-01-05T10:00")]
        }
        await sync.renameTank(store, tank: 1, from: "Wasser", to: "Keller")
        #expect(try await store.calDAVSettings().entries.map(\.title) == ["💦Wasserwechsel – Keller", "💦Wasserwechsel – Wasser"])
    }

    /// Connect, a water change series and a correction, then the interval changes, a shorter correction replaces the longer one,
    /// the tank is deleted; at last disconnecting removes what is left. The password never comes back and is stored encrypted.
    @Test func writesUpdatesAndRemoves() async throws {
        let store = try newStore(), fake = FakeCalDAV()
        let sync = CalDAVSync { await fake.handle($0) }
        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin, calDAV: sync))
        try await app.test(.router) { client in
            try await client.execute(uri: "/api/caldav/calendars", method: .post, body: json(account + "}")) { r in
                #expect(r.status == .ok)
                #expect(String(buffer: r.body).contains("Zuhause") && !String(buffer: r.body).contains("Aufgaben"))
            }
            // a calendar the server did not list is refused
            try await client.execute(uri: "/api/caldav", method: .put,
                                     body: json(account + #","calendar":{"href":"https://elsewhere.test/cal/","name":"x"}}"#)) { r in
                #expect(r.status == .badRequest)
            }
            try await client.execute(uri: "/api/caldav", method: .put,
                                     body: json(account + #","calendar":{"href":"https://p01-dav.example.test/123/calendars/home/","name":"Zuhause"}}"#)) { r in
                let o = try object(r.body)
                #expect(o["connected"] as? Bool == true && o["calendar"] as? String == "Zuhause")
                #expect(!String(buffer: r.body).contains("app-pass"))
            }
            let raw = try #require(try await store.calDAVSettings().secret), database = await store.pathname
            #expect(!raw.contains("app-pass") && CalDAVSecret.open(raw, database: database) == "app-pass")

            try await client.execute(uri: "/api/caldav/entries", method: .post, body: json(
                #"{"uid":"water-change-1","title":"💦Wasserwechsel","notes":"80 l","start":"2030-01-05T10:00","alarm":true}"#)) { r in
                #expect(r.status == .ok)
            }
            try await client.execute(uri: "/api/caldav/entries", method: .post, body: json(
                #"{"uid":"dose-1-afr-calcium","title":"💧10 ml (Tag {day})","start":"2030-01-02T09:00","days":3}"#)) { _ in }
            var events = await fake.events
            #expect(events.count == 4)
            let series = try #require(events["/123/calendars/home/water-change-1.ics"])
            #expect(series.contains("RRULE:FREQ=DAILY;INTERVAL=7") && !series.contains("METHOD:"))
            #expect(events["/123/calendars/home/dose-1-afr-calcium-20300102-3.ics"]?.contains("Tag 3") == true)

            // the interval follows the settings
            var settings = try await store.settings(tank: 1)
            settings.waterChangeIntervalDays = 14
            let body = String(decoding: try JSONEncoder().encode(settings), as: UTF8.self)
            try await client.execute(uri: "/api/settings", method: .put, body: json(body)) { r in #expect(r.status == .ok) }
            await sync.run(store)
            #expect(await fake.events["/123/calendars/home/water-change-1.ics"]?.contains("INTERVAL=14") == true)

            // a shorter correction of the same value: day 3 leaves the calendar
            try await client.execute(uri: "/api/caldav/entries", method: .post, body: json(
                #"{"uid":"dose-1-afr-calcium","title":"💧5 ml","start":"2030-01-02T09:00","days":2}"#)) { _ in }
            events = await fake.events
            #expect(events.count == 3 && events["/123/calendars/home/dose-1-afr-calcium-20300102-3.ics"] == nil)

            // nothing changed: only a look at the calendar, nothing is written again
            let before = await fake.requests.count
            await sync.run(store)
            #expect(await fake.requests.dropFirst(before).map(\.method) == ["PROPFIND"])

            // disconnecting deletes the written events and the account
            try await client.execute(uri: "/api/caldav", method: .delete) { r in
                let o = try object(r.body)
                #expect(o["connected"] as? Bool == false)
            }
            #expect(await fake.events.isEmpty)
            #expect(try await store.calDAVSettings().secret == nil)
        }
    }

    /// A deleted tank takes its series along; a failure is kept and the next run writes what is left.
    @Test func tankDeletedAndRetry() async throws {
        let store = try newStore(), fake = FakeCalDAV()
        let sync = CalDAVSync { await fake.handle($0) }
        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin, calDAV: sync))
        try await app.test(.router) { client in
            try await client.execute(uri: "/api/tanks", method: .post, body: json(#"{"name":"Testbecken","volume":80}"#)) { _ in }
            try await client.execute(uri: "/api/caldav", method: .put, body: json(account + #","newCalendar":"Riff"}"#)) { r in
                let o = try object(r.body)
                #expect(o["calendar"] as? String == "Riff")
            }
            #expect(await fake.made.count == 1)
            let home = try #require(try await store.calDAVSettings().calendar?.href)
            let path = URL(string: home)!.path
            await fake.setDown(true)
            try await client.execute(uri: "/api/caldav/entries", method: .post, body: json(
                #"{"uid":"water-change-2","title":"💦Wasserwechsel","start":"2030-01-05T10:00"}"#)) { r in
                let o = try object(r.body)
                #expect(o["error"] as? String == "failed" && o["pending"] as? Int == 1)
            }
            await fake.setDown(false)
            await sync.run(store)
            #expect(await fake.events.keys.contains(path + "/water-change-2.ics"))
            // the tank dissolved: the series pauses (its event leaves the calendar) and comes back when it is in use again
            var s2 = try await store.settings(tank: 2)
            s2.dissolvedOn = "2030-01-01"
            try await store.setSettings(s2, tank: 2)
            await sync.run(store)
            let kept = try await store.calDAVSettings().entries.count
            #expect(await fake.events.isEmpty)
            #expect(kept == 1)
            s2.dissolvedOn = nil
            try await store.setSettings(s2, tank: 2)
            await sync.run(store)
            #expect(await fake.events.count == 1)
            try await client.execute(uri: "/api/tanks/2", method: .delete) { r in #expect(r.status == .noContent) }
            await sync.run(store)
            #expect(await fake.events.isEmpty)
            #expect(try await store.calDAVSettings().entries.isEmpty)
        }
    }

    /// The next appointment: of a series the first one not before now, of a correction the day that is today or ahead.
    @Test func nextAppointment() {
        let cal = Calendar.current
        let now = cal.date(from: DateComponents(year: 2030, month: 1, day: 20, hour: 12))!
        let series = CalDAVEntry(uid: "water-change-1", title: "x", start: "2030-01-05T10:00", every: 7)
        #expect(CalDAVAPI.upcoming(series, now: now)?.next == "2030-01-26T10:00")
        let dose = CalDAVEntry(uid: "dose-1", title: "x", start: "2030-01-19T09:00", days: 3)
        #expect(CalDAVAPI.upcoming(dose, now: now).map { [$0.next, "\($0.day ?? 0)"] } == ["2030-01-20T09:00", "2"])
        // day 2 deleted in the calendar: day 3 is next
        #expect(CalDAVAPI.upcoming(dose, deleted: ["dose-1-2"], now: now).map { [$0.next, "\($0.day ?? 0)"] } == ["2030-01-21T09:00", "3"])
        #expect(CalDAVAPI.upcoming(CalDAVEntry(uid: "dose-2", title: "x", start: "2030-01-10T09:00", days: 2), now: now)?.next == nil)
    }

    /// Events the user deletes in the calendar are not written again; an entry whose events are all gone leaves the list,
    /// one with some days left keeps them; adding it again writes it again.
    @Test func deletedInTheCalendar() async throws {
        let store = try newStore(), fake = FakeCalDAV()
        let sync = CalDAVSync { await fake.handle($0) }
        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin, calDAV: sync))
        let home = "/123/calendars/home/"
        try await app.test(.router) { client in
            try await client.execute(uri: "/api/caldav", method: .put,
                                     body: json(account + #","calendar":{"href":"https://p01-dav.example.test/123/calendars/home/","name":"Zuhause"}}"#)) { _ in }
            let series = #"{"uid":"water-change-1","title":"💦","start":"2030-01-05T10:00"}"#
            try await client.execute(uri: "/api/caldav/entries", method: .post, body: json(series)) { _ in }
            try await client.execute(uri: "/api/caldav/entries", method: .post, body: json(
                #"{"uid":"dose-1-x-calcium","title":"💧","start":"2030-01-02T09:00","days":3}"#)) { _ in }
            #expect(await fake.events.count == 4)

            await fake.deleteByUser(home + "water-change-1.ics")
            await fake.deleteByUser(home + "dose-1-x-calcium-20300102-2.ics")
            await sync.run(store)
            let s = try await store.calDAVSettings()
            #expect(s.entries.map(\.uid) == ["dose-1-x-calcium"])          // the series left, the correction stays
            #expect(await fake.events.keys.sorted() == [home + "dose-1-x-calcium-20300102-1.ics", home + "dose-1-x-calcium-20300102-3.ics"])   // day 2 not written again

            try await client.execute(uri: "/api/caldav/entries", method: .post, body: json(series)) { _ in }
            #expect(await fake.events[home + "water-change-1.ics"] != nil)
        }
    }

    /// Unknown tanks and entries without a start are refused; without an account nothing is stored.
    @Test func refusedEntries() async throws {
        let store = try newStore(), fake = FakeCalDAV()
        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin, calDAV: CalDAVSync { await fake.handle($0) }))
        try await app.test(.router) { client in
            let entry = #"{"uid":"water-change-9","title":"x","start":"2030-01-05T10:00"}"#
            try await client.execute(uri: "/api/caldav/entries", method: .post, body: json(entry)) { r in #expect(r.status == .conflict) }
            try await client.execute(uri: "/api/caldav", method: .put, body: json(account + #","newCalendar":"Riff"}"#)) { _ in }
            try await client.execute(uri: "/api/caldav/entries", method: .post, body: json(entry)) { r in #expect(r.status == .badRequest) }
            try await client.execute(uri: "/api/caldav/entries", method: .post, body: json(#"{"uid":"dose-x","title":"x","start":"morgen"}"#)) { r in
                #expect(r.status == .badRequest)
            }
        }
    }

    /// The backup download leaves the calendar account out.
    @Test func backupDownloadDropsTheAccount() async throws {
        let store = try newStore()
        try await store.changeCalDAV { $0.url = "https://dav.example.test"; $0.user = "demo"; $0.secret = "x" }
        let folder = FileManager.default.temporaryDirectory.appending(path: "reefvista-caldav-backup-\(UUID().uuidString)").path
        let file = try await store.backup(to: folder)
        let data = try Backup.withoutLoginData(file.hasPrefix("/") ? file : (folder as NSString).appendingPathComponent(file))
        let copy = FileManager.default.temporaryDirectory.appending(path: "reefvista-caldav-copy-\(UUID().uuidString).sqlite")
        try data.write(to: copy)
        let other = try Store(pathname: copy.path)
        #expect(try await other.calDAVSettings().url == nil)
    }
}
