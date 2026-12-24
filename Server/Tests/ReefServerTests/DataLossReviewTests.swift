import Foundation
import Hummingbird
import HummingbirdTesting
import NIOCore
import ReefCore
import Testing
@testable import ReefServerLib

/// Data findings of the code review of 2026-12-24 (invented values).
@Suite("No data lost (review December 2026)")
struct DataLossReviewTests {
    private func newStore() throws -> Store {
        let dir = FileManager.default.temporaryDirectory.appending(path: "reefvista-loss-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return try Store(pathname: dir.appending(path: "reefvista.sqlite").path)
    }
    private func record(_ time: Double, _ change: (inout MeasurementRecord) -> Void) -> MeasurementRecord {
        var m = MeasurementRecord(time: time); m.source = "app"; change(&m); return m
    }
    private func day(_ t: Double) -> [Int] {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: t))
        return [c.year!, c.month!, c.day!]
    }

    /// A water change note, a salinity note and a measurement within a minute all come back; a second import adds nothing.
    @Test(arguments: ExchangeFormat.allCases) func entriesOfTheSameMinuteSurvive(_ format: ExchangeFormat) async throws {
        let t = 1_790_000_000.0
        let list = [record(t) { $0.note = "Water change" }, record(t + 20) { $0.note = "Salinity" }, record(t + 40) { $0.kh = 8.2 }]
        let data = try ExchangeWriter.export(format: format, content: .measurements, measurements: list.map { ("Reef", $0) }, icp: [], fileTag: "")
        let store = try newStore(), file = try ExchangeReader.read(data.data, name: data.fileName)
        let first = try await store.exchangeImport(file, options: ExchangeOptions(), current: 1)
        #expect(first.measurementsCreated == 3 && first.measurementsSkipped == 0)
        let second = try await store.exchangeImport(file, options: ExchangeOptions(), current: 1)
        #expect(second.measurementsCreated == 0 && second.measurementsSkipped == 3)
    }

    @Test func identicalRowsOfAFileCountOnce() async throws {
        let store = try newStore()
        let file = try ExchangeReader.read(Data("Date,KH\n2026-01-05 10:00,8.1\n2026-01-05 10:00,8.1\n2026-01-05 10:00,8.3\n".utf8), name: "x.csv")
        let r = try await store.exchangeImport(file, options: ExchangeOptions(), current: 1)
        #expect(r.measurementsCreated == 2 && r.measurementsSkipped == 1)
    }

    /// The same analysis in a second tank: the answer names the one stored there.
    @Test func analysisInASecondTankHasItsOwnID() async throws {
        let store = try newStore()
        let second = try await store.createTank(AppSettings.newTank(name: "Second", volume: 200, template: try await store.settings()))
        var a = ICPAnalysis(id: "tm-4711", lab: "Tropic Marin", date: 1_780_000_000, source: "import", values: [], imported: 1_780_000_000)
        a.tankId = 1
        #expect(try await store.importICP(a).analysis.id == "tm-4711")
        a.tankId = second
        let r = try await store.importICP(a).analysis
        #expect(r.id == "tm-4711-2" && r.tankId == second)
    }

    /// An error in the middle of an import leaves nothing behind.
    @Test func failedImportLeavesNothing() async throws {
        let store = try newStore()
        await #expect(throws: Stop.self) { try await store.importThatFails() }
        #expect(try await store.measurements(tank: 1).isEmpty)
        #expect(try await store.icpAnalyses(tank: 1).isEmpty)
    }

    /// Measurements with many lab values typed in stay measurements after export and import.
    @Test func manyLabValuesAreStillMeasurements() async throws {
        let m = record(1_790_000_000) { $0.kh = 8; $0.note = "x"; $0.additional = ["ba": 10, "li": 200, "mo": 11, "mn": 1.5, "zn": 4] }
        let data = try ExchangeWriter.export(format: .csv, content: .measurements, measurements: [("Reef", m)], icp: [], fileTag: "")
        let file = try ExchangeReader.read(data.data, name: data.fileName)
        #expect(file.measurements.count == 1 && file.icp.isEmpty)
        #expect(file.measurements.first?.value.additional?["mo"] == 11)
    }

    /// One order of day and month per file; without a clue the device's region, with a note.
    @Test func slashDatesAreReadInOneOrder() throws {
        let us = try ExchangeReader.read(Data("Date,KH\n12/05/2026,8.1\n12/13/2026,8.2\n5/3/26,8.3\n".utf8), name: "x.csv")
        #expect(us.measurements.map { day($0.value.time) } == [[2026, 12, 5], [2026, 12, 13], [2026, 5, 3]] && us.warnings.isEmpty)
        let eu = try ExchangeReader.read(Data("Date,KH\n05/12/2026,8.1\n13/12/2026,8.2\n".utf8), name: "x.csv")
        #expect(eu.measurements.map { day($0.value.time) } == [[2026, 12, 5], [2026, 12, 13]] && eu.warnings.isEmpty)
        let open = Data("Date,KH\n05/06/2026,8.1\n".utf8)
        try NumberFormat.$overriddenLocale.withValue(Locale(identifier: "en_US")) {
            let f = try ExchangeReader.read(open, name: "x.csv")
            #expect(day(f.measurements[0].value.time) == [2026, 5, 6] && f.warnings.count == 1)
        }
        try NumberFormat.$overriddenLocale.withValue(Locale(identifier: "it_IT")) {
            let f = try ExchangeReader.read(open, name: "x.csv")
            #expect(day(f.measurements[0].value.time) == [2026, 6, 5] && f.warnings.count == 1)
        }
    }

    @Test func nitrogenAndPhosphorusAreConverted() throws {
        let f = try ExchangeReader.read(Data("Date,NO3-N (mg/l),PO4-P,NO3\n2026-01-05,1,0.1,\n".utf8), name: "x.csv")
        let m = try #require(f.measurements.first?.value)
        #expect(abs((m.nitrate ?? 0) - 4.4266) < 0.001 && abs((m.phosphate ?? 0) - 0.30661) < 0.0001)
        let plain = try ExchangeReader.read(Data("Date,NO3 (mg/l),PO4\n2026-01-05,1,0.1\n".utf8), name: "x.csv")
        #expect(plain.measurements.first?.value.nitrate == 1 && plain.measurements.first?.value.phosphate == 0.1)
    }

    /// A dissolved first tank is not the default as long as another one is in use.
    @Test func defaultTankIsOneInUse() async throws {
        let store = try newStore()
        var e = try await store.settings(tank: 1)
        e.dissolvedOn = "2026-12-01"
        try await store.setSettings(e, tank: 1)
        #expect(try await store.tankId(nil) == 1)   // the only one
        let second = try await store.createTank(AppSettings.newTank(name: "New", volume: 300, template: try await store.settings(tank: 1)))
        #expect(try await store.tankId(nil) == second)
    }

    /// A name typed letter by letter in another language stays whole; other languages are added beside it.
    @Test func ownAdditiveNamedInItalian() {
        var a = Additive(id: "own-1", name: "", category: .own, unit: "ml")
        Language.$overridden.withValue(.it) { for n in ["V", "Vo", "Vodka"] { a.nameInLanguage = n; a.hintInLanguage = n + "!" } }
        #expect(a.name == "Vodka" && a.nameLanguage == "it" && a.hint == "Vodka!" && a.translations == nil)
        Language.$overridden.withValue(.de) { a.nameInLanguage = "Wodka" }
        #expect(a.name == "Vodka" && Language.$overridden.withValue(.de) { a.localized().name } == "Wodka")
        #expect(Language.$overridden.withValue(.it) { a.localized().name } == "Vodka" && Language.$overridden.withValue(.en) { a.localized().name } == "Vodka")
    }

    /// A later correction gets events of its own; the days of the finished one stay in the calendar.
    @Test func laterCorrectionKeepsTheFinishedOne() {
        let old = CalDAVEntry(uid: "dose-1-x-kh", title: "x", start: "2026-01-05T09:00", days: 4, stamp: "20260105")
        let new = CalDAVEntry(uid: "dose-1-x-kh", title: "x", start: "2030-01-05T09:00", days: 2, stamp: "20300105")
        #expect(CalDAVSync.isOver(old) && !CalDAVSync.isOver(new))
        #expect(Set(CalDAVSync.names(old)).isDisjoint(with: CalDAVSync.names(new)))
        #expect(CalDAVSync.names(CalDAVEntry(uid: "water-change-1", title: "x", start: "2026-01-05T09:00", every: 7)) == ["water-change-1"])
    }
}

private struct Stop: Error {}
private extension Store {
    /// What a file import does until something goes wrong: several steps, one of them with a transaction of its own.
    func importThatFails() throws {
        try db.transaction {
            _ = try createMeasurement(MeasurementRecord(time: 1_790_000_000))
            _ = try importICP(ICPAnalysis(id: "x", lab: "L", date: 1_780_000_000, source: "import", values: [], imported: 1))
            throw Stop()
        }
    }
}
