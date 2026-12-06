import Foundation
import Hummingbird
import HummingbirdTesting
import Testing
@testable import ReefServerLib

/// Crafted files to import (security review 2026-12-06): they are refused with a message instead of crashing the server, filling
/// its memory or holding it for minutes. Invented values only.
@Suite("Import limits")
struct ImportLimitTests {
    func temporary(_ name: String) -> String {
        FileManager.default.temporaryDirectory.appending(path: "reefvista-limits-\(UUID().uuidString)-\(name)").path
    }

    /// Infinity and absurdly large numbers never become a value: JSON cannot encode them, the list would break for good.
    @Test func noInfiniteValues() throws {
        let reader = CellReader(decimalComma: false)
        #expect(reader.number(.text("1e308")) == nil && reader.number(.number(.infinity)) == nil && reader.number(.text("9.3")) == 9.3)
        #expect(SQLValue.real(.infinity).double == nil && SQLValue.real(9e300).int == nil && SQLValue.real(.nan).int == nil)
        #expect(SQLValue.real(42.7).int == 42)
        let db = try SQLiteConnection(pathname: temporary("inf.sqlite"))
        try db.exec("CREATE TABLE t (v REAL)")
        try db.query("INSERT INTO t VALUES (?)", [.real(.infinity)])
        #expect(try db.query("SELECT v FROM t").first?["v"] == .null)
        #expect(AquaCalculator.measuredValue(.real(9e300)) == nil)
    }

    /// A view without end in a foreign database stops after the time limit instead of holding a thread for good.
    @Test func endlessViewStops() throws {
        let path = temporary("view.sqlite")
        let w = try SQLiteConnection(pathname: path)
        try w.exec("CREATE VIEW endless AS WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n) SELECT count(*) AS c FROM n")
        let db = try SQLiteConnection(pathname: path, readOnly: true)
        try db.limitUntrusted(seconds: 1)
        let start = Date()
        #expect(throws: SQLiteError.self) { try db.query("SELECT c FROM endless") }
        #expect(Date().timeIntervalSince(start) < 10)
    }

    /// Security report 2026-12-06 (A5): many „&“ parse in one pass, a file of tiny elements stops at the element limit, a forged
    /// AquaCalculator file with a view is refused, and CSV obeys the column limit like XML and JSON.
    @Test func reportOfDecember6() throws {
        let amps = "<a>" + String(repeating: "&", count: 200_000) + "&amp;</a>"
        let start = Date()
        #expect(try XMLReader.parse(Data(amps.utf8)).text == String(repeating: "&", count: 200_001))
        #expect(Date().timeIntervalSince(start) < 5)   // quadratic before: minutes
        let many = "<a>" + String(repeating: "<b/>", count: XMLReader.maxElements + 1) + "</a>"
        #expect(throws: (any Error).self) { try XMLReader.parse(Data(many.utf8)) }

        let path = temporary("acalc-view.sqlite")
        let w = try SQLiteConnection(pathname: path)
        try w.exec("CREATE TABLE ZTANK (Z_PK INTEGER, ZNAME TEXT, ZVOLUME REAL)")
        try w.exec("CREATE VIEW ZMEASUREMENT AS WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n LIMIT 10) SELECT i AS Z_PK FROM n")
        #expect(throws: ImportError.self) { try AquaCalculator.preview(duplicate: path) }

        let wide = Data((Array(repeating: "x", count: ExchangeLimit.columns + 1).joined(separator: ";") + "\n1\n").utf8)
        #expect(throws: ExchangeError.self) { try ExchangeReader.read(wide, name: "wide.csv") }
    }

