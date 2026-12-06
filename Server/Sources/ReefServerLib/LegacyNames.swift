import Foundation

/// Migration to schema version 10: the database used German names until 2026-11-16 (tables, columns, JSON fields in the
/// data columns and stored values such as `afrLoesung`). This file keeps the mapping old → new so that old databases and
/// backups are converted once when the server starts. The German strings here are the old names, not texts.
enum LegacyNames {
    /// JSON field names (old → new). `wert`/`werte` depend on the table (see `migrateJSON`).
    static let keys: [String: String] = [
        "abzugProzent": "deductionPercent", "aktiv": "active", "alkalinitaet": "alkalinity", "alt": "old", "analyse": "analysis",
        "analyseDatum": "analysisDate", "angleichTage": "adjustmentDays", "anhebung": "increase",
        "anmeldungNoetig": "authRequired", "ansatzLiter": "batchLiters", "anzahlMessungen": "measurementCount",
        "ausgangswert": "baseValue", "aussenmasse": "outerDimensions", "ballingAGrammJeLiter": "ballingAGramsPerLiter",
        "ballingBGrammJeLiter": "ballingBGramsPerLiter", "ballingBSalz": "ballingBSalt", "becken": "tankName",
        "beckenName": "tankName", "beckenTeile": "tankParts", "behaelterCalcium": "containerCalcium",
        "behaelterKH": "containerKH", "behaelterMagnesium": "containerMagnesium", "bemerkung": "remark", "benutzer": "user",
        "berechnen": "fromDimensions", "bild": "pictogram", "bisherigeTagesmenge": "previousDailyAmount", "bor": "boron",
        "breite": "width", "datum": "date", "dauerSekunden": "durationSeconds", "dichte": "density",
        "dosierprofile": "dosingProfiles", "dosierungen": "dosings", "eigen": "custom", "eigenes": "isCustom",
        "eingabeEinheit": "inputUnit", "eingabeFaktor": "inputFactor", "einheit": "unit", "einstellungen": "settings",
        "eintrag": "entry", "empfohleneTagesmenge": "recommendedDailyAmount", "entnahme": "sampling", "ergebnis": "result",
        "erhaltungsmenge": "maintenanceAmount", "ersetzt": "replaced", "ersteMessung": "firstMeasurement",
        "erstellt": "createdAt", "farbeBis": "endColor", "farbeVon": "startColor", "favoritenTests": "favoriteTests",
        "fehler": "error", "folgeTest": "followUpTest", "frischwasser": "freshWater", "fuellhoehe": "fillHeight",
        "geprueft": "verified", "gesamtmenge": "totalAmount", "gramm": "grams", "grammJeLiter": "gramsPerLiter",
        "grammJeTag": "gramsPerDay", "grenzen": "limits", "gruppe": "group", "hersteller": "manufacturer", "hinweis": "hint",
        "hoechstmengeJeTag": "maxAmountPerDay", "icpElemente": "icpElements", "importiert": "imported", "iod": "iodine",
        "ist": "actual", "jeTag": "perDay", "kachelReihenfolge": "tileOrder", "kalium": "potassium", "keine": "noChange",
        "kommentar": "comment", "korrektur": "correction", "kurz": "short", "labor": "lab", "laenge": "length",
        "laufendeTagesmenge": "currentDailyAmount", "leitwert": "conductivity", "letzte": "latest",
        "letzteJeWert": "latestPerValue", "letzteMessung": "lastMeasurement", "liter": "liters", "literJeTag": "litersPerDay",
        "loeffelGramm": "scoopGrams", "loesungen": "solutions", "maxJe100lProTag": "maxPer100lPerDay",
        "maxSalinitaetJeTag": "maxSalinityPerDay", "meldungen": "messages", "menge": "amount", "messbereich": "measuringRange",
        "messtests": "testInstructions", "messungAngelegt": "measurementCreated", "messungErzeugt": "measurementGenerated",
        "messungId": "measurementId", "messungen": "measurements", "messungenAktualisiert": "measurementsUpdated",
        "messungenNeu": "newMeasurements", "mgChlorid": "mgChloride", "mgSulfat": "mgSulfate", "mgcl2Anteil": "mgcl2Fraction",
        "mittel": "agent", "mittelId": "agentId", "nahco3Anteil": "nahco3Fraction", "natriumMeqJeEinheit": "sodiumMeqPerUnit",
        "natriumchloridfreiesSalzGramm": "sodiumChlorideFreeSaltGrams", "nebenwirkung": "sideEffect",
        "nebenwirkungJeTag": "sideEffectPerDay", "neu": "new", "nitrat": "nitrate", "notiz": "note", "nummer": "number",
        "osmoseNachfuellen": "roTopUp", "osmoseTauschen": "roExchange", "passwort": "password", "pflege": "care",
        "phosphat": "phosphate", "probe": "sample", "probenId": "sampleId", "produkt": "product", "pruefhinweise": "checkNotes",
        "pulverGramm": "powderGrams", "pulverGrammJeEinheit": "powderGramsPerUnit", "quelle": "source", "reagenz": "reagent",
        "reihenfolge": "order", "reinheitProzent": "purityPercent", "relativeDichte": "relativeDensity", "rhythmus": "rhythm",
        "salinitaet": "salinity", "salinitaetBerechnet": "salinityCalculated", "salinitaetImAnsatz": "salinityInBatch",
        "salinitaetIst": "salinityActual", "salz": "salt", "salzZugeben": "addSalt", "salze": "salts",
        "salzfaktor": "saltFactor", "schritte": "steps", "sicherheit": "safety", "skalaMax": "scaleMax", "skalaMin": "scaleMin",
        "standardSalz": "defaultSalt", "stellen": "decimals", "stufe": "level", "tage": "days", "temperatur": "temperature",
        "trennscheiben": "dividers", "trockenDosierbar": "dryDosable", "uebersetzungen": "translations",
        "uebersicht": "overview", "unsicher": "uncertain", "veraltet": "deprecated", "verbrauchJeTag": "consumptionPerDay",
        "verlaufJeTag": "changePerDay", "volumen": "volume", "volumenBerechnet": "volumeCalculated",
        "wandstaerke": "wallThickness", "wasserwechsel": "waterChange", "wasserwechselIntervallTage": "waterChangeIntervalDays",
        "wasserwechselLiter": "waterChangeLiters", "wirkung": "effect", "wochenschrittJe100l": "weeklyStepPer100l",
        "zaehlt": "counts", "zeit": "time", "ziel": "target", "zielSalinitaet": "targetSalinity", "zusatz": "additional",
        "zusatzwerte": "additionalParameters"
    ]

