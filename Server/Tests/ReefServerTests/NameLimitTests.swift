import Foundation
import Hummingbird
import HummingbirdTesting
import ReefCore
import Testing
@testable import ReefServerLib

/// Names users type are cut to `TextLimit` (since 2026-12-05), so a long name never takes over a page; invented names only.
@Suite("Name limits")
struct NameLimitTests {
    private static let data = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Data")
    private let long = String(repeating: "Korallenaufzucht", count: 10)   // 160 characters, no space

    @Test func longNamesAreCut() async throws {
        let store = try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-names-\(UUID().uuidString).sqlite").path)
        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin))
        try await app.test(.router) { client in
            // new tank
            try await client.execute(uri: "/api/tanks", method: .post, body: ByteBuffer(string: #"{"name":"  \#(long)  ","volume":80}"#)) { r in
                #expect(r.status == .created)
                let t = try JSONDecoder().decode(Tank.self, from: Data(buffer: r.body))
                #expect(t.name == String(long.prefix(40)))
            }
            // tank settings: name, part, ongoing dosing, own additive
            var e = try await store.settings()
            e.tankName = long
            e.tankParts[0].name = long
            e.dosings = [CurrentDosing(agent: long, parts: [DosingPart(name: long, amount: 2, unit: "ml", rhythm: "day")])]
            var own = Additive(id: "own-x", name: long, category: .own, unit: "ml")
            own.manufacturer = long
            e.agent.ownAdditives = [own]
            let body = String(decoding: try JSONEncoder().encode(e), as: UTF8.self)
            try await client.execute(uri: "/api/settings", method: .put, body: ByteBuffer(string: body)) { #expect($0.status == .ok) }
            let saved = try await store.settings()
            #expect(saved.tankName.count == TextLimit.tankName)
            #expect(saved.tankParts[0].name.count == TextLimit.tankName)
            #expect(saved.dosings[0].agent.count == TextLimit.productName)
            #expect(saved.dosings[0].parts[0].name.count == TextLimit.productName)
            #expect(saved.agent.ownAdditives[0].name.count == TextLimit.name)
            #expect(saved.agent.ownAdditives[0].manufacturer?.count == TextLimit.manufacturer)
            let first = try await store.tanks().first
            #expect(first?.name == String(long.prefix(40)))
            // salt and test instruction
            try await client.execute(uri: "/api/salts", method: .post, body: ByteBuffer(string: #"{"name":"\#(long)","measured":{"gramsPerLiter":36}}"#)) { r in
                let s = try JSONDecoder().decode(SaltProfile.self, from: Data(buffer: r.body))
                #expect(s.name.count == TextLimit.saltName)
            }
            let test = #"{"id":"","manufacturer":"\#(long)","name":"\#(long)","parameter":"kh","steps":[{"text":"Schritt 1"}]}"#
            try await client.execute(uri: "/api/test-instructions", method: .post, body: ByteBuffer(string: test)) { r in
                let t = try JSONDecoder().decode(TestInstruction.self, from: Data(buffer: r.body))
                #expect(t.name.count == TextLimit.name && t.manufacturer.count == TextLimit.manufacturer)
            }
        }
    }

    /// Every limit leaves room for the longest name in the shipped catalogs.
    @Test func catalogNamesFit() throws {
        let salts = try JSONDecoder().decode([SaltProfile].self, from: Data(contentsOf: Self.data.appending(path: "salts.json")))
        #expect(salts.allSatisfy { $0.name.count <= TextLimit.saltName })
        let tests = try JSONDecoder().decode([TestInstruction].self, from: Data(contentsOf: Self.data.appending(path: "test-instructions.json")))
        #expect(tests.allSatisfy { $0.name.count <= TextLimit.name && $0.manufacturer.count <= TextLimit.manufacturer })
        #expect(tests.allSatisfy { ($0.translations ?? [:]).values.allSatisfy { ($0.name?.count ?? 0) <= TextLimit.name } })
    }
}
