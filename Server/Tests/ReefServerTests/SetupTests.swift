import Foundation
import Hummingbird
import HummingbirdTesting
import HTTPTypes
import ReefCore
import Testing
@testable import ReefServerLib

@Suite("First-time setup")
struct SetupTests {
    func object(_ b: ByteBuffer) throws -> [String: Any] { try #require(try JSONSerialization.jsonObject(with: Data(buffer: b)) as? [String: Any]) }

    @Test func setupOnceOnTheHomeNetwork() async throws {
        let store = try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-setup-\(UUID().uuidString).sqlite").path)
        let app = Application(router: API.router(store: store, publicDir: nil))
        let proxy: HTTPFields = [HTTPField.Name("X-Forwarded-For")!: "203.0.113.5"]
        // Invented values
        let body = #"{"user":"tester","password":"ein-langes-pw","homeAddress":"192.168.1.10:8585","internetAddress":"reef.example.com/"}"#
        try await app.test(.live) { client in   // a real connection from the loopback address (a private network)
            try await client.execute(uri: "/api/setup", method: .get) { r in
                let o = try object(r.body)
                #expect(o["needsSetup"] as? Bool == true && o["homeAddress"] == nil)
            }
            // Never through the proxy
            try await client.execute(uri: "/api/setup", method: .post, headers: proxy, body: ByteBuffer(string: body)) { r in #expect(r.status == .forbidden) }
            try await client.execute(uri: "/api/setup", method: .post, body: ByteBuffer(string: #"{"user":"tester","password":"kurz"}"#)) { r in
                #expect(r.status == .badRequest)
            }
            try await client.execute(uri: "/api/setup", method: .post, body: ByteBuffer(string: body)) { r in
                let o = try object(r.body)
                #expect(r.status == .ok && o["needsSetup"] as? Bool == false)
                #expect(o["homeAddress"] as? String == "http://192.168.1.10:8585" && o["internetAddress"] as? String == "https://reef.example.com")
                #expect((r.headers[.setCookie] ?? "").hasPrefix(Authentication.cookieName + "="))   // signed in right away
            }
            // Only once
            try await client.execute(uri: "/api/setup", method: .post, body: ByteBuffer(string: body)) { r in #expect(r.status == .conflict) }
            // The new user can sign in through the proxy; there the addresses are not shown without login
            try await client.execute(uri: "/api/login", method: .post, headers: proxy, body: ByteBuffer(string: #"{"user":"tester","password":"ein-langes-pw"}"#)) { r in
                #expect(r.status == .ok)
            }
            try await client.execute(uri: "/api/setup", method: .get, headers: proxy) { r in
                let o = try object(r.body)
                #expect(o["needsSetup"] as? Bool == false && o["homeAddress"] == nil && o["internetAddress"] == nil && o["fromHomeNetwork"] as? Bool == false)
            }
            // Addresses can be changed later (signed in); invalid ones are refused
            let session: HTTPFields = [.cookie: try await client.execute(uri: "/api/login", method: .post,
                                                                          body: ByteBuffer(string: #"{"user":"tester","password":"ein-langes-pw"}"#)) { r in
                String(try #require(r.headers[.setCookie]).split(separator: ";")[0])
            }]
            try await client.execute(uri: "/api/server-addresses", method: .put, body: ByteBuffer(string: #"{"homeAddress":"x.local"}"#)) { r in
                #expect(r.status == .unauthorized)
            }
            try await client.execute(uri: "/api/server-addresses", method: .put, headers: session, body: ByteBuffer(string: #"{"homeAddress":"server.local:8585","internetAddress":""}"#)) { r in
                let o = try object(r.body)
                #expect(o["homeAddress"] as? String == "http://server.local:8585" && o["internetAddress"] == nil)
            }
            try await client.execute(uri: "/api/server-addresses", method: .put, headers: session, body: ByteBuffer(string: #"{"homeAddress":"ftp://x"}"#)) { r in
                #expect(r.status == .badRequest)
            }
        }
    }

    /// A salt's comment and the remark of its measured values keep their language; editing in Italian adds the Italian version.
    @Test func saltTextsInSeveralLanguages() async throws {
        let store = try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-saltlang-\(UUID().uuidString).sqlite").path)
        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin))
        @Sendable func json(_ s: String) -> ByteBuffer { ByteBuffer(string: s) }
        try await app.test(.router) { client in
            var id = ""
            try await client.execute(uri: "/api/salts", method: .post, headers: [.init("X-Language")!: "de"],
                                     body: json(#"{"name":"Testsalz","comment":"Im Fass ansetzen","measured":{"calcium":420,"gramsPerLiter":38,"remark":"selbst gemessen"}}"#)) {
                id = (try? JSONDecoder().decode(SaltProfile.self, from: Data(buffer: $0.body)))?.id ?? ""
            }
            try await client.execute(uri: "/api/salts/\(id)", method: .put, headers: [.init("X-Language")!: "it"],
                                     body: json(#"{"name":"Testsalz","comment":"Preparare nel fusto","measured":{"calcium":420,"gramsPerLiter":38,"remark":"misurato da me"}}"#)) {
                #expect($0.status == .ok)
            }
            for (lang, comment, remark) in [("de", "Im Fass ansetzen", "selbst gemessen"), ("it", "Preparare nel fusto", "misurato da me"),
                                            ("en", "Im Fass ansetzen", "selbst gemessen")] {
                try await client.execute(uri: "/api/salts", method: .get, headers: [.init("X-Language")!: lang]) { r in
                    let salt = (try? JSONDecoder().decode([SaltProfile].self, from: Data(buffer: r.body)))?.first { $0.id == id }
                    #expect(salt?.comment == comment && salt?.measured?.remark == remark, "\(lang)")
                    #expect(salt?.commentTranslations == nil)   // the versions are not served
                }
            }
            let stored = try #require(try await store.salt(id: id))
            #expect(stored.comment == "Im Fass ansetzen" && stored.commentLanguage == "de" && stored.commentTranslations == ["it": "Preparare nel fusto"])
        }
    }

    /// Notes of tank parts and ongoing dosings keep their language and their versions in other languages (2026-12-06).
    @Test func notesKeepTheirLanguages() throws {
        let json = #"{"tankParts":[{"name":"Becken","volume":100,"remark":"Glas 10 mm","remarkLanguage":"de","remarkTranslations":{"en":"Glass 10 mm"}}],"dosings":[{"agent":"X","parts":[],"remark":"abends","remarkTranslations":{"it":"di sera"}}]}"#
        let e = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        #expect(e.tankParts.first?.remarkTranslations == ["en": "Glass 10 mm"] && e.tankParts.first?.remarkLanguage == "de")
        #expect(e.dosings.first?.remarkTranslations == ["it": "di sera"])
        let again = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(e))
        #expect(again.tankParts == e.tankParts && again.dosings == e.dosings)
        // the part of a new tank has its name in all three languages, written in the language of the request
        let part = Language.$overridden.withValue(.it) { TankPart.defaultPart(volume: 100) }
        #expect(part.nameLanguage == "it" && Set(part.nameTranslations?.keys ?? [:].keys) == ["de", "en"])
        #expect(part.nameTranslations?["de"] != part.name && !(part.nameTranslations?["en"] ?? "").isEmpty)
    }

    /// An own additive copied from the example before it had all languages gets its translations; amounts and values stay.
    @Test func olderCopyOfTheExampleIsTranslated() async throws {
        let store = try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-example-\(UUID().uuidString).sqlite").path)
        var copy = OwnAdditiveExample.additive(language: .de)
        copy.id = "own-copy"; copy.strength = 90; copy.translations = nil
        func germanOnly(_ t: LocalizedText) -> LocalizedText { LocalizedText(["de": t.texts["de"] ?? ""]) }
        var m = try #require(copy.mix)
        m.notes = m.notes.map(germanOnly); m.warnings = m.warnings.map(germanOnly)
        m.parts[0].items = m.parts[0].items.map { var x = $0; x.name = germanOnly(x.name); x.amount += 10; return x }
        m.parts[0].items.append(MixRecipe.Item(name: LocalizedText(["de": "Eigene Zutat"]), amount: 5, unit: "ml"))
        copy.mix = m
        var e = try await store.settings()
        e.agent.ownAdditives = [copy]
        try await store.setSettings(e)

        #expect(try await store.translateOwnAdditivesLikeTheExample() == 1)
        let a = try #require(try await store.settings().agent.ownAdditives.first)
        #expect(a.strength == 90 && a.mix?.parts[0].items.map(\.amount) == m.parts[0].items.map(\.amount))
        #expect(a.mix?.parts[0].items[0].name.texts["it"] != nil && a.mix?.notes.allSatisfy { $0.texts["en"] != nil } == true)
        #expect(a.mix?.parts[0].items.last?.name.texts == ["de": "Eigene Zutat"])   // own texts stay as they are
        #expect(a.translations?["en"]?.hint != nil)
        #expect(try await store.translateOwnAdditivesLikeTheExample() == 0)        // nothing more to do
    }

    /// A new installation brings the example own additive (since 2026-11-29), named in the language of the setup request; its catalog
    /// model exists, so it calculates like the catalog additive at 95 %.
    @Test func setupAddsTheOwnAdditiveExample() async throws {
        let store = try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-setup-\(UUID().uuidString).sqlite").path)
        let app = Application(router: API.router(store: store, publicDir: nil))
        #expect(try await store.settings().agent.ownAdditives.isEmpty)
        let body = #"{"user":"tester","password":"ein-langes-pw","homeAddress":"server.local:8585"}"#
        try await app.test(.live) { client in
            try await client.execute(uri: "/api/setup", method: .post, headers: [HTTPField.Name("X-Language")!: "it"], body: ByteBuffer(string: body)) { r in
                #expect(r.status == .ok)
            }
        }
        let own = try await store.settings().agent.ownAdditives
        #expect(own.count == 1)
        let a = try #require(own.first)
        #expect(a.id == OwnAdditiveExample.id && a.name == "NP-Ex" && a.manufacturer == "ReefVista" && a.strength == 95)
        #expect(a.mix?.parts.first?.items.map(\.percent) == [37.5, 25])
        #expect(a.mix?.notes.first?.texts["de"]?.contains("6 Flaschen Wodka à 0,7 l (37,5 %)") == true)
        #expect(a.mix?.warnings.count == 2)
        // the model is in the additives catalog of the repository
        let catalog = try JSONDecoder().decode([Additive].self, from: Data(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: "Data/additives.json")))
        #expect(catalog.contains { $0.id == a.basedOn })
        // a second call does not add it twice
        try await store.addOwnAdditiveExample(language: .de)
        #expect(try await store.settings().agent.ownAdditives.count == 1)
    }
}
