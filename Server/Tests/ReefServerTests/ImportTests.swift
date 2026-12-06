import Foundation
import ReefCore
import Testing
@testable import ReefServerLib

@Suite("Import from AquaCalculator in the app")
struct AppImportTests {
    private func store() throws -> Store {
        try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-imp-\(UUID().uuidString).sqlite").path)
    }

    /// A salt of the catalog gets the measured values of the AquaCalculator salt with the same name (no second entry);
    /// a catalog salt deleted on purpose does not come back.
    @Test func catalogSaltGetsMeasuredValues() async throws {
        let s = try store()
        let label = SaltData(calcium: 465, magnesium: 1390, kh: 12, gramsPerLiter: 38.2)
        _ = try await s.supplementSalts([SaltProfile(id: "red-sea-coral-pro", name: "Red Sea - Coral Pro", manufacturer: label),
                                         SaltProfile(id: "tetra-marin-sea-salt", name: "Tetra Marin - Sea salt", manufacturer: label)])
        _ = try await s.deleteSalt(id: "tetra-marin-sea-salt")
        let measured = SaltData(calcium: 440, magnesium: 1300, kh: 11, gramsPerLiter: 38.5, source: "AquaCalculator")
        let r = try await s.applySeed(Seed(source: "Test", createdAt: 0, tankName: "", measurements: [], salts: [
            SaltProfile(id: "acalc-905", name: "Red Sea - Coral Pro", measured: measured),
            SaltProfile(id: "acalc-249", name: "Tetra Marin - Sea salt", measured: measured)]))
        #expect(r.salts == 1)
        let ids = try await s.salts().map(\.id)
        #expect(ids == ["red-sea-coral-pro"])
        let coral = try #require(try await s.salt(id: "red-sea-coral-pro"))
        #expect(coral.manufacturer == label && coral.measured == measured)
        // No tank was touched without measurements
        #expect(try await s.tanks().map(\.name) == ["Mein Becken"])
    }

    /// In the app, measurements imported earlier stay as they are (they may have been changed in ReefVista).
    @Test func existingMeasurementsStay() async throws {
        let s = try store()
        var m = MeasurementRecord(time: 1)
        m.calcium = 440; m.acalcId = 7
        _ = try await s.applySeed(Seed(source: "Test", createdAt: 0, tankName: "Riff Nord", tankAcalcId: 1, measurements: [m], salts: []))
        m.calcium = 999
        var n = MeasurementRecord(time: 2)
        n.kh = 9; n.acalcId = 8
        let r = try await s.applySeed(Seed(source: "Test", createdAt: 0, tankName: "Riff Nord", tankAcalcId: 1, measurements: [m, n], salts: []),
                                      intoTank: 1, updateExisting: false)
        #expect(r.newMeasurements == 1 && r.measurementsSkipped == 1 && r.measurementsUpdated == 0 && r.tankId == 1)
        #expect(try await s.measurements(tank: 1).compactMap(\.calcium) == [440])
    }

    /// Suggested tank: the unused tank of a new installation, later the linked one; otherwise a new tank.
    @Test func suggestedTank() async throws {
        let s = try store()
        #expect(try await s.suggestedImportTank(acalcId: 1, name: "Riff Nord") == 1)
        var m = MeasurementRecord(time: 1)
        m.calcium = 440; m.acalcId = 7
        _ = try await s.applySeed(Seed(source: "Test", createdAt: 0, tankName: "Riff Nord", tankAcalcId: 1, tankVolume: 350,
                                       measurements: [m], salts: []), intoTank: 1)
        // The empty default tank took name and volume from AquaCalculator
        #expect(try await s.tanks().map { "\($0.name) \(Int($0.volume))" } == ["Riff Nord 350"])
        #expect(try await s.suggestedImportTank(acalcId: 1, name: "anders") == 1)       // linked via the AquaCalculator number
        #expect(try await s.suggestedImportTank(acalcId: 2, name: "Riff Süd") == nil)   // → new tank
        let id = try await s.createImportTank(name: "Riff Süd", volume: 200, acalcId: 2)
        #expect(try await s.tanks().first { $0.id == id }?.volume == 200)
        #expect(try await s.suggestedImportTank(acalcId: 2, name: "Riff Süd") == id)
    }

