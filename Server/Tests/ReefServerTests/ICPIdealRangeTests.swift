import Foundation
import Testing
@testable import ReefServerLib

@Suite("ICP ideal ranges")
struct ICPIdealRangeTests {
    func freshStore() throws -> Store {
        try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-ideal-\(UUID().uuidString).sqlite").path)
    }

    /// Every ICP element is a test parameter (fixed or additional) and has a default range in a fresh installation.
    @Test func everyElementHasRange() async throws {
        let linked = Set(ICPIdealRanges.fixedParameter.keys).union(AdditionalParameters.catalog.compactMap(\.icp))
        #expect(linked == Set(ICPElements.allItems.map(\.key)))
        for a in AdditionalParameters.labOnly {
            #expect(a.unit == ICPElements.byKey[a.key]?.unit && a.active == false && (a.max ?? 0) > (a.min ?? 0), "\(a.key)")
        }
        let store = try freshStore()
        let ranges = try await store.icpIdealRanges()
        #expect(Set(ranges.keys) == Set(ICPElements.allItems.map(\.key)))
        // Only orthophosphate is the phosphate of the home tests; total phosphate (from P) is a lab-only value of its own
        #expect(AdditionalParameters.keys.contains("po4ges"))
        let po4 = try #require(try await store.targetRanges().first { $0.parameter == .phosphate })
        #expect(ranges["po4"]?.max == po4.max)
        #expect(ranges["po4ges"]?.min == 0.02 && ranges["po4ges"]?.max == 0.1)
    }

    /// Lab range stays ("lab"); otherwise the target range of the test parameters applies ("app"), also after changing it
    /// and converted to the analysis unit; stored analyses stay untouched.
    @Test func rangesFromSettingsWhereLabGivesNone() async throws {
        let store = try freshStore()
        let a = ICPAnalysis(id: "fm-4711", tankId: nil, lab: "Fauna Marin", analysisNumber: "4711", date: 1_800_000_000, link: nil,
                            source: "import", values: [
                                ICPValue(element: "ca", value: 430, status: .measured, idealMin: 400, idealMax: 440),
                                ICPValue(element: "zn", value: 5, status: .measured),
                                ICPValue(element: "cu", value: 4, status: .measured),
                                ICPValue(element: "mg", value: 1300, status: .measured),
                            ], imported: 1_800_000_000, measurementId: nil)
        _ = try await store.importICP(a)

        var zn = try #require(try await store.additionalParameters().first { $0.key == "zn" })
        zn.min = 2; zn.max = 9
        try await store.setAdditionalParameter(zn)
        var cu = try #require(try await store.additionalParameters().first { $0.key == "cu" })
        cu.min = 1; cu.max = 5   // µg/l like the analysis (since schema version 17)
        try await store.setAdditionalParameter(cu)

        let d = try #require(try await store.icpAnalysesWithIdealRanges(tank: nil).first)
        #expect(d.value("ca")?.idealMin == 400 && d.value("ca")?.idealSource == "lab")
        #expect(d.value("zn")?.idealMin == 2 && d.value("zn")?.idealMax == 9 && d.value("zn")?.idealSource == "app")
        #expect(d.value("cu")?.idealMin == 1 && d.value("cu")?.idealMax == 5)
        let mg = try #require(try await store.targetRanges().first { $0.parameter == .magnesium })
        #expect(d.value("mg")?.idealMin == mg.min && d.value("mg")?.idealMax == mg.max && d.value("mg")?.idealSource == "app")

        // Defaults stay delivered after a change (for „reset to default“)
        #expect(try await store.additionalParameters().first { $0.key == "zn" }?.defaults == RangeDefaults(min: 3, max: 8, scaleMin: 0, scaleMax: 16))
        #expect(mg.defaults?.min == WaterParameter.magnesium.targetDefault?.min)

        let saved = try #require(try await store.icpAnalyses().first)
        #expect(saved.value("zn")?.idealMin == nil && saved.value("zn")?.idealSource == nil)

        // Setting „rate by the target range“: the target range rates every value, the lab's range stays as information
        #expect(try await store.settings().icpRangeSource == .lab)
        var e = try await store.settings()
        e.icpRangeSource = .target
        try await store.setSettings(e)
        #expect(try await store.settings().icpRangeSource == .target)
        let ca = try #require(try await store.targetRanges().first { $0.parameter == .calcium })
        let t = try #require(try await store.icpAnalysesWithIdealRanges(tank: nil).first)
        #expect(t.value("ca")?.idealMin == ca.min && t.value("ca")?.idealMax == ca.max && t.value("ca")?.idealSource == "app")
        #expect(t.value("ca")?.labMin == 400 && t.value("ca")?.labMax == 440)
        #expect(t.value("zn")?.idealMin == 2 && t.value("zn")?.labMin == nil)
        #expect(try await store.icpAnalyses().first?.value("ca")?.idealMin == 400)
    }

