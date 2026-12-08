import Foundation
import Hummingbird
import HummingbirdTesting
import HTTPTypes
import ReefCore
import Testing
@testable import ReefServerLib

@Suite("Update check")
struct UpdateCheckTests {
    func object(_ b: ByteBuffer) throws -> [String: Any] { try #require(try JSONSerialization.jsonObject(with: Data(buffer: b)) as? [String: Any]) }

    /// Invented release list in GitHub's form: a later release, a later beta, a draft, a foreign link and a wrong tag.
    static let releases = """
    [
      {"tag_name": "v2099.1.0-beta.2", "prerelease": true, "draft": false, "html_url": "https://github.com/reefvista/reefvista/releases/tag/v2099.1.0-beta.2", "published_at": "2099-01-05T10:00:00Z"},
      {"tag_name": "v2099.1.0-beta.3", "prerelease": true, "draft": true, "html_url": "https://github.com/reefvista/reefvista/releases/tag/v2099.1.0-beta.3"},
      {"tag_name": "v2098.12.1", "prerelease": false, "draft": false, "html_url": "https://github.com/reefvista/reefvista/releases/tag/v2098.12.1", "published_at": "2098-12-20T10:00:00Z"},
      {"tag_name": "v2100.1.0", "prerelease": false, "draft": false, "html_url": "https://example.com/reefvista/releases/v2100.1.0"},
      {"tag_name": "v2101.1", "prerelease": false, "draft": false, "html_url": "https://github.com/reefvista/reefvista/releases/tag/v2101.1"},
      {"tag_name": "v2026.1.0", "prerelease": false, "draft": false, "html_url": "https://github.com/reefvista/reefvista/releases/tag/v2026.1.0"}
    ]
    """

    @Test func readsAndChoosesReleases() {
        let list = UpdateCheck.releases(Data(Self.releases.utf8))
        // the draft, the foreign link and the tag without three numbers are left out
        #expect(list.map(\.label) == ["2099.1.0 Beta 2", "2098.12.1", "2026.1.0"])
        #expect(UpdateCheck.newest(list, includeBetas: false)?.version == "2098.12.1")
        #expect(UpdateCheck.newest(list, includeBetas: true)?.label == "2099.1.0 Beta 2")
        #expect(UpdateCheck.releases(Data("no json".utf8)).isEmpty)
        #expect(UpdateCheck.isNewer(UpdateRelease(version: "2099.1.0", stage: nil, label: "", url: "", published: nil)))
        #expect(!UpdateCheck.isNewer(UpdateRelease(version: "2026.1.0", stage: nil, label: "", url: "", published: nil)))
    }

    @Test func containersOfDockerAndPodmanAreDocker() {
        let docker = UpdateConfig.detect(ingressProxy: "", fileExists: { $0 == "/.dockerenv" })
        let podman = UpdateConfig.detect(ingressProxy: "", fileExists: { $0 == "/run/.containerenv" })
        let addon = UpdateConfig.detect(ingressProxy: "172.30.32.2", fileExists: { _ in true })
        let plain = UpdateConfig.detect(ingressProxy: "", fileExists: { _ in false })
        #expect(docker.installation == "docker" && docker.supported)
        #expect(podman.installation == "docker" && podman.supported)
        #expect(addon.installation == "addon" && !addon.supported)
        #expect(["macos", "linux"].contains(plain.installation))
    }

    @Test func offUntilSwitchedOnAndNotInTheAddOn() async throws {
        let store = try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-update-\(UUID().uuidString).sqlite").path)
        let fetches = Counter()
        let config = UpdateConfig(supported: true, installation: "linux") { await fetches.add(); return Data(Self.releases.utf8) }
        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin, updates: config))
        try await app.test(.router) { client in
            // off by default: nothing is fetched, nothing reported
            try await client.execute(uri: "/api/update", method: .get) { r in
                let o = try object(r.body)
                #expect(o["supported"] as? Bool == true && o["enabled"] as? Bool == false && o["newer"] as? Bool == false)
                #expect(o["installation"] as? String == "linux")
            }
            try await store.checkForUpdate(config)
            #expect(await fetches.count == 0)
            // switched on: checked right away, the newest release (no betas) is reported
            try await client.execute(uri: "/api/update", method: .put, body: ByteBuffer(string: #"{"enabled":true}"#)) { r in
                let o = try object(r.body)
                #expect(o["enabled"] as? Bool == true && o["newer"] as? Bool == true && o["checkedAt"] != nil)
                #expect((o["latest"] as? [String: Any])?["label"] as? String == "2098.12.1")
            }
            #expect(await fetches.count == 1)
            // by hand at most once a minute
            try await client.execute(uri: "/api/update/check", method: .post) { r in #expect(r.status == .tooManyRequests) }
            #expect(await fetches.count == 1)
            #expect(try await !store.updateCheckDue())
        }
        // with betas (new throttle of a fresh router): the later beta
        try await store.setUpdateCheck(enabled: nil, includeBetas: true)
        try await store.checkForUpdate(config)
        #expect(try await store.updateState(config).latest?.label == "2099.1.0 Beta 2")
        // GitHub not reachable: marked as failed, the switches stay
        let offline = UpdateConfig(supported: true, installation: "linux") { throw URLError(.notConnectedToInternet) }
        try await store.checkForUpdate(offline)
        let afterFailure = try await store.updateState(offline)
        #expect(afterFailure.failed && afterFailure.enabled)

        // Home Assistant add-on: no check, also when switched on in the database
        let addon = UpdateConfig(supported: false, installation: "addon") { await fetches.add(); return Data() }
        try await store.checkForUpdate(addon)
        #expect(await fetches.count == 2)   // unchanged since the beta check
        let state = try await store.updateState(addon)
        #expect(!state.supported && !state.enabled && !state.newer)
        let addonApp = Application(router: API.router(store: store, publicDir: nil, access: .noLogin, updates: addon))
        try await addonApp.test(.router) { client in
            try await client.execute(uri: "/api/update", method: .put, body: ByteBuffer(string: #"{"enabled":true}"#)) { r in #expect(r.status == .conflict) }
        }
    }

    @Test func askedAtTheSetup() async throws {
        let store = try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-update-setup-\(UUID().uuidString).sqlite").path)
        let app = Application(router: API.router(store: store, publicDir: nil,
                                                 updates: UpdateConfig(supported: true, installation: "docker") { Data("[]".utf8) }))
        try await app.test(.live) { client in
            let body = #"{"user":"tester","password":"ein-langes-pw","homeAddress":"192.168.1.10:8585","updateCheck":true}"#
            try await client.execute(uri: "/api/setup", method: .post, body: ByteBuffer(string: body)) { r in #expect(r.status == .ok) }
        }
        #expect(try await store.updateSettings().enabled)
    }
}

actor Counter {
    var count = 0
    func add() { count += 1 }
}
