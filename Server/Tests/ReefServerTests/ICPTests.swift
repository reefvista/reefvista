import Foundation
import Testing
@testable import ReefServerLib

/// Invented share pages in the structure of the labs' pages (since 2026-12-06; analysis numbers, sample and values made up).
private func page(_ name: String) throws -> String {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "html", subdirectory: "Fixtures"))
    return try String(contentsOf: url, encoding: .utf8)
}

@Suite("ICP import")
struct ICPTests {
    @Test func linkCheck() throws {
        let (l, nr, url) = try ICPImport.check("https://lab.tropic-marin.com/de/share/analysis/1234567")
        #expect(l == .tropicMarin && nr == "1234567")
        #expect(url.absoluteString == "https://lab.tropic-marin.com/de/share/analysis/1234567")
        #expect(try ICPImport.check("https://lab.faunamarin.de/en/share/analysis/2345678").1 == "2345678")
        for wrong in ["http://lab.faunamarin.de/de/share/analysis/1", "https://example.com/de/share/analysis/1",
                       "https://lab.faunamarin.de/de/home/analysis/csv/1", "https://lab.faunamarin.de/de/share/analysis/1x"] {
            #expect(throws: ICPError.self) { try ICPImport.check(wrong) }
        }
    }

    @Test func tropicMarin() throws {
        let a = try ICPImport.read(try page("tropicmarin-sample"), lab: .tropicMarin, analysisNumber: "1234567", link: nil)
        #expect(a.id == "tm-1234567" && a.lab == "Tropic Marin")
        let day = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: a.date))
        #expect(day.year == 2026 && day.month == 3 && day.day == 12)
        #expect(a.value("na")?.value == 10650 && a.value("na")?.idealMin == 9400 && a.value("na")?.idealMax == 11000)
        #expect(a.value("k")?.value == 410)
        #expect(a.value("sr")?.value == 8.2)
        #expect(a.value("i")?.value == 0.052)
        #expect(a.value("mo")?.value == 14.5 && a.value("mo")?.idealMax == 20)      // µg/l
        #expect(a.value("ba")?.value == 18)
        #expect(a.value("sio4")?.value == 0.31)
        #expect(a.value("zn")?.status == .notDetectable)
        #expect(a.value("no3")?.status == .notMeasured)
    }

    @Test func faunaMarin() throws {
        let a = try ICPImport.read(try page("faunamarin-sample"), lab: .faunaMarin, analysisNumber: "2345678", link: nil)
        #expect(a.id == "fm-2345678" && a.lab == "Fauna Marin")
        let day = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: a.date))
        #expect(day.year == 2026 && day.month == 2 && day.day == 10)
        #expect(a.value("na")?.value == 10650)
        #expect(a.value("ca")?.value == 430 && a.value("ca")?.idealMin == 400 && a.value("ca")?.idealMax == 440)
        #expect(a.value("mo")?.value == 12.4 && a.value("mo")?.idealMin == 10)      // µg/l
        #expect(a.value("i")?.value == 0.0612)
        #expect(a.value("p")?.value == 0.048)
        #expect(a.value("zn")?.status == .notDetectable)
        // barium shown in mg/l: 0.021 mg/l = 21 µg/l
        #expect(a.value("ba")?.value == 21)
        // sample ID (= number in AquaCalculator) and sampling date 10.02.2026, analysis on 13.02.2026
        #expect(a.sampleId == "09876543")
        let analysis = Calendar(identifier: .gregorian).dateComponents([.day], from: Date(timeIntervalSince1970: a.analysisDate ?? 0))
        #expect(analysis.day == 13)
    }

    /// ATI: share link with a token (made in the ATI account), values as JSON in the page; the account page `/view/<ID>` needs the login.
    @Test func atiLink() throws {
        let (l, token, url) = try ICPImport.check("https://lab.atiaquaristik.com/share/0a1b2c3d4e5f60718293")
        #expect(l == .ati && token == "0a1b2c3d4e5f60718293" && url.absoluteString == "https://lab.atiaquaristik.com/share/0a1b2c3d4e5f60718293")
        #expect(throws: ICPError.self) { try ICPImport.check("https://lab.atiaquaristik.com/view/123456") }
        #expect(T("icp.atiLoginPage") != "icp.atiLoginPage")
        for wrong in ["http://lab.atiaquaristik.com/share/0a1b2c3d4e5f60718293", "https://lab.atiaquaristik.com/share/abc",
                      "https://lab.atiaquaristik.com/share/0a1b2c3d4e5f60718293/x", "https://lab.atiaquaristik.com/share/0a1b-2c3d4e5f6"] {
            #expect(throws: ICPError.self) { try ICPImport.check(wrong) }
        }
        // ATI in the lab choice with a number: its own message (the share link has a token, not the analysis number)
        #expect { try ICPImport.link(lab: .ati, analysisNumber: "123456") } throws: { e in
            if case ICPError.atiShareLinkOnly = e { return T("icp.atiShareLinkOnly") != "icp.atiShareLinkOnly" } else { return false }
        }
    }

    @Test func ati() throws {
        let a = try ICPImport.read(try page("ati-sample"), lab: .ati, analysisNumber: "0a1b2c3d4e5f60718293", link: "https://lab.atiaquaristik.com/share/0a1b2c3d4e5f60718293")
        #expect(a.id == "ati-123456" && a.lab == "ATI" && a.analysisNumber == "123456" && a.sampleId == "ABCD-1234-EFGH-5678")
        // the report link is the page in the ATI account: the share link may be deleted at ATI
        #expect(a.link == "https://lab.atiaquaristik.com/view/123456")
        // date: arrival in the lab (closest to sampling on the page); analysis date separately
        let cal = Calendar(identifier: .gregorian)
        #expect(cal.dateComponents([.day], from: Date(timeIntervalSince1970: a.date)).day == 1)
        #expect(cal.dateComponents([.day], from: Date(timeIntervalSince1970: a.analysisDate ?? 0)).day == 4)
        #expect(a.value("mg")?.value == 1350.5 && a.value("mg")?.idealMin == 1110 && a.value("mg")?.idealMax == 1340)
        #expect(a.value("ca")?.value == 420.25)
        // µg/l → mg/l for iodine, silicon and phosphorus; negative lower limits are 0
        #expect(a.value("i")?.value == 0.0585 && a.value("i")?.idealMin == 0.042 && a.value("si")?.value == 0.15 && a.value("p")?.value == 0.04)
        #expect(a.value("al")?.value == 2.5 && a.value("al")?.idealMin == 0 && a.value("al")?.idealMax == 45)
        // ATI's PO4 is total phosphate (P × 3.066)
        #expect(a.value("po4ges")?.value == 0.12 && a.value("po4") == nil)
        #expect(a.value("hg")?.status == .notDetectable && a.value("rb")?.status == .notDetectable && a.value("rb")?.idealMin == 75)
        #expect(a.value("no3")?.status == .notMeasured)
        // KH, salinity and elements ReefVista does not know (Nb) are left out
        #expect(a.values.count == 10)
    }

    @Test func atiPageWithoutValues() {
        #expect(throws: ICPError.self) { try ICPImport.read("<html><script>var viewData = {};</script></html>", lab: .ati, analysisNumber: "x", link: nil) }
        // a deleted share link: page without the analysis, with its own message
        #expect { try ICPImport.read("<html>Login</html>", lab: .ati, analysisNumber: "x", link: nil) } throws: { e in
            if case ICPError.atiLinkGone = e { return T("icp.atiLinkGone") != "icp.atiLinkGone" } else { return false }
        }
    }

    @Test func linkFromNumber() throws {
        #expect(try ICPImport.link(lab: .faunaMarin, analysisNumber: "2345678") == "https://lab.faunamarin.de/de/share/analysis/2345678")
        #expect(throws: ICPError.self) { try ICPImport.link(lab: .tropicMarin, analysisNumber: "12a") }
    }

    @Test func numbersAndUnits() {
        #expect(ICPImport.parseNumber("10.582") == 10582)
        #expect(ICPImport.parseNumber("0,0584") == 0.0584)
        #expect(ICPImport.parseNumber("92,9") == 92.9)
        let ba = ICPElements.byKey["ba"]!, ca = ICPElements.byKey["ca"]!
        #expect(ICPElements.convertUnit(0.124, from: "mg/l", for: ba) == 124)
        #expect(ICPElements.convertUnit(440, from: "mg/l", for: ca) == 440)
    }
}

