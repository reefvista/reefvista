import Foundation
import Hummingbird
import HummingbirdTesting
import HTTPTypes
import ReefCore
import Testing
@testable import ReefServerLib

@Suite("Salts with gaps")
struct SaltPartialTests {
    /// Manufacturer data without KH is accepted; the calculation takes KH from the measured set and says so.
    /// A deleted AquaCalculator profile does not come back with the next import.
    @Test func partialManufacturerDataAndRemovedSalts() async throws {
        let store = try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-salt-\(UUID().uuidString).sqlite").path)
        let measured = SaltData(calcium: 400, magnesium: 1300, kh: 8, gramsPerLiter: 36, source: SaltProfile.aquaCalculatorSource)
        let grotech = SaltProfile(id: "acalc-1", name: "Grotech - Coral Marine", measured: measured)
        let tetra = SaltProfile(id: "acalc-2", name: "Tetra Marin - Sea salt", measured: measured)
        _ = try await store.applySeed(Seed(source: "Test", createdAt: 0, tankName: "Riff Nord", measurements: [], salts: [grotech, tetra]))
        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin))
        try await app.test(.router) { client in
            let body = #"{"name":"Grotech - Coral Marine","manufacturer":{"calcium":450,"magnesium":1420,"gramsPerLiter":35,"remark":"KH nicht angegeben"},"measured":{"calcium":400,"magnesium":1300,"kh":8,"gramsPerLiter":36}}"#
            try await client.execute(uri: "/api/salts/grotech-coral-marine", method: .put, body: ByteBuffer(string: body)) { r in #expect(r.status == .ok) }
            try await client.execute(uri: "/api/calculate/fresh-water", method: .post,
                                     body: ByteBuffer(string: #"{"salt":"grotech-coral-marine","liters":10,"targetSalinity":35}"#)) { r in
                let s = String(buffer: r.body)
                #expect(s.contains(#""borrowed":["kh"]"#) && s.contains(#""grams":350"#) && s.contains(#""dataSet":"manufacturer""#))
            }
            // A data set without any value, or without the salt amount anywhere, is refused
            try await client.execute(uri: "/api/salts/grotech-coral-marine", method: .put,
                                     body: ByteBuffer(string: #"{"name":"X","manufacturer":{"source":"leer"},"measured":{"calcium":1,"magnesium":1,"kh":1,"gramsPerLiter":36}}"#)) { r in
                #expect(r.status == .badRequest)
            }
            try await client.execute(uri: "/api/salts/grotech-coral-marine", method: .put,
                                     body: ByteBuffer(string: #"{"name":"X","manufacturer":{"calcium":421,"magnesium":1313,"kh":7.5}}"#)) { r in
                #expect(r.status == .badRequest)
            }
            try await client.execute(uri: "/api/salts/tetra-marin-sea-salt", method: .delete) { r in #expect(r.status == .noContent) }
        }
        let r = try await store.applySeed(Seed(source: "Test", createdAt: 0, tankName: "Riff Nord", measurements: [], salts: [grotech, tetra]))
        #expect(r.salts == 1)
        #expect(try await store.salt(id: "tetra-marin-sea-salt") == nil)
        #expect(try await store.salt(id: "grotech-coral-marine")?.manufacturer?.kh == nil)
    }

    /// Version 15: salt IDs from the name, the AquaCalculator link only internal; the tank's water-change salt and the list
    /// of deleted salts follow; the API shows no „acalc-“ any more.
    @Test func migrationToNameIds() async throws {
        let pathname = FileManager.default.temporaryDirectory.appending(path: "reefvista-ids-\(UUID().uuidString).sqlite").path
        do { _ = try Store(pathname: pathname) }
        let db = try SQLiteConnection(pathname: pathname)
        try db.exec("""
            DROP INDEX salt_acalc; ALTER TABLE salt DROP COLUMN acalcId; DELETE FROM salt;
            INSERT INTO salt (id, name, measured, isCustom) VALUES ('acalc-905', 'Red Sea - Coral Pro', '{"gramsPerLiter":38.8}', 0),
                ('acalc-239', 'Tropic Marin - Pro Reef', '{"gramsPerLiter":40}', 0), ('acalc-252', 'Tropic Marin - Pro-Reef', '{"gramsPerLiter":40}', 0),
                ('eigen-abc', 'Mein Salz +Mg', '{"gramsPerLiter":36}', 1);
            UPDATE tank SET settings = json_set(settings, '$.defaultSalt', 'acalc-905');
            INSERT OR REPLACE INTO setting (key, value) VALUES ('removedSalts', '["acalc-288","acalc-271"]');
            PRAGMA user_version = 14;
            """)
        let store = try Store(pathname: pathname)
        #expect(try await store.salts().map(\.id).sorted() == ["mein-salz-plus-mg", "red-sea-coral-pro", "tropic-marin-pro-reef", "tropic-marin-pro-reef-2"])
        #expect(try await store.settings().defaultSalt == "red-sea-coral-pro")
        #expect(try await store.removedSalts() == [271, 288])
        // A later import finds the profile via its Z_PK and keeps the new ID; a deleted one stays away
        let seed = Seed(source: "Test", createdAt: 0, tankName: "Riff Nord", measurements: [], salts: [
            SaltProfile(id: "acalc-905", name: "Red Sea - Coral Pro", measured: SaltData(calcium: 440, magnesium: 1300, kh: 11, gramsPerLiter: 38.5)),
            SaltProfile(id: "acalc-288", name: "ATI - Coral Ocean", measured: SaltData(calcium: 1, magnesium: 1, kh: 1, gramsPerLiter: 35)),
            SaltProfile(id: "acalc-500", name: "Neues Salz", measured: SaltData(calcium: 1, magnesium: 1, kh: 1, gramsPerLiter: 35))])
        #expect(try await store.applySeed(seed).salts == 2)
        #expect(try await store.salt(id: "red-sea-coral-pro")?.measured?.calcium == 440)
        #expect(try await store.salts().count == 5)
        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin))
        try await app.test(.router) { client in
            try await client.execute(uri: "/api/salts", method: .get) { r in
                let body = String(buffer: r.body)
                #expect(!body.contains("acalc") && body.contains(#""id":"neues-salz""#))
            }
            try await client.execute(uri: "/api/salts", method: .post,
                                     body: ByteBuffer(string: #"{"name":"Red Sea - Coral Pro","measured":{"gramsPerLiter":38}}"#)) { r in
                #expect(String(buffer: r.body).contains(#""id":"red-sea-coral-pro-2""#))
            }
        }
    }

    /// The salt catalog fills an empty database, keeps the catalog salts' manufacturer statements on its own state and does not
    /// bring back deleted salts.
    @Test func saltCatalog() async throws {
        let store = try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-cat-\(UUID().uuidString).sqlite").path)
        let label = SaltData(calcium: 465, magnesium: 1390, kh: 12, gramsPerLiter: 38.2, source: "Etikett")
        let catalog = [SaltProfile(id: "red-sea-coral-pro", name: "Red Sea - Coral Pro", manufacturer: label),
                       SaltProfile(id: "tropic-marin-pro-reef", name: "Tropic Marin - Pro-Reef",
                                   manufacturer: SaltData(calcium: 440, magnesium: 1350, kh: 7.5, gramsPerLiter: 40))]
        #expect(try await store.salts().isEmpty)
        #expect(try await store.supplementSalts(catalog) == (2, 0, 0))
        #expect(try await store.supplementSalts(catalog) == (0, 0, 0))
        #expect(try await store.salt(id: "red-sea-coral-pro")?.measured == nil)
        // Changed manufacturer statements go back to the catalog; a deleted salt stays away
        var coral = try #require(try await store.salt(id: "red-sea-coral-pro"))
        coral.manufacturer?.remark = "eigene Notiz"
        try await store.saveSalt(coral)
        _ = try await store.deleteSalt(id: "tropic-marin-pro-reef")
        #expect(try await store.supplementSalts(catalog) == (0, 1, 0))
        #expect(try await store.salt(id: "red-sea-coral-pro")?.manufacturer == label)
        #expect(try await store.salt(id: "tropic-marin-pro-reef") == nil)
    }

    /// Manufacturer statements of catalog salts cannot be changed (since 2026-12-04): a correction of the catalog reaches the
    /// salt, the measured values stay; salts edited before become own salts once; copies are own salts and can be changed.
    @Test func catalogManufacturerDataIsLocked() async throws {
        let store = try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-lock-\(UUID().uuidString).sqlite").path)
        let label = SaltData(calcium: 450, magnesium: 1350, kh: 8, gramsPerLiter: 37, source: "Etikett Riffsalz", date: "2026-11-01")
        let nord = SaltProfile(id: "riffsalz-nord", name: "Riffsalz Nord", manufacturer: label)
        let sued = SaltProfile(id: "meersalz-sued", name: "Meersalz Süd", manufacturer: SaltData(calcium: 430, magnesium: 1320, kh: 8, gramsPerLiter: 37))
        // an older installation: one salt with edited manufacturer statements, one with measured values only
        var edited = Store.fromCatalog(nord)
        edited.manufacturer?.calcium = 470
        try await store.saveSalt(edited)
        try await store.saveSalt(SaltProfile(id: "meersalz-sued", name: "Meersalz Süd", measured: SaltData(calcium: 420, magnesium: 1300, kh: 7, gramsPerLiter: 36)))
        #expect(try await store.supplementSalts([nord, sued]) == (0, 2, 0))
        let own = try #require(try await store.salt(id: "riffsalz-nord"))
        #expect(own.isCustom && own.manufacturer?.calcium == 470)
        let filled = try #require(try await store.salt(id: "meersalz-sued"))
        #expect(!filled.isCustom && filled.manufacturer?.calcium == 430 && filled.measured?.calcium == 420)
        // from now on the catalog wins: a corrected catalog value reaches the salt
        var corrected = sued
        corrected.manufacturer?.kh = 7.5
        #expect(try await store.supplementSalts([nord, corrected]) == (0, 1, 0))
        #expect(try await store.salt(id: "meersalz-sued")?.manufacturer?.kh == 7.5)
        #expect(try await store.salt(id: "riffsalz-nord")?.manufacturer?.calcium == 470)

        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin))
        try await app.test(.router) { client in
            try await client.execute(uri: "/api/salts", method: .get) { r in
                let list = try JSONDecoder().decode([SaltProfile].self, from: Data(buffer: r.body))
                #expect(list.first { $0.id == "meersalz-sued" }?.catalog == true)
                #expect(list.first { $0.id == "riffsalz-nord" }?.catalog == nil)
            }
            // a change of the manufacturer statements is ignored, even marked as own; name, measured values and comment are saved
            let body = #"{"name":"Meersalz Süd (Eimer)","isCustom":true,"comment":"Eimer 2026","manufacturer":{"calcium":999,"magnesium":1,"kh":1,"gramsPerLiter":30},"measured":{"calcium":425,"magnesium":1310,"kh":7.2,"gramsPerLiter":36}}"#
            try await client.execute(uri: "/api/salts/meersalz-sued", method: .put, body: ByteBuffer(string: body)) { r in
                #expect(r.status == .ok)
                let s = try JSONDecoder().decode(SaltProfile.self, from: Data(buffer: r.body))
                #expect(s.manufacturer?.calcium == 430 && s.catalog == true && !s.isCustom)
            }
            let saved = try #require(try await store.salt(id: "meersalz-sued"))
            #expect(saved.name == "Meersalz Süd (Eimer)" && saved.comment == "Eimer 2026" && saved.measured?.calcium == 425)
            #expect(saved.manufacturer?.calcium == 430 && !saved.isCustom)
            // a copy is an own salt with its own manufacturer statements
            let copy = #"{"name":"Meersalz Süd (Kopie)","catalog":true,"manufacturer":{"calcium":999,"magnesium":1300,"kh":8,"gramsPerLiter":37}}"#
            try await client.execute(uri: "/api/salts", method: .post, body: ByteBuffer(string: copy)) { r in
                let s = try JSONDecoder().decode(SaltProfile.self, from: Data(buffer: r.body))
                #expect(r.status == .created && s.isCustom && s.catalog == nil && s.manufacturer?.calcium == 999)
            }
        }
    }
    /// A deleted catalog salt can be restored with the catalog's manufacturer statements; one that is no longer in the
    /// catalog, or whose ID a new salt took, is not offered.
    @Test func restoreDeletedCatalogSalt() async throws {
        let store = try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-restore-\(UUID().uuidString).sqlite").path)
        let catalog = [SaltProfile(id: "kent-reef-salt", name: "Kent - Reef Salt", manufacturer: SaltData(calcium: 420, magnesium: 1280, kh: 8, gramsPerLiter: 37)),
                       SaltProfile(id: "riffsalz-nord", name: "Riffsalz Nord", manufacturer: SaltData(calcium: 410, magnesium: 1300, kh: 7, gramsPerLiter: 36))]
        try await store.supplementSalts(catalog)
        var kent = try #require(try await store.salt(id: "kent-reef-salt"))
        kent.measured = SaltData(calcium: 400, magnesium: 1250, kh: 7, gramsPerLiter: 36.5)
        try await store.saveSalt(kent)
        _ = try await store.deleteSalt(id: "kent-reef-salt")
        _ = try await store.deleteSalt(id: "riffsalz-nord")
        // a new salt takes the ID of a deleted one: that one cannot come back
        try await store.saveSalt(SaltProfile(id: "riffsalz-nord", name: "Riffsalz Nord", measured: SaltData(calcium: 400, magnesium: 1300, kh: 8, gramsPerLiter: 35), isCustom: true))
        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin))
        try await app.test(.router) { client in
            try await client.execute(uri: "/api/salts/removed", method: .get) { r in
                let list = try JSONDecoder().decode([SaltProfile].self, from: Data(buffer: r.body))
                #expect(list.map(\.id) == ["kent-reef-salt"])
            }
            try await client.execute(uri: "/api/salts/kent-reef-salt/restore", method: .post) { r in #expect(r.status == .created) }
            try await client.execute(uri: "/api/salts/kent-reef-salt/restore", method: .post) { r in #expect(r.status == .notFound) }
            try await client.execute(uri: "/api/salts/riffsalz-nord/restore", method: .post) { r in #expect(r.status == .notFound) }
            try await client.execute(uri: "/api/salts/removed", method: .get) { r in #expect(String(buffer: r.body) == "[]") }
        }
        // back with the manufacturer statements only, and the next catalog run keeps it
        let restored = try #require(try await store.salt(id: "kent-reef-salt"))
        #expect(restored.manufacturer?.calcium == 420 && restored.measured == nil && !restored.isCustom)
        #expect(try await store.supplementSalts(catalog) == (0, 0, 0))
        #expect(try await store.salt(id: "kent-reef-salt") != nil)
    }

    /// A salt that leaves the catalog stays as an own salt; a missing or empty catalog changes nothing.
    @Test func saltLeavingTheCatalogBecomesOwn() async throws {
        let store = try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-orphan-\(UUID().uuidString).sqlite").path)
        let a = SaltProfile(id: "riffsalz-nord", name: "Riffsalz Nord", manufacturer: SaltData(calcium: 410, magnesium: 1300, kh: 7, gramsPerLiter: 36))
        let b = SaltProfile(id: "meersalz-sued", name: "Meersalz Süd", manufacturer: SaltData(calcium: 430, magnesium: 1320, kh: 8, gramsPerLiter: 37))
        #expect(try await store.supplementSalts([a, b]) == (2, 0, 0))
        #expect(try await store.supplementSalts([]) == (0, 0, 0))
        #expect(try await store.salts().allSatisfy { !$0.isCustom })
        #expect(try await store.supplementSalts([a]) == (0, 0, 1))
        let kept = try #require(try await store.salt(id: "meersalz-sued"))
        #expect(kept.isCustom && kept.manufacturer?.calcium == 430)
        #expect(try await store.salt(id: "riffsalz-nord")?.isCustom == false)
        #expect(try await store.supplementSalts([a]) == (0, 0, 0))
    }
}
