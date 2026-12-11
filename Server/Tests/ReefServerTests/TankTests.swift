import Foundation
import Hummingbird
import HummingbirdTesting
import HTTPTypes
import ReefCore
import Testing
@testable import ReefServerLib

private func temporaryDB() -> String {
    FileManager.default.temporaryDirectory.appending(path: "reefvista-tank-\(UUID().uuidString).sqlite").path
}

@Suite("Tanks")
struct TankTests {
    /// A dissolved tank (since 2026-12-11) stays readable, comes last in the list and refuses changes until it is in use again.
    @Test func dissolvedTankIsReadOnly() async throws {
        let store = try Store(pathname: temporaryDB())
        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin))
        try await app.test(.router) { client in
            let old = try await client.execute(uri: "/api/tanks", method: .post, body: ByteBuffer(string: #"{"name":"Altbecken","volume":80}"#)) { r in
                try JSONDecoder().decode(Tank.self, from: Data(buffer: r.body)).id
            }
            let header: HTTPFields = [HTTPField.Name("X-Tank")!: "\(old)"]
            let measured = try await client.execute(uri: "/api/measurements", method: .post, headers: header,
                                                    body: ByteBuffer(string: #"{"time":1700000000,"kh":7.5}"#)) { r in
                try JSONDecoder().decode(MeasurementRecord.self, from: Data(buffer: r.body)).id!
            }
            var e = try await store.settings(tank: old)
            e.dissolvedOn = "2026-11-30"
            try await client.execute(uri: "/api/settings", method: .put, headers: header, body: ByteBuffer(bytes: try JSONEncoder().encode(e))) { r in
                #expect(r.status == .ok)
            }
            try await client.execute(uri: "/api/tanks", method: .get) { r in
                let tanks = try JSONDecoder().decode([Tank].self, from: Data(buffer: r.body))
                #expect(tanks.last?.id == old && tanks.last?.dissolvedOn == "2026-11-30" && tanks.first?.dissolvedOn == nil)
            }
            // readable, but no new or changed measurements, no notes and no tank changes
            try await client.execute(uri: "/api/measurements", method: .get, headers: header) { r in #expect(r.status == .ok) }
            try await client.execute(uri: "/api/measurements", method: .post, headers: header, body: ByteBuffer(string: #"{"time":1700100000,"kh":7.8}"#)) { r in
                #expect(r.status == .conflict)
            }
            try await client.execute(uri: "/api/measurements/\(measured)", method: .delete) { r in #expect(r.status == .conflict) }
            var renamed = e
            renamed.tankName = "Neuer Name"
            try await client.execute(uri: "/api/settings", method: .put, headers: header, body: ByteBuffer(bytes: try JSONEncoder().encode(renamed))) { r in
                #expect(r.status == .conflict)
            }
            // the settings of all tanks still change while it is shown
            var global = e
            global.favoriteTests = ["salifert-kh"]
            try await client.execute(uri: "/api/settings", method: .put, headers: header, body: ByteBuffer(bytes: try JSONEncoder().encode(global))) { r in
                #expect(r.status == .ok)
            }
            // back in use: writable again
            var active = global
            active.dissolvedOn = nil
            try await client.execute(uri: "/api/settings", method: .put, headers: header, body: ByteBuffer(bytes: try JSONEncoder().encode(active))) { r in
                #expect(r.status == .ok)
            }
            try await client.execute(uri: "/api/measurements", method: .post, headers: header, body: ByteBuffer(string: #"{"time":1700100000,"kh":7.8}"#)) { r in
                #expect(r.status == .created)
            }
        }
    }

    /// Favourite dosing products (since 2026-12-11) are saved and apply to every tank, like the favourite tests.
    @Test func favoriteProductsForAllTanks() async throws {
        let store = try Store(pathname: temporaryDB())
        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin))
        try await app.test(.router) { client in
            let tank2 = try await client.execute(uri: "/api/tanks", method: .post, body: ByteBuffer(string: #"{"name":"Zweitbecken","volume":80}"#)) { r in
                try JSONDecoder().decode(Tank.self, from: Data(buffer: r.body)).id
            }
            var e = try await store.settings()
            e.favoriteProducts = ["tropic-marin-all-for-reef", "tropic-marin-bio-magnesium"]
            try await client.execute(uri: "/api/settings", method: .put, body: ByteBuffer(bytes: try JSONEncoder().encode(e))) { r in
                #expect(r.status == .ok)
            }
            let header: HTTPFields = [HTTPField.Name("X-Tank")!: "\(tank2)"]
            try await client.execute(uri: "/api/settings", method: .get, headers: header) { r in
                let s = try JSONDecoder().decode(AppSettings.self, from: Data(buffer: r.body))
                #expect(s.favoriteProducts == ["tropic-marin-all-for-reef", "tropic-marin-bio-magnesium"])
            }
        }
    }

    /// Writing to a tank deleted elsewhere is refused instead of landing in the first tank (code review 16); reading still falls back.
    @Test func writesToADeletedTankAreRefused() async throws {
        let store = try Store(pathname: temporaryDB())
        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin))
        try await app.test(.router) { client in
            let firstName = try await store.settings().tankName
            let gone: HTTPFields = [HTTPField.Name("X-Tank")!: "999"]
            let settings = try await client.execute(uri: "/api/settings", method: .get, headers: gone) { r in
                #expect(r.status == .ok)   // reading: the first tank
                return String(buffer: r.body)
            }
            let changed = settings.replacingOccurrences(of: "\"tankName\":\"\(firstName)\"", with: "\"tankName\":\"Anderes\"")
            try await client.execute(uri: "/api/settings", method: .put, headers: gone, body: ByteBuffer(string: changed)) { #expect($0.status == .conflict) }
            #expect(try await store.settings().tankName == firstName)
            try await client.execute(uri: "/api/measurements", method: .post, headers: gone, body: ByteBuffer(string: #"{"time":1700000000,"kh":8.1}"#)) {
                #expect($0.status == .conflict)
            }
            try await client.execute(uri: "/api/measurements", method: .post, body: ByteBuffer(string: #"{"time":1700000000,"kh":8.1,"tankId":999}"#)) {
                #expect($0.status == .conflict)   // queued offline entry of a deleted tank
            }
            try await client.execute(uri: "/api/salt-note", method: .post, headers: gone, body: ByteBuffer(string: #"{"kind":"waterChange","lines":["x"]}"#)) {
                #expect($0.status == .conflict)
            }
            #expect(try await store.measurements(tank: nil).isEmpty)
            try await client.execute(uri: "/api/measurements", method: .post, body: ByteBuffer(string: #"{"time":1700000000,"kh":8.1}"#)) {
                #expect($0.status == .created)   // without a tank: the first one, as before
            }
        }
    }

    /// Measurements, ICP analyses and the tank settings are separate per tank; shared settings apply to all.
    @Test func separateTanks() async throws {
        let store = try Store(pathname: temporaryDB())
        try await store.addShippedCatalog()
        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin))
        try await app.test(.router) { client in
            // A fresh database has exactly one tank with neutral defaults (100 l, weekly 10 l water change)
            let first = try await store.tanks()
            #expect(first.count == 1 && first[0].name == "Mein Becken" && first[0].volume == 100)

            let tank2 = try await client.execute(uri: "/api/tanks", method: .post,
                                                 body: ByteBuffer(string: #"{"name":" Riff Süd ","volume":200}"#)) { r in
                #expect(r.status == .created)
                let t = try JSONDecoder().decode(Tank.self, from: Data(buffer: r.body))
                #expect(t.name == "Riff Süd" && t.volume == 200 && t.measurementCount == 0)
                return t.id
            }
            let header: HTTPFields = [HTTPField.Name("X-Tank")!: "\(tank2)"]
            try await client.execute(uri: "/api/tanks", method: .post, body: ByteBuffer(string: #"{"name":" ","volume":10}"#)) { r in
                #expect(r.status == .badRequest)
            }

            // Measurement in tank 2 (header), one in tank 1 (no header = first tank)
            try await client.execute(uri: "/api/measurements", method: .post, headers: header,
                                     body: ByteBuffer(string: #"{"time": 100, "calcium": 440}"#)) { r in
                let m = try JSONDecoder().decode(MeasurementRecord.self, from: Data(buffer: r.body))
                #expect(m.tankId == tank2)
            }
            try await client.execute(uri: "/api/measurements", method: .post, body: ByteBuffer(string: #"{"time": 200, "calcium": 460}"#)) { _ in }
            // Body wins over the header (queued entries of the Mac app keep their tank)
            try await client.execute(uri: "/api/measurements", method: .post, headers: header,
                                     body: ByteBuffer(string: #"{"time": 300, "kh": 9, "tankId": 1}"#)) { r in
                let m = try JSONDecoder().decode(MeasurementRecord.self, from: Data(buffer: r.body))
                #expect(m.tankId == 1)
            }
            try await client.execute(uri: "/api/measurements?tank=\(tank2)", method: .get) { r in
                let list = try JSONDecoder().decode([MeasurementRecord].self, from: Data(buffer: r.body))
                #expect(list.map(\.calcium) == [440])
            }
            try await client.execute(uri: "/api/overview", method: .get, headers: header) { r in
                let s = String(buffer: r.body)
                #expect(s.contains(#""measurementCount":1"#) && s.contains(#""tankId":\#(tank2)"#) && s.contains(#""tankName":"Riff Süd""#))
            }
            try await client.execute(uri: "/api/overview", method: .get) { r in
                #expect(String(buffer: r.body).contains(#""measurementCount":2"#))
            }
            // Unknown tank → first tank
            try await client.execute(uri: "/api/measurements?tank=999", method: .get) { r in
                let list = try JSONDecoder().decode([MeasurementRecord].self, from: Data(buffer: r.body))
                #expect(list.count == 2)
            }

            // New tank: one part with the volume, no ongoing dosing, water change as in the template tank
            var e2 = try await store.settings(tank: tank2)
            #expect(e2.volume == 200 && e2.dosings.isEmpty && e2.tankParts.count == 1 && e2.waterChangeLiters == 10)
            // Tank field (water change) only for tank 2, shared field (salt data set, limits) for all
            e2.waterChangeLiters = 40
            e2.saltDataSet = .measured
            e2.limits.kh = 0.5
            try await client.execute(uri: "/api/settings", method: .put, headers: header,
                                     body: ByteBuffer(data: try JSONEncoder().encode(e2))) { r in #expect(r.status == .ok) }
            let e1 = try await store.settings(tank: 1)
            #expect(e1.waterChangeLiters == 10 && e1.tankName == "Mein Becken" && e1.volume == 100)
            #expect(e1.saltDataSet == .measured && e1.limits.kh == 0.5)
            #expect(try await store.settings(tank: tank2).waterChangeLiters == 40)
            // Renaming goes through the settings; an empty name is refused
            e2.tankName = "Riff Süd alt"
            try await client.execute(uri: "/api/settings", method: .put, headers: header,
                                     body: ByteBuffer(data: try JSONEncoder().encode(e2))) { _ in }
            #expect(try await store.tanks().map(\.name) == ["Mein Becken", "Riff Süd alt"])
            e2.tankName = ""
            try await client.execute(uri: "/api/settings", method: .put, headers: header,
                                     body: ByteBuffer(data: try JSONEncoder().encode(e2))) { r in #expect(r.status == .badRequest) }

            // The calculator uses the volume of the requested tank
            let k = #"{"agent":"bioMgPowder","parameter":"magnesium","actual":1250,"target":1270}"#
            try await client.execute(uri: "/api/calculate/correction", method: .post, headers: header, body: ByteBuffer(string: k)) { r in
                #expect(String(buffer: r.body).contains(#""volume":200"#))
            }

            // Deleting a tank removes its measurements; the last tank stays
            try await client.execute(uri: "/api/tanks/\(tank2)", method: .delete) { r in #expect(r.status == .noContent) }
            #expect(try await store.measurements(tank: nil).count == 2)
            try await client.execute(uri: "/api/tanks/1", method: .delete) { r in #expect(r.status == .conflict) }
        }
    }

    /// Version 14: the tank fields of the settings document move into the first tank; measurements and ICP belong to it.
    @Test func migrationToTanks() async throws {
        let pathname = temporaryDB()
        do { _ = try Store(pathname: pathname) }
        let db = try SQLiteConnection(pathname: pathname)
        try db.exec("""
            DROP TABLE tank; DROP INDEX measurement_tank_time;
            ALTER TABLE measurement DROP COLUMN tankId; ALTER TABLE icp DROP COLUMN tankId;
            INSERT INTO measurement (time, calcium, acalcId, source) VALUES (1, 440, 7, 'aquacalculator');
            INSERT OR REPLACE INTO setting (key, value) VALUES ('app', '{"tankName":"Riff Nord","volume":400,"waterChangeLiters":75,"saltDataSet":"measured","favoriteTests":["x"]}');
            PRAGMA user_version = 13;
            """)
        let store = try Store(pathname: pathname)
        let tanks = try await store.tanks()
        #expect(tanks.count == 1 && tanks[0].id == 1 && tanks[0].measurementCount == 1)
        let e = try await store.settings()
        #expect(e.waterChangeLiters == 75 && e.saltDataSet == .measured && e.favoriteTests == ["x"])
        let raw = try db.query("SELECT value FROM setting WHERE key = 'app'").first?["value"]?.string ?? ""
        #expect(!raw.contains("waterChangeLiters") && raw.contains("favoriteTests"))
        #expect(try db.query("SELECT acalcTankId FROM tank").first?["acalcTankId"]?.int == 1)
    }

    /// The first import fills the unused tank of a new installation (name, volume, AquaCalculator link); further seeds go to
    /// the tank with their AquaCalculator ID or name, an unknown tank is created with the seed's volume.
    @Test func seedChoosesTank() async throws {
        let store = try Store(pathname: temporaryDB())
        var first = MeasurementRecord(time: 1)
        first.calcium = 430; first.acalcId = 800
        _ = try await store.applySeed(Seed(source: "Test", createdAt: 0, tankName: "Riff Nord", tankAcalcId: 1, tankVolume: 600,
                                           measurements: [first], salts: []))
        var tanks = try await store.tanks()
        #expect(tanks.count == 1 && tanks[0].name == "Riff Nord" && tanks[0].volume == 600 && tanks[0].measurementCount == 1)

        var m = MeasurementRecord(time: 2)
        m.calcium = 440; m.acalcId = 900; m.source = "aquacalculator"
        let r = try await store.applySeed(Seed(source: "Test", createdAt: 0, tankName: "Riff Süd", tankAcalcId: 2, tankVolume: 200,
                                               measurements: [m], salts: []))
        #expect(r.newMeasurements == 1)
        tanks = try await store.tanks()
        #expect(tanks.map(\.name) == ["Riff Nord", "Riff Süd"] && tanks[1].volume == 200 && tanks[1].measurementCount == 1)
        // Second import: same tank (via the AquaCalculator ID, even after renaming), nothing doubled
        var e = try await store.settings(tank: tanks[1].id)
        e.tankName = "Riff Süd (aufgelöst)"
        try await store.setSettings(e, tank: tanks[1].id)
        _ = try await store.applySeed(Seed(source: "Test", createdAt: 0, tankName: "Riff Süd", tankAcalcId: 2, measurements: [m], salts: []))
        #expect(try await store.tanks().count == 2)
        #expect(try await store.measurements(tank: tanks[1].id).count == 1)
        // Seed without tank ID → tank with the same name
        var s = MeasurementRecord(time: 3)
        s.kh = 9; s.acalcId = 901
        _ = try await store.applySeed(Seed(source: "Test", createdAt: 0, tankName: "Riff Nord", measurements: [s], salts: []))
        #expect(try await store.measurements(tank: 1).count == 2)
    }
}
