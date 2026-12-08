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
        #expect(a.link == "https://lab.atiaquaristik.com/share/0a1b2c3d4e5f60718293")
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
    @Test func importReplacesOldDataAndCreatesMeasurement() async throws {
        let store = try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-icp-\(UUID().uuidString).sqlite").path)
        // Measurement from AquaCalculator (acalcId 901) and the matching ICP analysis from AquaCalculator
        var m = MeasurementRecord(time: 1_770_715_800)   // 10.02.2026
        m.calcium = 430
        m.acalcId = 901
        let old = ICPAnalysis(id: "acalc-901", lab: "Fauna Marin", analysisNumber: "09876543", date: 1_770_715_800, link: nil,
                             source: "aquacalculator", values: [ICPValue(element: "ba", value: 21, status: .measured)], imported: 0)
        let r0 = try await store.applySeed(Seed(source: "Test", createdAt: 0, tankName: "Riff Nord", measurements: [m], salts: [], icp: [old]))
        #expect(r0.icp == 1)
        let beforeValue = try await store.icpAnalyses()
        #expect(beforeValue.first?.measurementId != nil)

        // The same analysis via the share link: replaces the old data, no second measurement
        let page = try String(contentsOf: try #require(Bundle.module.url(forResource: "faunamarin-sample", withExtension: "html", subdirectory: "Fixtures")), encoding: .utf8)
        let new = try ICPImport.read(page, lab: .faunaMarin, analysisNumber: "2345678", link: nil)
        let r = try await store.importICP(new)
        #expect(r.replaced && !r.measurementCreated && r.analysis.measurementId == beforeValue.first?.measurementId)
        // The linked AquaCalculator measurement is now an ICP measurement with lab values and origin
        let linked = try await store.measurement(id: try #require(r.analysis.measurementId))
        #expect(linked?.source == "icp" && linked?.potassium == 395 && linked?.time == 1_770_715_800)
        #expect(linked?.note == "ICP-Analyse Fauna Marin, Analyse 2345678, Probe 09876543")
        // Importing again from AquaCalculator does not overwrite it
        _ = try await store.applySeed(Seed(source: "Test", createdAt: 0, tankName: "Riff Nord", measurements: [m], salts: []))
        let afterImport = try await store.measurement(id: try #require(r.analysis.measurementId))
        #expect(afterImport?.source == "icp")
        let list = try await store.icpAnalyses()
        #expect(list.count == 1 && list[0].id == "fm-2345678")
        // Importing the old data again creates no duplicates
        let r2 = try await store.applySeed(Seed(source: "Test", createdAt: 0, tankName: "Riff Nord", measurements: [], salts: [], icp: [old]))
        #expect(r2.icp == 0)

        // Matching via the sample ID (AquaCalculator number), even if the date differs widely
        var remote = old
        remote.id = "acalc-999"; remote.date = 1_700_000_000; remote.analysisNumber = "08765432"
        _ = try await store.applySeed(Seed(source: "Test", createdAt: 0, tankName: "Riff Nord", measurements: [], salts: [], icp: [remote]))
        var fm2 = new
        fm2.id = "fm-3456789"; fm2.analysisNumber = "3456789"; fm2.sampleId = "08765432"; fm2.date = 1_772_366_400
        let r3 = try await store.importICP(fm2)
        #expect(r3.replaced)

        // Values already entered by hand (measurement on the same day with the same Ca/Mg): no second measurement
        var manual = MeasurementRecord(time: 1_772_452_800)   // 02.03.2026
        manual.calcium = 425; manual.magnesium = 1370
        let manualId = try #require(try await store.createMeasurement(manual).id)

        // New analysis without a counterpart: creates a measurement with Ca, Mg, K
        let tmPage = try String(contentsOf: try #require(Bundle.module.url(forResource: "tropicmarin-sample", withExtension: "html", subdirectory: "Fixtures")), encoding: .utf8)
        let tm = try await store.importICP(try ICPImport.read(tmPage, lab: .tropicMarin, analysisNumber: "1234567", link: nil))
        #expect(tm.measurementCreated && !tm.replaced)   // analysis date 12.03.2026: no measurement nearby
        let mid = try #require(tm.analysis.measurementId)
        let tmMeasurement = try await store.measurement(id: mid)
        #expect(tmMeasurement?.calcium == 425 && tmMeasurement?.potassium == 410 && tmMeasurement?.source == "icp")

        // Importing again with sampling date 02.03.2026: the created measurement is dropped, the hand-entered one is linked
        var tmNew = try ICPImport.read(tmPage, lab: .tropicMarin, analysisNumber: "1234567", link: nil)
        tmNew.date = 1_772_452_800
        let tm2 = try await store.importICP(tmNew)
        #expect(tm2.replaced && !tm2.measurementCreated && tm2.analysis.measurementId == manualId)
        let deleted = try await store.measurement(id: mid)
        #expect(deleted == nil)
    }
}