    /// IDs of the values (fixed and additional), also columns and dictionary keys.
    static let parameters: [String: String] = [
        "bor": "boron", "dichte": "density", "iod": "iodine", "kalium": "potassium", "leitwert": "conductivity",
        "nitrat": "nitrate", "phosphat": "phosphate", "relativeDichte": "relativeDensity", "salinitaet": "salinity",
        "temperatur": "temperature"
    ]

    static let testIds: [String: String] = [
        "redsea-iod": "redsea-iodine", "salifert-bor": "salifert-boron", "salifert-iod": "salifert-iodine"
    ]

    /// Stored values per (new) field name.
    static let values: [String: [String: String]] = [
        "agentId": [
            "afrLoesung": "afrSolution", "afrPulver": "afrPowder", "bioMgLoesung": "bioMgSolution", "bioMgPulver": "bioMgPowder",
            "mgMischung": "mgMix"
        ],
        "ballingBSalt": [
            "calciumchloridDihydrat": "calciumChlorideDihydrate", "magnesiumchloridHexahydrat": "magnesiumChlorideHexahydrate",
            "magnesiumsulfatHeptahydrat": "magnesiumSulfateHeptahydrate", "natriumcarbonat": "sodiumCarbonate",
            "natriumhydrogencarbonat": "sodiumBicarbonate"
        ],
        "rhythm": [
            "bedarf": "asNeeded", "tag": "day", "woche": "week"
        ],
        "pictogram": [
            "ablesen": "read", "abwischen": "wipe", "aufschuetteln": "shake", "aufziehen": "drawUp", "bereitstellen": "setUp",
            "einfuellen": "fill", "farbkarte": "colorChart", "komparator": "comparator", "photometer": "photometer",
            "pulver": "powder", "rechnen": "calculate", "schwenken": "swirl", "spuelen": "rinse", "tabelle": "table",
            "kein": "none", "titrieren": "titrate", "tropfen": "drops", "warten": "wait"
        ],
        "sample": [
            "bis": "end", "farblos": "colorless", "gleich": "same", "von": "start"
        ],
        "status": [
            "gemessen": "measured", "nichtGemessen": "notMeasured", "nichtNachweisbar": "notDetectable"
        ],
        "source": [
            "freigabelink": "shareLink"
        ],
        "parameter": parameters, "tileOrder": parameters,
        "id": testIds, "followUpTest": testIds, "favoriteTests": testIds,
    ]

