import Foundation
import ReefCore

/// The ReefVista database (single source of data). All access goes through this actor.
///
/// Other programs (e.g. the wiki) may read the file with `sqlite3 -readonly`;
/// WAL mode allows this while the server is writing.
public actor Store {
    let db: SQLiteConnection
    /// Catalog of additives (`Server/Data/additives.json`, since 2026-11-28), loaded at start, not stored in the database.
    /// Deleted ones (setting `removedAdditiveIds`, since 2026-12-02) are left out of `additives`; the file stays the source.
    private var additiveCatalog: [Additive] = []
    private var removedAdditives: Set<String> = []
    /// In the language of the request (hint and remark, since 2026-12-02).
    /// Catalog additives without the deleted ones; pure chemicals cannot be deleted (since 2026-12-02), one deleted before stays.
    public var additives: [Additive] {
        additiveCatalog.filter { $0.isPureChemical || !removedAdditives.contains($0.id) }.map { $0.localized() }
    }
    public func setAdditives(_ list: [Additive]) throws {
        additiveCatalog = list
        removedAdditives = Set(try readSetting("removedAdditiveIds", as: [String].self) ?? [])
    }
    /// Salt catalog (`Server/Data/salts.json`) as read at start by `supplementSalts`, for restoring deleted catalog salts.
    var saltCatalog: [SaltProfile] = []
    /// Dosing systems of the catalog file (`Data/dosing-profiles.json`), for restoring deleted ones (since 2026-12-02).
    var dosingCatalog: [DosingProfile] = []
    /// Test instruction templates (`Data/test-instructions.json`) as read at start, for „↺ Template“ (since 2026-12-04).
    var testTemplates: [String: TestInstruction] = [:]
    public let pathname: String

    /// Schema version (PRAGMA user_version).
    static let version = 21

    /// - Parameter backupFolder: where the copy before a schema migration goes; default the folder `backups` next to the database.
    public init(pathname: String, backupFolder: String? = nil) throws {
        self.pathname = pathname
        let folder = (pathname as NSString).deletingLastPathComponent
        if !folder.isEmpty {
            try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        }
        db = try SQLiteConnection(pathname: pathname)
        // only for the owner (since 2026-12-04; -wal and -shm follow the database file): it holds all data and the password hash
        for suffix in ["", "-wal", "-shm"] { try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: pathname + suffix) }
        try db.exec("PRAGMA journal_mode = WAL; PRAGMA foreign_keys = ON;")
        // An existing database of an older schema is copied before it is migrated (since 2026-11-30): a failed or unwanted
        // migration can then be undone by hand, e.g. after a container update.
        let v = try db.query("PRAGMA user_version").first?["user_version"]?.int ?? 0
        if v > 0, v < Self.version {
            let target = backupFolder ?? Backup.defaultFolder(database: pathname)
            let file = try Backup.save(db, to: target, prefix: "reefvista-before-v\(Self.version)-", keep: Backup.keepBeforeMigration)
            FileHandle.standardError.write(Data("Database schema \(v) → \(Self.version), copy before the migration: \(file)\n".utf8))
        }
        try Self.migrate(db)
    }

    /// All migration steps in one transaction (since 2026-11-30): if one fails, the database stays at its old version
    /// instead of being left half migrated.
    static func migrate(_ db: SQLiteConnection) throws {
        // the version is read inside the transaction: of two processes starting on one database the second finds it migrated already
        try db.transaction {
            let v = try db.query("PRAGMA user_version").first?["user_version"]?.int ?? 0
            if v < version { try migrateSteps(db, from: v) }
        }
    }

    private static func migrateSteps(_ db: SQLiteConnection, from v: Int) throws {
        if v < 1 { try createSchema(db) }
        if v < 2 {
            // Version 2: display scale per value
            try db.exec("ALTER TABLE zielbereich ADD COLUMN skalaMin REAL; ALTER TABLE zielbereich ADD COLUMN skalaMax REAL;")
        }
        if v < 3 {
            // Version 3: Balling/dosing profiles from AquaCalculator (as JSON per profile)
            try db.exec("CREATE TABLE IF NOT EXISTS dosierprofil (id TEXT PRIMARY KEY, name TEXT NOT NULL, daten TEXT NOT NULL);")
        }
        if v < 4 {
            // Version 4: water test instructions
            try db.exec("CREATE TABLE IF NOT EXISTS messtest (id TEXT PRIMARY KEY, hersteller TEXT NOT NULL, name TEXT NOT NULL, daten TEXT NOT NULL);")
        }
        if v < 5 {
            // Version 5: ICP analyses (lab, date, all elements as JSON)
            try db.exec("CREATE TABLE IF NOT EXISTS icp (id TEXT PRIMARY KEY, labor TEXT NOT NULL, datum REAL NOT NULL, daten TEXT NOT NULL);")
        }
        if v < 6 {
            // Version 6: origin from AquaCalculator is in the note instead of only in the field `source`
            let h = AquaCalculator.legacyNoteHint
            try db.query("""
                UPDATE messung SET notiz = CASE WHEN notiz IS NULL OR notiz = '' THEN ? ELSE notiz || char(10) || ? END
                WHERE quelle = 'aquacalculator' AND (notiz IS NULL OR instr(notiz, ?) = 0)
                """, [.text(h), .text(h), .text(h)])
        }
        if v < 7 {
            // Version 7: login (users with password hash, sessions; only the hash of the token is stored)
            try db.exec("""
                CREATE TABLE IF NOT EXISTS benutzer (name TEXT PRIMARY KEY, hash TEXT NOT NULL, salz TEXT NOT NULL, runden INTEGER NOT NULL, geaendert REAL);
                CREATE TABLE IF NOT EXISTS sitzung (tokenHash TEXT PRIMARY KEY, benutzer TEXT NOT NULL, erstellt REAL NOT NULL, zuletzt REAL NOT NULL, geraet TEXT);
                """)
        }
        if v < 8 {
            // Version 8: additional values from home tests (JSON per measurement) and their settings
            try db.exec("""
                ALTER TABLE messung ADD COLUMN zusatz TEXT;
                CREATE TABLE IF NOT EXISTS zusatzwert (key TEXT PRIMARY KEY, aktiv INTEGER NOT NULL, reihenfolge INTEGER, min REAL, max REAL, skalaMin REAL, skalaMax REAL);
                """)
        }
        if v < 9 {
            // Version 9: fixed values can be switched on/off (NULL = on)
            try db.exec("ALTER TABLE zielbereich ADD COLUMN aktiv INTEGER;")
        }
        if v < 10 {
            // Version 10: English names for tables, columns, JSON fields and stored values
            try LegacyNames.migrateToVersion10(db)
        }
        if v < 11 {
            // Version 11: remove the origin line „Übernommen aus AquaCalculator“ from the notes again (it was always
            // appended as the last line); a note that consists only of it becomes empty (NULL)
            let h = AquaCalculator.legacyNoteHint
            try db.query("""
                UPDATE measurement SET note = NULLIF(CASE WHEN note = ? THEN '' ELSE replace(note, char(10) || ?, '') END, '')
                WHERE instr(note, ?) > 0
                """, [.text(h), .text(h), .text(h)])
        }
        if v < 12 {
            // Version 12: units of the ongoing dosing as ID ("Messlöffel" → "scoops", "Tropfen" → "drops", "Kapseln" → "capsules")
            if let raw = try db.query("SELECT value FROM setting WHERE key = 'app'").first?["value"]?.string,
               var json = try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any],
               let dosings = json["dosings"] as? [[String: Any]] {
                json["dosings"] = dosings.map { d -> [String: Any] in
                    var d = d
                    if let u = d["unit"] as? String { d["unit"] = DosingUnitWord.normalized(u) }
                    return d
                }
                let data = try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys])
                try db.query("UPDATE setting SET value = ? WHERE key = 'app'", [.text(String(decoding: data, as: UTF8.self))])
            }
        }
        if v < 13 {
            // Version 13: each salt has two data sets (manufacturer statements and measured values, JSON per set).
            // The previous values all came from AquaCalculator (measurement date unknown) → measured data set.
            let old = try db.query("SELECT * FROM salt")
            try db.exec("""
                CREATE TABLE salt_new (id TEXT PRIMARY KEY, name TEXT NOT NULL, manufacturer TEXT, measured TEXT,
                                       comment TEXT, isCustom INTEGER NOT NULL DEFAULT 0);
                """)
            for z in old {
                let custom = (z["isCustom"]?.int ?? 0) != 0
                let measured = SaltData(calcium: z["calcium"]?.double ?? 0, magnesium: z["magnesium"]?.double ?? 0,
                                        kh: z["kh"]?.double ?? 0, gramsPerLiter: z["gramsPerLiter"]?.double ?? 0,
                                        source: custom ? nil : SaltProfile.aquaCalculatorSource, saltFactor: z["saltFactor"]?.double)
                try db.query("INSERT INTO salt_new (id, name, measured, comment, isCustom) VALUES (?, ?, ?, ?, ?)",
                             [.text(z["id"]?.string ?? ""), .text(z["name"]?.string ?? ""), .text(try Self.json(measured)),
                              (z["comment"]?.string).sql, .integer(custom ? 1 : 0)])
            }
            try db.exec("DROP TABLE salt; ALTER TABLE salt_new RENAME TO salt;")
        }
        if v < 14 {
            // Version 14: several tanks. Measurements and ICP analyses belong to a tank; the tank-specific settings
            // (`AppSettings.tankKeys`) move from the settings document into the row of the tank. Everything so far
            // belongs to the first tank (Z_PK 1 in AquaCalculator if measurements came from there).
            // Written so that it can run again (tests set the version back on a newer database)
            try db.exec("""
                CREATE TABLE IF NOT EXISTS tank (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, sortOrder INTEGER NOT NULL DEFAULT 0,
                                                 settings TEXT NOT NULL, acalcTankId INTEGER UNIQUE);
                CREATE TABLE IF NOT EXISTS icp (id TEXT PRIMARY KEY, lab TEXT NOT NULL, date REAL NOT NULL, data TEXT NOT NULL);
                """)
            for table in ["measurement", "icp"] where try !db.query("PRAGMA table_info(\(table))").contains(where: { $0["name"]?.string == "tankId" }) {
                try db.exec("ALTER TABLE \(table) ADD COLUMN tankId INTEGER NOT NULL DEFAULT 1;")
            }
            try db.exec("CREATE INDEX IF NOT EXISTS measurement_tank_time ON measurement(tankId, time);")
            var json: [String: Any] = [:]
            if let raw = try db.query("SELECT value FROM setting WHERE key = 'app'").first?["value"]?.string {
                json = (try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any]) ?? [:]
            }
            let defaults = try Self.dictionary(AppSettings())
            var tankPart: [String: Any] = [:]
            for k in AppSettings.tankKeys { tankPart[k] = json[k] ?? defaults[k] }
            let name = (tankPart["tankName"] as? String) ?? T("tank.defaultName")
            let fromAquaCalculator = try db.query("SELECT count(*) AS n FROM measurement WHERE acalcId IS NOT NULL").first?["n"]?.int ?? 0
            try db.query("INSERT OR IGNORE INTO tank (id, name, sortOrder, settings, acalcTankId) VALUES (1, ?, 0, ?, ?)",
                         [.text(name), .text(try Self.jsonText(tankPart)), fromAquaCalculator > 0 ? .integer(1) : .null])
            if !json.isEmpty {
                for k in AppSettings.tankKeys { json.removeValue(forKey: k) }
                try db.query("UPDATE setting SET value = ? WHERE key = 'app'", [.text(try Self.jsonText(json))])
            }
        }
        if v < 15 {
            // Version 15: salt IDs no longer show AquaCalculator keys („acalc-905“, „eigen-<uuid>“) but come from the name
            // („red-sea-coral-pro“). The link to AquaCalculator (Z_PK) stays internal in `salt.acalcId` so that a later import
            // still finds the profile; references in the tanks (`defaultSalt`) and the list of deleted salts follow.
            if try !db.query("PRAGMA table_info(salt)").contains(where: { $0["name"]?.string == "acalcId" }) {
                try db.exec("ALTER TABLE salt ADD COLUMN acalcId INTEGER;")
            }
            try db.exec("CREATE UNIQUE INDEX IF NOT EXISTS salt_acalc ON salt(acalcId);")
            var renamed: [String: String] = [:]
            var taken = Set<String>()
            for z in try db.query("SELECT id, name FROM salt ORDER BY name COLLATE NOCASE, id") {
                guard let old = z["id"]?.string else { continue }
                let new = Self.uniqueSlug(z["name"]?.string ?? "", taken: taken)
                taken.insert(new)
                renamed[old] = new
            }
            for (old, new) in renamed {
                let acalc = old.hasPrefix("acalc-") ? Int(old.dropFirst(6)) : nil
                try db.query("UPDATE salt SET id = ?, acalcId = coalesce(acalcId, ?) WHERE id = ?", [.text(new), acalc.sql, .text(old)])
            }
            if try db.query("SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'tank'").first != nil {
                for t in try db.query("SELECT id, settings FROM tank") {
                    guard let raw = t["settings"]?.string,
                          var json = try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any],
                          let salt = json["defaultSalt"] as? String, let new = renamed[salt] else { continue }
                    json["defaultSalt"] = new
                    try db.query("UPDATE tank SET settings = ? WHERE id = ?", [.text(try Self.jsonText(json)), t["id"] ?? .null])
                }
            }
            // Deleted AquaCalculator salts: Z_PK numbers instead of „acalc-…“
            if let raw = try db.query("SELECT value FROM setting WHERE key = 'removedSalts'").first?["value"]?.string,
               let list = try? JSONDecoder().decode([String].self, from: Data(raw.utf8)) {
                let numbers = list.compactMap { $0.hasPrefix("acalc-") ? Int($0.dropFirst(6)) : Int($0) }.sorted()
                try db.query("UPDATE setting SET value = ? WHERE key = 'removedSalts'",
                             [.text(String(decoding: try JSONEncoder().encode(numbers), as: UTF8.self))])
            }
        }
        if v < 16 {
            // Version 16: dosing profile IDs from the name instead of „acalc-b<Z_PK>“; the link to AquaCalculator stays internal
            // in `dosingProfile.acalcId` (a later import finds the profile there).
            try db.exec("CREATE TABLE IF NOT EXISTS dosingProfile (id TEXT PRIMARY KEY, name TEXT NOT NULL, data TEXT NOT NULL);")
            if try !db.query("PRAGMA table_info(dosingProfile)").contains(where: { $0["name"]?.string == "acalcId" }) {
                try db.exec("ALTER TABLE dosingProfile ADD COLUMN acalcId INTEGER;")
            }
            try db.exec("CREATE UNIQUE INDEX IF NOT EXISTS dosingProfile_acalc ON dosingProfile(acalcId);")
            var taken = Set(DosingAgent.allCases.map(\.rawValue))
            for z in try db.query("SELECT id, name, data FROM dosingProfile ORDER BY name COLLATE NOCASE, id") {
                guard let old = z["id"]?.string, let raw = z["data"]?.string,
                      var json = try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any] else { continue }
                let new = Self.uniqueSlug(z["name"]?.string ?? "", taken: taken)
                taken.insert(new)
                json["id"] = new
                let acalc = Self.acalcNumber(old, prefix: "acalc-b")
                try db.query("UPDATE dosingProfile SET id = ?, data = ?, acalcId = coalesce(acalcId, ?) WHERE id = ?",
                             [.text(new), .text(try Self.jsonText(json)), acalc.sql, .text(old)])
            }
        }
        if v < 17 {
            // Version 17: copper and iron in µg/l like the ICP analyses instead of mg/l (× 1000): stored values, target range and
            // scale (the old default scale 0–0.1 mg/l becomes the new default), test instructions read in mg/l (`inputFactor`).
            let keys = AdditionalParameters.microgramsSinceVersion17
            func micro(_ x: Double) -> Double { (x * 1000 * 1e6).rounded() / 1e6 }
            for z in try db.query("SELECT id, additional FROM measurement WHERE additional IS NOT NULL") {
                guard let id = z["id"]?.int, let raw = z["additional"]?.string,
                      var json = try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any],
                      keys.contains(where: { json[$0] != nil }) else { continue }
                for k in keys { if let x = (json[k] as? NSNumber)?.doubleValue { json[k] = micro(x) } }
                try db.query("UPDATE measurement SET additional = ? WHERE id = ?", [.text(try Self.jsonText(json)), .integer(Int64(id))])
            }
            for k in keys {
                try db.query("""
                    UPDATE additionalParameter SET min = min * 1000, max = max * 1000,
                    scaleMin = CASE WHEN scaleMin = 0 AND scaleMax = 0.1 THEN NULL ELSE scaleMin * 1000 END,
                    scaleMax = CASE WHEN scaleMin = 0 AND scaleMax = 0.1 THEN NULL ELSE scaleMax * 1000 END WHERE key = ?
                    """, [.text(k)])
            }
            let hasInstructions = try !db.query("SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'testInstruction'").isEmpty
            for z in hasInstructions ? try db.query("SELECT id, data FROM testInstruction") : [] {
                guard let id = z["id"]?.string, let raw = z["data"]?.string,
                      var json = try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any],
                      let parameter = json["parameter"] as? String, keys.contains(parameter) else { continue }
                if let f = (json["inputFactor"] as? NSNumber)?.doubleValue { json["inputFactor"] = micro(f) }
                else { json["inputUnit"] = json["inputUnit"] ?? "mg/l"; json["inputFactor"] = 1000 }
                try db.query("UPDATE testInstruction SET data = ? WHERE id = ?", [.text(try Self.jsonText(json)), .text(id)])
            }
        }
        if v < 18 {
            // Version 18: total phosphate (P × 3.066, with organic phosphate) is not the phosphate of the home tests. Measurements
            // linked to an ICP analysis that took it over as phosphate (AquaCalculator stored it so) lose it; the analysis keeps it.
            let hasICP = try !db.query("SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'icp'").isEmpty
            for z in hasICP ? try db.query("SELECT data FROM icp") : [] {
                guard let raw = z["data"]?.string, let a = try? JSONDecoder().decode(ICPAnalysis.self, from: Data(raw.utf8)),
                      let mid = a.measurementId,
                      let p = try db.query("SELECT phosphate FROM measurement WHERE id = ?", [.integer(Int64(mid))]).first?["phosphate"]?.double,
                      a.isTotalPhosphate(p) else { continue }
                try db.query("UPDATE measurement SET phosphate = NULL WHERE id = ?", [.integer(Int64(mid))])
            }
        }
        if v < 19 {
            // Version 19 (2026-12-06): the language of a salt's comment and its versions in other languages (JSON {language, translations})
            if try !db.query("PRAGMA table_info(salt)").contains(where: { $0["name"]?.string == "commentVersions" }) {
                try db.exec("ALTER TABLE salt ADD COLUMN commentVersions TEXT")
            }
        }
        if v < 20 {
            // Version 20 (2026-12-08): an imported ICP analysis stands in the measurement list itself; a link to a measurement
            // only serves the comparison home test ↔ lab. Measurements earlier imports created or turned into ICP measurements
            // (copies of the lab values, also from AquaCalculator) are deleted; one with values of its own becomes an own
            // measurement again (origin lines out of the note) and stays linked. Values overwritten back then cannot be restored.
            let hasICP = try !db.query("SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'icp'").isEmpty
            let enc = JSONEncoder()
            for z in hasICP ? try db.query("SELECT id, data FROM icp") : [] {
                guard let id = z["id"]?.string, let raw = z["data"]?.string,
                      var a = try? JSONDecoder().decode(ICPAnalysis.self, from: Data(raw.utf8)), let mid = a.measurementId else { continue }
                let row = try db.query("SELECT * FROM measurement WHERE id = ?", [.integer(Int64(mid))]).first
                let m = row.map(Self.measurement)
                a.measurementGenerated = nil
                // a link set by hand (since 2026-12-08) stays as it is; any other link came from an import or AquaCalculator,
                // whatever source the row has (AquaCalculator rows never re-imported by link still say „aquacalculator“)
                if let m, a.measurementLinkedByHand != true {
                    if a.isLabCopy(m) {
                        try db.query("DELETE FROM measurement WHERE id = ?", [.integer(Int64(mid))])
                        a.measurementId = nil
                        a.measurementLinkedByHand = nil
                    } else {
                        let own = ICPAnalysis.ownAgain(m, lab: a.lab)
                        try db.query("UPDATE measurement SET source = ?, note = ? WHERE id = ?", [own.source.sql, own.note.sql, .integer(Int64(mid))])
                        a.measurementLinkedByHand = true
                    }
                } else if m == nil {
                    a.measurementId = nil
                    a.measurementLinkedByHand = nil
                } else {
                    a.measurementLinkedByHand = true
                }
                try db.query("UPDATE icp SET data = ? WHERE id = ?", [.text(String(decoding: try enc.encode(a), as: UTF8.self)), .text(id)])
            }
        }
        if v < 21 {
            // Version 21 (2026-12-08): ATI analyses imported by share link point to the page in the ATI account (…/view/<analysis ID>)
            // instead of the share link, which the user can delete at ATI
            let hasICP = try !db.query("SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'icp'").isEmpty
            let enc = JSONEncoder()
            for z in hasICP ? try db.query("SELECT id, data FROM icp WHERE lab = 'ATI'") : [] {
                guard let id = z["id"]?.string, let raw = z["data"]?.string,
                      var a = try? JSONDecoder().decode(ICPAnalysis.self, from: Data(raw.utf8)),
                      a.link?.hasPrefix("https://\(ICPImport.Lab.ati.rawValue)/share/") == true,
                      let account = a.analysisNumber.flatMap(ICPImport.atiAccountLink) else { continue }
                a.link = account
                try db.query("UPDATE icp SET data = ? WHERE id = ?", [.text(String(decoding: try enc.encode(a), as: UTF8.self)), .text(id)])
            }
        }
        try db.exec("PRAGMA user_version = \(version)")
    }

    static func createSchema(_ db: SQLiteConnection) throws {
        // Schema of version 1 with the original (German) names; version 10 renames them.
        let cols = ["calcium", "magnesium", "kh", "kalium", "nitrat", "phosphat", "temperatur", "dichte", "relativeDichte", "salinitaet", "ph"]
            .map { "\($0) REAL" }.joined(separator: ", ")
        try db.exec("""
            CREATE TABLE IF NOT EXISTS messung (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                zeit REAL NOT NULL,
                \(cols),
                notiz TEXT,
                quelle TEXT,
                acalcId INTEGER UNIQUE
            );
            CREATE INDEX IF NOT EXISTS messung_zeit ON messung(zeit);
            CREATE TABLE IF NOT EXISTS zielbereich (wert TEXT PRIMARY KEY, min REAL, max REAL);
            CREATE TABLE IF NOT EXISTS salz (
                id TEXT PRIMARY KEY,
                name TEXT NOT NULL,
                calcium REAL NOT NULL,
                magnesium REAL NOT NULL,
                kh REAL NOT NULL,
                grammJeLiter REAL NOT NULL,
                salzfaktor REAL,
                kommentar TEXT,
                eigenes INTEGER NOT NULL DEFAULT 0
            );
            CREATE TABLE IF NOT EXISTS einstellung (schluessel TEXT PRIMARY KEY, wert TEXT NOT NULL);
            """)
    }

    // MARK: Measurements

    static func measurement(_ z: [String: SQLValue]) -> MeasurementRecord {
        var m = MeasurementRecord(id: z["id"]?.int, time: z["time"]?.double ?? 0)
        m.tankId = z["tankId"]?.int
        for w in WaterParameter.allCases { m[w] = z[w.rawValue]?.double }
        m.note = z["note"]?.string
        m.source = z["source"]?.string
        m.acalcId = z["acalcId"]?.int
        m.additional = z["additional"]?.string.flatMap { try? JSONDecoder().decode([String: Double].self, from: Data($0.utf8)) }
        if m.salinity == nil { m.salinityCalculated = m.salinityEffective }
        return m
    }

    /// Measurements of tank `tank` (all tanks for `nil`), newest first; optionally only from `since` (Unix time).
    public func measurements(tank: Int?, since: Double? = nil, limit: Int? = nil) throws -> [MeasurementRecord] {
        var sql = "SELECT * FROM measurement"
        var conditions: [String] = []
        var p: [SQLValue] = []
        if let tank { conditions.append("tankId = ?"); p.append(.integer(Int64(tank))) }
        if let since { conditions.append("time >= ?"); p.append(.real(since)) }
        if !conditions.isEmpty { sql += " WHERE " + conditions.joined(separator: " AND ") }
        sql += " ORDER BY time DESC"
        if let limit { sql += " LIMIT ?"; p.append(.integer(Int64(limit))) }
        return try db.query(sql, p).map(Self.measurement)
    }

    public func measurement(id: Int) throws -> MeasurementRecord? {
        try db.query("SELECT * FROM measurement WHERE id = ?", [.integer(Int64(id))]).first.map(Self.measurement)
    }

    private func valueBindings(_ m: MeasurementRecord) -> [SQLValue] {
        let additional: String? = (m.additional?.isEmpty ?? true) ? nil
            : (try? JSONEncoder().encode(m.additional)).map { String(decoding: $0, as: UTF8.self) }
        return [.real(m.time)] + WaterParameter.allCases.map { m[$0].sql } + [m.note.sql, m.source.sql, m.acalcId.sql, additional.sql,
                                                                              m.tankId.sql]
    }

    private static let columnList = (["time"] + WaterParameter.allCases.map(\.rawValue) + ["note", "source", "acalcId", "additional", "tankId"])

    /// Creates a measurement in tank `m.tankId` (the first tank if missing or unknown).
    @discardableResult
    public func createMeasurement(_ m: MeasurementRecord) throws -> MeasurementRecord {
        var m = m
        m.tankId = try tankId(m.tankId)
        let s = Self.columnList
        try db.query("INSERT INTO measurement (\(s.joined(separator: ","))) VALUES (\(s.map { _ in "?" }.joined(separator: ",")))",
                       valueBindings(m))
        return try measurement(id: db.lastID)!
    }

    /// Changes the values of a measurement; its tank and AquaCalculator ID stay.
    public func updateMeasurement(id: Int, _ m: MeasurementRecord) throws -> MeasurementRecord? {
        var new = m
        let old = try measurement(id: id)
        new.acalcId = old?.acalcId
        new.tankId = old?.tankId
        let s = Self.columnList
        try db.query("UPDATE measurement SET \(s.map { "\($0) = ?" }.joined(separator: ",")) WHERE id = ?",
                       valueBindings(new) + [.integer(Int64(id))])
        return try measurement(id: id)
    }

    public func deleteMeasurement(id: Int) throws -> Bool {
        try db.query("DELETE FROM measurement WHERE id = ?", [.integer(Int64(id))])
        let deleted = db.changed > 0
        // An analysis linked to it keeps no link to a measurement that is gone
        for var a in try icpAnalyses() where a.measurementId == id {
            a.measurementId = nil
            a.measurementGenerated = nil
            a.measurementLinkedByHand = nil
            try saveICP(a)
        }
        return deleted
    }

    // MARK: Target ranges

    public func targetRanges() throws -> [TargetRange] {
        let saved = Dictionary(uniqueKeysWithValues: try db.query("SELECT * FROM targetRange").compactMap { z -> (String, [String: SQLValue])? in
            guard let w = z["parameter"]?.string else { return nil }
            return (w, z)
        })
        return WaterParameter.allCases.map { w in
            var z = TargetRange(parameter: w, min: w.targetDefault?.min, max: w.targetDefault?.max)
            if let g = saved[w.rawValue] {
                z.min = g["min"]?.double
                z.max = g["max"]?.double
                z.active = g["active"]?.int.map { $0 != 0 }
            }
            // Scale: stored value, otherwise default (per limit individually)
            z.scaleMin = saved[w.rawValue]?["scaleMin"]?.double ?? w.scaleDefault?.min
            z.scaleMax = saved[w.rawValue]?["scaleMax"]?.double ?? w.scaleDefault?.max
            z.defaults = RangeDefaults(min: w.targetDefault?.min, max: w.targetDefault?.max, scaleMin: w.scaleDefault?.min, scaleMax: w.scaleDefault?.max)
            return z
        }
    }

    public func setTargetRange(_ z: TargetRange) throws {
        try db.query("INSERT OR REPLACE INTO targetRange (parameter, min, max, scaleMin, scaleMax, active) VALUES (?, ?, ?, ?, ?, ?)",
                       [.text(z.parameter.rawValue), z.min.sql, z.max.sql, z.scaleMin.sql, z.scaleMax.sql,
                        z.active == false ? .integer(0) : .null])
    }

    // MARK: Salts

    static func json(_ d: some Encodable) throws -> String {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        return String(decoding: try enc.encode(d), as: UTF8.self)
    }

    static func saltData(_ v: SQLValue?) -> SaltData? {
        guard let t = v?.string else { return nil }
        return try? JSONDecoder().decode(SaltData.self, from: Data(t.utf8))
    }

    static func salt(_ z: [String: SQLValue]) -> SaltProfile {
        var s = SaltProfile(id: z["id"]?.string ?? "", name: z["name"]?.string ?? "",
                            manufacturer: saltData(z["manufacturer"]), measured: saltData(z["measured"]),
                            comment: z["comment"]?.string, isCustom: (z["isCustom"]?.int ?? 0) != 0)
        if let v = z["commentVersions"]?.string.flatMap({ try? JSONDecoder().decode(CommentVersions.self, from: Data($0.utf8)) }) {
            s.commentLanguage = v.language; s.commentTranslations = v.translations
        }
        return s
    }

    /// Language and versions of a salt's comment as stored in the column `commentVersions` (since 2026-12-06); `nil` = none.
    struct CommentVersions: Codable {
        var language: String?
        var translations: [String: String]?
        init?(_ s: SaltProfile) {
            guard s.commentLanguage != nil || s.commentTranslations != nil else { return nil }
            language = s.commentLanguage; translations = s.commentTranslations
        }
    }

    /// All salts, catalog texts in the language of the request (`SaltProfile.localized(catalog:)`); for serving only, never saved back.
    public func salts() throws -> [SaltProfile] {
        let catalog = Dictionary(saltCatalog.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return try db.query("SELECT * FROM salt ORDER BY name COLLATE NOCASE").map(Self.salt).map { Self.served($0, catalog: catalog[$0.id]) }
    }

    /// A salt as the API serves it: catalog texts in the language of the request, `catalog` set for a salt of the catalog.
    static func served(_ s: SaltProfile, catalog: SaltProfile?) -> SaltProfile {
        var r = s.localized(catalog: catalog)
        r.catalog = isLocked(s, catalog: catalog) ? true : nil
        return r
    }

    /// The manufacturer statements of a catalog salt are the catalog's (since 2026-12-04): only an own salt has its own.
    static func isLocked(_ s: SaltProfile, catalog: SaltProfile?) -> Bool { !s.isCustom && catalog?.manufacturer != nil }

    /// The catalog entry of a salt (with its translations), nil for own salts.
    public func catalogSalt(id: String) -> SaltProfile? { saltCatalog.first { $0.id == id } }

    public func salt(id: String) throws -> SaltProfile? {
        try db.query("SELECT * FROM salt WHERE id = ?", [.text(id)]).first.map(Self.salt)
    }

    /// Saves a salt profile; the internal link to AquaCalculator (`acalcId`) stays as it is.
    public func saveSalt(_ s: SaltProfile, acalcId: Int? = nil) throws {
        try db.query("""
            INSERT INTO salt (id, name, manufacturer, measured, comment, commentVersions, isCustom, acalcId) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET name = excluded.name, manufacturer = excluded.manufacturer, measured = excluded.measured,
                comment = excluded.comment, commentVersions = excluded.commentVersions, isCustom = excluded.isCustom,
                acalcId = coalesce(excluded.acalcId, salt.acalcId)
            """, [.text(s.id), .text(s.name), try s.manufacturer.map(Self.json).sql, try s.measured.map(Self.json).sql,
                  s.comment.sql, try CommentVersions(s).map(Self.json).sql, .integer(s.isCustom ? 1 : 0), acalcId.sql])
    }

    /// ID for a new salt profile from its name: lower case, umlauts written out, other characters as „-“
    /// (e.g. „Red Sea - Coral Pro“ → „red-sea-coral-pro“); with a number if the ID is taken.
    public func newSaltId(_ name: String) throws -> String {
        let taken = Set(try db.query("SELECT id FROM salt").compactMap { $0["id"]?.string })
        return Self.uniqueSlug(name, taken: taken)
    }

    static func uniqueSlug(_ name: String, taken: Set<String>) -> String {
        var t = name.lowercased()
        for (a, b) in [("ä", "ae"), ("ö", "oe"), ("ü", "ue"), ("ß", "ss"), ("+", " plus ")] { t = t.replacingOccurrences(of: a, with: b) }
        t = t.folding(options: .diacriticInsensitive, locale: Locale(identifier: "en"))
        let base = t.split(whereSeparator: { !($0.isASCII && ($0.isLetter || $0.isNumber)) }).joined(separator: "-")
        let slug = base.isEmpty ? "salt" : base
        var candidate = slug, n = 2
        while taken.contains(candidate) { candidate = "\(slug)-\(n)"; n += 1 }
        return candidate
    }

    /// Deletes a salt profile. Profiles from AquaCalculator are remembered by their Z_PK (setting `removedSalts`) so that a
    /// later import does not bring them back.
    public func deleteSalt(id: String) throws -> Bool {
        let acalc = try db.query("SELECT acalcId FROM salt WHERE id = ?", [.text(id)]).first?["acalcId"]?.int
        try db.query("DELETE FROM salt WHERE id = ?", [.text(id)])
        let deleted = db.changed > 0
        if deleted {
            // The salt catalog does not bring it back either (`supplementSalts`)
            var ids = try removedSaltIds()
            ids.insert(id)
            try db.query("INSERT OR REPLACE INTO setting (key, value) VALUES ('removedSaltIds', ?)",
                         [.text(String(decoding: try JSONEncoder().encode(ids.sorted()), as: UTF8.self))])
        }
        if deleted, let acalc {
            var removed = try removedSalts()
            removed.insert(acalc)
            let text = String(decoding: try JSONEncoder().encode(removed.sorted()), as: UTF8.self)
            try db.query("INSERT OR REPLACE INTO setting (key, value) VALUES ('removedSalts', ?)", [.text(text)])
        }
        return deleted
    }

    /// IDs of deleted salt profiles (any origin).
    func removedSaltIds() throws -> Set<String> {
        guard let t = try db.query("SELECT value FROM setting WHERE key = 'removedSaltIds'").first?["value"]?.string else { return [] }
        return Set(try JSONDecoder().decode([String].self, from: Data(t.utf8)))   // unreadable: an error instead of an empty list that the next save would write over it (code review 27)
    }

    /// Supplements the salt catalog (`Data/salts.json`: name and manufacturer statements only, no AquaCalculator data):
    /// new IDs are created unless the salt was deleted; an existing salt only gets the catalog's manufacturer statements if
    /// it has none (everything entered in the app stays).
    /// A salt that was in the previous catalog and is missing from this one (no longer sold) stays in the database as an own
    /// salt (`orphaned`, since 2026-12-02); the IDs of the previous catalog are kept in the setting `catalogSaltIds`, so an
    /// empty or missing catalog file never turns every salt into an own one.
    @discardableResult
    public func supplementSalts(_ catalog: [SaltProfile]) throws -> (new: Int, updated: Int, orphaned: Int) {
        try db.transaction { try addSalts(catalog) }
    }
    private func addSalts(_ catalog: [SaltProfile]) throws -> (new: Int, updated: Int, orphaned: Int) {
        saltCatalog = catalog.filter { !$0.id.isEmpty }
        let removed = try removedSaltIds()
        // Before 2026-12-04 manufacturer statements could be edited: such a salt becomes an own salt once, keeping its values
        let firstLock = try readSetting("saltManufacturerLocked", as: Bool.self) != true
        var new = 0, updated = 0, orphaned = 0
        for c in saltCatalog where !removed.contains(c.id) {
            if var old = try salt(id: c.id) {
                // the catalog's manufacturer statements: corrections of the catalog reach every installation
                guard !old.isCustom, let m = c.manufacturer, old.manufacturer != m else { continue }
                if firstLock, old.manufacturer != nil { old.isCustom = true } else { old.manufacturer = m }
                try saveSalt(old)
                updated += 1
            } else {
                try saveSalt(Self.fromCatalog(c))
                new += 1
            }
        }
        guard !saltCatalog.isEmpty else { return (new, updated, orphaned) }
        if firstLock { try saveSetting("saltManufacturerLocked", true) }
        let ids = Set(saltCatalog.map(\.id))
        for id in (try readSetting("catalogSaltIds", as: [String].self) ?? []) where !ids.contains(id) {
            guard var s = try salt(id: id), !s.isCustom else { continue }
            s.isCustom = true
            try saveSalt(s)
            orphaned += 1
        }
        try saveSetting("catalogSaltIds", ids.sorted())
        return (new, updated, orphaned)
    }

    /// A catalog salt as it is created in the database: manufacturer statements only.
    static func fromCatalog(_ c: SaltProfile) -> SaltProfile {
        var s = c
        s.measured = nil
        s.isCustom = false
        return s
    }

    /// Deleted salts of the current catalog that can be restored (sorted by name). A deleted salt that is no longer in the
    /// catalog, or whose ID a new salt took meanwhile, is not offered.
    public func restorableSalts() throws -> [SaltProfile] {
        let removed = try removedSaltIds()
        let taken = Set(try db.query("SELECT id FROM salt").compactMap { $0["id"]?.string })
        return saltCatalog.filter { removed.contains($0.id) && !taken.contains($0.id) }.map(Self.fromCatalog)
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Brings a deleted catalog salt back with the catalog's manufacturer statements (values measured earlier are gone).
    /// Returns nil if the salt cannot be restored (see `restorableSalts`).
    public func restoreSalt(id: String) throws -> SaltProfile? {
        guard let s = try restorableSalts().first(where: { $0.id == id }) else { return nil }
        try db.transaction {
            try saveSalt(s)
            try saveSetting("removedSaltIds", (try removedSaltIds()).subtracting([id]).sorted())
        }
        return s
    }

    /// Z_PK in AquaCalculator of deleted salt profiles.
    func removedSalts() throws -> Set<Int> {
        guard let t = try db.query("SELECT value FROM setting WHERE key = 'removedSalts'").first?["value"]?.string else { return [] }
        return Set(try JSONDecoder().decode([Int].self, from: Data(t.utf8)))   // unreadable: an error instead of an empty list that the next save would write over it (code review 27)
    }

    /// Z_PK of a salt in a seed: seeds from the importer carry „acalc-<Z_PK>“ as ID (transfer format only).
    static func seedAcalcId(_ s: SaltProfile) -> Int? { acalcNumber(s.id, prefix: "acalc-") }

    // MARK: Settings

    /// Settings as seen from tank `tank`: the shared fields from the settings document, the tank fields
    /// (`AppSettings.tankKeys`) from the row of the tank.
    public func settings(tank: Int? = nil) throws -> AppSettings {
        var json: [String: Any] = [:]
        if let t = try db.query("SELECT value FROM setting WHERE key = 'app'").first?["value"]?.string {
            json = (try JSONSerialization.jsonObject(with: Data(t.utf8)) as? [String: Any]) ?? [:]
        }
        for k in AppSettings.tankKeys { json.removeValue(forKey: k) }
        let row = try db.query("SELECT name, settings FROM tank WHERE id = ?", [.integer(Int64(try tankId(tank)))]).first
        if let t = row?["settings"]?.string, let own = try JSONSerialization.jsonObject(with: Data(t.utf8)) as? [String: Any] {
            for k in AppSettings.tankKeys { if let v = own[k] { json[k] = v } }
        }
        if let name = row?["name"]?.string { json["tankName"] = name }
        return try JSONDecoder().decode(AppSettings.self, from: try JSONSerialization.data(withJSONObject: json))
    }

    /// Stores the shared fields in the settings document and the tank fields in the row of tank `tank`.
    public func setSettings(_ e: AppSettings, tank: Int? = nil) throws {
        var e = e
        e.limitNames()
        let id = try tankId(tank)
        var shared = try Self.dictionary(e)
        var own: [String: Any] = [:]
        for k in AppSettings.tankKeys { own[k] = shared.removeValue(forKey: k) }
        let sharedText = try Self.jsonText(shared), ownText = try Self.jsonText(own)
        try db.transaction {
            try db.query("INSERT OR REPLACE INTO setting (key, value) VALUES ('app', ?)", [.text(sharedText)])
            try db.query("UPDATE tank SET name = ?, settings = ? WHERE id = ?",
                         [.text(e.tankName), .text(ownText), .integer(Int64(id))])
        }
    }

    static func dictionary<E: Encodable>(_ value: E) throws -> [String: Any] {
        (try JSONSerialization.jsonObject(with: try JSONEncoder().encode(value)) as? [String: Any]) ?? [:]
    }

    static func jsonText(_ json: [String: Any]) throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys]), as: UTF8.self)
    }

    // MARK: Tanks

    /// The tank `requested` if it exists, otherwise the first tank (lowest sort order).
    public func tankId(_ requested: Int?) throws -> Int {
        if let requested, try db.query("SELECT id FROM tank WHERE id = ?", [.integer(Int64(requested))]).first != nil { return requested }
        return try defaultTankId()
    }

    public func tankExists(_ id: Int) throws -> Bool {
        try db.query("SELECT id FROM tank WHERE id = ?", [.integer(Int64(id))]).first != nil
    }

    func defaultTankId() throws -> Int {
        // the first tank in use: a dissolved one is read-only and only the default when there is no other (code review 2026-12-24)
        let ids = try db.query("SELECT id FROM tank ORDER BY sortOrder, id").compactMap { $0["id"]?.int }
        return try ids.first { try !tankDissolved($0) } ?? ids.first ?? 1
    }

    public func tanks() throws -> [Tank] {
        try db.query("""
            SELECT t.id, t.name, t.sortOrder, t.settings,
                   (SELECT count(*) FROM measurement m WHERE m.tankId = t.id) AS measurementCount,
                   (SELECT count(*) FROM icp i WHERE i.tankId = t.id) AS icpCount
            FROM tank t ORDER BY t.sortOrder, t.id
            """).map { z in
            let own = z["settings"]?.string.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
            return Tank(id: z["id"]?.int ?? 0, name: z["name"]?.string ?? "", sortOrder: z["sortOrder"]?.int ?? 0,
                        volume: own?["volume"] as? Double ?? 0, measurementCount: z["measurementCount"]?.int ?? 0,
                        icpCount: z["icpCount"]?.int ?? 0, dissolvedOn: own?["dissolvedOn"] as? String)
        }
        // dissolved tanks after the ones in use (since 2026-12-11), otherwise in their order
        .enumerated().sorted { ($0.element.dissolvedOn != nil ? 1 : 0, $0.offset) < ($1.element.dissolvedOn != nil ? 1 : 0, $1.offset) }.map(\.element)
    }

    /// The tank was dissolved (since 2026-12-11): it is read-only until it is in use again.
    public func tankDissolved(_ id: Int) throws -> Bool {
        // only this tank's settings, not the whole list with its counts (every write asks)
        guard let json = try db.query("SELECT settings FROM tank WHERE id = ?", [.integer(Int64(id))]).first?["settings"]?.string,
              let own = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any] else { return false }
        return own["dissolvedOn"] is String
    }

    /// Tank of an ICP analysis (nil when there is none with this ID).
    public func icpTankId(_ id: String) throws -> Int? {
        try db.query("SELECT tankId FROM icp WHERE id = ?", [.text(id)]).first?["tankId"]?.int
    }

    /// Creates a tank with the given settings (the tank fields of `e` are used) and returns its ID.
    @discardableResult
    public func createTank(_ e: AppSettings, acalcTankId: Int? = nil) throws -> Int {
        var e = e
        e.limitNames()   // also tank names from an imported file
        var own: [String: Any] = [:]
        let all = try Self.dictionary(e)
        for k in AppSettings.tankKeys { own[k] = all[k] }
        let order = (try db.query("SELECT max(sortOrder) AS m FROM tank").first?["m"]?.int ?? -1) + 1
        try db.query("INSERT INTO tank (name, sortOrder, settings, acalcTankId) VALUES (?, ?, ?, ?)",
                     [.text(e.tankName), .integer(Int64(order)), .text(try Self.jsonText(own)), acalcTankId.sql])
        return db.lastID
    }

    /// Deletes a tank with its measurements and ICP analyses; the last tank cannot be deleted.
    public func deleteTank(id: Int) throws -> Bool {
        guard try tanks().count > 1 else { throw TankError.lastTank }
        return try db.transaction {
            try db.query("DELETE FROM measurement WHERE tankId = ?", [.integer(Int64(id))])
            try db.query("DELETE FROM icp WHERE tankId = ?", [.integer(Int64(id))])
            try db.query("DELETE FROM tank WHERE id = ?", [.integer(Int64(id))])
            return db.changed > 0
        }
    }

    public enum TankError: Error { case lastTank }

    /// Tank of a seed: via its AquaCalculator ID, then by name; otherwise a new tank with the seed's name and volume.
    func seedTank(_ seed: Seed, into chosen: Int? = nil) throws -> Int {
        // Tank chosen in the import dialog: link it to the AquaCalculator tank unless another tank already is. A tank that
        // is still empty and has the default name (new installation) takes the AquaCalculator name and, if its volume was
        // not set yet, the AquaCalculator volume.
        if let chosen, let info = try tanks().first(where: { $0.id == chosen }) {
            if let a = seed.tankAcalcId, try db.query("SELECT id FROM tank WHERE acalcTankId = ?", [.integer(Int64(a))]).first == nil {
                try db.query("UPDATE tank SET acalcTankId = ? WHERE id = ?", [.integer(Int64(a)), .integer(Int64(chosen))])
            }
            var e = try settings(tank: chosen)
            if info.measurementCount == 0, info.icpCount == 0, AppSettings.isDefaultName(e.tankName), !seed.tankName.isEmpty {
                e.tankName = seed.tankName
                if let v = seed.tankVolume, e.volumeCalculated, e.tankParts.count == 1, e.tankParts[0].volume == 100,
                   !e.tankParts[0].fromDimensions, AppSettings.isDefaultName(e.tankParts[0].name, part: true) {
                    e.tankParts = [TankPart.defaultPart(volume: v)]
                    e.reconcile()
                }
                var own: [String: Any] = [:]
                let fields = try Self.dictionary(e)
                for k in AppSettings.tankKeys { own[k] = fields[k] }
                try db.query("UPDATE tank SET name = ?, settings = ? WHERE id = ?",
                             [.text(e.tankName), .text(try Self.jsonText(own)), .integer(Int64(chosen))])
            }
            return chosen
        }
        if let a = seed.tankAcalcId,
           let id = try db.query("SELECT id FROM tank WHERE acalcTankId = ?", [.integer(Int64(a))]).first?["id"]?.int { return id }
        if let id = try db.query("SELECT id FROM tank WHERE name = ? COLLATE NOCASE", [.text(seed.tankName)]).first?["id"]?.int {
            if let a = seed.tankAcalcId {
                try db.query("UPDATE tank SET acalcTankId = ? WHERE id = ? AND acalcTankId IS NULL", [.integer(Int64(a)), .integer(Int64(id))])
            }
            return id
        }
        // A new installation has one tank that was never used: the first import fills it (name, AquaCalculator link and,
        // if the tank still has the untouched default volume, the volume) instead of adding a second tank.
        let all = try tanks()
        if all.count == 1, let only = all.first, only.measurementCount == 0, only.icpCount == 0,
           try db.query("SELECT acalcTankId FROM tank WHERE id = ?", [.integer(Int64(only.id))]).first?["acalcTankId"]?.int == nil {
            var e = try settings(tank: only.id)
            e.tankName = seed.tankName
            if let v = seed.tankVolume, e.volumeCalculated, e.tankParts.count == 1, e.tankParts[0].volume == 100,
               !e.tankParts[0].fromDimensions, AppSettings.isDefaultName(e.tankParts[0].name, part: true) {
                e.tankParts = [TankPart.defaultPart(volume: v)]
                e.reconcile()
            }
            var own: [String: Any] = [:]
            let fields = try Self.dictionary(e)
            for k in AppSettings.tankKeys { own[k] = fields[k] }
            try db.query("UPDATE tank SET name = ?, settings = ?, acalcTankId = ? WHERE id = ?",
                         [.text(e.tankName), .text(try Self.jsonText(own)), seed.tankAcalcId.sql, .integer(Int64(only.id))])
            return only.id
        }
        var e = AppSettings.newTank(name: seed.tankName, volume: seed.tankVolume ?? 100, template: try settings())
        e.tankName = seed.tankName
        return try createTank(e, acalcTankId: seed.tankAcalcId)
    }

    // MARK: Apply seed

    public struct SeedResult: Codable, Sendable {
    enum CodingKeys: String, CodingKey { case newMeasurements, measurementsUpdated, salts, dosingProfiles, icp, measurementsSkipped, tankId }
        public var newMeasurements: Int
        public var measurementsUpdated: Int
        public var salts: Int
        public var dosingProfiles: Int
        public var icp: Int = 0
        /// Measurements that existed already and were left unchanged.
        public var measurementsSkipped: Int = 0
        /// Tank the measurements went to.
        public var tankId: Int? = nil
    }

    // MARK: Dosing profiles

    /// All dosing profiles, names in the language of the request (`DosingProfile.localized()`).
    public func dosingProfiles() throws -> [DosingProfile] {
        try db.query("SELECT data FROM dosingProfile ORDER BY name COLLATE NOCASE").compactMap {
            $0["data"]?.string.flatMap { try? JSONDecoder().decode(DosingProfile.self, from: Data($0.utf8)) }?.localized()
        }
    }

    /// One dosing profile, names in the language of the request like `dosingProfiles()` (the calculators name its solutions).
    public func dosingProfile(id: String) throws -> DosingProfile? {
        try db.query("SELECT data FROM dosingProfile WHERE id = ?", [.text(id)]).first?["data"]?.string
            .flatMap { try? JSONDecoder().decode(DosingProfile.self, from: Data($0.utf8)) }?.localized()
    }

    /// Deletes a dosing profile. The ID is remembered (setting `removedDosingProfileIds`, the catalog does not bring it back),
    /// a profile from AquaCalculator also by its Z_PK (`removedDosingProfiles`, a later import skips it).
    public func deleteDosingProfile(id: String) throws -> Bool {
        let acalc = try db.query("SELECT acalcId FROM dosingProfile WHERE id = ?", [.text(id)]).first?["acalcId"]?.int
        try db.query("DELETE FROM dosingProfile WHERE id = ?", [.text(id)])
        guard db.changed > 0 else { return false }
        try saveSetting("removedDosingProfileIds", (try removedDosingProfileIds()).union([id]).sorted())
        if let acalc { try saveSetting("removedDosingProfiles", (try removedDosingProfiles()).union([acalc]).sorted()) }
        return true
    }

    func removedDosingProfileIds() throws -> Set<String> { Set(try readSetting("removedDosingProfileIds", as: [String].self) ?? []) }
    func removedDosingProfiles() throws -> Set<Int> { Set(try readSetting("removedDosingProfiles", as: [Int].self) ?? []) }

    /// Random identity of this installation (made at the first request), so the Mac app can tell its own server from another
    /// device answering under the home address in a foreign network (security report 2026-12-06, A3).
    func instanceId() throws -> String {
        if let id = try readSetting("instanceId", as: String.self) { return id }
        let id = Authentication.random(16).map { String(format: "%02x", $0) }.joined()
        try saveSetting("instanceId", id)
        return id
    }

    func readSetting<T: Decodable>(_ key: String, as: T.Type) throws -> T? {
        guard let t = try db.query("SELECT value FROM setting WHERE key = ?", [.text(key)]).first?["value"]?.string else { return nil }
        return try JSONDecoder().decode(T.self, from: Data(t.utf8))   // unreadable: an error instead of an empty list that the next save would write over it (code review 27)
    }

    func saveSetting<T: Encodable>(_ key: String, _ value: T) throws {
        try db.query("INSERT OR REPLACE INTO setting (key, value) VALUES (?, ?)",
                     [.text(key), .text(String(decoding: try JSONEncoder().encode(value), as: UTF8.self))])
    }

    /// Supplements the own catalog of dosing profiles (`Server/Data/dosing-profiles.json`, manufacturer statements, no
    /// AquaCalculator data) at server start: new IDs are created, catalog profiles are updated when the file changed.
    /// Deleted catalog profiles do not come back. Profiles from an import (AquaCalculator) are never touched: if one already uses the catalog ID (imported before the
    /// catalog existed), the catalog profile goes to „<id>-hersteller“; only if that is taken as well is it skipped.
    public func supplementDosingProfiles(_ catalog: [DosingProfile]) throws -> (new: Int, updated: Int, skipped: Int) {
        try db.transaction { try addDosingProfiles(catalog) }
    }
    private func addDosingProfiles(_ catalog: [DosingProfile]) throws -> (new: Int, updated: Int, skipped: Int) {
        dosingCatalog = catalog.filter { !$0.id.isEmpty && $0.isCatalog }
        var new = 0, updated = 0, skipped = 0
        let enc = JSONEncoder()
        enc.outputFormatting = .sortedKeys
        func row(_ id: String) throws -> (old: DosingProfile?, imported: Bool)? {
            guard let r = try db.query("SELECT data, acalcId FROM dosingProfile WHERE id = ?", [.text(id)]).first else { return nil }
            let old = r["data"]?.string.flatMap { try? JSONDecoder().decode(DosingProfile.self, from: Data($0.utf8)) }
            return (old, r["acalcId"]?.int != nil || old?.isCatalog != true)
        }
        let removed = try removedDosingProfileIds()
        for var c in catalog where !c.id.isEmpty && c.isCatalog {
            if removed.contains(c.id) {
                // the deleted ID was an imported profile; the catalog profile lives under "<id>-hersteller" and is still updated
                guard let r = try row(c.id + "-hersteller"), !r.imported else { continue }
                c.id += "-hersteller"
            } else if let r = try row(c.id), r.imported { c.id += "-hersteller" }
            guard !removed.contains(c.id) else { continue }
            let t = String(decoding: try enc.encode(c), as: UTF8.self)
            if let r = try row(c.id) {
                let old = r.old
                guard !r.imported else { skipped += 1; continue }
                guard old != c else { continue }
                try db.query("UPDATE dosingProfile SET name = ?, data = ? WHERE id = ?", [.text(c.name), .text(t), .text(c.id)])
                updated += 1
            } else {
                try db.query("INSERT INTO dosingProfile (id, name, data) VALUES (?, ?, ?)", [.text(c.id), .text(c.name), .text(t)])
                new += 1
            }
        }
        return (new, updated, skipped)
    }

    /// A running dosing of this tank uses the catalog product, or an own additive builds on it, so it is not deleted.
    public enum DosingProductError: Error { case inUse(tank: String), baseOfOwn(name: String) }

    /// Product ID of a catalog additive („additive-<id>“, `DosingProducts.additiveProducts`).
    static let additivePrefix = "additive-"

    /// Deletes a catalog product with all its forms (since 2026-12-02, from the dosing calculator); the IDs are remembered like
    /// `deleteDosingProfile`, so the catalog does not bring them back. Refused while a tank's running dosing uses the product.
    /// Returns false if no catalog dosing system belongs to the product (built-in agents, additives, AquaCalculator profiles).
    /// A catalog additive (since 2026-12-02) is only left out of the selection; refused while an own additive builds on it. Pure
    /// chemicals cannot be deleted (false).
    public func deleteDosingProduct(id key: String) throws -> Bool {
        let members = try dosingProfiles().filter { $0.isCatalog && ($0.product ?? $0.id) == key }
        let additive = key.hasPrefix(Self.additivePrefix) ? additives.first { Self.additivePrefix + $0.id == key && !$0.isPureChemical } : nil
        guard !members.isEmpty || additive != nil else { return false }
        for t in try tanks() where try settings(tank: t.id).dosings.contains(where: { $0.product == key }) {
            throw DosingProductError.inUse(tank: t.name)
        }
        if let a = additive {
            if let own = try settings().agent.ownAdditives.first(where: { $0.basedOn == a.id }) { throw DosingProductError.baseOfOwn(name: own.name) }
            let removed = removedAdditives.union([a.id])
            try saveSetting("removedAdditiveIds", removed.sorted())
            removedAdditives = removed
            return true
        }
        try db.transaction { for d in members { _ = try deleteDosingProfile(id: d.id) } }
        return true
    }

    /// A deleted catalog product that can be restored: product ID and name.
    public struct RemovedDosingProduct: Codable, Sendable, Equatable {
        public var id: String
        public var name: String
    }

    /// Deleted dosing systems of the current catalog with the ID they come back under: their own, or `<id>-hersteller` while an
    /// imported profile holds `<id>` (like `supplementDosingProfiles`). Not offered while the catalog version is in the database.
    private func restorableDosingProfiles() throws -> [(profile: DosingProfile, id: String)] {
        let removed = try removedDosingProfileIds()
        var imported: [String: Bool] = [:]   // ID → true for an imported profile, false for a catalog one
        for r in try db.query("SELECT id, data, acalcId FROM dosingProfile") {
            guard let id = r["id"]?.string else { continue }
            let d = r["data"]?.string.flatMap { try? JSONDecoder().decode(DosingProfile.self, from: Data($0.utf8)) }
            imported[id] = r["acalcId"]?.int != nil || d?.isCatalog != true
        }
        return dosingCatalog.compactMap { c in
            let alt = c.id + "-hersteller"
            guard removed.contains(c.id) || removed.contains(alt), imported[c.id] != false, imported[alt] != false else { return nil }
            let id = imported[c.id] == nil ? c.id : alt
            return imported[id] == nil ? (c, id) : nil
        }
    }

    /// Deleted catalog products that can be restored, sorted by name (Settings → Agents).
    public func restorableDosingProducts() throws -> [RemovedDosingProduct] {
        var seen = Set<String>()
        return try restorableDosingProfiles().compactMap { x -> RemovedDosingProduct? in
            let p = x.profile.localized()
            let key = p.product ?? p.id
            guard seen.insert(key).inserted else { return nil }
            return RemovedDosingProduct(id: key, name: p.productName ?? p.name)
        }
        + additiveCatalog.filter { removedAdditives.contains($0.id) && !$0.isPureChemical }
            .map { RemovedDosingProduct(id: Self.additivePrefix + $0.id, name: $0.localized().displayName) }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Brings back the deleted forms of a catalog product with the catalog's statements. False if there is nothing to restore.
    public func restoreDosingProduct(id key: String) throws -> Bool {
        if let a = additiveCatalog.first(where: { Self.additivePrefix + $0.id == key && removedAdditives.contains($0.id) }) {
            let removed = removedAdditives.subtracting([a.id])
            try saveSetting("removedAdditiveIds", removed.sorted())
            removedAdditives = removed
            return true
        }
        let list = try restorableDosingProfiles().filter { ($0.profile.product ?? $0.profile.id) == key }
        guard !list.isEmpty else { return false }
        let enc = JSONEncoder()
        enc.outputFormatting = .sortedKeys
        try db.transaction {
            var removed = try removedDosingProfileIds()
            for (c, id) in list {
                var p = c
                p.id = id
                try db.query("INSERT INTO dosingProfile (id, name, data) VALUES (?, ?, ?)",
                             [.text(id), .text(p.name), .text(String(decoding: try enc.encode(p), as: UTF8.self))])
                removed.subtract([c.id, c.id + "-hersteller"])
            }
            try saveSetting("removedDosingProfileIds", removed.sorted())
        }
        return true
    }

    /// Saves a dosing profile from a seed: found via its AquaCalculator Z_PK (seed ID „acalc-b<Z_PK>“, transfer format only),
    /// otherwise created with an ID from the name; the link to AquaCalculator stays internal (`acalcId`).
    public func saveDosingProfile(_ p: DosingProfile) throws {
        var p = p
        let acalc = Self.acalcNumber(p.id, prefix: "acalc-b")
        if let acalc, let id = try db.query("SELECT id FROM dosingProfile WHERE acalcId = ?", [.integer(Int64(acalc))]).first?["id"]?.string {
            p.id = id
        } else if acalc != nil || p.id.isEmpty {
            let taken = Set(try db.query("SELECT id FROM dosingProfile").compactMap { $0["id"]?.string } + DosingAgent.allCases.map(\.rawValue))
            p.id = Self.uniqueSlug(p.name, taken: taken)
        }
        let t = String(decoding: try JSONEncoder().encode(p), as: UTF8.self)
        try db.query("""
            INSERT INTO dosingProfile (id, name, data, acalcId) VALUES (?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET name = excluded.name, data = excluded.data, acalcId = coalesce(excluded.acalcId, dosingProfile.acalcId)
            """, [.text(p.id), .text(p.name), .text(t), acalc.sql])
    }

    /// Z_PK from a transfer ID of the importer („acalc-905“, „acalc-b12“); `nil` for any other ID.
    static func acalcNumber(_ id: String, prefix: String) -> Int? {
        id.hasPrefix(prefix) ? Int(id.dropFirst(prefix.count)) : nil
    }

    /// Applies a seed: measurements are matched via `acalcId` (new or updated),
    /// salt profiles replaced by their ID. Measurements created by hand stay untouched.
    /// - `intoTank`: tank chosen in the import dialog (otherwise found via `seedTank`); only needed when the seed brings
    ///   measurements or ICP analyses.
    /// - `updateExisting`: measurements imported earlier are overwritten with the seed's values (command line `load`);
    ///   the import in the app passes `false` so that values changed in ReefVista stay.
    public func applySeed(_ seed: Seed, intoTank: Int? = nil, updateExisting: Bool = true) throws -> SeedResult {
        try db.transaction {
            var new = 0, updated = 0, skipped = 0
            let needsTank = !seed.measurements.isEmpty || !(seed.icp ?? []).isEmpty
            let tank = needsTank ? try seedTank(seed, into: intoTank) : try defaultTankId()
            // AquaCalculator keeps an ICP analysis as a measurement row with the lab values; the analysis stands in the
            // measurement list itself (since 2026-12-08), so a row that is a mere copy of it is not taken over
            let analysisOfRow = Dictionary((seed.icp ?? []).compactMap { a in Self.acalcNumber(a.id, prefix: "acalc-").map { ($0, a) } },
                                           uniquingKeysWith: { a, _ in a })
            for m in seed.measurements {
                if let pk = m.acalcId, let a = analysisOfRow[pk], a.isLabCopy(m) { skipped += 1; continue }
                if let a = m.acalcId,
                   let z = try db.query("SELECT id, source FROM measurement WHERE acalcId = ?", [.integer(Int64(a))]).first,
                   let existing = z["id"]?.int {
                    // Rows that have become ICP measurements keep the lab values
                    if z["source"]?.string == "icp" || !updateExisting { skipped += 1; continue }
                    var m = m
                    if m.additional == nil { m.additional = try measurement(id: existing)?.additional }   // keep values added in the app
                    _ = try updateMeasurement(id: existing, m)
                    updated += 1
                } else {
                    var m = m
                    m.tankId = tank
                    try createMeasurement(m)
                    new += 1
                }
            }
            let removed = try removedSalts()
            var saltCount = 0
            for s in seed.salts {
                // Profiles from AquaCalculator are found via their Z_PK (internal), deleted ones are skipped; the ID in
                // ReefVista comes from the name. A seed brings measured values only: manufacturer statements, the name
                // and the comment entered in the app stay.
                let acalc = Self.seedAcalcId(s)
                if let acalc, removed.contains(acalc) { continue }
                var s = s
                // Linked via the Z_PK, or (seed without AquaCalculator number) the salt with the same ID
                let existing = acalc == nil
                    ? (s.id.isEmpty ? nil : try salt(id: s.id))
                    : try db.query("SELECT id FROM salt WHERE acalcId = ?", [.integer(Int64(acalc!))]).first?["id"]?.string.flatMap { try salt(id: $0) }
                // Not linked yet: the salt of the catalog with the same name (ID from the name) gets the measured values
                let base = Self.uniqueSlug(s.name, taken: [])
                let catalogSalt = existing == nil && acalc != nil
                    ? try db.query("SELECT id FROM salt WHERE id = ? AND acalcId IS NULL", [.text(base)]).first?["id"]?.string.flatMap { try salt(id: $0) }
                    : nil
                if let x0 = existing ?? catalogSalt {
                    var x = x0
                    x.measured = s.measured ?? x0.measured
                    s = x
                } else {
                    if acalc != nil, try removedSaltIds().contains(base) { continue }   // deleted from the catalog on purpose
                    s.id = acalc == nil && !s.id.isEmpty ? s.id : try newSaltId(s.name)
                }
                try saveSalt(s, acalcId: acalc)
                saltCount += 1
            }
            // Deleted dosing profiles from AquaCalculator are not created again
            let removedProfiles = try removedDosingProfiles()
            var profileCount = 0
            for p in seed.dosingProfiles ?? [] {
                if let a = Self.acalcNumber(p.id, prefix: "acalc-b"), removedProfiles.contains(a) { continue }
                try saveDosingProfile(p)
                profileCount += 1
            }
            let icp = try icpFromAquaCalculator(seed.icp ?? [], tank: tank)
            return SeedResult(newMeasurements: new, measurementsUpdated: updated, salts: saltCount,
                                    dosingProfiles: profileCount, icp: icp, measurementsSkipped: skipped, tankId: tank)
        }
    }
}
