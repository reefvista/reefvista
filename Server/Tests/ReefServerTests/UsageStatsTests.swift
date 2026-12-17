import Foundation
import Hummingbird
import HummingbirdTesting
import HTTPTypes
import ReefCore
import Testing
@testable import ReefServerLib

/// Collects what the server would send (instead of the receiver).
actor Outbox {
    var reports: [Data] = []
    func add(_ d: Data) { reports.append(d) }
}

@Suite("Usage statistics")
struct UsageStatsTests {
    func object(_ b: ByteBuffer) throws -> [String: Any] { try #require(try JSONSerialization.jsonObject(with: Data(buffer: b)) as? [String: Any]) }
    func newStore() throws -> Store {
        try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-usage-\(UUID().uuidString).sqlite").path)
    }

    @Test func offUntilSwitchedOnAndOnlyTheListedFields() async throws {
        let store = try newStore()
        let outbox = Outbox()
        let config = UsageConfig(installation: "docker") { await outbox.add($0) }
        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin, usage: config))
        let italian: HTTPFields = [HTTPField.Name("X-Language")!: "it"]
        try await app.test(.router) { client in
            // off by default: not asked yet, no ID, nothing sent
            try await client.execute(uri: "/api/usage-stats", method: .get) { r in
                let o = try object(r.body)
                #expect(o["enabled"] as? Bool == false && o["answered"] as? Bool == false && o["receiver"] as? Bool == true)
                #expect((o["report"] as? [String: Any])?["id"] as? String == "…")
            }
            try await store.sendUsageReport(config)
            #expect(await outbox.reports.isEmpty)

            // an invented second tank with a name that must never leave the server
            try await client.execute(uri: "/api/tanks", method: .post, body: ByteBuffer(string: #"{"name":"Testbecken Nord","volume":80}"#)) { _ in }
            try await client.execute(uri: "/api/usage-stats", method: .put, headers: italian, body: ByteBuffer(string: #"{"enabled":true}"#)) { r in
                let o = try object(r.body)
                #expect(o["enabled"] as? Bool == true && o["answered"] as? Bool == true)
            }
            // switching on sends the first report right away (in the background), no waiting for the next look
            for _ in 0..<100 where await outbox.reports.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
            #expect(await outbox.reports.count == 1)
            let sent = try #require(await outbox.reports.first)
            let report = try #require(try JSONSerialization.jsonObject(with: sent) as? [String: Any])
            #expect(Set(report.keys) == ["id", "version", "installation", "language", "arch", "uses"])
            #expect(report["installation"] as? String == "docker" && report["language"] as? String == "it")
            #expect(["arm64", "x86_64", "other"].contains(report["arch"] as? String ?? ""))
            let uses = try #require(report["uses"] as? [String: Bool])
            #expect(Set(uses.keys) == ["icp", "dosing", "ownAdditives", "saltNotes", "tests", "mcp", "multipleTanks"])
            #expect(uses["multipleTanks"] == true && uses["icp"] == false && uses["mcp"] == false)
            #expect(!String(decoding: sent, as: UTF8.self).contains("Testbecken"))
            let firstId = try #require(report["id"] as? String)
            #expect(firstId.count == 36)

            // sent: not due again for a week; switching on again while on sends nothing more
            for _ in 0..<100 where try await store.usageReportDue() { try await Task.sleep(for: .milliseconds(20)) }
            #expect(try await !store.usageReportDue())
            try await client.execute(uri: "/api/usage-stats", method: .put, body: ByteBuffer(string: #"{"enabled":true}"#)) { _ in }
            try await Task.sleep(for: .milliseconds(100))
            #expect(await outbox.reports.count == 1)

            // off drops the ID; on again makes a new one
            try await client.execute(uri: "/api/usage-stats", method: .put, body: ByteBuffer(string: #"{"enabled":false}"#)) { r in
                let id = (try object(r.body)["report"] as? [String: Any])?["id"] as? String
                #expect(id == "…")
            }
            try await store.sendUsageReport(config)
            #expect(await outbox.reports.count == 1)
            try await client.execute(uri: "/api/usage-stats", method: .put, body: ByteBuffer(string: #"{"enabled":true}"#)) { r in
                let id = (try object(r.body)["report"] as? [String: Any])?["id"] as? String
                #expect(id != nil && id != firstId && id != "…")
            }
        }
    }

    /// After an update the next look reports at once (the statistics show the version in use), not only a week later.
    @Test func newVersionIsReportedAtOnce() async throws {
        let store = try newStore()
        let ok = UsageConfig(installation: "macos") { _ in }
        try await store.setUsageStats(enabled: true, language: "de")
        try await store.sendUsageReport(ok)
        #expect(try await !store.usageReportDue())
        // the last report came from an older version (an update since): due right away
        var s = try await store.usageSettings()
        s.sentVersion = "2026.12.0-beta.7"
        try await store.saveSetting("usageStats", s)
        #expect(try await store.usageReportDue())
        // a report sent before this field existed also counts as another version
        s.sentVersion = nil
        try await store.saveSetting("usageStats", s)
        #expect(try await store.usageReportDue())
    }

    @Test func failedReportIsTriedAgainAndNoReceiverSendsNothing() async throws {
        let store = try newStore()
        let failing = UsageConfig(installation: "linux") { _ in throw URLError(.notConnectedToInternet) }
        try await store.setUsageStats(enabled: true, language: "de")
        try await store.sendUsageReport(failing)
        #expect(try await store.usageState(failing).failed)
        #expect(try await store.usageReportDue())   // not counted as sent

        // without a receiver nothing goes out, even when switched on
        let none = UsageConfig(installation: "linux", send: nil)
        #expect(try await !store.usageState(none).receiver)
        try await store.sendUsageReport(none)
        #expect(try await store.usageState(none).sentAt == nil)
        // the project's own receiver, nothing else
        #expect(UsageStats.endpoint?.absoluteString == "https://stats.reefvista.com/v1/report")
    }

    @Test func askedAtTheSetupAndTheExampleAdditiveDoesNotCount() async throws {
        let store = try newStore()
        let app = Application(router: API.router(store: store, publicDir: nil))
        // Invented values
        let body = #"{"user":"tester","password":"ein-langes-pw","homeAddress":"192.168.1.10:8585","usageStats":true}"#
        try await app.test(.live) { client in
            try await client.execute(uri: "/api/setup", method: .post, body: ByteBuffer(string: body)) { r in #expect(r.status == .ok) }
        }
        let state = try await store.usageState(UsageConfig(installation: "linux", send: nil))
        #expect(state.enabled && state.answered && state.report.id.count == 36)
        // the setup adds the example own additive; it is not „own additives in use“
        #expect(state.report.uses["ownAdditives"] == false)
    }

    @Test func setupWithoutTheQuestionLeavesItOff() async throws {
        let store = try newStore()
        let app = Application(router: API.router(store: store, publicDir: nil))
        let body = #"{"user":"tester","password":"ein-langes-pw","homeAddress":"192.168.1.10:8585"}"#
        try await app.test(.live) { client in
            try await client.execute(uri: "/api/setup", method: .post, body: ByteBuffer(string: body)) { r in #expect(r.status == .ok) }
        }
        let state = try await store.usageState(UsageConfig(installation: "linux", send: nil))
        #expect(!state.enabled && !state.answered)
    }
}