    /// Tables with their renamed columns (old names).
    static let columns: [(table: String, columns: [String: String])] = [
        ("messung", [
            "dichte": "density", "kalium": "potassium", "nitrat": "nitrate", "notiz": "note", "phosphat": "phosphate",
            "quelle": "source", "relativeDichte": "relativeDensity", "salinitaet": "salinity", "temperatur": "temperature",
            "zeit": "time", "zusatz": "additional"
        ]),
        ("zielbereich", [
            "aktiv": "active", "skalaMax": "scaleMax", "skalaMin": "scaleMin", "wert": "parameter"
        ]),
        ("salz", [
            "eigenes": "isCustom", "grammJeLiter": "gramsPerLiter", "kommentar": "comment", "salzfaktor": "saltFactor"
        ]),
        ("einstellung", [
            "schluessel": "key", "wert": "value"
        ]),
        ("dosierprofil", [
            "daten": "data"
        ]),
        ("messtest", [
            "daten": "data", "hersteller": "manufacturer"
        ]),
        ("icp", [
            "daten": "data", "datum": "date", "labor": "lab"
        ]),
        ("benutzer", [
            "geaendert": "changedAt", "runden": "rounds", "salz": "salt"
        ]),
        ("sitzung", [
            "benutzer": "user", "erstellt": "createdAt", "geraet": "device", "zuletzt": "lastSeen"
        ]),
        ("zusatzwert", [
            "aktiv": "active", "reihenfolge": "sortOrder", "skalaMax": "scaleMax", "skalaMin": "scaleMin"
        ]),
    ]
    static let tables: [String: String] = [
        "benutzer": "user", "dosierprofil": "dosingProfile", "einstellung": "setting", "icp": "icp",
        "messtest": "testInstruction", "messung": "measurement", "salz": "salt", "sitzung": "session",
        "zielbereich": "targetRange", "zusatzwert": "additionalParameter"
    ]

    /// Renames the keys of a JSON value recursively and converts the stored values. `value` names the meaning of
    /// `wert` (number → "value", value ID → "parameter"); `werte` becomes "values".
    static func migrateJSON(_ any: Any, wert: String = "value") -> Any {
        if let a = any as? [Any] { return a.map { migrateJSON($0, wert: wert) } }
        guard let o = any as? [String: Any] else { return any }
        var r: [String: Any] = [:]
        for (k, v) in o {
            let key = k == "wert" ? wert : k == "werte" ? "values" : keys[k] ?? k
            var value = migrateJSON(v, wert: wert)
            if let map = values[key] {
                if let s = value as? String { value = map[s] ?? s }
                else if let l = value as? [String] { value = l.map { map[$0] ?? $0 } }
            }
            r[key] = value
        }
        return r
    }

