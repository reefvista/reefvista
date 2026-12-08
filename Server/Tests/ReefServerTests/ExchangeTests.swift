import Foundation
import Hummingbird
import HummingbirdTesting
import HTTPTypes
import ReefCore
import Testing
@testable import ReefServerLib

// Export and import of measurements and ICP analyses. Invented values only.
@Suite("Export and import")
struct ExchangeTests {
    func newStore() throws -> Store {
        try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-exchange-\(UUID().uuidString).sqlite").path)
    }

    func object(_ b: ByteBuffer) throws -> [String: Any] { try #require(try JSONSerialization.jsonObject(with: Data(buffer: b)) as? [String: Any]) }

    func localTime(_ text: String) -> Double {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = .current; f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.date(from: text)!.timeIntervalSince1970
    }

    /// Store with a tank „Testbecken“, two measurements and one ICP analysis (which creates a third measurement).
    func filledStore() async throws -> Store {
        let store = try newStore()
        var e = try await store.settings()
        e.tankName = "Testbecken"
        try await store.setSettings(e)
        var a = MeasurementRecord(time: localTime("2025-03-01 18:00"))
        a.calcium = 431; a.magnesium = 1312; a.kh = 8.4; a.nitrate = 4.5; a.phosphate = 0.035; a.density = 1.0241; a.temperature = 25.4
        a.additional = ["nh4": 0.02]; a.note = "Erste; mit \"Anführungszeichen\"\nund Zeilenumbruch"; a.source = "app"
        _ = try await store.createMeasurement(a)
        var b = MeasurementRecord(time: localTime("2025-03-08 09:15"))
        b.kh = 7.9; b.ph = 8.12
        _ = try await store.createMeasurement(b)
        var icp = ICPAnalysis(id: "fm-900001", lab: "Fauna Marin", analysisNumber: "900001", date: localTime("2025-03-05 10:00"),
                              link: "https://example.com/analysis/900001", source: "shareLink",
                              values: [ICPValue(element: "ca", value: 428, status: .measured), ICPValue(element: "mg", value: 1305, status: .measured),
                                       ICPValue(element: "na", value: 10650, status: .measured), ICPValue(element: "mo", value: nil, status: .notDetectable),
                                       ICPValue(element: "zn", value: 2.4, status: .measured)],
                              imported: 0)
        icp.values[2].idealMin = 10500; icp.values[2].idealMax = 11000
        // An ICP measurement as earlier versions created it (copy of the lab values): an export of such a store carries it,
        // the import leaves it out because the analysis stands in the measurement list itself
        var copy = MeasurementRecord(time: icp.date)
        copy.calcium = 428; copy.magnesium = 1305; copy.source = "icp"; copy.note = Store.icpNote(icp)
        icp.measurementId = try await store.createMeasurement(copy).id
        icp.measurementGenerated = true
        _ = try await store.importICP(icp)
        return store
    }

    func export(_ store: Store, _ query: String) async throws -> Data {
        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin))
        return try await app.test(.router) { client in
            try await client.execute(uri: "/api/export?\(query)", method: .get) { r in
                #expect(r.status == .ok)
                #expect(r.headers[.contentDisposition]?.contains("ReefVista-") == true)
                return Data(buffer: r.body)
            }
        }
    }

    func importFile(_ store: Store, _ data: Data, name: String, options: String? = nil) async throws -> (preview: [String: Any], result: [String: Any]) {
        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin))
        var uri = "/api/import/file?name=\(name)"
        if let options { uri += "&options=" + options.addingPercentEncoding(withAllowedCharacters: .alphanumerics)! }
        let (p, r) = try await app.test(.router) { [uri] client in
            let p = try await client.execute(uri: "/api/import/file/preview?name=\(name)", method: .post, body: ByteBuffer(bytes: data)) { r in
                #expect(r.status == .ok, "\(String(buffer: r.body))")
                return Data(buffer: r.body)
            }
            let r = try await client.execute(uri: uri, method: .post, body: ByteBuffer(bytes: data)) { r in
                #expect(r.status == .ok, "\(String(buffer: r.body))")
                return Data(buffer: r.body)
            }
            return (p, r)
        }
        return (try object(ByteBuffer(bytes: p)), try object(ByteBuffer(bytes: r)))
    }

    func part(_ p: [String: Any], _ key: String) -> [String: Any] { p[key] as? [String: Any] ?? [:] }

    @Test(arguments: ["xlsx", "xml", "json"])
    func roundTrip(format: String) async throws {
        let source = try await filledStore()
        let data = try await export(source, "format=\(format)&content=all&scope=all")
        let target = try newStore()
        let (preview, result) = try await importFile(target, data, name: "export.\(format)")
        #expect(part(preview, "measurements")["count"] as? Int == 2)
        #expect(part(preview, "icp")["count"] as? Int == 1)
        // The unused tank of the new installation is suggested and takes over the name
        let tanks = preview["tanks"] as? [[String: Any]] ?? []
        #expect(tanks.count == 1 && tanks.first?["name"] as? String == "Testbecken" && tanks.first?["suggestedTankId"] as? Int == 1)
        #expect(result["measurementsCreated"] as? Int == 2 && result["icpCreated"] as? Int == 1)
        #expect((result["tanksCreated"] as? [String])?.isEmpty == true)
        #expect(try await target.tanks().map(\.name) == ["Testbecken"])

        let measurements = try await target.measurements(tank: nil).sorted { $0.time < $1.time }
        #expect(measurements.count == 2)
        let a = try #require(measurements.first)
        #expect(a.time == localTime("2025-03-01 18:00") && a.calcium == 431 && a.magnesium == 1312 && a.kh == 8.4)
        #expect(a.phosphate == 0.035 && a.density == 1.0241 && a.additional?["nh4"] == 0.02 && a.source == "app")
        #expect(a.note == "Erste; mit \"Anführungszeichen\"\nund Zeilenumbruch")
        #expect(measurements[1].kh == 7.9 && measurements[1].ph == 8.12)
        // The ICP analysis comes without the copy of its values
        let icp = try #require(try await target.icpAnalyses().first)
        #expect(icp.id == "fm-900001" && icp.lab == "Fauna Marin" && icp.analysisNumber == "900001")
        #expect(icp.value("na")?.value == 10650 && icp.value("zn")?.value == 2.4 && icp.value("mo")?.status == .notDetectable)
        #expect(icp.measurementId == nil && !measurements.contains { $0.source == "icp" })
        if format != "xlsx" { #expect(icp.value("na")?.idealMin == 10500) }

        // Importing again changes nothing
        let (again, second) = try await importFile(target, data, name: "export.\(format)")
        #expect(part(again, "measurements")["duplicates"] as? Int == 2 && part(again, "icp")["duplicates"] as? Int == 1)
        #expect(second["measurementsCreated"] as? Int == 0 && second["measurementsSkipped"] as? Int == 2)
        #expect(second["icpCreated"] as? Int == 0 && second["icpSkipped"] as? Int == 1)
        #expect(try await target.measurements(tank: nil).count == 2)
    }

    @Test func csvRoundTripAndTables() async throws {
        let source = try await filledStore()
        let csv = try await export(source, "format=csv&content=measurements")
        let text = String(decoding: csv, as: UTF8.self)
        // German: semicolon and decimal comma, header with unit
        #expect(text.hasPrefix("\u{FEFF}Becken;Datum und Uhrzeit;Calcium (mg/l)"))
        #expect(text.contains("2025-03-01 18:00") && text.contains("0,035"))
        let icpCSV = String(decoding: try await export(source, "format=csv&content=icp"), as: UTF8.self)
        #expect(icpCSV.contains("Labor") && icpCSV.contains("Natrium (mg/l)") && icpCSV.contains("n. n."))

        let target = try newStore()
        let (_, r1) = try await importFile(target, csv, name: "m.csv")
        #expect(r1["measurementsCreated"] as? Int == 3)
        let (preview, r2) = try await importFile(target, Data(icpCSV.utf8), name: "icp.csv")
        #expect(part(preview, "icp")["count"] as? Int == 1 && r2["icpCreated"] as? Int == 1)
        let icp = try #require(try await target.icpAnalyses().first)
        #expect(icp.value("mo")?.status == .notDetectable && icp.value("zn")?.value == 2.4)
        #expect(try await target.measurements(tank: nil).count == 3)

        // CSV with both tables is refused
        let app = Application(router: API.router(store: source, publicDir: nil, access: .noLogin))
        try await app.test(.router) { client in
            try await client.execute(uri: "/api/export?format=csv&content=all", method: .get) { r in #expect(r.status == .badRequest) }
        }
    }

    @Test func foreignGermanCSV() async throws {
        let csv = """
        Datum;Uhrzeit;Ca;Mg;KH [meq/l];NO₃;PO4 (ppb);Temp (°F);Notiz;Unbekannt
        12.03.2025;19:30;430;1.320;3,0;5;40;77;Test;x
        13.03.2025;08:00;;;;;;;;
        kein Datum;;420;;;;;;;
        14.03.2025;20:00;abc;1310;;;;;;
        """
        let store = try newStore()
        let (preview, result) = try await importFile(store, Data(csv.utf8), name: "werte.csv")
        let columns = preview["columns"] as? [[String: Any]] ?? []
        #expect(columns.first { $0["header"] as? String == "KH [meq/l]" }?["conversion"] as? String == "meq/l → °dKH")
        #expect(columns.first { $0["header"] as? String == "Unbekannt" }?["target"] == nil)
        #expect(preview["warningCount"] as? Int == 3)
        #expect(result["measurementsCreated"] as? Int == 2)
        let m = try await store.measurements(tank: nil).sorted { $0.time < $1.time }
        let a = try #require(m.first)
        #expect(a.time == localTime("2025-03-12 19:30") && a.calcium == 430 && a.magnesium == 1320)
        #expect(a.kh == 8.4 && a.nitrate == 5 && a.phosphate == 0.04 && a.temperature == 25)
        #expect(a.note == "Test" && a.source == "import")
        #expect(m[1].calcium == nil && m[1].magnesium == 1310)
    }

    /// CSV export of the Tropic Marin lab: share-page keys, `id` = analysis number, only the analysis date, 0 = not detectable.
    /// Invented values.
    @Test func tropicMarinExport() async throws {
        let csv = """
        id;water_type;owner_type;ag;al;b;ba;br;ca;i;k;li;mg;mn;mo;na;ni;p;s;si;sr;zn;chloride;bromide;sulfate;po4g;po4er;smell;analysis_date;note;aquarium_id
        4711;0;0;0;3,1;4,5;10;66;420;0,05;400;180;1300;0,5;12;10500;0,9;0,02;880;0,1;8,2;0;;;2600;;0,06;0;2025-04-02 00:00:00;;7
        """
        let store = try newStore()
        let (preview, result) = try await importFile(store, Data(csv.utf8), name: "icp-analysis-4711-de.csv")
        let icp = try #require(preview["icp"] as? [String: Any])
        #expect(icp["count"] as? Int == 1 && (preview["measurements"] as? [String: Any])?["count"] as? Int == 0)
        #expect(preview["warningCount"] as? Int == 1)
        #expect(result["icpCreated"] as? Int == 1)
        let a = try #require(try await store.icpAnalyses().first)
        #expect(a.id == "tm-4711" && a.lab == "Tropic Marin" && a.analysisNumber == "4711")
        #expect(a.link == "https://lab.tropic-marin.com/de/share/analysis/4711")
        #expect(a.date == localTime("2025-04-02 00:00") && a.analysisDate == a.date)
        #expect(a.value("ca")?.value == 420 && a.value("li")?.value == 180 && a.value("so4")?.value == 2600 && a.value("po4ges")?.value == 0.06)
        #expect(a.value("ag")?.status == .notDetectable && a.value("zn")?.status == .notDetectable)
        #expect(a.value("cl") == nil || a.value("cl")?.status != .measured)
        // a second import of the same file finds it as the same analysis
        let (again, _) = try await importFile(store, Data(csv.utf8), name: "icp-analysis-4711-de.csv")
        #expect((again["icp"] as? [String: Any])?["duplicates"] as? Int == 1)
    }

    /// The Fauna Marin export has the same format plus `sample_id` and further columns.
    @Test func faunaMarinExport() async throws {
        let csv = """
        id;water_type;owner_type;ag;al;b;ba;ca;k;li;mg;mo;na;s;sr;sulfate;po4er;sak254;npoc;analysis_date;note;aquarium_id;sample_id
        5150;0;0;0;3;4,3;12;430;390;190;1310;10;10400;850;8,1;2550;0,08;;;2025-05-06 13:30:00;;9;0042
        """
        let store = try newStore()
        let (preview, result) = try await importFile(store, Data(csv.utf8), name: "icp-analysis-5150-de.csv")
        #expect((preview["icp"] as? [String: Any])?["count"] as? Int == 1 && result["icpCreated"] as? Int == 1)
        let a = try #require(try await store.icpAnalyses().first)
        #expect(a.id == "fm-5150" && a.lab == "Fauna Marin" && a.sampleId == "0042")
        #expect(a.link == "https://lab.faunamarin.de/de/share/analysis/5150")
        #expect(a.value("mg")?.value == 1310 && a.value("ag")?.status == .notDetectable)
    }

    /// ATI lab export: header block, then one row per element; Windows-1252 with CRLF like the lab's file (invented values).
    /// A link set by hand survives export and import (own JSON and XML); an ICP copy of an earlier version in a CSV of measurements
    /// is left out when the analysis is already stored, other rows come in.
    @Test func manualLinkAndOldCopies() async throws {
        let analysis = ICPAnalysis(id: "fm-900002", lab: "Fauna Marin", analysisNumber: "900002", date: localTime("2025-04-02 10:00"),
                                   link: nil, source: "shareLink", values: [ICPValue(element: "ca", value: 428, status: .measured)], imported: 0)
        let source = try newStore()
        var own = MeasurementRecord(time: localTime("2025-04-02 18:30"))
        own.calcium = 440; own.source = "app"
        let ownId = try #require(try await source.createMeasurement(own).id)
        _ = try await source.importICP(analysis)
        _ = try await source.linkICP(id: "fm-900002", measurementId: ownId)
        for format in ["json", "xml"] {
            let target = try newStore()
            _ = try await importFile(target, try await export(source, "format=\(format)&content=all&scope=all"), name: "export.\(format)")
            let a = try #require(try await target.icpAnalyses().first)
            let m = try await target.measurements(tank: nil).first
            #expect(m?.calcium == 440 && a.measurementId == m?.id && a.measurementLinkedByHand == true, "\(format)")
        }

        // Measurements exported by an earlier version: the ICP copy of the analysis and a home test
        let old = try newStore()
        var copy = MeasurementRecord(time: analysis.date)
        copy.calcium = 428; copy.source = "icp"; copy.note = Store.icpNote(analysis)
        _ = try await old.createMeasurement(copy)
        var test = MeasurementRecord(time: localTime("2025-04-03 09:00"))
        test.calcium = 445; test.source = "app"
        _ = try await old.createMeasurement(test)
        let csv = try await export(old, "format=csv&content=measurements")
        let target = try newStore()
        _ = try await target.importICP(analysis)
        let (preview, result) = try await importFile(target, csv, name: "m.csv")
        #expect(part(preview, "measurements")["duplicates"] as? Int == 1)
        #expect(result["measurementsCreated"] as? Int == 1 && result["measurementsSkipped"] as? Int == 1)
        #expect(try await target.measurements(tank: nil).map(\.calcium) == [445])
    }

    @Test func atiExport() async throws {
        let csv = """
        "User";"Tank ID";"Tank Name";"Analysis ID";"Analysis Type";"Date";"Barcode"\r
        "Test User";"777";"Testbecken";"123456";"Base salt water";"2025-07-04 10:15:00";"ABCD-1234-EFGH-5678"\r
        \r
        "Element";"Symbol";"Value";"Ideal value";"Difference";"Unit";"Status"\r
        "Salinity";"Sal. total";"34,80";"35,00";"-0,20";"PSU";"o"\r
        "Carbonate hardness";"KH";"0,00";"0,00";"0,00";"°dKH";"n.n."\r
        "Magnesium";"Mg";"1325,40";"1236,62";"+88,78";"mg/l";"+"\r
        "Calcium";"Ca";"428,10";"395,90";"+32,20";"mg/l";"o"\r
        "Fluorine";"F";"0,00";"0,00";"0,00";"mg/l";"n.n."\r
        "Iodine";"I";"55,20";"61,13";"-5,93";"µg/l";"o"\r
        "Silicon";"Si";"120,50";"94,04";"+26,46";"µg/l";"o"\r
        "Arsenic";"As";"0,00";"0,47";"0,00";"µg/l";"n.n."\r
        "Zinc";"Zn";"4,20";"1,88";"+2,32";"µg/l";"+"\r
        "Phosphorus";"P";"30,00";"14,11";"+15,89";"µg/l";"+"\r
        "Phosphate";"PO4";"0,09";"0,04";"+0,05";"mg/l";"+"\r
        "Aluminium";"Al.";"1,50";"0,09";"+1,41";"µg/l";"o"\r
        "Mercury";"Hg";"0,00";"0,00";"0,00";"µg/l";"n.n."\r

        """
        let store = try newStore()
        let data = try #require(csv.data(using: .windowsCP1252))
        let (preview, result) = try await importFile(store, data, name: "analysis-123456.csv")
        #expect((preview["icp"] as? [String: Any])?["count"] as? Int == 1 && result["icpCreated"] as? Int == 1)
        let a = try #require(try await store.icpAnalyses().first)
        #expect(a.id == "ati-123456" && a.lab == "ATI" && a.analysisNumber == "123456" && a.sampleId == "ABCD-1234-EFGH-5678")
        #expect(a.link == "https://lab.atiaquaristik.com/view/123456")
        #expect(a.value("mg")?.value == 1325.4 && a.value("ca")?.value == 428.1 && a.value("zn")?.value == 4.2 && a.value("al")?.value == 1.5)
        // µg/l → mg/l where ReefVista keeps mg/l (iodine, silicon, phosphorus); PO4 of ATI is total phosphate, not orthophosphate
        #expect(a.value("i")?.value == 0.0552 && a.value("si")?.value == 0.1205 && a.value("p")?.value == 0.03)
        #expect(a.value("po4ges")?.value == 0.09 && a.value("po4") == nil)
        // n.n. with an ideal value: not detectable; with ideal value 0 not part of the analysis, except contaminants
        #expect(a.value("as")?.status == .notDetectable && a.value("hg")?.status == .notDetectable && a.value("f")?.status == .notMeasured)
        // ATI gives one ideal value, no range; salinity and KH are no ICP elements
        #expect(a.values.allSatisfy { $0.idealMin == nil && $0.idealMax == nil } && a.values.count == 11)
        let preview2 = try await importFile(store, data, name: "analysis-123456.csv").0
        #expect((preview2["icp"] as? [String: Any])?["duplicates"] as? Int == 1)
    }

    @Test func otherJSONAndXML() async throws {
        let json = #"[{"Date":"2025-03-12T19:30:00Z","Calcium":"430","Alkalinity (dKH)":8.1},{"Date":"2025-03-13T19:30:00Z","Calcium":425}]"#
        let store = try newStore()
        let (_, r1) = try await importFile(store, Data(json.utf8), name: "apex.json")
        #expect(r1["measurementsCreated"] as? Int == 2)
        let xml = "<data><row><Datum>2025-04-01 10:00</Datum><Magnesium>1290</Magnesium></row><row><Datum>2025-04-02 10:00</Datum><Nitrat>3</Nitrat></row></data>"
        let (_, r2) = try await importFile(store, Data(xml.utf8), name: "werte.xml")
        #expect(r2["measurementsCreated"] as? Int == 2)
        let all = try await store.measurements(tank: nil)
        #expect(all.contains { $0.kh == 8.1 && $0.calcium == 430 } && all.contains { $0.magnesium == 1290 } && all.contains { $0.nitrate == 3 })
    }

    @Test func newTankFromFileAndChoice() async throws {
        let csv = "Becken;Datum;KH\nZweites Becken;2025-05-01 08:00;8\nTestbecken;2025-05-01 09:00;7\n"
        let store = try await filledStore()
        let (preview, result) = try await importFile(store, Data(csv.utf8), name: "t.csv")
        let tanks = preview["tanks"] as? [[String: Any]] ?? []
        #expect(tanks.count == 2 && tanks[0]["suggestedTankId"] == nil && tanks[1]["suggestedTankId"] as? Int == 1)
        #expect(result["tanksCreated"] as? [String] == ["Zweites Becken"])
        let all = try await store.tanks()
        #expect(all.map(\.name) == ["Testbecken", "Zweites Becken"] && all[1].measurementCount == 1)
        // Chosen tank instead of a new one
        let csv2 = "Becken;Datum;KH\nDrittes;2025-06-01 08:00;8\n"
        let (_, r2) = try await importFile(store, Data(csv2.utf8), name: "t.csv", options: #"{"tanks":[{"name":"Drittes","tankId":1}]}"#)
        #expect(r2["measurementsCreated"] as? Int == 1 && (r2["tanksCreated"] as? [String])?.isEmpty == true)
        #expect(try await store.tanks().count == 2)
    }

    @Test func refusedFiles() async throws {
        let store = try newStore()
        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin))
        try await app.test(.router) { client in
            try await client.execute(uri: "/api/import/file/preview?name=alt.xls", method: .post, body: ByteBuffer(bytes: [0xD0, 0xCF, 0x11, 0xE0, 0, 0])) { r in
                #expect(r.status == .badRequest)
            }
            try await client.execute(uri: "/api/import/file/preview?name=leer.csv", method: .post, body: ByteBuffer(string: "a;b\n1;2\n")) { r in
                #expect(r.status == .badRequest)
            }
            try await client.execute(uri: "/api/export?format=pdf", method: .get) { r in #expect(r.status == .badRequest) }
        }
    }

    @Test func formatsAndColumns() throws {
        // ZIP with deflate and back
        let text = Data(String(repeating: "ReefVista ", count: 500).utf8)
        let files = try Zip.read(Zip.write([("a.txt", text), ("b/c.xml", Data("<x/>".utf8))]))
        #expect(files["a.txt"] == text && files["b/c.xml"] == Data("<x/>".utf8))
        // Excel sheets
        let xlsx = XLSX.write([.init(name: "Tab:1", headers: ["Datum", "Ca"], rows: [[.number(45000.5), .number(430)], [.text("x & <y>"), .empty]])])
        let tables = try XLSX.read(xlsx)
        #expect(tables.first?.name == "Tab1" && tables.first?.headers == ["Datum", "Ca"])
        #expect(tables.first?.rows.first == [.number(45000.5), .number(430)] && tables.first?.rows.last?.first == .text("x & <y>"))
        // Headers
        #expect(ColumnNames.split("KH [meq/l]").unit == "meq/l" && ColumnNames.split("Nitrate in ppm").unit == "ppm")
        #expect(ColumnNames.split("Phosphat (gesamt)").unit == nil)
        let m = ColumnNames.map(["Date", "NO₃", "Alkalinität", "Salinité", "Calcio (mg/l)", "Silikat"])
        #expect(m.kind == .measurements && m.columns == [.date, .parameter(.nitrate), .parameter(.kh), nil, .parameter(.calcium), .additional("sio4")])
        let i = ColumnNames.map(["Labor", "Entnahmedatum", "Natrium (mg/l)", "Mo (µg/l)"])
        #expect(i.kind == .icp && i.columns == [.lab, .date, .element("na"), .element("mo")])
        // Numbers
        let de = CellReader(decimalComma: true), en = CellReader(decimalComma: false)
        #expect(de.number(.text("1.320")) == 1320 && de.number(.text("1,0241")) == 1.0241 && de.number(.text("1.025"), decimalDot: true) == 1.025)
        #expect(en.number(.text("1,320")) == 1320 && en.number(.text("0.035")) == 0.035 && en.number(.text("1.234,5")) == 1234.5)
        #expect(de.notDetectable(.text("n. n.")) && de.notDetectable(.text("<0,01")) && !de.notDetectable(.text("0,01")))
    }
}
