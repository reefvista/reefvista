import Foundation
import Hummingbird
import HummingbirdTesting
import HTTPTypes
import ReefCore
import Testing
@testable import ReefServerLib

@Suite("Version")
struct ServerVersionTests {
    @Test func versionEndpoint() async throws {
        let store = try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-version-\(UUID().uuidString).sqlite").path)
        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin))
        try await app.test(.router) { client in
            // Also through the proxy without login (the apps check it before signing in)
            try await client.execute(uri: "/api/version", method: .get, headers: [HTTPField.Name("X-Forwarded-For")!: "203.0.113.5"]) { r in
                #expect(r.status == .ok)
                let o = try #require(try JSONSerialization.jsonObject(with: Data(buffer: r.body)) as? [String: Any])
                #expect(o["version"] as? String == AppVersion.version && o["apiVersion"] as? Int == AppVersion.apiVersion)
                #expect(o["label"] as? String == AppVersion.label)   // shown version, e.g. „2026.12.0 Beta“
            }
        }
    }
}