    static func migrateJSONText(_ text: String?, wert: String = "value") -> String? {
        guard let text, let any = try? JSONSerialization.jsonObject(with: Data(text.utf8)) else { return text }
        let data = try? JSONSerialization.data(withJSONObject: migrateJSON(any, wert: wert), options: [.sortedKeys])
        return data.map { String(decoding: $0, as: UTF8.self) } ?? text
    }

    static func migrateToVersion10(_ db: SQLiteConnection) throws {
        let existing = Set(try db.query("SELECT name FROM sqlite_master WHERE type = 'table'").compactMap { $0["name"]?.string })
        func columnsOf(_ table: String) throws -> Set<String> {
            Set(try db.query("PRAGMA table_info(\(table))").compactMap { $0["name"]?.string })
        }
        try db.exec("SAVEPOINT version10")   // nested in the transaction of `Store.migrate`
        do {
            // 1. Stored values and JSON (still under the old names)
            for z in try (existing.contains("zielbereich") ? db.query("SELECT wert FROM zielbereich") : []) {
                if let w = z["wert"]?.string, let n = parameters[w] {
                    try db.query("UPDATE zielbereich SET wert = ? WHERE wert = ?", [.text(n), .text(w)])
                }
            }
            for z in try (existing.contains("zusatzwert") ? db.query("SELECT key FROM zusatzwert") : []) {
                if let w = z["key"]?.string, let n = parameters[w] {
                    try db.query("UPDATE zusatzwert SET key = ? WHERE key = ?", [.text(n), .text(w)])
                }
            }
            for z in try (existing.contains("messung") ? db.query("SELECT id, zusatz FROM messung WHERE zusatz IS NOT NULL") : []) {
                try db.query("UPDATE messung SET zusatz = ? WHERE id = ?", [migrateJSONText(z["zusatz"]?.string).sql, z["id"] ?? .null])
            }
            for z in try (existing.contains("einstellung") ? db.query("SELECT schluessel, wert FROM einstellung") : []) {
                try db.query("UPDATE einstellung SET wert = ? WHERE schluessel = ?", [migrateJSONText(z["wert"]?.string).sql, z["schluessel"] ?? .null])
            }
            for z in try (existing.contains("messtest") ? db.query("SELECT id, daten FROM messtest") : []) {
                guard let id = z["id"]?.string else { continue }
                try db.query("UPDATE messtest SET id = ?, daten = ? WHERE id = ?",
                             [.text(testIds[id] ?? id), migrateJSONText(z["daten"]?.string, wert: "parameter").sql, .text(id)])
            }
            for z in try (existing.contains("icp") ? db.query("SELECT id, daten FROM icp") : []) {
                try db.query("UPDATE icp SET daten = ? WHERE id = ?", [migrateJSONText(z["daten"]?.string).sql, z["id"] ?? .null])
            }
            for z in try (existing.contains("dosierprofil") ? db.query("SELECT id, daten FROM dosierprofil") : []) {
                try db.query("UPDATE dosierprofil SET daten = ? WHERE id = ?", [migrateJSONText(z["daten"]?.string).sql, z["id"] ?? .null])
            }
            // 2. Columns, then tables
            try db.exec("DROP INDEX IF EXISTS messung_zeit")
            for (table, cols) in columns where existing.contains(table) {
                let present = try columnsOf(table)
                for (old, new) in cols.sorted(by: { $0.key < $1.key }) where present.contains(old) {
                    try db.exec("ALTER TABLE \(table) RENAME COLUMN \(old) TO \(new)")
                }
            }
            for (old, new) in tables.sorted(by: { $0.key < $1.key }) where old != new && existing.contains(old) {
                try db.exec("ALTER TABLE \(old) RENAME TO \(new)")
            }
            try db.exec("CREATE INDEX IF NOT EXISTS measurement_time ON measurement(time)")
            try db.exec("RELEASE version10")
        } catch {
            try? db.exec("ROLLBACK TO version10; RELEASE version10")
            throw error
        }
    }
}