    /// Version 17: copper and iron move from mg/l to µg/l (values, target range, scale, test instructions); own exports of
    /// format 1 are converted on import.
    @Test func copperAndIronInMicrograms() async throws {
        let pathname = FileManager.default.temporaryDirectory.appending(path: "reefvista-ugl-\(UUID().uuidString).sqlite").path
        do { _ = try Store(pathname: pathname) }
        let db = try SQLiteConnection(pathname: pathname)
        try db.exec("""
            INSERT INTO measurement (time, additional, source) VALUES (1, '{"cu":0.004,"fe":0.0021,"sr":8}', 'app');
            INSERT OR REPLACE INTO additionalParameter (key, active, sortOrder, min, max, scaleMin, scaleMax) VALUES ('cu', 1, 7, NULL, 0.008, 0, 0.1);
            INSERT OR REPLACE INTO additionalParameter (key, active, sortOrder, min, max, scaleMin, scaleMax) VALUES ('fe', 1, 8, 0.0001, 0.002, 0, 0.005);
            INSERT OR REPLACE INTO testInstruction (id, manufacturer, name, data) VALUES ('own-cu', 'X', 'Cu',
              '{"id":"own-cu","manufacturer":"X","name":"Cu","parameter":"cu","steps":[{"text":"a"}],"own":true}');
            PRAGMA user_version = 16;
            """)
        let store = try Store(pathname: pathname)
        let m = try #require(try await store.measurements(tank: nil).first)
        #expect(m.additional?["cu"] == 4 && m.additional?["fe"] == 2.1 && m.additional?["sr"] == 8)
        let z = try await store.additionalParameters()
        let cu = try #require(z.first { $0.key == "cu" }), fe = try #require(z.first { $0.key == "fe" })
        #expect(cu.unit == "µg/l" && cu.max == 8 && cu.scaleMin == 0 && cu.scaleMax == 12)
        #expect(fe.min == 0.1 && fe.max == 2 && fe.scaleMax == 5)
        let t = try #require(try await store.testInstruction(id: "own-cu"))
        #expect(t.inputUnit == "mg/l" && t.inputFactor == 1000)

        // Own JSON export of format 1 (mg/l) and of the current format (µg/l)
        func file(_ version: Int) throws -> ExchangeFile {
            let json = #"{"format":"reefvista","formatVersion":\#(version),"measurements":[{"time":1800000000,"additional":{"cu":0.003}}]}"#
            return try ExchangeReader.read(Data(json.utf8), name: "x.json")
        }
        #expect(try file(1).measurements.first?.value.additional?["cu"] == 3)
        #expect(try file(ExchangeWriter.formatVersion).measurements.first?.value.additional?["cu"] == 0.003)
    }

    /// Version 18: a phosphate that is the linked analysis's total phosphate (taken over from AquaCalculator) is removed; a home-test
    /// value that differs and one beside measured orthophosphate stay.
    @Test func totalPhosphateIsNotPhosphate() async throws {
        let pathname = FileManager.default.temporaryDirectory.appending(path: "reefvista-po4-\(UUID().uuidString).sqlite").path
        var ids: [Int] = []
        do {
            let store = try Store(pathname: pathname)
            for (i, (phosphate, ortho)) in [(0.0921, false), (0.05, false), (0.2, true)].enumerated() {
                var m = MeasurementRecord(time: 1_800_000_000 + Double(i) * 86_400)
                m.phosphate = phosphate
                let id = try #require(try await store.createMeasurement(m).id)
                ids.append(id)
                var values = [ICPValue(element: "po4ges", value: i == 0 ? 0.092 : 0.2, status: .measured)]
                if ortho { values.append(ICPValue(element: "po4", value: 0.2, status: .measured)) }
                try await store.saveICP(ICPAnalysis(id: "fm-\(i)", tankId: nil, lab: "Fauna Marin", analysisNumber: "\(i)",
                                                    date: m.time, link: nil, source: "import", values: values, imported: m.time,
                                                    measurementId: id))
            }
        }
        try SQLiteConnection(pathname: pathname).exec("PRAGMA user_version = 17")
        let store = try Store(pathname: pathname)
        #expect(try await store.measurement(id: ids[0])?.phosphate == nil)
        #expect(try await store.measurement(id: ids[1])?.phosphate == 0.05)
        #expect(try await store.measurement(id: ids[2])?.phosphate == 0.2)
        #expect(try await store.icpAnalyses().first { $0.id == "fm-0" }?.value("po4ges")?.value == 0.092)
    }

