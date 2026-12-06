import Foundation
import ReefCore

/// Reads measurements and salt profiles from a **copy** of the AquaCalculator database (read-only).
///
/// Original database: ~/Library/Containers/com.thallos.de.aCalcAbo/Data/Library/Application Support/
/// AquaCalculator/aCalc.sqlite (+ -wal, -shm). Never open the original: `copyFiles(to:)` first creates
/// a copy of all three files.
public enum AquaCalculator {
    /// Line that schema versions 6–10 appended to the note of every imported measurement; version 11 removes it
    /// again (the origin stays in the fields `source` and `acalcId`).
    public static let legacyNoteHint = "Übernommen aus AquaCalculator"

    /// Core Data time: seconds since 2001-01-01; Unix time = value + 978307200.
    public static let coreDataOffset = 978_307_200.0

    /// A number from the foreign file only within `limit` (security report 2026-12-06): a forged 1e300 otherwise reached the salt
    /// calculator, the dosing texts and the exports. The limits lie far above any real value.
    static func bounded(_ v: SQLValue?, _ limit: Double) -> Double? {
        guard let x = v?.double, x.isFinite, abs(x) <= limit else { return nil }
        return x
    }
    /// Core Data time of a row as Unix time, only between 1990 and 2100.
    static func date(_ v: SQLValue?) -> Double? {
        guard let x = v?.double.map({ $0 + coreDataOffset }), (631_152_000.0...4_102_444_800.0).contains(x) else { return nil }
        return x
    }

