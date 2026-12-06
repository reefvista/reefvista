import Foundation
import Hummingbird
import HummingbirdTesting
import HTTPTypes
import ReefCore
import Testing
@testable import ReefServerLib

@Suite("No AquaCalculator keys in the API")
struct AquaCalculatorIdTests {
    /// Measurements keep their AquaCalculator number internally (seed files carry it), the API never shows it;
    /// dosing profiles get IDs from the name and are found again by a second import.
    @Test func keysStayInternal() async throws {
        let store = try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-acalc-\(UUID().uuidString).sqlite").path)
        var m = MeasurementRecord(time: 100)
        m.calcium = 440; m.acalcId = 77; m.source = "aquacalculator"
        let profile = DosingProfile(id: "acalc-b1", name: "Test-Balling Flüssigset", calcium: 76,
                                    alkalinity: 80, nahco3Fraction: 80, magnesium: 0)
        let seed = Seed(source: "Test", createdAt: 0, tankName: "Riff Nord", measurements: [m], salts: [], dosingProfiles: [profile])
        // Seed file round trip: the number is written only with the flag
        let enc = JSONEncoder()
        enc.userInfo[.withAquaCalculatorIds] = true
        let file = try enc.encode(seed)
        #expect(String(decoding: file, as: UTF8.self).contains(#""acalcId":77"#))
        #expect(!String(decoding: try JSONEncoder().encode(m), as: UTF8.self).contains("acalcId"))
        let decoded = try JSONDecoder().decode(Seed.self, from: file)
        _ = try await store.applySeed(decoded)
        let again = try await store.applySeed(decoded)
        #expect(again.newMeasurements == 0 && again.measurementsUpdated == 1)
        #expect(try await store.dosingProfiles().map(\.id) == ["test-balling-fluessigset"])
        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin))
        try await app.test(.router) { client in
            for uri in ["/api/measurements", "/api/overview", "/api/dosing-profiles", "/api/agents"] {
                try await client.execute(uri: uri, method: .get) { r in
                    let body = String(buffer: r.body)
                    #expect(!body.contains("acalcId") && !body.contains("acalc-"), "\(uri)")
                }
            }
        }
    }

    /// The salt catalog that a new installation gets has no AquaCalculator data: only names and manufacturer
    /// statements, no measured values, no AquaCalculator keys; the default water-change salt is in it.
    @Test func saltCatalogHasNoAquaCalculatorData() async throws {
        let url = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Data/salts.json")
        let data = try Data(contentsOf: url)
        let text = String(decoding: data, as: UTF8.self)
        #expect(!text.contains("acalc") && !text.contains("AquaCalculator") && !text.contains("\"measured\""))
        let catalog = try JSONDecoder().decode([SaltProfile].self, from: data)
        #expect(catalog.allSatisfy { $0.manufacturer != nil && $0.measured == nil && !$0.id.isEmpty })
        #expect(Set(catalog.map(\.id)).count == catalog.count)
        let store = try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-fresh-\(UUID().uuidString).sqlite").path)
        #expect(try await store.supplementSalts(catalog).new == catalog.count)
        #expect(try await store.salt(id: AppSettings().defaultSalt) != nil)
        // texts in Italian and English (since 2026-12-02), served in the language of the request
        for s in catalog where s.comment != nil || s.manufacturer?.remark != nil {
            #expect(s.translations?["it"] != nil && s.translations?["en"] != nil, "\(s.id)")
        }
        let english = try await Language.$overridden.withValue(.en) { try await store.salts() }
        #expect(english.allSatisfy { $0.translations == nil && $0.comment?.contains("Im Handel") != true })
        #expect(try await store.salt(id: catalog[0].id)?.comment == catalog[0].comment)   // stored German
        // a salt edited in English keeps its German catalog texts
        let edited = await Language.$overridden.withValue(.en) { english[0].delocalized(catalog: catalog.first { $0.id == english[0].id }) }
        #expect(edited.comment == catalog.first { $0.id == english[0].id }?.comment)
    }
}
