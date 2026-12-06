import Foundation
import Testing
@testable import ReefServerLib

/// Import findings of the code review of 2026-11-30 (invented values).
@Suite("Import fixes")
struct ImportReviewTests {
    func newStore() throws -> Store {
        try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-impfix-\(UUID().uuidString).sqlite").path)
    }

    /// Two-digit years are 20xx, not the year 25 (13); „0,035“ stays 0.035 in a file without decimal comma (14).
    @Test func yearsAndNumbers() {
        let r = CellReader(decimalComma: false)
        let d = r.date(.text("01.02.25")).map { Date(timeIntervalSince1970: $0) }
        #expect(d.map { Calendar.current.component(.year, from: $0) } == 2025)
        #expect(r.date(.text("01.02.2025")).map { Calendar.current.component(.year, from: Date(timeIntervalSince1970: $0)) } == 2025)
        #expect(r.number(.text("0,035")) == 0.035)
        #expect(r.number(.text("1,300")) == 1300)
        #expect(CellReader(decimalComma: true).number(.text("0.050")) == 0.05)
    }

    /// Tab-separated: decimal comma only when the numbers use it (14).
    @Test func tabSeparatedNotation() throws {
        let dot = try CSV.read(Data("Datum\tKH\n2025-01-01\t8.4\n".utf8), name: "x.tsv")
        let comma = try CSV.read(Data("Datum\tKH\n2025-01-01\t8,4\n".utf8), name: "x.tsv")
        #expect(!dot.decimalComma && comma.decimalComma)
    }

    /// The clock is the wall-clock time also on the day daylight saving time starts (47).
    @Test func clockOnTheDayTheClockChanges() throws {
        var cal = Calendar.current
        cal.timeZone = .current
        let r = CellReader(decimalComma: false)
        let day = try #require(r.date(.text("2026-03-29")))
        let c = try #require(r.clock(.text("14:30")))
        let start = cal.startOfDay(for: Date(timeIntervalSince1970: day))
        let t = try #require(cal.date(bySettingHour: Int(c) / 3600, minute: Int(c) % 3600 / 60, second: 0, of: start))
        #expect(cal.component(.hour, from: t) == 14 && cal.component(.minute, from: t) == 30)
    }

    /// The same analysis in a second tank does not replace the first tank's (12).
    @Test func sameAnalysisInTwoTanks() async throws {
        let store = try newStore()
        let second = try await store.createTank(AppSettings.newTank(name: "Zweites", volume: 200, template: try await store.settings()))
        var a = ICPAnalysis(id: "tm-4711", lab: "Tropic Marin", date: 1_780_000_000, source: "import", values: [], imported: 1_780_000_000)
        a.tankId = try await store.tankId(nil)
        try await store.saveICP(a)
        a.tankId = second
        try await store.saveICP(a)
        #expect(try await store.icpAnalyses(tank: nil).count == 1 + 1)
        #expect(try await store.icpAnalyses(tank: second).count == 1)
    }

    @Test func notesOfTheCalculatorsKeepTheirOrigin() {
        #expect(ExchangeWriter.ownSources.isSuperset(of: ["dosing", "salt"]))
    }
}
