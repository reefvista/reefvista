import Foundation
import Hummingbird
import HummingbirdTesting
import HTTPTypes
import ReefCore
import Testing
@testable import ReefServerLib

private func temporaryDB() -> String {
    FileManager.default.temporaryDirectory.appending(path: "reefvista-test-\(UUID().uuidString).sqlite").path
}

@Suite("Server")
struct APITests {
    @Test func measurementCreateReadUpdateDelete() async throws {
        let store = try Store(pathname: temporaryDB())
        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin))
        try await app.test(.router) { client in
            let new = #"{"time": 1794508000, "calcium": 440, "kh": 8.4, "density": 1.0234, "temperature": 24.8, "note": "Test"}"#
            let id = try await client.execute(uri: "/api/measurements", method: .post, body: ByteBuffer(string: new)) { r in
                #expect(r.status == .created)
                let m = try JSONDecoder().decode(MeasurementRecord.self, from: Data(buffer: r.body))
                #expect(m.magnesium == nil)                   // not measured stays empty
                #expect(abs((m.salinityCalculated ?? 0) - 34.8) < 0.2)
                return try #require(m.id)
            }
            try await client.execute(uri: "/api/measurements/\(id)", method: .put,
                                     body: ByteBuffer(string: #"{"time": 1794508000, "magnesium": 1300}"#)) { r in
                let m = try JSONDecoder().decode(MeasurementRecord.self, from: Data(buffer: r.body))
                #expect(m.magnesium == 1300 && m.calcium == nil)
            }
            try await client.execute(uri: "/api/measurements", method: .get) { r in
                let list = try JSONDecoder().decode([MeasurementRecord].self, from: Data(buffer: r.body))
                #expect(list.count == 1)
            }
            try await client.execute(uri: "/api/measurements", method: .post, body: ByteBuffer(string: #"{"time": 1}"#)) { r in
                #expect(r.status == .badRequest)
            }
            try await client.execute(uri: "/api/measurements/\(id)", method: .delete) { r in #expect(r.status == .noContent) }
        }
    }

    @Test func calculateAndSettings() async throws {
        let store = try Store(pathname: temporaryDB())
        try await store.addShippedCatalog()
        var tank = AppSettings()
        tank.volumeCalculated = false
        tank.volume = 480
        try await store.setSettings(tank)
        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin))
        try await app.test(.router) { client in
            let a = #"{"agent":"afrSolution","parameter":"kh","firstMeasurement":8.9,"lastMeasurement":9.3,"days":7,"previousDailyAmount":50,"target":8.5}"#
            try await client.execute(uri: "/api/calculate/consumption", method: .post, body: ByteBuffer(string: a)) { r in
                let s = String(buffer: r.body)
                // rounded to the dosing step (0,1 ml by default, since 2026-11-29): 45,10 → 45,1
                #expect(s.contains(#""maintenanceAmount":45.1,"#) || s.contains(#""maintenanceAmount":45.1}"#))
            }
            // Changing the volume affects the calculation
            var e = AppSettings()
            e.volumeCalculated = false   // entered by hand
            e.volume = 100
            try await client.execute(uri: "/api/settings", method: .put, body: ByteBuffer(data: try JSONEncoder().encode(e))) { r in
                #expect(r.status == .ok)
            }
            let k = #"{"agent":"bioMgPowder","parameter":"magnesium","actual":1250,"target":1270}"#
            try await client.execute(uri: "/api/calculate/correction", method: .post, body: ByteBuffer(string: k)) { r in
                #expect(String(buffer: r.body).contains(#""totalAmount":2"#))   // 20 mg/l in 100 l = 2 scoops
            }
            let f = #"{"agent":"bioMgPowder","parameter":"kh","actual":7,"target":8}"#
            try await client.execute(uri: "/api/calculate/correction", method: .post, body: ByteBuffer(string: f)) { r in
                #expect(String(buffer: r.body).contains("wirkt nicht"))
            }
        }
    }

    @Test func saltsAndSeed() async throws {
        let store = try Store(pathname: temporaryDB())
        var m = MeasurementRecord(time: 1_000)
        m.calcium = 440
        m.acalcId = 7
        let coral = SaltProfile(id: "acalc-905", name: "Red Sea - Coral Pro",
                                measured: SaltData(calcium: 440, magnesium: 1300, kh: 11, gramsPerLiter: 38.5, source: "AquaCalculator"))
        let seed = Seed(source: "Test", createdAt: 0, tankName: "Riff Nord", measurements: [m], salts: [coral])
        let r1 = try await store.applySeed(seed)
        #expect(r1.newMeasurements == 1)
        let r2 = try await store.applySeed(seed)          // importing twice creates no duplicates
        #expect(r2.newMeasurements == 0 && r2.measurementsUpdated == 1)
        let measurementTotal = try await store.measurements(tank: nil).count
        #expect(measurementTotal == 1)

        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin))
        try await app.test(.router) { client in
            try await client.execute(uri: "/api/calculate/fresh-water", method: .post,
                                     body: ByteBuffer(string: #"{"liters":80,"targetSalinity":35,"batchLiters":68}"#)) { r in
                #expect(String(buffer: r.body).contains(#""grams":3080"#))
            }
            // Units of the device (since 2026-12-04): messages name gallons, the numbers stay metric
            try await client.execute(uri: "/api/calculate/fresh-water", method: .post,
                                     headers: [HTTPField.Name("X-Language")!: "en", HTTPField.Name("X-Units")!: "imperial"],
                                     body: ByteBuffer(string: #"{"liters":80,"targetSalinity":35,"batchLiters":68}"#)) { r in
                let s = String(buffer: r.body)
                #expect(s.contains(#""grams":3080"#) && s.contains(#""roTopUp":12"#))
                #expect(s.contains("3.2 gal of RO water"))
            }
            try await client.execute(uri: "/api/salts", method: .post,
                                     body: ByteBuffer(string: #"{"id":"","name":"Tunze Eigenes","calcium":440,"magnesium":1300,"kh":8,"gramsPerLiter":36,"isCustom":true}"#)) { r in
                #expect(r.status == .created)
            }
            try await client.execute(uri: "/api/salts", method: .get) { r in
                let list = try JSONDecoder().decode([SaltProfile].self, from: Data(buffer: r.body))
                #expect(list.count == 2)
                // Sorted by name only: a custom salt does not go to the top
                #expect(list.map(\.name) == ["Red Sea - Coral Pro", "Tunze Eigenes"])
                // Old format of the custom profile → measured data set without source
                #expect(list.first { $0.isCustom }?.measured?.calcium == 440 && list.first { $0.isCustom }?.measured?.source == nil)
            }
            // Manufacturer statements (label at density 1,024 ≈ 31,87 ‰) added: preferred by default, measured on request
            let label = #"{"calcium":495,"magnesium":1340,"kh":12,"gramsPerLiter":38.2,"referenceSalinity":35,"source":"Etikett"}"#
            try await client.execute(uri: "/api/salts/red-sea-coral-pro", method: .put,
                                     body: ByteBuffer(string: #"{"name":"Red Sea - Coral Pro","manufacturer":\#(label),"measured":{"calcium":440,"magnesium":1300,"kh":11,"gramsPerLiter":38.5,"source":"AquaCalculator"}}"#)) { r in
                #expect(r.status == .ok)
            }
            try await client.execute(uri: "/api/calculate/fresh-water", method: .post,
                                     body: ByteBuffer(string: #"{"liters":10,"targetSalinity":35}"#)) { r in
                let s = String(buffer: r.body)
                #expect(s.contains(#""dataSet":"manufacturer""#) && s.contains(#""grams":382"#))
            }
            try await client.execute(uri: "/api/calculate/fresh-water", method: .post,
                                     body: ByteBuffer(string: #"{"liters":80,"targetSalinity":35,"dataSet":"measured"}"#)) { r in
                #expect(String(buffer: r.body).contains(#""grams":3080"#))
            }
            // A new seed from AquaCalculator keeps the manufacturer statements
            _ = try await store.applySeed(seed)
            #expect(try await store.salt(id: "red-sea-coral-pro")?.manufacturer?.source == "Etikett")
            // Reference salinity outside 20–45 ‰ is refused
            try await client.execute(uri: "/api/salts/red-sea-coral-pro", method: .put,
                                     body: ByteBuffer(string: #"{"name":"X","manufacturer":{"calcium":1,"magnesium":1,"kh":1,"gramsPerLiter":38,"referenceSalinity":1.024}}"#)) { r in
                #expect(r.status == .badRequest)
            }
        }
    }

    /// Version 13: the single set of values of each salt becomes the measured data set (source AquaCalculator).
    @Test func migrationSaltDataSets() async throws {
        let pathname = temporaryDB()
        do {
            let store = try Store(pathname: pathname)
            _ = store
        }
        let db = try SQLiteConnection(pathname: pathname)
        try db.exec("""
            DROP TABLE salt;
            CREATE TABLE salt (id TEXT PRIMARY KEY, name TEXT NOT NULL, calcium REAL NOT NULL, magnesium REAL NOT NULL, kh REAL NOT NULL,
                               gramsPerLiter REAL NOT NULL, saltFactor REAL, comment TEXT, isCustom INTEGER NOT NULL DEFAULT 0);
            INSERT INTO salt VALUES ('acalc-905', 'Red Sea - Coral Pro', 440, 1300, 11, 38.5, 0.9, NULL, 0);
            INSERT INTO salt VALUES ('eigen-1', 'Mein Salz', 430, 1300, 8, 36, NULL, 'x', 1);
            PRAGMA user_version = 12;
            """)
        let store = try Store(pathname: pathname)
        let coral = try #require(try await store.salt(id: "red-sea-coral-pro"))
        #expect(coral.manufacturer == nil)
        #expect(coral.measured == SaltData(calcium: 440, magnesium: 1300, kh: 11, gramsPerLiter: 38.5, source: "AquaCalculator", saltFactor: 0.9))
        let own = try #require(try await store.salt(id: "mein-salz"))
        #expect(own.isCustom && own.measured?.source == nil && own.comment == "x")
    }

    @Test func targetRangesDefaultAndChange() async throws {
        let store = try Store(pathname: temporaryDB())
        let beforeValue = try await store.targetRanges().first { $0.parameter == .calcium }
        #expect(beforeValue == TargetRange(parameter: .calcium, min: 400, max: 450, scaleMin: 340, scaleMax: 500))
        try await store.setTargetRange(TargetRange(parameter: .calcium, min: 425, max: 445))
        let afterValue = try await store.targetRanges().first { $0.parameter == .calcium }
        #expect(afterValue?.min == 425)
        #expect(afterValue?.scaleMin == 340)    // unsaved scale stays at the default
        try await store.setTargetRange(TargetRange(parameter: .calcium, min: 425, max: 445, scaleMin: 380, scaleMax: 480))
        let scale = try await store.targetRanges().first { $0.parameter == .calcium }
        #expect(scale?.scaleMin == 380 && scale?.scaleMax == 480)
    }
}

@Suite("AquaCalculator import")
struct ImportTests {
    @Test func missingValues() {
        #expect(AquaCalculator.measuredValue(.real(-1)) == nil)
        #expect(AquaCalculator.measuredValue(.real(0)) == nil)                       // e.g. salinity 0 = not measured
        #expect(AquaCalculator.measuredValue(.real(0), zeroAllowed: true) == 0)      // nitrate 0 is a measured value
        #expect(AquaCalculator.measuredValue(.real(1.0234)) == 1.0234)
        #expect(AquaCalculator.measuredValue(.null) == nil)
    }
}

@Suite("Migration")
struct MigrationTests {
    @Test func version1IsSupplemented() async throws {
        // Database at the state of version 1 (without scale columns) with a stored target range
        let pathname = FileManager.default.temporaryDirectory.appending(path: "reefvista-mig-\(UUID().uuidString).sqlite").path
        let old = try SQLiteConnection(pathname: pathname)
        try Store.createSchema(old)
        try old.exec("INSERT INTO zielbereich (wert, min, max) VALUES ('kh', 7.5, 9); PRAGMA user_version = 1;")
        let store = try Store(pathname: pathname)
        let kh = try await store.targetRanges().first { $0.parameter == .kh }
        #expect(kh == TargetRange(parameter: .kh, min: 7.5, max: 9, scaleMin: 5, scaleMax: 13))
    }
}

@Suite("Migration to versions 10 to 12")
struct EnglishNamesMigrationTests {
    @Test func oldGermanDatabaseIsConverted() async throws {
        // Database at version 9 with German names (tables, columns, JSON fields, stored values)
        let pathname = FileManager.default.temporaryDirectory.appending(path: "reefvista-v10-\(UUID().uuidString).sqlite").path
        let old = try SQLiteConnection(pathname: pathname)
        try Store.createSchema(old)
        try old.exec(#"""
            ALTER TABLE zielbereich ADD COLUMN skalaMin REAL; ALTER TABLE zielbereich ADD COLUMN skalaMax REAL; ALTER TABLE zielbereich ADD COLUMN aktiv INTEGER;
            CREATE TABLE dosierprofil (id TEXT PRIMARY KEY, name TEXT NOT NULL, daten TEXT NOT NULL);
            CREATE TABLE messtest (id TEXT PRIMARY KEY, hersteller TEXT NOT NULL, name TEXT NOT NULL, daten TEXT NOT NULL);
            CREATE TABLE icp (id TEXT PRIMARY KEY, labor TEXT NOT NULL, datum REAL NOT NULL, daten TEXT NOT NULL);
            CREATE TABLE benutzer (name TEXT PRIMARY KEY, hash TEXT NOT NULL, salz TEXT NOT NULL, runden INTEGER NOT NULL, geaendert REAL);
            CREATE TABLE sitzung (tokenHash TEXT PRIMARY KEY, benutzer TEXT NOT NULL, erstellt REAL NOT NULL, zuletzt REAL NOT NULL, geraet TEXT);
            ALTER TABLE messung ADD COLUMN zusatz TEXT;
            CREATE TABLE zusatzwert (key TEXT PRIMARY KEY, aktiv INTEGER NOT NULL, reihenfolge INTEGER, min REAL, max REAL, skalaMin REAL, skalaMax REAL);
            INSERT INTO zielbereich (wert, min, max, aktiv) VALUES ('kalium', 380, 480, 0);
            INSERT INTO zusatzwert (key, aktiv, reihenfolge, min, max) VALUES ('iod', 1, 5, 0.05, 0.09);
            INSERT INTO messung (zeit, kalium, nitrat, notiz, quelle, zusatz) VALUES (1, 400, 5, 'n', 'app', '{"iod":0.06,"nh4":0.01}');
            INSERT INTO messung (zeit, kalium, notiz, quelle, acalcId) VALUES (2, 410, 'eigen' || char(10) || 'Übernommen aus AquaCalculator', 'aquacalculator', 7);
            INSERT INTO messung (zeit, kalium, notiz, quelle, acalcId) VALUES (3, 420, 'Übernommen aus AquaCalculator', 'aquacalculator', 8);
            INSERT INTO einstellung (schluessel, wert) VALUES ('app', '{"volumen":400,"kachelReihenfolge":["calcium","kalium","iod"],"dosierungen":[{"mittel":"All-For-Reef Lösung","mittelId":"afrLoesung","menge":60,"einheit":"ml","rhythmus":"tag"},{"mittel":"Bio-Magnesium Pulver","mittelId":"bioMgPulver","einheit":"Messlöffel","rhythmus":"bedarf"}],"mittel":{"loeffelGramm":9,"ballingBSalz":"natriumhydrogencarbonat"},"beckenTeile":[{"name":"S","laenge":120,"breite":50,"fuellhoehe":45,"zaehlt":true,"berechnen":true}],"favoritenTests":["salifert-iod"]}');
            INSERT INTO messtest (id, hersteller, name, daten) VALUES ('salifert-iod', 'Salifert', 'Iod', '{"id":"salifert-iod","hersteller":"Salifert","name":"Iod","wert":"iod","quelle":"Beipackzettel","folgeTest":"salifert-bor","farbeVon":"gelb","schritte":[{"text":"Schwenken","bild":"schwenken","probe":"von","dauerSekunden":30}],"uebersetzungen":{"it":{"name":"Iodio","schritte":["Agitare"]}}}');
            INSERT INTO icp (id, labor, datum, daten) VALUES ('fm-1', 'faunamarin', 1, '{"id":"fm-1","labor":"faunamarin","datum":1,"quelle":"freigabelink","importiert":2,"werte":[{"element":"ca","wert":440,"status":"gemessen"},{"element":"ba","status":"nichtNachweisbar"}]}');
            PRAGMA user_version = 9;
            """#)
        let store = try Store(pathname: pathname)
        let k = try await store.targetRanges().first { $0.parameter == .potassium }
        #expect(k?.min == 380 && k?.active == false)
        #expect(try await store.additionalParameters().first { $0.key == "iodine" }?.active == true)
        let all = try await store.measurements(tank: nil)
        // Version 11: origin line removed from the notes, own text stays
        #expect(all.first { $0.acalcId == 7 }?.note == "eigen" && all.first { $0.acalcId == 8 }?.note == nil)
        let m = try #require(all.first { $0.potassium == 400 })
        #expect(m.potassium == 400 && m.nitrate == 5 && m.note == "n" && m.additional == ["iodine": 0.06, "nh4": 0.01])
        let e = try await store.settings()
        #expect(e.volume == 400 && e.tileOrder == ["calcium", "potassium", "iodine"] && e.favoriteTests == ["salifert-iodine"])
        // Old entries with an agent ID become product, form and one part (2026-11-27)
        #expect(e.dosings.map(\.product) == [DosingProducts.allForReef, DosingProducts.bioMagnesium] && e.dosings.map(\.form) == ["afrSolution", "bioMgPowder"])
        #expect(e.dosings.flatMap(\.parts).map(\.rhythm) == ["day", "day"])   // "as needed" became "day" without an amount (2026-11-28)
        #expect(e.dosings.flatMap(\.parts).map(\.unit) == ["ml", "scoops"])   // version 12: unit as ID
        #expect(e.agent.scoopWeights.isEmpty && e.agent.ballingBSalt == .sodiumBicarbonate)
        #expect(e.tankParts.first?.partLength == 120 && e.tankParts.first?.breadth == 50)
        let t = try #require(try await store.testInstruction(id: "salifert-iodine"))
        #expect(t.parameter == "iodine" && t.followUpTest == "salifert-boron" && t.colorFrom == "gelb")
        #expect(t.steps.first?.pictogram == "swirl" && t.steps.first?.sample == "start" && t.translations?["it"]?.steps == ["Agitare"])
        let a = try #require(try await store.icpAnalyses().first)
        #expect(a.source == "shareLink" && a.values.map(\.status) == [.measured, .notDetectable] && a.values.first?.value == 440)
    }
}

@Suite("Dosing profiles")
struct DosingProfileAPITests {
    @Test func profileInCalculator() async throws {
        let store = try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-dp-\(UUID().uuidString).sqlite").path)
        // Invented test profile (no values from AquaCalculator); the seed carries the transfer ID like the importer
        let tm = DosingProfile(id: "acalc-b1", name: "Test-Balling Flüssigset", calcium: 76,
                              alkalinity: 80, nahco3Fraction: 80, magnesium: 0, containerCalcium: "A", containerKH: "B")
        let r = try await store.applySeed(Seed(source: "Test", createdAt: 0, tankName: "Riff Nord", measurements: [], salts: [], dosingProfiles: [tm]))
        #expect(r.dosingProfiles == 1)
        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin))
        try await app.test(.router) { client in
            try await client.execute(uri: "/api/agents", method: .get) { r in
                let s = String(buffer: r.body)
                // ID from the name, no AquaCalculator key
                #expect(s.contains(#""id":"test-balling-fluessigset""#) && !s.contains("acalc-") && s.contains("AquaCalculator-Profile"))
            }
            let k = #"{"agent":"test-balling-fluessigset","parameter":"kh","actual":8,"target":9}"#
            try await client.execute(uri: "/api/calculate/correction", method: .post, body: ByteBuffer(string: k)) { r in
                let s = String(buffer: r.body)
                #expect(s.contains(#""totalAmount""#) && s.contains("Lösung B"))
            }
            let m = #"{"agent":"test-balling-fluessigset","parameter":"magnesium","actual":1250,"target":1300}"#
            try await client.execute(uri: "/api/calculate/correction", method: .post, body: ByteBuffer(string: m)) { r in
                #expect(String(buffer: r.body).contains("wirkt nicht"))
            }
            try await client.execute(uri: "/api/dosing-profiles", method: .get) { r in
                let list = try JSONDecoder().decode([DosingProfile].self, from: Data(buffer: r.body))
                var expected = tm
                expected.id = "test-balling-fluessigset"
                #expect(list == [expected])
            }
            let x = #"{"agent":"gibtsnicht","parameter":"kh","actual":8,"target":9}"#
            try await client.execute(uri: "/api/calculate/correction", method: .post, body: ByteBuffer(string: x)) { r in
                #expect(r.status == .badRequest)
            }
        }
    }
}

@Suite("Test instructions")
struct TestInstructionTests {
    let template = TestInstruction(id: "salifert-no3", manufacturer: "Salifert", name: "Nitrat Profi-Test", parameter: "nitrate",
                           steps: [.init(text: "1 ml Wasser in das Röhrchen"), .init(text: "Warten", durationSeconds: 180)])

    @Test func templatesSupplementDoesNotOverwriteChanges() async throws {
        let store = try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-mt-\(UUID().uuidString).sqlite").path)
        var r = try await store.supplementTestInstructions([template])
        #expect(r.new == 1)
        var changed = template
        changed.steps[1].durationSeconds = 240
        changed.own = true
        try await store.saveTestInstruction(changed)
        var newTemplate = template
        newTemplate.name = "Nitrat Profi-Test (neu)"
        r = try await store.supplementTestInstructions([newTemplate])
        #expect(r.new == 0 && r.updated == 0)                // edited instructions stay
        let t = try await store.testInstruction(id: "salifert-no3")
        #expect(t?.steps[1].durationSeconds == 240)
    }

    /// „↺ Template“ and the note about a newer template (since 2026-12-04): an edited test shows that it differs, a later template
    /// change is reported until the user keeps the own version or takes the template.
    @Test func templateResetAndUpdateNote() async throws {
        let store = try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-mt3-\(UUID().uuidString).sqlite").path)
        try await store.supplementTestInstructions([template])
        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin))
        @Sendable func current() async throws -> TestInstruction { try #require(try await store.testInstructions().first { $0.id == "salifert-no3" }) }
        try await app.test(.router) { client in
            // the template itself: nothing to offer
            #expect(try await current().templateChanged == nil)
            var edited = template
            edited.steps[1].durationSeconds = 240
            let body = String(decoding: try JSONEncoder().encode(edited), as: UTF8.self)
            try await client.execute(uri: "/api/test-instructions/salifert-no3", method: .put, body: ByteBuffer(string: body)) { r in
                let t = try JSONDecoder().decode(TestInstruction.self, from: Data(buffer: r.body))
                #expect(r.status == .ok && t.templateChanged == true && t.templateUpdated == nil && t.templateBase == nil)
            }
            // a newer template: the edit stays, the test says so
            var newer = template
            newer.steps[0].text = "2 ml Wasser in das Röhrchen"
            try await store.supplementTestInstructions([newer])
            var t = try await current()
            #expect(t.steps[1].durationSeconds == 240 && t.templateChanged == true && t.templateUpdated == true)
            // keep the own version: the note goes away, „↺ Template“ stays
            try await client.execute(uri: "/api/test-instructions/salifert-no3/keep", method: .post) { r in #expect(r.status == .ok) }
            t = try await current()
            #expect(t.templateUpdated == nil && t.templateChanged == true)
            // a further template change is reported again
            var newest = newer
            newest.measuringRange = "0–100 mg/l"
            try await store.supplementTestInstructions([newest])
            #expect(try await current().templateUpdated == true)
            // back to the template: edits and marks are gone
            try await client.execute(uri: "/api/test-instructions/salifert-no3/reset", method: .post) { r in #expect(r.status == .ok) }
            t = try await current()
            #expect(t == newest)
            // own tests have no template
            try await client.execute(uri: "/api/test-instructions/eigen-x/reset", method: .post) { r in #expect(r.status == .notFound) }
            try await client.execute(uri: "/api/test-instructions/salifert-no3/keep", method: .post) { r in #expect(r.status == .notFound) }
        }
    }

    /// A test edited before 2026-12-04 has no template base: it counts as based on the current template, no note.
    @Test func olderEditCountsAsBasedOnTheCurrentTemplate() async throws {
        let store = try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-mt4-\(UUID().uuidString).sqlite").path)
        var edited = template
        edited.steps[1].durationSeconds = 240
        edited.own = true
        try await store.saveTestInstruction(edited)
        try await store.supplementTestInstructions([template])
        let t = try #require(try await store.testInstructions().first)
        #expect(t.templateChanged == true && t.templateUpdated == nil)
    }

    @Test func apiCreateAndCheck() async throws {
        let store = try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-mt2-\(UUID().uuidString).sqlite").path)
        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin))
        try await app.test(.router) { client in
            let good = #"{"id":"","manufacturer":"Eigen","name":"Test","parameter":"kh","steps":[{"text":"Schritt 1","durationSeconds":60}],"templateChanged":true,"templateUpdated":true}"#
            try await client.execute(uri: "/api/test-instructions", method: .post, body: ByteBuffer(string: good)) { r in
                #expect(r.status == .created)
                // notes about a template only for instructions that have one, not echoed from the request (code review 2026-12-06)
                let o = try JSONSerialization.jsonObject(with: Data(buffer: r.body)) as? [String: Any]
                #expect(o?["templateChanged"] == nil && o?["templateUpdated"] == nil)
            }
            let copy = #"{"id":"","name":"Kopie","measured":{"gramsPerLiter":36},"translations":{"en":{"comment":"Catalog text"}}}"#
            try await client.execute(uri: "/api/salts", method: .post, body: ByteBuffer(string: copy)) { r in
                let o = try JSONSerialization.jsonObject(with: Data(buffer: r.body)) as? [String: Any]
                #expect(r.status == .created && o?["name"] as? String == "Kopie" && o?["translations"] == nil)
            }
            let bad = #"{"id":"","manufacturer":"Eigen","name":"Test","parameter":"unbekannt","steps":[]}"#
            try await client.execute(uri: "/api/test-instructions", method: .post, body: ByteBuffer(string: bad)) { r in
                #expect(r.status == .badRequest)
            }
            try await client.execute(uri: "/api/test-instructions", method: .get) { r in
                let list = try JSONDecoder().decode([TestInstruction].self, from: Data(buffer: r.body))
                #expect(list.count == 1 && list[0].own == true)
            }
        }
    }
}

@Suite("Favorites")
struct FavoritesTests {
    @Test func tankPartsAndTotalVolume() async throws {
        // Older settings without the flag: with tank parts → computed; without → stays manual
        let a = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"volume": 480, "tankParts": [{"name": "A", "volume": 400}, {"name": "B", "volume": 80}]}"#.utf8))
        let b = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"volume": 600}"#.utf8))
        #expect(a.volumeCalculated && a.tankParts.count == 2 && !b.volumeCalculated)
        var e = AppSettings()
        // Invented tank: main tank outside 150 × 60, 10 mm, water level 50, 15 % rock → approx. 364.8 l;
        // technical chambers inside (width 40.8 cm), top-off chamber does not count
        e.tankParts = [.init(name: "Hauptbecken", fromDimensions: true, partLength: 150, breadth: 60, fillHeight: 50, outerDimensions: true,
                               wallThickness: 10, deductionPercent: 15),
                         .init(name: "Pumpenkammer", fromDimensions: true, partLength: 30, breadth: 40.8, fillHeight: 25),
                         .init(name: "Filterkammer", fromDimensions: true, partLength: 45, breadth: 40.8, fillHeight: 30, deductionPercent: 30),
                         .init(name: "Nachfüllkammer", fromDimensions: true, partLength: 20, breadth: 40.8, fillHeight: 35, counts: false),
                         .init(name: "Refugium", volume: 20.5)]
        #expect(abs((e.tankParts[0].volumeGross ?? 0) - 429.2) < 0.1)
        e.reconcile()
        #expect(e.volume == 454)                                            // 364.82 + 30.6 + 38.56 + 20.5 = 454.48 → whole litres
        // Older entries (dimensions, no volume, no switch) are computed
        let oldPart = try JSONDecoder().decode(TankPart.self, from: Data(#"{"name":"R","length":50,"width":30,"fillHeight":25,"counts":true}"#.utf8))
        #expect(oldPart.fromDimensions && oldPart.volumeEffective == 37.5)
        e.volumeCalculated = false; e.volume = 600; e.reconcile()
        #expect(e.volume == 600)                                                                   // manual stays
        // Computed without volume: error instead of 0 l
        let store = try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-bt-\(UUID().uuidString).sqlite").path)
        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin))
        try await app.test(.router) { client in
            var empty = AppSettings(); empty.tankParts = [.init(name: "Schaubecken", volume: nil)]
            try await client.execute(uri: "/api/settings", method: .put, body: ByteBuffer(data: try JSONEncoder().encode(empty))) { r in
                #expect(r.status == .badRequest)
            }
        }
    }

    /// Grams of the own Balling batch and the scoop weight: above 0, Part D from 0 (0 = without Part D).
    @Test func recipeAmountsAreChecked() async throws {
        let store = try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-ra-\(UUID().uuidString).sqlite").path)
        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin))
        try await app.test(.router) { client in
            func put(_ change: (inout AgentSettings) -> Void) async throws -> HTTPResponse.Status {
                var e = AppSettings(); change(&e.agent)
                return try await client.execute(uri: "/api/settings", method: .put, body: ByteBuffer(data: try JSONEncoder().encode(e))) { $0.status }
            }
            let zeroD = try await put { $0.ballingDGramsPerLiter = 0 }
            #expect(zeroD == .ok)
            let refused: [(inout AgentSettings) -> Void] = [{ $0.ballingDGramsPerLiter = -5 }, { $0.ballingAGramsPerLiter = 0 },
                                                            { $0.ballingBGramsPerLiter = -1 }]
            for change in refused {
                let status = try await put(change)
                #expect(status == .badRequest)
            }
        }
    }

    /// Ongoing dosing before products (one amount, agent ID): read as product, form and one part; a product with several
    /// components keeps a line each, and only the finished All-For-Reef solution counts for the calculator's daily amount.
    @Test func dosingsWithComponents() throws {
        let old = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"dosings":[{"agent":"AFR","agentId":"afrPowder","amount":40,"unit":"ml","rhythm":"day"},{"agent":"Frei","amount":2,"unit":"ml","rhythm":"week","remark":"r"}]}"#.utf8))
        #expect(old.dosings[0].product == DosingProducts.allForReef && old.dosings[0].form == "afrPowder" && old.dosings[0].parts[0].component == "1")
        #expect(old.dosings[1].product == nil && old.dosings[1].parts.count == 1 && old.dosings[1].parts[0].amount == 2 && old.dosings[1].remark == "r")
        var e = AppSettings()
        e.dosings = [.init(agent: "Aqua Medic – ICP Xtra", product: "aqua-medic-icp-xtra-a-b-d-pulver-direkt", form: "aqua-medic-icp-xtra-a-b-d-pulver-direkt",
                           parts: ["1", "2", "3", "4"].map { .init(component: $0, name: $0, amount: 20, unit: "ml", rhythm: $0 == "4" ? "asNeeded" : "day") }),
                     .init(agent: "AFR", product: DosingProducts.allForReef, form: "afrPowder", parts: [.init(component: "1", name: "AFR", amount: 30, unit: "ml", rhythm: "day")]),
                     .init(agent: "AFR", product: DosingProducts.allForReef, form: "afrSolution", parts: [.init(component: "1", name: "AFR", amount: 12, unit: "ml", rhythm: "day")])]
        e.reconcile()
        let again = try JSONDecoder().decode(AppSettings.self, from: try JSONEncoder().encode(e))
        #expect(again.dosings == e.dosings && again.dosings[0].parts.map(\.rhythm) == ["day", "day", "day", "day"])
        #expect(again.dosings[0].parts[3].amount == nil)
        #expect(DosingPart(name: "w", amount: 14, unit: "ml", rhythm: "week").dailyAmount == 2)
    }

    @Test func currentDosings() async throws {
        // Settings without a list: no ongoing dosing (neutral default, no personal values in the code)
        let old = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"currentDailyAmount": 50}"#.utf8))
        #expect(old.dosings.isEmpty)
        let store = try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-dos-\(UUID().uuidString).sqlite").path)
        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin))
        try await app.test(.router) { client in
            var e = AppSettings()
            e.dosings = [.init(agent: "Tropic Marin – All-For-Reef", product: DosingProducts.allForReef, form: "afrSolution",
                               parts: [.init(component: "1", name: "All-For-Reef", amount: 55, unit: "ml", rhythm: "day")], remark: "Dosierpumpe, 6 × täglich"),
                         .init(agent: "  ", parts: [.init(name: "", amount: 1, unit: "ml", rhythm: "day")]),
                         .init(agent: "Iod", parts: [.init(name: "Iod", amount: 3, unit: "Tropfen", rhythm: "week")])]
            try await client.execute(uri: "/api/settings", method: .put, body: ByteBuffer(data: try JSONEncoder().encode(e))) { r in
                let g = try JSONDecoder().decode(AppSettings.self, from: Data(buffer: r.body))
                #expect(g.dosings.count == 2)                       // empty name removed
                #expect(g.dosings[0].remark == "Dosierpumpe, 6 × täglich")
                #expect(g.dosings[1].parts[0].unit == "drops")         // unit word stored as ID
            }
        }
    }

    /// Balling without NaCl-free salt (since 2026-12-03): the products carry the water-change note of the tank of the request.
    @Test func ballingWithoutPartDGetsTheTanksWaterChange() async throws {
        let store = try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-wc-\(UUID().uuidString).sqlite").path)
        var e = try await store.settings()
        e.volume = 300; e.volumeCalculated = false; e.waterChangeLiters = 40; e.waterChangeIntervalDays = 14
        try await store.setSettings(e)
        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin))
        try await app.test(.router) { client in
            try await client.execute(uri: "/api/dosing-products", method: .get) { r in
                let forms = try JSONDecoder().decode([DosingProductInfo].self, from: Data(buffer: r.body)).first { $0.id == DosingProducts.balling }!.forms
                #expect(forms[0].advice == DosingProducts.partDOptionalAdvice(volume: 300, waterChangeLiters: 40, intervalDays: 14))
                #expect(forms[1].advice == DosingProducts.waterChangeAdvice(volume: 300, waterChangeLiters: 40, intervalDays: 14))
                #expect(forms[0].advice?.level == .info && forms[1].advice?.level == .warning)
            }
        }
    }

    @Test func favoritesAreSavedAndOldSettingsStayReadable() async throws {
        // Settings without the new field (state before the favourites)
        let old = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"volume": 480}"#.utf8))
        #expect(old.favoriteTests.isEmpty)
        let store = try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-fav-\(UUID().uuidString).sqlite").path)
        var e = try await store.settings()
        e.favoriteTests = ["salifert-no3", "hanna-po4-ulr"]
        try await store.setSettings(e)
        let new = try await store.settings()
        #expect(new.favoriteTests == ["salifert-no3", "hanna-po4-ulr"])
    }
}

@Suite("Pictograms")
struct PictogramTests {
    @Test func cleanUp() {
        var t = TestInstruction(id: "x", manufacturer: "H", name: "N", parameter: "nitrate",
                         steps: [.init(text: "a", pictogram: "swirl"), .init(text: "b", pictogram: "<script>")])
        t.colorFrom = "#ED93B1"; t.colorTo = "red; background:url(x)"
        t.cleanUp()
        #expect(t.steps[0].pictogram == "swirl" && t.steps[1].pictogram == nil)
        #expect(t.colorFrom == "#ED93B1" && t.colorTo == nil)
    }
}

@Suite("Migration of the note")
struct NoteMigrationTests {
    /// Version 6 appends the origin line, version 11 removes it again: an old database ends up with its own notes only.
    @Test func hintIsAppendedAndRemovedAgain() async throws {
        let pathname = FileManager.default.temporaryDirectory.appending(path: "reefvista-notiz-\(UUID().uuidString).sqlite").path
        let old = try SQLiteConnection(pathname: pathname)
        try Store.createSchema(old)
        try old.exec("""
            ALTER TABLE zielbereich ADD COLUMN skalaMin REAL; ALTER TABLE zielbereich ADD COLUMN skalaMax REAL;
            INSERT INTO messung (zeit, calcium, notiz, quelle) VALUES (1, 440, NULL, 'aquacalculator'), (2, 450, 'K+: Tropic Marin', 'aquacalculator'), (3, 460, 'eigene', 'app');
            PRAGMA user_version = 5;
            """)
        let store = try Store(pathname: pathname)
        let notes = try await store.measurements(tank: nil).sorted { $0.time < $1.time }.map(\.note)
        #expect(notes == [nil, "K+: Tropic Marin", "eigene"])
    }
}

@Suite("Login")
struct AuthenticationTests {
    @Test func changePassword() async throws {
        let store = try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-pw-\(UUID().uuidString).sqlite").path)
        try await store.setUser(name: "Tester", passwordText: "korrektes-pferd")
        let app = Application(router: API.router(store: store, publicDir: nil))
        try await app.test(.router) { client in
            let proxy: HTTPFields = [.init("X-Forwarded-For")!: "203.0.113.5", .init("X-Forwarded-Proto")!: "https"]
            let login = { () async throws -> HTTPFields in
                let c = try await client.execute(uri: "/api/login", method: .post, headers: proxy,
                                                 body: ByteBuffer(string: #"{"user":"Tester","password":"korrektes-pferd"}"#)) { r in
                    String(try #require(r.headers[.setCookie]).split(separator: ";")[0])
                }
                var h = proxy; h[.cookie] = c; return h
            }
            let ipad = try await login(), iphone = try await login()
            // Not possible without a session (home network directly)
            try await client.execute(uri: "/api/password", method: .post, body: ByteBuffer(string: #"{"old":"korrektes-pferd","new":"batterie-heftklammer"}"#)) { r in
                #expect(r.status == .unauthorized)
            }
            // Too short, old one wrong
            try await client.execute(uri: "/api/password", method: .post, headers: ipad, body: ByteBuffer(string: #"{"old":"korrektes-pferd","new":"kurz"}"#)) { r in
                #expect(r.status == .badRequest)
            }
            try await client.execute(uri: "/api/password", method: .post, headers: ipad, body: ByteBuffer(string: #"{"old":"falsch-falsch","new":"batterie-heftklammer"}"#)) { r in
                #expect(r.status == .forbidden)
            }
            // Correct: this device stays logged in, the other one is logged out, new password applies
            try await client.execute(uri: "/api/password", method: .post, headers: ipad, body: ByteBuffer(string: #"{"old":"korrektes-pferd","new":"batterie-heftklammer"}"#)) { r in
                #expect(r.status == .ok)
            }
            try await client.execute(uri: "/api/measurements", method: .get, headers: ipad) { r in #expect(r.status == .ok) }
            try await client.execute(uri: "/api/measurements", method: .get, headers: iphone) { r in #expect(r.status == .unauthorized) }
            let new = try await store.login(name: "Tester", passwordText: "batterie-heftklammer", device: nil)
            let old = try await store.login(name: "Tester", passwordText: "korrektes-pferd", device: nil)
            #expect(new != nil && old == nil)
        }
    }

    @Test func expiry() async throws {
        let store = try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-auth-\(UUID().uuidString).sqlite").path)
        try await store.setUser(name: "Tester", passwordText: "korrektes-pferd")
        let app = Application(router: API.router(store: store, publicDir: nil))
        try await app.test(.router) { client in
            let proxy: HTTPFields = [.init("X-Forwarded-For")!: "203.0.113.5", .init("X-Forwarded-Proto")!: "https"]
            // Directly on the home network too: blocked without a session (since 2026-12-06)
            try await client.execute(uri: "/api/measurements", method: .get) { r in #expect(r.status == .unauthorized) }
            try await client.execute(uri: "/api/me", method: .get) { r in #expect(String(buffer: r.body).contains(#""authRequired":true"#)) }
            // Through the proxy without a session: blocked
            try await client.execute(uri: "/api/measurements", method: .get, headers: proxy) { r in #expect(r.status == .unauthorized) }
            try await client.execute(uri: "/api/me", method: .get, headers: proxy) { r in
                #expect(String(buffer: r.body).contains(#""authRequired":true"#))
            }
            // Wrong password
            try await client.execute(uri: "/api/login", method: .post, headers: proxy,
                                     body: ByteBuffer(string: #"{"user":"Tester","password":"falsch"}"#)) { r in
                #expect(r.status == .unauthorized)
            }
            // Correct password (case of the name does not matter): persistent, secure cookie
            let cookie = try await client.execute(uri: "/api/login", method: .post, headers: proxy,
                                                  body: ByteBuffer(string: #"{"user":"tester","password":"korrektes-pferd"}"#)) { r in
                #expect(r.status == .ok)
                let c = try #require(r.headers[.setCookie])
                #expect(c.contains("Max-Age=34560000") && c.contains("HttpOnly") && c.contains("Secure"))
                return String(c.split(separator: ";")[0])
            }
            var withCookie = proxy
            withCookie[.cookie] = cookie
            try await client.execute(uri: "/api/measurements", method: .get, headers: withCookie) { r in #expect(r.status == .ok) }
            // Logging out ends the session
            try await client.execute(uri: "/api/logout", method: .post, headers: withCookie) { r in #expect(r.status == .noContent) }
            try await client.execute(uri: "/api/measurements", method: .get, headers: withCookie) { r in #expect(r.status == .unauthorized) }
        }
        // A new password ends old sessions
        let t = try #require(try await store.login(name: "Tester", passwordText: "korrektes-pferd", device: nil))
        try await store.setUser(name: "Tester", passwordText: "neues-passwort-1")
        let s = try await store.loginSession(t)
        #expect(s == nil)
    }

    /// Cookie name until 2026-11-16 (`riff_session`) still works and is replaced by `reefvista_session`.
    @Test func legacyCookie() async throws {
        let store = try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-legacy-\(UUID().uuidString).sqlite").path)
        try await store.setUser(name: "Tester", passwordText: "korrektes-pferd")
        let token = try #require(try await store.login(name: "Tester", passwordText: "korrektes-pferd", device: nil))
        let app = Application(router: API.router(store: store, publicDir: nil))
        try await app.test(.router) { client in
            var old: HTTPFields = [.init("X-Forwarded-For")!: "203.0.113.5", .init("X-Forwarded-Proto")!: "https"]
            old[.cookie] = "riff_session=\(token)"
            try await client.execute(uri: "/api/measurements", method: .get, headers: old) { r in
                #expect(r.status == .ok)
                let cookies = r.headers[values: .setCookie]
                #expect(cookies.contains { $0.hasPrefix("reefvista_session=\(token)") && $0.contains("Max-Age=34560000") })
                #expect(cookies.contains { $0.hasPrefix("riff_session=;") && $0.contains("Max-Age=0") })
            }
            // Once the new cookie is there, nothing is set again
            var both = old
            both[.cookie] = "reefvista_session=\(token); riff_session=\(token)"
            try await client.execute(uri: "/api/me", method: .get, headers: both) { r in
                #expect(String(buffer: r.body).contains(#""user":"Tester""#))
                #expect(r.headers[values: .setCookie].isEmpty)
            }
        }
    }
}

@Suite("Additional parameters")
struct AdditionalParameterTests {
    @Test func recordAndShow() async throws {
        let store = try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-zw-\(UUID().uuidString).sqlite").path)
        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin))
        try await app.test(.router) { client in
            // Only catalogue keys are stored; a measurement with only an additional value is valid
            let new = #"{"time": 1794600000, "additional": {"nh4": 0.02, "sr": 8.5, "fantasie": 1}}"#
            let id = try await client.execute(uri: "/api/measurements", method: .post, body: ByteBuffer(string: new)) { r in
                #expect(r.status == .created)
                let m = try JSONDecoder().decode(MeasurementRecord.self, from: Data(buffer: r.body))
                #expect(m.additional == ["nh4": 0.02, "sr": 8.5])
                return try #require(m.id)
            }
            // Activate: appears in the overview with target range and latest value
            var sr = try #require(AdditionalParameters.catalog.first { $0.key == "sr" })
            sr.active = true; sr.min = 8; sr.max = 11
            try await client.execute(uri: "/api/additional-parameters", method: .put, body: ByteBuffer(data: try JSONEncoder().encode([sr]))) { r in
                let list = try JSONDecoder().decode([AdditionalParameter].self, from: Data(buffer: r.body))
                #expect(list.first { $0.key == "sr" }?.active == true)
            }
            try await client.execute(uri: "/api/overview", method: .get) { r in
                let s = String(buffer: r.body)
                #expect(s.contains(#""id":"sr""#) && s.contains(#""additional":true"#) && s.contains(#""min":8"#))
                #expect(!s.contains(#""id":"nh4""#))          // not active
                #expect(s.contains(#""sr":{"#))                // latest value
            }
            // Changing without additional values removes them
            try await client.execute(uri: "/api/measurements/\(id)", method: .put, body: ByteBuffer(string: #"{"time": 1794600000, "calcium": 440}"#)) { r in
                let m = try JSONDecoder().decode(MeasurementRecord.self, from: Data(buffer: r.body))
                #expect(m.additional == nil && m.calcium == 440)
            }
        }
    }

    @Test func disableFixedValues() async throws {
        let store = try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-off-\(UUID().uuidString).sqlite").path)
        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin))
        try await app.test(.router) { client in
            var targetEntries = try await store.targetRanges()
            let i = try #require(targetEntries.firstIndex { $0.parameter == .potassium })
            targetEntries[i].active = false
            try await client.execute(uri: "/api/target-ranges", method: .put, body: ByteBuffer(data: try JSONEncoder().encode(targetEntries))) { r in
                let list = try JSONDecoder().decode([TargetRange].self, from: Data(buffer: r.body))
                #expect(list.first { $0.parameter == .potassium }?.active == false)
                #expect(list.first { $0.parameter == .calcium }?.active == nil)
            }
            try await client.execute(uri: "/api/overview", method: .get) { r in
                let s = String(buffer: r.body)
                #expect(s.contains(#""active":false"#) && s.contains(#""id":"potassium""#))   // stays described, only marked
            }
            // Without the field `active` (older web app) the value is switched on again
            targetEntries[i].active = nil
            try await client.execute(uri: "/api/target-ranges", method: .put, body: ByteBuffer(data: try JSONEncoder().encode(targetEntries))) { r in
                let list = try JSONDecoder().decode([TargetRange].self, from: Data(buffer: r.body))
                #expect(list.first { $0.parameter == .potassium }?.active == nil)
            }
        }
    }

    @Test func testInstructionForAdditionalParameter() {
        let t = TestInstruction(id: "x", manufacturer: "Salifert", name: "Strontium", parameter: "sr", steps: [.init(text: "a")])
        #expect(t.valid)
    }
}

@Suite("Languages")
struct LanguageAPITests {
    @Test func languagePerRequest() async throws {
        let store = try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-sp-\(UUID().uuidString).sqlite").path)
        try await store.addShippedCatalog()
        var tank = AppSettings()
        tank.volumeCalculated = false
        tank.volume = 480
        try await store.setSettings(tank)
        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin))
        try await app.test(.router) { client in
            try await client.execute(uri: "/api/overview", method: .get, headers: [HTTPField.Name("X-Language")!: "it"]) { r in
                let s = String(buffer: r.body)
                #expect(s.contains(#""name":"Calcio""#) && s.contains("Potassio"))
            }
            try await client.execute(uri: "/api/overview", method: .get, headers: [.acceptLanguage: "en-GB,en;q=0.9"]) { r in
                #expect(String(buffer: r.body).contains(#""name":"Potassium""#))
            }
            try await client.execute(uri: "/api/overview", method: .get) { r in
                #expect(String(buffer: r.body).contains(#""name":"Kalium""#))
            }
            let k = #"{"agent":"afrSolution","parameter":"kh","actual":7.5,"target":8.5,"currentDailyAmount":60}"#
            try await client.execute(uri: "/api/calculate/correction", method: .post, headers: [HTTPField.Name("X-Language")!: "en"], body: ByteBuffer(string: k)) { r in
                let s = String(buffer: r.body)
                #expect(s.contains("Spread over") && s.contains("All-For-Reef"))
            }
            try await client.execute(uri: "/api/measurements", method: .post, headers: [HTTPField.Name("X-Language")!: "it"], body: ByteBuffer(string: #"{"time": 1}"#)) { r in
                #expect(r.status == .badRequest && String(buffer: r.body).contains("Inserire almeno un valore"))
            }
            try await client.execute(uri: "/api/icp/elements", method: .get, headers: [HTTPField.Name("X-Language")!: "en"]) { r in
                #expect(String(buffer: r.body).contains("Trace elements"))
            }
        }
    }
}

@Suite("Translated test instructions")
struct TestInstructionTranslationTests {
    @Test func translationsAreSupplemented() async throws {
        let store = try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-mu-\(UUID().uuidString).sqlite").path)
        var t = TestInstruction(id: "x-no3", manufacturer: "Salifert", name: "Nitrat", parameter: "nitrate", steps: [.init(text: "1 ml Wasser"), .init(text: "Warten", durationSeconds: 60)])
        t.verified = true
        try await store.saveTestInstruction(t)
        var v = t
        v.verified = nil
        v.translations = ["it": .init(name: "Nitrati", steps: ["1 ml d'acqua", "Attendere"]), "en": .init(steps: ["nur ein Schritt"])]
        let r = try await store.supplementTestInstructions([v])
        #expect(r.updated == 1)
        let new = try #require(try await store.testInstruction(id: "x-no3"))
        #expect(new.verified == true)                         // verification mark stays
        #expect(new.translations?["it"]?.steps.count == 2)
        #expect(new.translations?["en"] == nil)             // wrong number of steps discarded
        // German text edited: do not add a translation any more
        var b = new; b.translations = nil; b.own = true; b.steps[0].text = "2 ml Wasser"
        try await store.saveTestInstruction(b)
        #expect(try await store.supplementTestInstructions([v]).updated == 0)
    }
}

@Suite("Server texts")
struct ServerTextTests {
    @Test func dictionaryIsCompleteAndUsed() {
        let pattern = /\{([A-Za-z0-9]+)\}/
        for (id, entry) in serverTexts {
            #expect(id.wholeMatch(of: /[a-z]+[A-Za-z]*\.[A-Za-z0-9]+/) != nil, "ID \(id)")
            #expect(!entry.de.isEmpty && !entry.it.isEmpty && !entry.en.isEmpty, "Translation missing: \(id)")
            let names = { (s: String) in Set(s.matches(of: pattern).map { String($0.1) }) }
            #expect(names(entry.de) == names(entry.it) && names(entry.de) == names(entry.en), "Placeholders differ: \(id)")
        }
        // The module's own T (not ReefCore.T) answers with server texts.
        Language.$overridden.withValue(.en) {
            #expect(ReefServerLib.T("settings.passwordTooShort", ["count": "10"]) == "The new password needs at least 10 characters.")
        }
    }
}
