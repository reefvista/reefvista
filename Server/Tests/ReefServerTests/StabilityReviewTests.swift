import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking  // URLRequest on Linux
#endif
import Hummingbird
import HummingbirdTesting
import NIOCore
import Testing
@testable import ReefServerLib

/// Crashes and security findings of the code review of 2026-12-24.
@Suite("Stability and security (review December 2026)")
struct StabilityReviewTests {
    private func newStore() throws -> Store {
        let dir = FileManager.default.temporaryDirectory.appending(path: "reefvista-stable-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return try Store(pathname: dir.appending(path: "reefvista.sqlite").path)
    }

    /// Numbers no tank has: an answer, not the end of the server – also with values stored before the limit existed.
    @Test func hugeNumbersAreAnswered() async throws {
        let store = try newStore()
        try await Application(router: API.router(store: store, publicDir: nil, access: .noLogin)).test(.router) { client in
            var e = try await store.settings(tank: 1)
            e.waterChangeIntervalDays = 1e20
            try await store.setSettings(e, tank: 1)
            try await client.execute(uri: "/api/caldav", method: .get) { r in #expect(r.status == .ok) }
            try await client.execute(uri: "/api/settings", method: .put, body: ByteBuffer(data: try JSONEncoder().encode(e))) { r in
                #expect(r.status == .ok)
                let saved = try JSONDecoder().decode(AppSettings.self, from: Data(buffer: r.body))
                #expect(saved.waterChangeIntervalDays == 3650)
            }
            try await client.execute(uri: "/api/calculate/correction", method: .post,
                                     body: ByteBuffer(string: #"{"agent":"nahco3","parameter":"kh","actual":7,"target":1e30}"#)) { r in #expect(r.status == .ok) }
        }
    }

    /// A server started from a downloaded backup is another one for the Mac app.
    @Test func backupDownloadHasNoIdentity() async throws {
        let store = try newStore(), id = try await store.instanceId()
        let folder = FileManager.default.temporaryDirectory.appending(path: "reefvista-stable-backup-\(UUID().uuidString)").path
        let file = try await store.backup(to: folder)
        let copy = FileManager.default.temporaryDirectory.appending(path: "reefvista-stable-copy-\(UUID().uuidString).sqlite")
        try Backup.withoutLoginData(file.hasPrefix("/") ? file : (folder as NSString).appendingPathComponent(file)).write(to: copy)
        let other = try await Store(pathname: copy.path).instanceId()
        #expect(other != id)
    }

    /// A calendar password revoked while nothing is left to write: reported, and not tried again by itself.
    @Test func revokedCalendarPassword() async throws {
        let store = try newStore(), fake = FakeCalDAV(password: "new")
        let sync = CalDAVSync { await fake.handle($0) }
        let secret = try CalDAVSecret.seal("app-pass", database: await store.pathname)
        let home = CalDAVCalendar(href: "https://p01-dav.example.test/123/calendars/home/", name: "Home")
        try await store.changeCalDAV {
            $0.url = "https://dav.example.test"; $0.user = "demo@example.test"; $0.secret = secret; $0.calendar = home
            $0.events = ["dose-1": .init(href: home.href + "dose-1.ics", hash: "x")]
        }
        await sync.run(store, hourly: true)
        #expect(try await store.calDAVSettings().failure == "unauthorized")
        let tried = await fake.requests.count
        await sync.run(store, hourly: true)
        await sync.look(store)
        #expect(await fake.requests.count == tried)
        #expect(try await store.calDAVSettings().syncedAt == nil)
    }

    /// The password works again: the failure goes with the next attempt, also when no event is left.
    @Test func passwordWorksAgain() async throws {
        let store = try newStore(), fake = FakeCalDAV()
        let sync = CalDAVSync { await fake.handle($0) }
        let secret = try CalDAVSecret.seal("app-pass", database: await store.pathname)
        try await store.changeCalDAV {
            $0.url = "https://dav.example.test"; $0.user = "demo@example.test"; $0.secret = secret; $0.failure = "unauthorized"
            $0.calendar = CalDAVCalendar(href: "https://p01-dav.example.test/123/calendars/home/", name: "Home")
        }
        await sync.look(store)
        #expect(try await store.calDAVSettings().failure == nil)
    }

    /// A salinity limit of 0 stored earlier is put right with the next change instead of refusing it.
    @Test func storedSalinityLimitOfZero() async throws {
        let store = try newStore()
        var e = try await store.settings(tank: 1)
        e.maxSalinityPerDay = 0
        try await store.setSettings(e, tank: 1)
        let body = ByteBuffer(data: try JSONEncoder().encode(e))
        try await Application(router: API.router(store: store, publicDir: nil, access: .noLogin)).test(.router) { client in
            try await client.execute(uri: "/api/settings", method: .put, body: body) { r in #expect(r.status == .ok) }
        }
        #expect(try await store.settings(tank: 1).maxSalinityPerDay > 0)
    }

    /// Disconnecting from a calendar that does not answer gives up at the first event instead of waiting for each.
    @Test func unreachableCalendarDoesNotHoldUpDisconnecting() async throws {
        let store = try newStore(), calls = Calls()
        let sync = CalDAVSync { r in await calls.add(r.url!.absoluteString); throw URLError(.timedOut) }
        var s = CalDAVSettings()
        s.url = "https://dav.example.test"; s.user = "u"; s.secret = try CalDAVSecret.seal("p", database: await store.pathname)
        s.events = Dictionary(uniqueKeysWithValues: (1...20).map { ("e\($0)", .init(href: "https://dav.example.test/cal/e\($0).ics", hash: "x")) })
        await sync.removeAll(s, store: store)
        #expect(await calls.urls.count == 1)
    }

    /// An answer above the limit is stopped, a redirect is handed back instead of being followed.
    @Test func answersAreLimited() async throws {
        let router = Router()
        router.get("big") { _, _ in String(repeating: "x", count: 200_000) }
        router.get("small") { _, _ in "ok" }
        router.get("away") { _, _ in Response.redirect(to: "/small") }
        try await Application(router: router).test(.live) { client in
            let base = "http://localhost:\(client.port!)/"
            await #expect(throws: CalDAVError.tooLarge) { _ = try await LimitedLoad.run(URLRequest(url: URL(string: base + "big")!), maxBytes: 100_000) }
            let ok = try await LimitedLoad.run(URLRequest(url: URL(string: base + "small")!), maxBytes: 100)
            #expect(String(decoding: ok.0, as: UTF8.self) == "ok" && ok.1.statusCode == 200)
            let away = try await LimitedLoad.run(URLRequest(url: URL(string: base + "away")!), maxBytes: 100).1.statusCode
            #expect((300..<400).contains(away))
        }
    }

    /// Two processes starting on the same old database: the second finds it migrated and supplemented.
    @Test func twoServersOnOneDatabase() async throws {
        let store = try newStore()
        let catalog = ShippedCatalog.profiles, path = await store.pathname
        async let a = store.supplementDosingProfiles(catalog)
        async let b = Store(pathname: path).supplementDosingProfiles(catalog)
        let created = try await a.new + b.new
        #expect(created == catalog.count)
    }
}