@Suite("ICP storage")
struct ICPStoreTests {
    @Test func importReplacesOldDataAndLinksByHand() async throws {
        let store = try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-icp-\(UUID().uuidString).sqlite").path)
        // AquaCalculator: a row with values of its own (home-test Ca; the analysis has only barium) stays and is linked for the comparison
        var m = MeasurementRecord(time: 1_770_715_800)   // 10.02.2026
        m.calcium = 430
        m.acalcId = 901
        let old = ICPAnalysis(id: "acalc-901", lab: "Fauna Marin", analysisNumber: "09876543", date: 1_770_715_800, link: nil,
                             source: "aquacalculator", values: [ICPValue(element: "ba", value: 21, status: .measured)], imported: 0)
        // … a row that holds only the lab values of its analysis is not taken over: the analysis stands in the list itself
        var copyRow = MeasurementRecord(time: 1_760_000_000)
        copyRow.calcium = 425; copyRow.magnesium = 1370; copyRow.acalcId = 902
        let copyAnalysis = ICPAnalysis(id: "acalc-902", lab: "Fauna Marin", analysisNumber: "07654321", date: 1_760_000_000, link: nil,
                                       source: "aquacalculator", values: [ICPValue(element: "ca", value: 425, status: .measured),
                                                                          ICPValue(element: "mg", value: 1370, status: .measured)], imported: 0)
        let r0 = try await store.applySeed(Seed(source: "Test", createdAt: 0, tankName: "Riff Nord", measurements: [m, copyRow], salts: [],
                                                icp: [old, copyAnalysis]))
        #expect(r0.icp == 2)
        #expect(try await store.measurements(tank: nil).map(\.acalcId) == [901])
        let beforeValue = try await store.icpAnalyses()
        let rowId = try #require(beforeValue.first { $0.id == "fm-09876543" }?.measurementId)
        #expect(beforeValue.first { $0.id == "fm-07654321" }?.measurementId == nil)
        #expect(try await store.measurement(id: rowId)?.source != "icp")

        // The same analysis via the share link: replaces the old data, keeps the link, leaves the measurement alone
        let page = try String(contentsOf: try #require(Bundle.module.url(forResource: "faunamarin-sample", withExtension: "html", subdirectory: "Fixtures")), encoding: .utf8)
        let new = try ICPImport.read(page, lab: .faunaMarin, analysisNumber: "2345678", link: nil)
        let r = try await store.importICP(new)
        #expect(r.replaced && r.analysis.measurementId == rowId && !r.measurementCreated)
        let linked = try await store.measurement(id: rowId)
        #expect(linked?.source != "icp" && linked?.calcium == 430 && linked?.potassium == nil)
        let list = try await store.icpAnalyses()
        #expect(list.count == 2 && list.contains { $0.id == "fm-2345678" })
        // Importing the old data again creates no duplicates, and the copy row does not come back
        let r2 = try await store.applySeed(Seed(source: "Test", createdAt: 0, tankName: "Riff Nord", measurements: [copyRow], salts: [],
                                                icp: [old, copyAnalysis]))
        #expect(r2.icp == 0 && r2.newMeasurements == 0)

        // Matching via the sample ID (AquaCalculator number), even if the date differs widely
        var remote = old
        remote.id = "acalc-999"; remote.date = 1_700_000_000; remote.analysisNumber = "08765432"
        _ = try await store.applySeed(Seed(source: "Test", createdAt: 0, tankName: "Riff Nord", measurements: [], salts: [], icp: [remote]))
        var fm2 = new
        fm2.id = "fm-3456789"; fm2.analysisNumber = "3456789"; fm2.sampleId = "08765432"; fm2.date = 1_772_366_400
        let r3 = try await store.importICP(fm2)
        #expect(r3.replaced)

        // A new analysis gets no measurement of its own, even if a measurement of the same day exists
        var own = MeasurementRecord(time: 1_772_452_800)   // 02.03.2026, home tests
        own.calcium = 440; own.magnesium = 1310; own.potassium = 380; own.note = "Heimtest"
        let ownId = try #require(try await store.createMeasurement(own).id)
        let tmPage = try String(contentsOf: try #require(Bundle.module.url(forResource: "tropicmarin-sample", withExtension: "html", subdirectory: "Fixtures")), encoding: .utf8)
        var tmA = try ICPImport.read(tmPage, lab: .tropicMarin, analysisNumber: "1234567", link: nil)
        tmA.date = 1_772_452_800
        let count = try await store.measurements(tank: nil).count
        let tm = try await store.importICP(tmA)
        #expect(!tm.replaced && tm.analysis.measurementId == nil)
        #expect(try await store.measurements(tank: nil).count == count)

        // Linked by hand: the home test values stay as they are
        let linked2 = try #require(try await store.linkICP(id: tm.analysis.id, measurementId: ownId))
        #expect(linked2.measurementId == ownId)
        let after = try await store.measurement(id: ownId)
        #expect(after?.calcium == 440 && after?.potassium == 380 && after?.source == own.source && after?.note == "Heimtest")
        // Importing the analysis again keeps the link and still leaves the measurement alone
        let tm2 = try await store.importICP(tmA)
        #expect(tm2.replaced && tm2.analysis.measurementId == ownId)
        #expect(try await store.measurement(id: ownId)?.calcium == 440)
        // An ICP measurement of another analysis or a measurement that does not exist cannot be linked
        var leftover = MeasurementRecord(time: 1_772_452_800)
        leftover.calcium = 425; leftover.source = "icp"
        let leftoverId = try #require(try await store.createMeasurement(leftover).id)
        await #expect(throws: ICPLinkError.self) { try await store.linkICP(id: tm.analysis.id, measurementId: leftoverId) }
        await #expect(throws: ICPLinkError.self) { try await store.linkICP(id: tm.analysis.id, measurementId: 999_999) }
        // Unlinking keeps the measurement; deleting the measurement removes a link to it
        #expect(try await store.linkICP(id: tm.analysis.id, measurementId: nil)?.measurementId == nil)
        #expect(try await store.measurement(id: ownId) != nil)
        _ = try await store.linkICP(id: tm.analysis.id, measurementId: ownId)
        _ = try await store.deleteMeasurement(id: ownId)
        #expect(try await store.icpAnalyses().first { $0.id == tm.analysis.id }?.measurementId == nil)
        #expect(try await store.linkICP(id: "tm-0", measurementId: nil) == nil)
    }

    /// Version 20: measurements earlier versions created or turned into ICP measurements are deleted if they are mere copies of
    /// the lab values; with values of their own they become own measurements again and stay linked for the comparison.
    @Test func migrationRemovesLabCopies() async throws {
        let pathname = FileManager.default.temporaryDirectory.appending(path: "reefvista-icp20-\(UUID().uuidString).sqlite").path
        let labValues = [ICPValue(element: "ca", value: 425, status: .measured), ICPValue(element: "mg", value: 1370, status: .measured),
                         ICPValue(element: "k", value: 410, status: .measured), ICPValue(element: "sr", value: 8.2, status: .measured)]
        func analysis(_ n: Int, _ mid: Int?, generated: Bool? = nil) -> ICPAnalysis {
            var a = ICPAnalysis(id: "fm-\(n)", lab: "Fauna Marin", analysisNumber: "\(n)", date: 1_772_452_800 + Double(n) * 86_400,
                                link: nil, source: "shareLink", values: labValues, imported: 0, measurementId: mid)
            a.measurementGenerated = generated
            return a
        }
        func copy(_ n: Int, _ change: (inout MeasurementRecord) -> Void = { _ in }) -> MeasurementRecord {
            var m = MeasurementRecord(time: 1_772_452_800 + Double(n) * 86_400)
            m.calcium = 425; m.magnesium = 1370; m.potassium = 410; m.source = "icp"
            m.note = "ICP-Analyse Fauna Marin, Analyse \(n)"
            change(&m)
            return m
        }
        var ids: [Int] = []
        do {
            let store = try Store(pathname: pathname)
            // 1 created by an import · 2 own measurement linked by an earlier import (own KH and note) · 3 AquaCalculator copy with
            // Sr as further value · 4 AquaCalculator row with an own temperature · 5 own measurement linked by hand · 6 link to nothing
            // · 7 AquaCalculator copy never re-imported by link (source still „aquacalculator“)
            let rows = [copy(1), copy(2) { $0.kh = 8.1; $0.note! += "\nICP-Analyse kommt bald\nEigene Notiz" },
                        copy(3) { $0.acalcId = 77; $0.additional = ["sr": 8.2] },
                        copy(4) { $0.acalcId = 78; $0.temperature = 25.2 }, { var m = MeasurementRecord(time: 1_773_000_000); m.calcium = 440; return m }(),
                        copy(7) { $0.acalcId = 79; $0.source = "aquacalculator"; $0.note = nil }]
            for m in rows { ids.append(try #require(try await store.createMeasurement(m).id)) }
            for (i, id) in ids.enumerated() {
                var a = analysis(i == 5 ? 7 : i + 1, id, generated: i == 0 ? true : nil)
                if i == 4 { a.measurementLinkedByHand = true }
                try await store.saveICP(a)
            }
            try await store.saveICP(analysis(6, 999_999))
        }
        try SQLiteConnection(pathname: pathname).exec("PRAGMA user_version = 19")
        let store = try Store(pathname: pathname)
        let a = Dictionary(uniqueKeysWithValues: try await store.icpAnalyses().map { ($0.id, $0) })
        #expect(try await store.measurement(id: ids[0]) == nil && a["fm-1"]?.measurementId == nil)
        let own = try await store.measurement(id: ids[1])
        #expect(own?.source == "app" && own?.note == "ICP-Analyse kommt bald\nEigene Notiz" && own?.kh == 8.1 && a["fm-2"]?.measurementId == ids[1])
        #expect(a["fm-2"]?.measurementLinkedByHand == true && a["fm-2"]?.measurementGenerated == nil)
        #expect(try await store.measurement(id: ids[2]) == nil && a["fm-3"]?.measurementId == nil)
        let fromACalc = try await store.measurement(id: ids[3])
        #expect(fromACalc?.source == "aquacalculator" && fromACalc?.note == nil && fromACalc?.temperature == 25.2)
        #expect(try await store.measurement(id: ids[4])?.calcium == 440 && a["fm-5"]?.measurementLinkedByHand == true)
        #expect(a["fm-6"]?.measurementId == nil)
        #expect(try await store.measurement(id: ids[5]) == nil && a["fm-7"]?.measurementId == nil)
    }

    /// Version 21: an ATI analysis imported by share link gets the link to the page in the ATI account; other links stay.
    @Test func migrationGivesATIAnalysesTheAccountLink() async throws {
        let pathname = FileManager.default.temporaryDirectory.appending(path: "reefvista-icp21-\(UUID().uuidString).sqlite").path
        do {
            let store = try Store(pathname: pathname)
            let values = [ICPValue(element: "ca", value: 425, status: .measured)]
            try await store.saveICP(ICPAnalysis(id: "ati-123456", lab: "ATI", analysisNumber: "123456", date: 1_772_452_800,
                                                link: "https://lab.atiaquaristik.com/share/0a1b2c3d4e5f60718293", source: "shareLink",
                                                values: values, imported: 0))
            try await store.saveICP(ICPAnalysis(id: "fm-4711", lab: "Fauna Marin", analysisNumber: "4711", date: 1_772_452_800,
                                                link: "https://lab.faunamarin.de/de/share/analysis/4711", source: "shareLink",
                                                values: values, imported: 0))
        }
        try SQLiteConnection(pathname: pathname).exec("PRAGMA user_version = 20")
        let store = try Store(pathname: pathname)
        let a = Dictionary(uniqueKeysWithValues: try await store.icpAnalyses().map { ($0.id, $0.link) })
        #expect(a["ati-123456"] == "https://lab.atiaquaristik.com/view/123456")
        #expect(a["fm-4711"] == "https://lab.faunamarin.de/de/share/analysis/4711")
    }

    @Test func originLines() {
        #expect(ICPAnalysis.isOriginLine("ICP-Analyse Fauna Marin, Analyse 123, Probe 0456"))
        #expect(ICPAnalysis.isOriginLine("ICP-Analyse ATI"))
        #expect(ICPAnalysis.isOriginLine("ICP-Analyse Mein Labor, Analyse 7", lab: "Mein Labor"))
        #expect(!ICPAnalysis.isOriginLine("ICP-Analyse kommt nächste Woche"))
        #expect(!ICPAnalysis.isOriginLine("ICP-Analyse ATIX"))
    }
}