    public static var originalFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Containers/com.thallos.de.aCalcAbo/Data/Library/Application Support/AquaCalculator")
    }

    /// Copies aCalc.sqlite together with -wal and -shm into `folder` and returns the path of the copy.
    public static func copyFiles(to folder: URL, from source: URL = originalFolder) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        for fileSuffix in ["", "-wal", "-shm"] {
            let q = source.appending(path: "aCalc.sqlite" + fileSuffix)
            let z = folder.appending(path: "aCalc.sqlite" + fileSuffix)
            guard fm.fileExists(atPath: q.path) else { continue }
            if fm.fileExists(atPath: z.path) { try fm.removeItem(at: z) }
            try fm.copyItem(at: q, to: z)
        }
        return folder.appending(path: "aCalc.sqlite")
    }

    /// AquaCalculator stores missing values as -1 instead of NULL, and for salinity and relative density
    /// also as 0 (e.g. 44 measurements with ZSALINITY = 0 alongside a measured density).
    /// 0 therefore counts as a measured value only where it is possible in a reef tank (nitrate, phosphate).
    static func measuredValue(_ v: SQLValue?, zeroAllowed: Bool = false) -> Double? {
        guard let d = v?.double, d >= 0, d < CellReader.maxMagnitude else { return nil }
        if d == 0 && !zeroAllowed { return nil }
        return d
    }

    /// ICP analyses: measurements with `ZORIGIN = 1` (import from the lab, `ZORIGINID` = analysis number in AquaCalculator).
    /// All values there in mg/l; 0 = not detectable, −1 = not measured. Lab: Fauna Marin (Tropic Marin analyses
    /// are no ICP import in AquaCalculator).
    static func icpAnalyses(_ db: SQLiteConnection, tank: Int) throws -> [ICPAnalysis] {
        let elements = ICPElements.allItems.filter { $0.acalc != nil }
        let cols = elements.compactMap(\.acalc).joined(separator: ", ")
        return try db.query("SELECT Z_PK, ZDATE, ZORIGINID, \(cols) FROM ZMEASUREMENT WHERE ZTANK = ? AND ZORIGIN = 1 ORDER BY ZDATE",
                              [.integer(Int64(tank))]).compactMap { z in
            guard let pk = z["Z_PK"]?.int, let d = date(z["ZDATE"]) else { return nil }
            let values: [ICPValue] = elements.compactMap { e in
                guard let v = bounded(z[e.acalc!], 1e7), v >= 0 else { return nil }
                return v == 0 ? ICPValue(element: e.key, value: nil, status: .notDetectable)
                    : ICPValue(element: e.key, value: ICPElements.convertUnit(v, from: "mg/l", for: e), status: .measured)
            }
            return ICPAnalysis(id: "acalc-\(pk)", lab: "Fauna Marin", analysisNumber: z["ZORIGINID"]?.string ?? z["ZORIGINID"]?.int.map(String.init), date: d,
                              link: nil, source: "aquacalculator", values: values, imported: Date().timeIntervalSince1970)
        }
    }

    /// Balling/dosing profiles from `ZBALLING` (for how the fields are read see `DosingProfile`).
    static func dosingProfiles(_ db: SQLiteConnection) throws -> [DosingProfile] {
        func text(_ v: SQLValue?) -> String? {
            let t = v?.string?.trimmingCharacters(in: .whitespacesAndNewlines)
            return (t?.isEmpty ?? true) ? nil : t
        }
        return try db.query("""
            SELECT Z_PK, ZNAME1, ZCA, ZALK, ZMG, ZDEF_NAHCO3_RATIO, ZDEF_MGCL2_RATIO,
                   ZCONTLETTERCA, ZCONTLETTERALK, ZCONTLETTERMG, ZPRODTXTCA, ZPRODTXTALK, ZPRODTXTMG,
                   ZMIXINGIFUCA1, ZMIXINGIFUALK1, ZMIXINGIFUMG1, ZOUTDATED, ZALLOWDRYDOSAGE
            FROM ZBALLING ORDER BY ZNAME1
            """).compactMap { z in
            guard let pk = z["Z_PK"]?.int, let name = text(z["ZNAME1"]) else { return nil }
            let batch = [("Ca", z["ZMIXINGIFUCA1"]), ("KH", z["ZMIXINGIFUALK1"]), ("Mg", z["ZMIXINGIFUMG1"])]
                .compactMap { k, v in text(v).map { "\(k): \($0)" } }
            return DosingProfile(
                id: "acalc-b\(pk)", name: name,
                calcium: max(bounded(z["ZCA"], 1e5) ?? 0, 0), alkalinity: max(bounded(z["ZALK"], 1e5) ?? 0, 0),
                nahco3Fraction: min(max(bounded(z["ZDEF_NAHCO3_RATIO"], 100) ?? 100, 0), 100),
                magnesium: max(bounded(z["ZMG"], 1e5) ?? 0, 0), mgcl2Fraction: min(max(bounded(z["ZDEF_MGCL2_RATIO"], 100) ?? 100, 0), 100),
                containerCalcium: text(z["ZCONTLETTERCA"]), containerKH: text(z["ZCONTLETTERALK"]),
                containerMagnesium: text(z["ZCONTLETTERMG"]),
                // Name of the solution: product text, otherwise the preparation text (e.g. „TM Salzloesung B“)
                nameCalcium: text(z["ZPRODTXTCA"]) ?? text(z["ZMIXINGIFUCA1"]),
                nameKH: text(z["ZPRODTXTALK"]) ?? text(z["ZMIXINGIFUALK1"]),
                nameMagnesium: text(z["ZPRODTXTMG"]) ?? text(z["ZMIXINGIFUMG1"]),
                hint: batch.isEmpty ? nil : LocalizedText(["de": "Ansatz laut AquaCalculator – " + batch.joined(separator: "; ")]),
                deprecated: (z["ZOUTDATED"]?.int ?? 0) == 1, dryDosable: (z["ZALLOWDRYDOSAGE"]?.int ?? 0) == 1)
        }
    }

    /// Overview of a copy for the import dialog: tanks with counts, number of salt and dosing profiles.
    /// Throws `ImportError.notAquaCalculator` if the file is not an AquaCalculator database.
    public static func preview(duplicate pathname: String) throws -> AquaCalculatorPreview {
        let db = try open(pathname)
        let tanks = try db.query("SELECT Z_PK, ZNAME, ZVOLUME FROM ZTANK ORDER BY Z_PK").compactMap { z -> AquaCalculatorPreview.Tank? in
            guard let pk = z["Z_PK"]?.int else { return nil }
            let n = try db.query("""
                SELECT count(*) AS n, sum(CASE WHEN ZORIGIN = 1 THEN 1 ELSE 0 END) AS icp, min(ZDATE) AS a, max(ZDATE) AS b
                FROM ZMEASUREMENT WHERE ZTANK = ?
                """, [.integer(Int64(pk))]).first
            return AquaCalculatorPreview.Tank(
                acalcId: pk, name: (z["ZNAME"]?.string ?? "").trimmingCharacters(in: .whitespaces),
                volume: bounded(z["ZVOLUME"], 100_000).flatMap { $0 > 0 ? $0 : nil },
                measurementCount: n?["n"]?.int ?? 0, icpCount: n?["icp"]?.int ?? 0,
                first: n?["a"]?.double.map { $0 + coreDataOffset }, last: n?["b"]?.double.map { $0 + coreDataOffset })
        }
        let salts = try db.query("SELECT count(*) AS n FROM ZSALZ").first?["n"]?.int ?? 0
        let profiles = try dosingProfiles(db)
        return AquaCalculatorPreview(tanks: tanks, salts: salts, dosingProfiles: profiles.count,
                                     outdatedDosingProfiles: profiles.filter(\.deprecated).count)
    }

    static func open(_ pathname: String) throws -> SQLiteConnection {
        precondition(!pathname.contains("com.thallos.de.aCalcAbo"), "Only read a copy, never the AquaCalculator container.")
        let db: SQLiteConnection
        do {
            db = try SQLiteConnection(pathname: pathname, readOnly: true)
            try db.limitUntrusted()
            // A Core Data store holds only tables. A view (or virtual table) could generate endless rows from a tiny file and fill the
            // memory before the time limit stops it (security report 2026-12-06); real tables are bounded by the file size.
            let generated = try db.query("""
                SELECT count(*) AS n FROM sqlite_master WHERE type = 'view' OR (type = 'table' AND sql LIKE 'CREATE VIRTUAL%')
                """).first?["n"]?.int ?? 0
            guard generated == 0 else { throw ImportError.notAquaCalculator }
            _ = try db.query("SELECT Z_PK, ZNAME FROM ZTANK LIMIT 1")
            _ = try db.query("SELECT Z_PK FROM ZMEASUREMENT LIMIT 1")
        } catch {
            throw ImportError.notAquaCalculator
        }
        return db
    }

    /// Reads tank `tankName` (name in ZTANK) and all salt profiles from the copy at `pathname` (command line `import`).
    /// Tank by name; empty name = the tank with the most measurements.
    public static func read(duplicate pathname: String, tankName: String = "") throws -> Seed {
        let db = try open(pathname)
        let rows = tankName.isEmpty
            ? try db.query("SELECT ZTANK AS Z_PK, count(*) AS n FROM ZMEASUREMENT GROUP BY ZTANK ORDER BY n DESC LIMIT 1")
            : try db.query("SELECT Z_PK FROM ZTANK WHERE ZNAME = ?", [.text(tankName)])
        guard let tank = rows.first?["Z_PK"]?.int else {
            throw SQLiteError.exec("Tank “\(tankName)” not found", sql: "ZTANK")
        }
        return try read(duplicate: pathname, tank: tank)
    }

    /// Reads the copy at `pathname`: measurements and ICP analyses of tank `tank` (Z_PK; `nil` = none) plus all salt and
    /// dosing profiles. IDs are AquaCalculator transfer IDs („acalc-…“); `Store.applySeed` turns them into ReefVista IDs.
    public static func read(duplicate pathname: String, tank: Int?) throws -> Seed {
        let db = try open(pathname)
        let tankRow = try tank.flatMap { try db.query("SELECT Z_PK, ZNAME, ZVOLUME FROM ZTANK WHERE Z_PK = ?", [.integer(Int64($0))]).first }
        if tank != nil && tankRow == nil { throw ImportError.tankNotFound }
        let rows = try tank.map { try db.query("""
            SELECT Z_PK, ZDATE, ZCALCIUM, ZMAGNESIUM, ZALKALINITY, ZPOTASSIUM, ZNITRATE, ZPHOSPHATE,
                   ZTEMPERATURE, ZDENSITY, ZRELDENSITY, ZSALINITY, ZPH, ZNOTE
            FROM ZMEASUREMENT WHERE ZTANK = ? ORDER BY ZDATE
            """, [.integer(Int64($0))]) } ?? []
        let measurements: [MeasurementRecord] = rows.compactMap { z in
            guard let time = date(z["ZDATE"]) else { return nil }
            var m = MeasurementRecord(time: time)
            m.calcium = measuredValue(z["ZCALCIUM"])
            m.magnesium = measuredValue(z["ZMAGNESIUM"])
            m.kh = measuredValue(z["ZALKALINITY"])
            m.potassium = measuredValue(z["ZPOTASSIUM"])
            m.nitrate = measuredValue(z["ZNITRATE"], zeroAllowed: true)
            m.phosphate = measuredValue(z["ZPHOSPHATE"], zeroAllowed: true)
            m.temperature = measuredValue(z["ZTEMPERATURE"])
            m.density = measuredValue(z["ZDENSITY"])
            m.relativeDensity = measuredValue(z["ZRELDENSITY"])
            m.salinity = measuredValue(z["ZSALINITY"])
            m.ph = measuredValue(z["ZPH"])
            let note = z["ZNOTE"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines)
            m.note = (note?.isEmpty ?? true) ? nil : note
            m.source = "aquacalculator"
            m.acalcId = z["Z_PK"]?.int
            return m
        }

        let salts: [SaltProfile] = try db.query("""
            SELECT Z_PK, ZNAME, ZCALCIUM, ZMAGNESIUM, ZALK, ZGPROL, ZSALFACT, ZCOMMENT, ZEDITABLE FROM ZSALZ
            """).compactMap { z in
            guard let pk = z["Z_PK"]?.int, let name = z["ZNAME"]?.string else { return nil }
            let comment = z["ZCOMMENT"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines)
            let factor = bounded(z["ZSALFACT"], 100)
            // AquaCalculator does not say when or how the values were obtained → measured data set, date unknown
            let measured = SaltData(calcium: bounded(z["ZCALCIUM"], 1e5) ?? 0, magnesium: bounded(z["ZMAGNESIUM"], 1e5) ?? 0,
                                    kh: bounded(z["ZALK"], 1e5) ?? 0, gramsPerLiter: bounded(z["ZGPROL"], 1e5) ?? 0,
                                    source: SaltProfile.aquaCalculatorSource, saltFactor: (factor ?? 0) > 0 ? factor : nil)
            return SaltProfile(id: "acalc-\(pk)", name: name, measured: measured,
                              comment: (comment?.isEmpty ?? true) ? nil : comment,
                              isCustom: (z["ZEDITABLE"]?.int ?? 0) == 1)
        }

        return Seed(source: "AquaCalculator (Kopie)", createdAt: Date().timeIntervalSince1970,
                    tankName: (tankRow?["ZNAME"]?.string ?? "").trimmingCharacters(in: .whitespaces), tankAcalcId: tank,
                    tankVolume: bounded(tankRow?["ZVOLUME"], 100_000).flatMap { $0 > 0 ? $0 : nil },
                    measurements: measurements, salts: salts, dosingProfiles: try dosingProfiles(db),
                    icp: try tank.map { try icpAnalyses(db, tank: $0) } ?? [])
    }

    /// Salifert calcium and magnesium tables give ppm; mg/l = ppm × 1,023 (Salifert package insert, as for the Salifert
    /// test instructions in `Data/test-instructions.json`). Offered as an option in the import because AquaCalculator
    /// stores the values as entered.
    public static let salifertPpmToMgPerLiter = 1.023
}

/// Overview of an AquaCalculator copy for the import dialog.
public struct AquaCalculatorPreview: Codable, Sendable {
    enum CodingKeys: String, CodingKey { case tanks, salts, dosingProfiles, outdatedDosingProfiles }
    public struct Tank: Codable, Sendable {
        enum CodingKeys: String, CodingKey { case acalcId, name, volume, measurementCount, icpCount, first, last }
        /// Z_PK of the tank in AquaCalculator (used only during the import).
        public var acalcId: Int
        public var name: String
        public var volume: Double?
        /// All measurements of the tank, including the ICP analyses (`icpCount`).
        public var measurementCount: Int
        public var icpCount: Int
        /// First and last measurement (Unix time).
        public var first: Double?
        public var last: Double?
    }
    public var tanks: [Tank]
    public var salts: Int
    public var dosingProfiles: Int
    /// Of these, marked as outdated in AquaCalculator (old formula or label).
    public var outdatedDosingProfiles: Int
}

public enum ImportError: Error {
    case notAquaCalculator, tankNotFound, filesMissing, sessionExpired, busy
}