    /// B4 of the report: absurd numbers and dates from a forged AquaCalculator file never arrive (invented values).
    @Test func aquaCalculatorNumbersAreBounded() throws {
        let path = temporary("acalc-numbers.sqlite")
        let w = try SQLiteConnection(pathname: path)
        let measured = ["ZCALCIUM", "ZMAGNESIUM", "ZALKALINITY", "ZPOTASSIUM", "ZNITRATE", "ZPHOSPHATE", "ZTEMPERATURE", "ZDENSITY",
                        "ZRELDENSITY", "ZSALINITY", "ZPH"]
        let icp = ICPElements.allItems.compactMap(\.acalc).filter { !measured.contains($0) }
        let columns = (measured + icp).map { "\($0) REAL" }.joined(separator: ", ")
        try w.exec("CREATE TABLE ZTANK (Z_PK INTEGER, ZNAME TEXT, ZVOLUME REAL)")
        try w.exec("CREATE TABLE ZMEASUREMENT (Z_PK INTEGER, ZTANK INTEGER, ZDATE REAL, ZNOTE TEXT, ZORIGIN INTEGER, ZORIGINID TEXT, \(columns))")
        try w.exec("CREATE TABLE ZSALZ (Z_PK INTEGER, ZNAME TEXT, ZCALCIUM REAL, ZMAGNESIUM REAL, ZALK REAL, ZGPROL REAL, ZSALFACT REAL, ZCOMMENT TEXT, ZEDITABLE INTEGER)")
        try w.exec("""
            CREATE TABLE ZBALLING (Z_PK INTEGER, ZNAME1 TEXT, ZCA REAL, ZALK REAL, ZMG REAL, ZDEF_NAHCO3_RATIO REAL, ZDEF_MGCL2_RATIO REAL,
              ZCONTLETTERCA TEXT, ZCONTLETTERALK TEXT, ZCONTLETTERMG TEXT, ZPRODTXTCA TEXT, ZPRODTXTALK TEXT, ZPRODTXTMG TEXT,
              ZMIXINGIFUCA1 TEXT, ZMIXINGIFUALK1 TEXT, ZMIXINGIFUMG1 TEXT, ZOUTDATED INTEGER, ZALLOWDRYDOSAGE INTEGER)
            """)
        try w.exec("INSERT INTO ZTANK VALUES (1, 'Riff Test', 1e300)")
        try w.exec("INSERT INTO ZMEASUREMENT (Z_PK, ZTANK, ZDATE, ZCALCIUM) VALUES (1, 1, 1e300, 420), (2, 1, 700000000, 430)")
        try w.exec("INSERT INTO ZMEASUREMENT (Z_PK, ZTANK, ZDATE, ZORIGIN, ZSODIUM) VALUES (3, 1, 700000000, 1, 1e300)")
        try w.exec("INSERT INTO ZSALZ VALUES (1, 'Testsalz', 1e300, 1300, 8, 38, 1e308, NULL, 1)")
        try w.exec("INSERT INTO ZBALLING (Z_PK, ZNAME1, ZCA, ZALK, ZMG, ZDEF_NAHCO3_RATIO, ZDEF_MGCL2_RATIO) VALUES (1, 'Test', 1e300, -1e300, 5, 500, -3)")
        let seed = try AquaCalculator.read(duplicate: path, tank: 1)
        #expect(seed.tankVolume == nil)
        #expect(seed.measurements.compactMap(\.calcium) == [430] && !seed.measurements.contains { $0.acalcId == 1 })   // absurd date left out
        #expect(seed.icp?.first?.values.allSatisfy { ($0.value ?? 0) < 1e12 } == true)
        #expect(seed.salts.first?.measured?.calcium == 0 && seed.salts.first?.measured?.saltFactor == nil)
        let profile = try #require(seed.dosingProfiles?.first)
        #expect(profile.calcium == 0 && profile.alkalinity == 0 && profile.nahco3Fraction == 100 && profile.mgcl2Fraction == 0)
    }

    /// A few kilobytes of Excel with one far cell per row, a CSV with millions of empty fields, too many tank names.
    @Test func tooLargeFiles() async throws {
        let rows = (1...130).map { #"<row><c r="XFD\#($0)"><v>1</v></c></row>"# }.joined()
        let sparse = Zip.write([("xl/workbook.xml", Data(#"<workbook><sheets><sheet name="A"/></sheets></workbook>"#.utf8)),
                                ("xl/worksheets/sheet1.xml", Data("<worksheet><sheetData>\(rows)</sheetData></worksheet>".utf8))])
        #expect(sparse.count < 10_000)
        #expect { try XLSX.read(sparse) } throws: { if case ExchangeError.tooLarge = $0 { true } else { false } }
        #expect { try CSV.parse(String(repeating: ";", count: ExchangeLimit.cells + 1), separator: ";") } throws: {
            if case ExchangeError.tooLarge = $0 { true } else { false }
        }
        let store = try Store(pathname: temporary("tanks.sqlite"))
        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin))
        let csv = "Becken;Datum;KH\n" + (0...ExchangeLimit.tanks).map { "T\($0);01.03.2025 18:00;8\n" }.joined()
        try await app.test(.router) { client in
            try await client.execute(uri: "/api/import/file/preview?name=becken.csv", method: .post, body: ByteBuffer(string: csv)) { r in
                #expect(r.status == .badRequest && String(buffer: r.body).contains("\(ExchangeLimit.tanks)"), "\(r.status) \(String(buffer: r.body))")
            }
        }
        #expect(try await store.tanks().count == 1)
    }

    /// Only a few uploads of AquaCalculator copies at the same time; their folder belongs to the server's user only.
    @Test func importSessionsAreLimited() async throws {
        let sessions = ImportSessions()
        var ids: [String] = []
        for _ in 0..<ImportSessions.maxSessions { ids.append(try await sessions.create()) }
        await #expect(throws: ImportError.self) { try await sessions.create() }
        let folder = await sessions.folder(ids[0]).deletingLastPathComponent().path
        let mode = try FileManager.default.attributesOfItem(atPath: folder)[.posixPermissions] as? NSNumber
        #expect(mode?.intValue == 0o700)
        for id in ids { await sessions.remove(id) }
    }

    /// A wrong file ends its import, so wrong files picked again and again never use up the open imports.
    @Test func failedImportsFreeTheirPlace() async throws {
        let store = try Store(pathname: temporary("failed.sqlite"))
        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin))
        try await app.test(.router) { client in
            for _ in 0...ImportSessions.maxSessions {
                let id = try await client.execute(uri: "/api/import/aquacalculator", method: .post) { r in
                    #expect(r.status == .created)
                    return try #require((try JSONSerialization.jsonObject(with: Data(buffer: r.body)) as? [String: Any])?["id"] as? String)
                }
                try await client.execute(uri: "/api/import/aquacalculator/\(id)/aCalc.sqlite", method: .put,
                                         body: ByteBuffer(string: "no database")) { r in #expect(r.status == .noContent) }
                try await client.execute(uri: "/api/import/aquacalculator/\(id)", method: .get) { r in #expect(r.status == .badRequest) }
            }
        }
    }
}