    /// Every path that links an ICP measurement (a copy of the lab values) removes a phosphate that is the analysis's total
    /// phosphate: the share-link import of an analysis that already has one (`measurementFromICP`) and the AquaCalculator import
    /// (`icpFromAquaCalculator`); the analysis keeps it. An own measurement linked by hand keeps its phosphate.
    @Test func linkingRemovesTotalPhosphate() async throws {
        let store = try freshStore()
        // Share-link import of an analysis whose ICP measurement came from AquaCalculator
        var m = MeasurementRecord(time: 1_800_000_000)
        m.calcium = 431; m.magnesium = 1312; m.phosphate = 0.0874; m.source = "icp"
        let linked = try #require(try await store.createMeasurement(m).id)
        let a = ICPAnalysis(id: "fm-9001", tankId: nil, lab: "Fauna Marin", analysisNumber: "9001", date: 1_800_000_000, link: nil,
                            source: "shareLink", values: [ICPValue(element: "ca", value: 431, status: .measured),
                                                          ICPValue(element: "mg", value: 1312, status: .measured),
                                                          ICPValue(element: "po4ges", value: 0.087, status: .measured)],
                            imported: 1_800_000_000, measurementId: linked)
        let r = try await store.importICP(a)
        #expect(r.analysis.measurementId == linked)
        #expect(try await store.measurement(id: linked)?.phosphate == nil)
        // Linked by hand: the own measurement keeps its phosphate
        var own = MeasurementRecord(time: 1_800_000_000)
        own.phosphate = 0.0874
        let ownId = try #require(try await store.createMeasurement(own).id)
        var b = a
        b.id = "fm-9003"; b.analysisNumber = "9003"; b.measurementId = nil
        _ = try await store.importICP(b)
        _ = try await store.linkICP(id: "fm-9003", measurementId: ownId)
        #expect(try await store.measurement(id: ownId)?.phosphate == 0.0874)

        // AquaCalculator import: the measurement is the row with the same Z_PK
        var row = MeasurementRecord(time: 1_810_000_000)
        row.phosphate = 0.1533; row.acalcId = 4242
        let rowId = try #require(try await store.createMeasurement(row).id)
        let fromACalc = ICPAnalysis(id: "acalc-4242", tankId: nil, lab: "Fauna Marin", analysisNumber: "9002", date: 1_810_000_000,
                                    link: nil, source: "aquacalculator",
                                    values: [ICPValue(element: "po4ges", value: 0.153, status: .measured)], imported: 1_810_000_000,
                                    measurementId: nil)
        #expect(try await store.icpFromAquaCalculator([fromACalc], tank: try await store.defaultTankId()) == 1)
        #expect(try await store.measurement(id: rowId)?.phosphate == nil)
        #expect(try await store.icpAnalyses().first { $0.id == "fm-9002" }?.value("po4ges")?.value == 0.153)
    }

    /// The labs' silicate (SiO₂ basis) is rated against the SiO₄ target range converted to SiO₂; silicon in AquaCalculator is Si.
    @Test func silicateRangeOnSiO2Basis() async throws {
        let ranges = try await freshStore().icpIdealRanges()
        let sio4 = try #require(AdditionalParameters.catalog.first { $0.key == "sio4" })
        #expect(abs((ranges["sio4"]?.max ?? 0) - (sio4.max ?? 0) * 60.08 / 96.08) < 1e-9)
        #expect(ICPElements.byKey["si"]?.acalc == "ZSILICATE" && ICPElements.byKey["sio4"]?.acalc == nil)
    }
}