    /// Ca/Mg conversion (Salifert ppm → mg/l) for measurements, not for rows that are ICP analyses; parts not chosen are removed.
    @Test func dialogChoices() throws {
        var a = MeasurementRecord(time: 1); a.calcium = 440; a.magnesium = 1300; a.acalcId = 10
        var icpRow = MeasurementRecord(time: 2); icpRow.calcium = 431.5; icpRow.acalcId = 11
        let icp = ICPAnalysis(id: "acalc-11", lab: "Fauna Marin", date: 2, source: "aquacalculator", values: [], imported: 0)
        var seed = Seed(source: "Test", createdAt: 0, tankName: "T", measurements: [a, icpRow],
                        salts: [SaltProfile(id: "acalc-1", name: "S")], dosingProfiles: [], icp: [icp])
        let json = #"{"tanks":[],"measurements":true,"icp":true,"convertCaMg":true,"salts":false,"dosingProfiles":true}"#
        let o = try JSONDecoder().decode(ImportOptions.self, from: Data(json.utf8))
        ImportAPI.prepare(&seed, o, withCatalogs: true)
        #expect(seed.measurements.map(\.calcium) == [450, 431.5] && seed.measurements[0].magnesium == 1330)
        #expect(seed.salts.isEmpty && seed.dosingProfiles != nil && seed.icp?.count == 1)

        // ICP analyses not chosen: the ICP rows still keep their lab values
        var seed2 = Seed(source: "Test", createdAt: 0, tankName: "T", measurements: [a, icpRow], salts: [], icp: [icp])
        let o2 = try JSONDecoder().decode(ImportOptions.self, from: Data(json.replacingOccurrences(of: #""icp":true"#, with: #""icp":false"#).utf8))
        ImportAPI.prepare(&seed2, o2, withCatalogs: true)
        #expect(seed2.measurements.map(\.calcium) == [450, 431.5] && seed2.icp?.isEmpty == true)
    }

    /// Profiles AquaCalculator marks as outdated stay out unless the user ticks them (older clients do not send the option).
    @Test func outdatedDosingProfilesOnlyWhenChosen() throws {
        let current = DosingProfile(id: "acalc-b1", name: "Neu", calcium: 20, alkalinity: 2, magnesium: 1)
        let old = DosingProfile(id: "acalc-b2", name: "Alt", calcium: 20, alkalinity: 2, magnesium: 1, deprecated: true)
        func prepared(_ options: String) throws -> [String]? {
            var seed = Seed(source: "Test", createdAt: 0, tankName: "T", measurements: [], salts: [], dosingProfiles: [current, old])
            let json = #"{"tanks":[],"measurements":true,"icp":true,"convertCaMg":false,"salts":false,"dosingProfiles":true"# + options + "}"
            ImportAPI.prepare(&seed, try JSONDecoder().decode(ImportOptions.self, from: Data(json.utf8)), withCatalogs: true)
            return seed.dosingProfiles?.map(\.id)
        }
        #expect(try prepared("") == ["acalc-b1"])
        #expect(try prepared(#","outdatedDosingProfiles":false"#) == ["acalc-b1"])
        #expect(try prepared(#","outdatedDosingProfiles":true"#) == ["acalc-b1", "acalc-b2"])
    }

    @Test func seedWithoutNumberKeepsManufacturerStatements() async throws {
        let s = try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-seedsalt-\(UUID().uuidString).sqlite").path)
        // Invented values
        var catalog = SaltProfile(id: "test-salz", name: "Test Salz")
        catalog.manufacturer = SaltData(calcium: 420, magnesium: 1300, kh: 7, gramsPerLiter: 36)
        _ = try await s.supplementSalts([catalog])
        var seedSalt = SaltProfile(id: "test-salz", name: "Anderer Name")
        seedSalt.measured = SaltData(calcium: 410, magnesium: 1280, kh: 7.5, gramsPerLiter: 37)
        _ = try await s.applySeed(Seed(source: "Test", createdAt: 0, tankName: "Riff Nord", measurements: [], salts: [seedSalt]))
        let x = try #require(try await s.salt(id: "test-salz"))
        #expect(x.name == "Test Salz" && x.manufacturer?.calcium == 420 && x.measured?.calcium == 410)
    }

    @Test func removeOnlyRealSessions() async throws {
        let sessions = ImportSessions()
        let id = try await sessions.create()
        let folder = await sessions.folder(id)
        await sessions.remove("..")
        #expect(FileManager.default.fileExists(atPath: folder.deletingLastPathComponent().path))
        await sessions.remove(id)
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }
}
