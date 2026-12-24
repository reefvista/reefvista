import Foundation
import Hummingbird
import ReefCore

// Export and import of measurements and ICP analyses (since 2026-11-21): CSV, Excel (.xlsx), XML and JSON.
// - Export: `GET /api/export?format=csv|xlsx|xml|json&content=measurements|icp|all&scope=tank|all` (CSV only one table).
//   Headers in the language of the request with unit, e.g. „Calcium (mg/l)“; one row per measurement or per ICP analysis
//   (one column per element). XML and JSON in ReefVista's own form keep everything (ICP ideal ranges, status).
// - Import: `POST /api/import/file/preview?name=<file name>` (raw body) → preview; `POST /api/import/file?name=…&options=<JSON>`
//   → result. Columns are recognised by name in German, Italian and English (also abbreviations such as Ca, NO3, KH, dKH)
//   with the unit from the header (KH in meq/l or ppm CaCO₃, °F, µg/l …). Existing measurements (same tank, at most
//   60 s apart) and existing ICP analyses (`Store.icpSame`) are skipped – nothing is overwritten or deleted.

enum ExchangeError: Error {
    case empty
    case unreadable(String)
    case oldExcel
    case numbers
    /// Nothing usable; the first warning explains why (e.g. no date column).
    case noData(String?)
    /// More than `ExchangeLimit.cells` cells or `ExchangeLimit.columns` columns.
    case tooLarge
    /// More than `ExchangeLimit.tanks` tank names.
    case tooManyTanks
}

/// Limits of a file to import (security review 2026-12-06): a few kilobytes of Excel with sparse cells or a file with thousands of
/// tank names otherwise used gigabytes of memory or held the server for minutes. Far above any real export (10 years of daily
/// measurements with 60 values are 220,000 cells).
enum ExchangeLimit {
    static let cells = 2_000_000, columns = 2_000, tanks = 50
}

enum ExchangeFormat: String, Codable, Sendable, CaseIterable {
    case csv, xlsx, xml, json

    var contentType: String {
        switch self {
        case .csv: "text/csv; charset=utf-8"
        case .xlsx: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
        case .xml: "application/xml; charset=utf-8"
        case .json: "application/json; charset=utf-8"
        }
    }

    /// By file extension, otherwise by content.
    static func detect(name: String, data: Data) throws -> ExchangeFormat {
        let ext = (name as NSString).pathExtension.lowercased()
        if data.starts(with: [0xD0, 0xCF, 0x11, 0xE0]) || ext == "xls" { throw ExchangeError.oldExcel }
        if ext == "numbers" { throw ExchangeError.numbers }
        switch ext {
        case "csv", "tsv", "txt": return .csv
        case "xlsx", "xlsm": return .xlsx
        case "xml": return .xml
        case "json": return .json
        default: break
        }
        if data.starts(with: [0x50, 0x4B, 0x03, 0x04]) { return .xlsx }
        let start = String(decoding: data.prefix(64), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines.union(["\u{FEFF}"]))
        if start.hasPrefix("<") { return .xml }
        if start.hasPrefix("{") || start.hasPrefix("[") { return .json }
        return .csv
    }
}

enum ExchangeContent: String, Sendable { case measurements, icp, all }

// MARK: - Column recognition

enum ExchangeColumn: Hashable, Sendable {
    case tank, time, date, clock, note, source
    case parameter(WaterParameter)
    case additional(String)
    case lab, number, sampleId, analysisDate, link
    case element(String)

    var label: String {
        switch self {
        case .tank: T("exchange.colTank")
        case .time: T("exchange.colTime")
        case .date: T("exchange.colDate")
        case .clock: T("exchange.colClock")
        case .note: T("exchange.colNote")
        case .source: T("exchange.colSource")
        case .parameter(let w): Names.t(w.name)
        case .additional(let k): Names.t(AdditionalParameters.catalog.first { $0.key == k }?.name ?? k)
        case .lab: T("exchange.colLab")
        case .number: T("exchange.colNumber")
        case .sampleId: T("exchange.colSampleId")
        case .analysisDate: T("exchange.colAnalysisDate")
        case .link: T("exchange.colLink")
        case .element(let k): Names.t("icp.\(k)")
        }
    }
}

enum ColumnNames {
    /// „Calcium (mg/l)“ → „calcium“; umlauts and accents folded, subscript digits as digits, only a–z and 0–9.
    static func normalized(_ s: String) -> String {
        var t = s.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        for (i, c) in "₀₁₂₃₄₅₆₇₈₉".enumerated() { t = t.replacingOccurrences(of: String(c), with: String(i)) }
        t = t.replacingOccurrences(of: "ß", with: "ss")
        return String(t.unicodeScalars.filter { ("a"..."z").contains($0) || ("0"..."9").contains($0) }.map(Character.init))
    }

    /// Normalised unit: lower case, without spaces, µ for u/μ.
    static func unit(_ s: String) -> String {
        var u = s.lowercased().replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "μ", with: "µ")
        if u.hasPrefix("ug") { u = "µ" + u.dropFirst() }
        return u
    }

    static let unitWords: Set<String> = ["mg/l", "µg/l", "g/l", "kg/l", "ppm", "ppb", "ppt", "‰", "psu", "g/kg", "°c", "c", "°f", "f",
                                         "°dkh", "dkh", "°kh", "kh", "°dh", "dh", "meq/l", "meq", "mmol/l", "mv", "ms/cm", "µs/cm", "%",
                                         "kg/m3", "kg/m³", "g/cm3", "g/cm³", "sg"]

    /// Splits a header into name and unit: „Calcium (mg/l)“, „KH [meq/l]“, „Nitrate in ppm“, „PO4 mg/l“.
    static func split(_ header: String) -> (name: String, unit: String?) {
        let name = header.trimmingCharacters(in: .whitespaces)
        for (open, close) in [("(", ")"), ("[", "]")] {
            if name.hasSuffix(close), let r = name.range(of: open, options: .backwards) {
                let inner = String(name[r.upperBound..<name.index(before: name.endIndex)])
                if looksLikeUnit(inner) { return (String(name[..<r.lowerBound]), unit(inner)) }
            }
        }
        for sep in [" in ", " "] {
            if let r = name.range(of: sep, options: .backwards) {
                let tail = String(name[r.upperBound...])
                if looksLikeUnit(tail), !name[..<r.lowerBound].trimmingCharacters(in: .whitespaces).isEmpty {
                    return (String(name[..<r.lowerBound]), unit(tail))
                }
            }
        }
        return (name, nil)
    }

    static func looksLikeUnit(_ s: String) -> Bool {
        let u = unit(s)
        return unitWords.contains(u) || (u.contains("/") && u.count <= 8)
    }

    private static func names(_ id: String) -> [String] {
        guard let t = Names.table[id] else { return [id] }
        return [t.de, t.it, t.en]
    }

    private static func texts(_ id: String) -> [String] {
        guard let t = serverTexts[id] else { return [] }
        return [t.de, t.it, t.en]
    }

    private static func dictionary(_ entries: [(ExchangeColumn, [String])]) -> [String: ExchangeColumn] {
        var d: [String: ExchangeColumn] = [:]
        for (c, list) in entries {
            for n in list { let k = normalized(n); if !k.isEmpty && d[k] == nil { d[k] = c } }
        }
        return d
    }

    private static var common: [(ExchangeColumn, [String])] {
        [(.tank, texts("exchange.colTank") + ["becken", "vasca", "tank", "aquarium", "acquario", "tankname"]),
         (.time, texts("exchange.colTime") + ["datumuhrzeit", "datetime", "timestamp", "zeitpunkt", "dataora", "datumzeit"]),
         (.date, texts("exchange.colDate") + ["datum", "data", "date", "day", "tag", "giorno", "messdatum", "measured"]),
         (.clock, texts("exchange.colClock") + ["uhrzeit", "zeit", "ora", "time", "orario"]),
         (.note, texts("exchange.colNote") + ["notiz", "notizen", "note", "notes", "nota", "bemerkung", "kommentar", "comment", "commento"]),
         (.source, texts("exchange.colSource") + ["herkunft", "origine", "source", "quelle", "fonte"])]
    }

    static let measurement: [String: ExchangeColumn] = {
        var e = common
        let extra: [WaterParameter: [String]] = [
            .kh: ["alkalinity", "alkalinität", "alcalinità", "alkalinita", "alk", "dkh", "karbonathärte", "carbonatehardness", "durezzacarbonatica"],
            .temperature: ["temp", "wassertemperatur", "watertemperature"],
            .density: ["rho", "dichte"],
            .relativeDensity: ["sg", "specificgravity", "spezifisches gewicht", "pesospecifico", "reldichte"],
            .salinity: ["sal", "salzgehalt", "salinity"],
            .nitrate: ["no3"], .phosphate: ["po4"], .calcium: ["ca"], .magnesium: ["mg"], .potassium: ["k"],
        ]
        for w in WaterParameter.allCases {
            e.append((.parameter(w), [w.rawValue] + names(w.name) + names(w.short) + (extra[w] ?? [])))
        }
        for a in AdditionalParameters.catalog {
            var list = [a.key] + names(a.name) + names(a.short)
            switch a.key {
            case "iodine": list += ["jod", "iod", "iodide"]
            case "conductivity": list += ["lf", "ec", "leitwert"]
            case "orp": list += ["redox"]
            case "nh4": list += ["nh3nh4", "ammoniak", "ammonia"]
            default: break
            }
            e.append((.additional(a.key), list))
        }
        return dictionary(e)
    }()

    static let icp: [String: ExchangeColumn] = {
        var e = common
        e.append((.lab, texts("exchange.colLab") + ["labor", "laboratorio", "lab", "laboratory"]))
        e.append((.number, texts("exchange.colNumber") + ["analysenummer", "analysennummer", "analysisnumber", "analysisid", "analysenid",
                                                          "numeroanalisi", "analyse", "analisi", "analysis"]))
        e.append((.sampleId, texts("exchange.colSampleId") + ["probe", "probennummer", "sample", "sampleid", "campione"]))
        e.append((.analysisDate, texts("exchange.colAnalysisDate") + ["analysedatum", "analysisdate", "dataanalisi"]))
        e.append((.link, texts("exchange.colLink") + ["link", "url"]))
        // Sampling date counts as the date of the analysis
        e.append((.date, texts("exchange.colSamplingDate") + ["entnahmedatum", "samplingdate", "sampledate", "dataprelievo"]))
        for el in ICPElements.allItems {
            // Field names of the labs as well: the CSV export of both labs uses the keys of the Tropic Marin share page
            // (`chloride`, `sulfate`, `po4er` = total phosphate from P, `po4g` = orthophosphate), Fauna Marin its anchors.
            var list = [el.key] + names(el.name) + [el.tm, el.fm].compactMap { $0 }
            switch el.key {
            case "s": list += ["sulfur", "zolfo"]
            case "so4": list += ["sulfate", "solfato"]
            case "po4": list += ["phosphat", "phosphate", "fosfato", "orthophosphat"]
            case "po4ges": list += ["po4total", "totalphosphate", "phosphatgesamt"]
            case "no3": list += ["nitrat", "nitrate", "nitrato"]
            case "no2": list += ["nitrit", "nitrite", "nitrito"]
            case "i": list += ["iod", "jod", "iodine", "iodio"]
            default: break
            }
            e.append((.element(el.key), list))
        }
        return dictionary(e)
    }()

    /// Elements that only an ICP table has (not also a home-test value); decide whether a table holds ICP analyses.
    static let icpOnly: Set<String> = ["na", "cl", "s", "so4", "br", "f", "li", "ba", "mo", "mn", "zn", "v", "ni", "co", "cr", "al", "se",
                                       "sn", "sb", "as", "be", "cd", "pb", "hg", "ag", "la", "ti", "w", "zr", "sc", "rb", "tl", "bi", "te"]

    enum Kind { case measurements, icp }

    struct Mapping {
        var kind: Kind
        var columns: [ExchangeColumn?]
        var units: [String?]
    }

    static func lookup(_ header: String, in d: [String: ExchangeColumn]) -> (ExchangeColumn?, String?) {
        let (name, unit) = split(header)
        if let c = d[normalized(name)] { return (c, unit) }
        if let c = d[normalized(header)] { return (c, nil) }
        // „NO3-N“, „PO4-P (mg/l)“: given as nitrogen or phosphorus, converted by `UnitConversion` (code review 2026-12-24: read as NO₃/PO₄)
        let low = name.trimmingCharacters(in: .whitespaces).lowercased()
        if let r = low.range(of: #"[\s\-–]+(n|p|nitrogen|stickstoff|azoto|phosphorus|phosphor|fosforo)$"#, options: .regularExpression) {
            let nitrogen = "nsa".contains(low[r].trimmingCharacters(in: CharacterSet(charactersIn: " -–\t")).first ?? "p")
            if let c = d[normalized(String(low[..<r.lowerBound]))], UnitConversion.elementFactor(c, nitrogen: nitrogen) != nil {
                return (c, (unit ?? "mg/l") + (nitrogen ? UnitConversion.asNitrogen : UnitConversion.asPhosphorus))
            }
        }
        // „Calcium – Ca“, „Ca (Calcium)“: try the parts
        for part in name.split(whereSeparator: { "–-/()".contains($0) }) {
            if let c = d[normalized(String(part))] { return (c, unit) }
        }
        return (nil, unit)
    }

    /// CSV export of the Tropic Marin and Fauna Marin labs („icp-analysis-<number>-de.csv“, the same format from the same lab
    /// software): element keys of the Tropic Marin share page plus `id` (analysis number), `water_type`, `owner_type`,
    /// `aquarium_id`, `analysis_date` – no lab column, no sampling date. Fauna Marin adds `sample_id` and further columns
    /// (`sak254`, `npoc`, `tnb` …); Tropic Marin has no sample IDs.
    static func labExport(_ headers: [String]) -> ICPImport.Lab? {
        let n = Set(headers.map(normalized))
        guard n.isSuperset(of: ["id", "watertype", "ownertype", "aquariumid"]) else { return nil }
        return n.contains("sampleid") || !n.isDisjoint(with: ["sak254", "npoc", "tnb"]) ? .faunaMarin : .tropicMarin
    }

    static func map(_ headers: [String]) -> Mapping {
        var asICP = headers.map { lookup($0, in: icp) }
        let hasLab = asICP.contains { $0.0 == .lab }
        let onlyICP = asICP.filter { if case .element(let k) = $0.0 { icpOnly.contains(k) } else { false } }.count
        let asMeasurement = headers.map { lookup($0, in: measurement) }
        // no lab reports a note, an origin or the water temperature: such a table holds measurements with many lab values typed in, e.g.
        // the own export of them (code review 2026-12-24)
        let ownColumns = asMeasurement.contains { [.note, .source, .parameter(.temperature)].contains($0.0) }
        if hasLab || labExport(headers) != nil || (onlyICP >= 4 && !ownColumns) {
            if labExport(headers) != nil, !asICP.contains(where: { $0.0 == .number }),
               let i = headers.firstIndex(where: { normalized($0) == "id" }) {
                asICP[i] = (.number, nil)
            }
            return Mapping(kind: .icp, columns: unique(asICP.map(\.0)), units: asICP.map(\.1))
        }
        return Mapping(kind: .measurements, columns: unique(asMeasurement.map(\.0)), units: asMeasurement.map(\.1))
    }

    /// The first column of each kind counts; later ones with the same target are ignored.
    private static func unique(_ list: [ExchangeColumn?]) -> [ExchangeColumn?] {
        var seen = Set<ExchangeColumn>()
        return list.map { c in
            guard let c else { return nil }
            return seen.insert(c).inserted ? c : nil
        }
    }
}

// MARK: - Values

/// Reading numbers, dates and „not detectable“ from cells (locale-independent, in the server's time zone).
final class CellReader {
    let decimalComma: Bool
    private let isoFull = ISO8601DateFormatter()
    private let isoFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()
    private let formatters: [DateFormatter]

    /// Order of day and month in the dates with slashes of a column (code review 2026-12-24: it used to be decided row by row, so in a US
    /// file 12/05 became 12 May and 12/13 became 13 December). One date that is only valid in one order decides for all; without
    /// one the region of the device does, and `ambiguous` says so.
    static func slashOrder(_ texts: [String]) -> (monthFirst: Bool, ambiguous: Bool) {
        var day = false, month = false, any = false
        for t in texts {
            let p = t.split(separator: "/", maxSplits: 2).map { $0.prefix { $0.isNumber } }
            guard p.count == 3, p[0].count <= 2, p[1].count <= 2, let a = Int(p[0]), let b = Int(p[1]) else { continue }
            any = true
            if a > 12 { day = true }
            if b > 12 { month = true }
        }
        if day != month { return (month, false) }
        let pattern = DateFormatter.dateFormat(fromTemplate: "dMy", options: 0, locale: NumberFormat.locale) ?? "dMy"
        let regionMonthFirst = (pattern.firstIndex(of: "M") ?? pattern.endIndex) < (pattern.firstIndex(of: "d") ?? pattern.endIndex) && !pattern.hasPrefix("y")
        return (regionMonthFirst && !day, any && !day)
    }

    init(decimalComma: Bool, monthFirst: Bool = false) {
        self.decimalComma = decimalComma
        let us = ["MM/dd/yyyy h:mm:ss a", "MM/dd/yyyy h:mm a", "MM/dd/yyyy HH:mm:ss", "MM/dd/yyyy HH:mm", "MM/dd/yyyy",
                  "MM/dd/yy h:mm a", "MM/dd/yy HH:mm", "MM/dd/yy"]
        formatters = ((monthFirst ? us : []) + ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd",
                      "dd.MM.yyyy HH:mm:ss", "dd.MM.yyyy HH:mm", "dd.MM.yyyy", "dd.MM.yy HH:mm", "dd.MM.yy", "d.M.yy H:mm", "d.M.yy",
                      "dd/MM/yy HH:mm", "dd/MM/yy",
                      "yyyy/MM/dd HH:mm:ss", "yyyy/MM/dd HH:mm", "yyyy/MM/dd",
                      "dd/MM/yyyy HH:mm:ss", "dd/MM/yyyy HH:mm", "dd/MM/yyyy",
                      "dd-MM-yyyy HH:mm", "dd-MM-yyyy", "d.M.yyyy H:mm", "d.M.yyyy", "d/M/yyyy H:mm", "d/M/yyyy"] + (monthFirst ? [] : us)).map { p in
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.timeZone = .current
            f.isLenient = false
            f.dateFormat = p
            return f
        }
    }

    /// Number from a cell: „1,025“ (decimal comma file), „1.300“ in a decimal comma file = 1300, „1,300.5“.
    /// `decimalDot`: values that never have thousands (density, relative density, pH) read „1.025“ as a decimal also there.
    /// Larger numbers are no reading, date or Unix time; above it, unit conversions could overflow to infinity, which no answer
    /// can encode as JSON (security review 2026-12-06: „1e308“ in a KH column broke the measurement list).
    static let maxMagnitude = 1e12

    func number(_ c: Cell, decimalDot: Bool = false) -> Double? {
        switch c {
        case .empty: return nil
        case .number(let v): return v.isFinite && abs(v) < Self.maxMagnitude ? v : nil
        case .text(let s):
            var t = s.replacingOccurrences(of: "\u{00A0}", with: "").replacingOccurrences(of: " ", with: "")
                .replacingOccurrences(of: "\u{2212}", with: "-")
            if t.isEmpty { return nil }
            let comma = t.lastIndex(of: ","), dot = t.lastIndex(of: ".")
            if let comma, let dot {
                t = comma > dot ? t.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
                    : t.replacingOccurrences(of: ",", with: "")
            } else if comma != nil {
                let groups = t.split(separator: ",")
                // „0,035“ is never thirty-five: a leading zero does not start a thousands group (code review 14)
                let lead = groups.first?.filter(\.isNumber) ?? ""
                let thousands = !decimalComma && groups.count > 1 && groups.dropFirst().allSatisfy { $0.count == 3 } && !lead.hasPrefix("0")
                t = thousands ? t.replacingOccurrences(of: ",", with: "") : t.replacingOccurrences(of: ",", with: ".")
            } else if dot != nil, decimalComma, !decimalDot {
                // „1.300“ in a German or Italian file is 1300 (thousands separator)
                let groups = t.split(separator: ".", omittingEmptySubsequences: false)
                if groups.count > 1, groups.dropFirst().allSatisfy({ $0.count == 3 }), (1...3).contains(groups[0].filter(\.isNumber).count),
                   groups[0].filter(\.isNumber) != "0" {
                    t = t.replacingOccurrences(of: ".", with: "")
                }
            }
            return Double(t).flatMap { $0.isFinite && abs($0) < Self.maxMagnitude ? $0 : nil }
        }
    }

    /// „n. n.“, „n.d.“, „<0.01“, „nicht nachweisbar“, „non rilevabile“, „not detectable“, „BDL“ …
    func notDetectable(_ c: Cell) -> Bool {
        guard case .text(let s) = c else { return false }
        let t = s.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("<") { return true }
        let n = ColumnNames.normalized(t)
        return ["nn", "nd", "nr", "nb", "bdl", "lod", "nichtnachweisbar", "nonrilevabile", "notdetectable", "nonrilevato", "undetectable",
                "unternachweisgrenze", "belowdetectionlimit"].contains(n)
    }

    /// Unix time from a date cell: ISO 8601, common date formats, Excel serial number, Unix seconds or milliseconds.
    func date(_ c: Cell) -> Double? {
        switch c {
        case .empty: return nil
        case .number(let v): return numericDate(v)
        case .text(let s):
            let t = s.trimmingCharacters(in: .whitespaces)
            if let d = isoFull.date(from: t) ?? isoFraction.date(from: t) { return d.timeIntervalSince1970 }
            // a four-digit pattern also accepts „01.02.25“ as the year 25: such years are left to the two-digit patterns (code review 13)
            for f in formatters {
                if let d = f.date(from: t), f.dateFormat.contains("yyyy") ? Calendar.current.component(.year, from: d) >= 1900 : true {
                    return d.timeIntervalSince1970
                }
            }
            return Double(t).flatMap(numericDate)
        }
    }

    private func numericDate(_ v: Double) -> Double? {
        if v > 1e12 && v < 1e14 { return v / 1000 }
        if v > 1e9 && v < 1e11 { return v }
        if v > 20000 && v < 80000 {
            // Excel serial number: days since 1899-12-30 in local time
            let local = ((v - 25569) * 86400).rounded()
            return local - Double(TimeZone.current.secondsFromGMT(for: Date(timeIntervalSince1970: local)))
        }
        return nil
    }

    /// Seconds since midnight from a time cell: „14:30“, „14:30:05“, „14.30“, Excel fraction of a day.
    func clock(_ c: Cell) -> Double? {
        switch c {
        case .empty: return nil
        case .number(let v): return v >= 0 && v < 1 ? (v * 86400).rounded() : nil
        case .text(let s):
            let parts = s.trimmingCharacters(in: .whitespaces).split(whereSeparator: { $0 == ":" || $0 == "." }).map { Int($0) }
            guard parts.count >= 2, parts.count <= 3, parts.allSatisfy({ $0 != nil }) else { return nil }
            let h = parts[0]!, m = parts[1]!, sec = parts.count == 3 ? parts[2]! : 0
            guard h < 24, m < 60, sec < 60 else { return nil }
            return Double(h * 3600 + m * 60 + sec)
        }
    }
}

enum UnitConversion {
    static let asNitrogen = " as n", asPhosphorus = " as p"
    /// Nitrogen or phosphorus → the ion, ratio of the molar masses (N 14.007, P 30.974, O 15.999, H 1.008 g/mol): NO₃ 62.004/14.007,
    /// NO₂ 46.005/14.007, NH₄ 18.039/14.007, PO₄ 94.970/30.974. Derived. nil: the column cannot be given that way.
    static func elementFactor(_ c: ExchangeColumn, nitrogen: Bool) -> Double? {
        switch c {
        case .parameter(.nitrate), .element("no3"): nitrogen ? 62.004 / 14.007 : nil
        case .additional("no2"), .element("no2"): nitrogen ? 46.005 / 14.007 : nil
        case .additional("nh4"), .element("nh4"): nitrogen ? 18.039 / 14.007 : nil
        case .parameter(.phosphate), .element("po4"): nitrogen ? nil : 94.970 / 30.974
        default: nil
        }
    }
    /// Unit without „as n“/„as p“ and the factor to the ion.
    private static func plain(_ unit: String?, _ c: ExchangeColumn) -> (unit: String?, factor: Double) {
        guard let u = unit else { return (nil, 1) }
        for (suffix, nitrogen) in [(asNitrogen, true), (asPhosphorus, false)] where u.hasSuffix(suffix) {
            return (String(u.dropLast(suffix.count)), elementFactor(c, nitrogen: nitrogen) ?? 1)
        }
        return (u, 1)
    }

    /// Value from the file in the app's unit. Sources of the factors:
    /// - KH: 1 °dKH = 0.3566 meq/l (1 °dH = 10 mg/l CaO = 0.1783 mmol/l, alkalinity counts twice) → 1 meq/l = 2.8 °dKH;
    ///   as CaCO₃: 1 meq/l = 50.04 mg/l → 1 °dKH = 17.848 mg/l („ppm“). Derived.
    /// - °F → °C: (F − 32) × 5/9. Density/relative density in kg/m³ or g/l (values > 500) → kg/l.
    /// - µg/l (ppb) → mg/l: ÷ 1000 (values kept in µg/l: mg/l × 1000); µS/cm → mS/cm: ÷ 1000.
    static func value(_ v: Double, column: ExchangeColumn, unit: String?) -> Double {
        let (u, factor) = plain(unit, column)
        let r = converted(v, column: column, unit: u) * factor
        // Converted values without floating point noise (3.0 meq/l → 8.4, not 8.399999999999999)
        return r == v ? v : (r * 1e6).rounded() / 1e6
    }

    private static func converted(_ v: Double, column: ExchangeColumn, unit: String?) -> Double {
        let u = unit ?? ""
        switch column {
        case .parameter(.kh):
            if u.contains("meq") || u.contains("mmol") { return v * 2.8 }
            if u == "ppm" || u == "mg/l" { return v / 17.848 }
            return v
        case .parameter(.temperature):
            return u == "°f" || u == "f" ? (v - 32) * 5 / 9 : v
        case .parameter(.density), .parameter(.relativeDensity):
            return v > 500 ? v / 1000 : v
        case .parameter(.calcium), .parameter(.magnesium), .parameter(.potassium), .parameter(.nitrate), .parameter(.phosphate):
            return u == "µg/l" || u == "ppb" ? v / 1000 : v
        case .additional(let k):
            if k == "conductivity" { return u == "µs/cm" ? v / 1000 : v }
            if k == "orp" { return v }
            // Lab-only values of trace elements are kept in µg/l like the ICP analyses
            if AdditionalParameters.catalog.first(where: { $0.key == k })?.unit == "µg/l" { return u == "mg/l" || u == "ppm" ? v * 1000 : v }
            return u == "µg/l" || u == "ppb" ? v / 1000 : v
        default:
            return v
        }
    }

    /// ICP value in the element's unit (mg/l or µg/l).
    static func element(_ v: Double, key: String, unit: String?) -> Double {
        let (plainUnit, factor) = plain(unit, .element(key))
        let v = factor == 1 ? v : (v * factor * 1e6).rounded() / 1e6
        guard let target = ICPElements.allItems.first(where: { $0.key == key })?.unit, let u = plainUnit else { return v }
        let fileMicro = u == "µg/l" || u == "ppb", fileMilli = u == "mg/l" || u == "ppm"
        if target == "mg/l" && fileMicro { return (v / 1000 * 1e9).rounded() / 1e9 }
        if target == "µg/l" && fileMilli { return (v * 1000 * 1e6).rounded() / 1e6 }
        return v
    }

    /// Short description of a conversion for the preview („meq/l → °dKH“), nil without conversion.
    static func note(column: ExchangeColumn, unit: String?) -> String? {
        guard let u = unit else { return nil }
        switch column {
        case .parameter(let w):
            let probe = value(100, column: column, unit: u)
            return probe == 100 ? nil : "\(u) → \(w.unit)"
        case .additional(let k):
            let probe = value(100, column: column, unit: u)
            let target = AdditionalParameters.catalog.first { $0.key == k }?.unit ?? ""
            return probe == 100 ? nil : "\(u) → \(target)"
        case .element(let k):
            let probe = element(100, key: k, unit: u)
            let target = ICPElements.allItems.first { $0.key == k }?.unit ?? ""
            return probe == 100 ? nil : "\(u) → \(target)"
        default: return nil
        }
    }
}

// MARK: - Parsed file

struct ExchangeItem<T: Sendable>: Sendable {
    /// Tank name from the file; empty = the file names no tank.
    var tank: String
    var value: T
}

public struct ExchangeColumnInfo: Codable, Sendable {
    enum CodingKeys: String, CodingKey { case table, header, target, conversion }
    var table: String
    var header: String
    /// What ReefVista reads from the column (in the language of the request); nil = ignored.
    var target: String?
    var conversion: String?
}

struct ExchangeFile: Sendable {
    var format: ExchangeFormat
    var measurements: [ExchangeItem<MeasurementRecord>] = []
    var icp: [ExchangeItem<ICPAnalysis>] = []
    var columns: [ExchangeColumnInfo] = []
    var warnings: [String] = []
    var warningCount = 0

    mutating func warn(_ text: String) {
        warningCount += 1
        if warnings.count < 20 { warnings.append(text) }
    }

    /// Exports of earlier versions hold an ICP measurement per analysis (copy of the lab values). The analysis stands in the
    /// measurement list itself since 2026-12-08: a mere copy of an analysis of the same file (same tank, at most a day apart)
    /// is left out. Other ICP measurements are decided on import against the analyses already stored (`Store.labCopyOfStored`).
    mutating func dropLabCopies() {
        measurements = measurements.filter { item in
            item.value.source != "icp" || !icp.contains { a in
                a.tank.lowercased() == item.tank.lowercased() && abs(a.value.date - item.value.time) <= 86400 && a.value.isLabCopy(item.value)
            }
        }
    }

    /// Own XML/JSON exports of format 1 stored copper and iron in mg/l; since format 2 (schema version 17) they are in µg/l.
    mutating func convertOldUnits(format: Int) {
        guard format < 2 else { return }
        for i in measurements.indices {
            guard var a = measurements[i].value.additional else { continue }
            for k in AdditionalParameters.microgramsSinceVersion17 { if let x = a[k] { a[k] = (x * 1000 * 1e6).rounded() / 1e6 } }
            measurements[i].value.additional = a
        }
    }
}

enum ExchangeReader {
    static func read(_ data: Data, name: String) throws -> ExchangeFile {
        guard !data.isEmpty else { throw ExchangeError.empty }
        let format = try ExchangeFormat.detect(name: name, data: data)
        var file = ExchangeFile(format: format)
        switch format {
        case .csv:
            let base = (name as NSString).deletingPathExtension
            let table = try limited(CSV.read(data, name: base.isEmpty ? "CSV" : base))
            if ATIExport.matches(table) { ATIExport.add(table, to: &file) } else { add(table, to: &file) }
        case .xlsx:
            let tables = try XLSX.read(data)
            guard !tables.isEmpty else { throw ExchangeError.noData(nil) }
            for t in tables { add(try limited(t), to: &file) }
        case .xml:
            let root = try XMLNode.parse(data)
            if root.name == "reefvista" { readOwnXML(root, into: &file); file.convertOldUnits(format: Int(root.attributes["format"] ?? "") ?? 1) } else {
                guard let t = try genericTable(root) else { throw ExchangeError.noData(nil) }
                add(t, to: &file)
            }
        case .json:
            guard let json = try? JSONSerialization.jsonObject(with: data) else { throw ExchangeError.unreadable("JSON") }
            if let d = json as? [String: Any], d["format"] as? String == "reefvista" {
                readOwnJSON(d, into: &file)
                file.convertOldUnits(format: (d["formatVersion"] as? NSNumber)?.intValue ?? 1)
            } else {
                let tables = try genericTables(json)
                guard !tables.isEmpty else { throw ExchangeError.noData(nil) }
                for t in tables { add(t, to: &file) }
            }
        }
        file.dropLabCopies()
        if file.measurements.isEmpty && file.icp.isEmpty { throw ExchangeError.noData(file.warnings.first) }
        return file
    }

    // MARK: Tables (CSV, Excel, other XML/JSON)

    /// The column limit for CSV and Excel too (until 2026-12-06 only XML and JSON had it; 400,000 columns kept the server busy).
    static func limited(_ table: Table) throws -> Table {
        guard table.headers.count <= ExchangeLimit.columns else { throw ExchangeError.tooLarge }
        return table
    }

    static func add(_ table: Table, to file: inout ExchangeFile) {
        let m = ColumnNames.map(table.headers)
        let dateColumns = m.columns.indices.filter { [.time, .date, .analysisDate].contains(m.columns[$0]) }
        let order = CellReader.slashOrder(table.rows.flatMap { row in dateColumns.compactMap { row.indices.contains($0) ? row[$0].text : nil } })
        if order.ambiguous { file.warn(T(order.monthFirst ? "exchange.monthFirst" : "exchange.dayFirst", ["table": table.name])) }
        let reader = CellReader(decimalComma: table.decimalComma, monthFirst: order.monthFirst)
        for (i, h) in table.headers.enumerated() where !h.isEmpty {
            let c = m.columns[i]
            file.columns.append(ExchangeColumnInfo(table: table.name, header: h, target: c?.label,
                                                   conversion: c.flatMap { UnitConversion.note(column: $0, unit: m.units[i]) }))
        }
        func index(_ c: ExchangeColumn) -> Int? { m.columns.firstIndex(of: c) }
        var dateColumn = index(.time) ?? index(.date) ?? index(.clock)
        let clockColumn = index(.clock).flatMap { $0 == dateColumn ? nil : $0 }
        if dateColumn == nil, m.kind == .icp, let a = index(.analysisDate) {
            // e.g. the export of Tropic Marin and Fauna Marin: only the analysis date; the sampling date is not in the file
            dateColumn = a
            if !table.rows.isEmpty { file.warn(T("exchange.analysisDateAsDate", ["table": table.name])) }
        }
        guard let dateColumn else {
            if !table.rows.isEmpty { file.warn(T("exchange.noDateColumn", ["table": table.name])) }
            return
        }
        let labExport = m.kind == .icp ? ColumnNames.labExport(table.headers) : nil
        let calendar = Calendar.current
        for (r, row) in table.rows.enumerated() {
            func cell(_ i: Int?) -> Cell { i.flatMap { row.indices.contains($0) ? row[$0] : nil } ?? .empty }
            if row.allSatisfy({ $0.text == nil }) { continue }
            let rowName = "\(table.name) \(r + 2)"
            guard var time = reader.date(cell(dateColumn)) else {
                file.warn(T("exchange.rowDate", ["row": rowName])); continue
            }
            if let clock = reader.clock(cell(clockColumn)) {
                // hours and minutes on the calendar day, not seconds after midnight: on the days the clock changes they differ by an hour
                // (code review 47)
                let day = calendar.startOfDay(for: Date(timeIntervalSince1970: time))
                let c = Int(clock)
                time = calendar.date(bySettingHour: c / 3600, minute: c % 3600 / 60, second: c % 60, of: day)?.timeIntervalSince1970
                    ?? day.timeIntervalSince1970 + clock
            }
            let tank = cell(index(.tank)).text?.trimmingCharacters(in: .whitespaces) ?? ""
            switch m.kind {
            case .measurements:
                var rec = MeasurementRecord(time: time)
                for (i, c) in m.columns.enumerated() {
                    guard let c else { continue }
                    let value = cell(i)
                    switch c {
                    case .parameter(let w):
                        if let v = reader.number(value, decimalDot: [.density, .relativeDensity, .ph].contains(w)) { rec[w] = UnitConversion.value(v, column: c, unit: m.units[i]) }
                        else if let t = value.text, !reader.notDetectable(value) {
                            file.warn(T("exchange.rowNumber", ["row": rowName, "column": table.headers[i], "value": t]))
                        }
                    case .additional(let k):
                        if let v = reader.number(value) {
                            var a = rec.additional ?? [:]; a[k] = UnitConversion.value(v, column: c, unit: m.units[i]); rec.additional = a
                        } else if let t = value.text, !reader.notDetectable(value) {
                            file.warn(T("exchange.rowNumber", ["row": rowName, "column": table.headers[i], "value": t]))
                        }
                    case .note: rec.note = value.text
                    case .source: rec.source = value.text
                    default: break
                    }
                }
                guard rec.hasValues || rec.note != nil else { file.warn(T("exchange.rowEmpty", ["row": rowName])); continue }
                file.measurements.append(ExchangeItem(tank: tank, value: rec))
            case .icp:
                var values: [ICPValue] = []
                for (i, c) in m.columns.enumerated() {
                    guard case .element(let k)? = c else { continue }
                    let value = cell(i)
                    if reader.notDetectable(value) || reader.number(value) == 0 {
                        // A lab never reports exactly 0: it means below the detection limit (Tropic Marin export, share page)
                        values.append(ICPValue(element: k, value: nil, status: .notDetectable))
                    } else if let v = reader.number(value) {
                        values.append(ICPValue(element: k, value: UnitConversion.element(v, key: k, unit: m.units[i]), status: .measured))
                    } else if let t = value.text {
                        file.warn(T("exchange.rowNumber", ["row": rowName, "column": table.headers[i], "value": t]))
                    }
                }
                guard !values.isEmpty else { file.warn(T("exchange.rowEmpty", ["row": rowName])); continue }
                let lab = cell(index(.lab)).text ?? labExport?.name ?? "ICP"
                let number = cell(index(.number)).text
                let link = cell(index(.link)).text
                    ?? labExport.flatMap { l in number.flatMap { try? ICPImport.link(lab: l, analysisNumber: $0) } }
                var a = ICPAnalysis(id: analysisId(lab: lab, number: number, date: time), lab: lab, analysisNumber: number, date: time,
                                    link: link, source: "import", values: values,
                                    imported: Date().timeIntervalSince1970)
                a.sampleId = cell(index(.sampleId)).text
                a.analysisDate = reader.date(cell(index(.analysisDate)))
                file.icp.append(ExchangeItem(tank: tank, value: a))
            }
        }
    }

    /// Like the share-link import: „fm-<number>“ / „tm-<number>“, other labs by name; without number by date.
    static func analysisId(lab: String, number: String?, date: Double) -> String {
        let n = ColumnNames.normalized(lab)
        let short = n.contains("faunamarin") ? "fm" : n.contains("tropicmarin") ? "tm" : (n.isEmpty ? "icp" : n)
        if let number, !number.isEmpty { return "\(short)-\(number)" }
        return "\(short)-\(Int(date))"
    }

    /// Repeated element of any XML file (the one occurring most often with leaf children or attributes) as a table.
    static func genericTable(_ root: XMLNode) throws -> Table? {
        var groups: [String: [XMLNode]] = [:]
        func walk(_ n: XMLNode) {
            let leafs = n.children.filter { $0.children.isEmpty }
            if !n.children.isEmpty && leafs.count == n.children.count || (!n.attributes.isEmpty && n.children.isEmpty && n !== root) {
                groups[n.name, default: []].append(n)
            }
            for c in n.children { walk(c) }
        }
        walk(root)
        guard let best = groups.max(by: { $0.value.count < $1.value.count })?.value, !best.isEmpty else { return nil }
        var headers: [String] = [], seen = Set<String>()
        for n in best {
            for k in n.attributes.keys.sorted() where seen.insert(k).inserted { headers.append(k) }
            for c in n.children where seen.insert(c.name).inserted { headers.append(c.name) }
        }
        guard headers.count <= ExchangeLimit.columns, headers.count * best.count <= ExchangeLimit.cells else { throw ExchangeError.tooLarge }
        let rows: [[Cell]] = best.map { n in
            var texts: [String: String] = [:]   // first child of each name, like `child(_:)`, without searching for every column
            for c in n.children where texts[c.name] == nil { texts[c.name] = c.text }
            return headers.map { h in
                let t = n.attributes[h] ?? texts[h]
                return t.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : Cell.text($0) } ?? .empty
            }
        }
        return Table(name: best[0].name, headers: headers, rows: rows)
    }

    /// JSONSerialization returns true/false as NSNumber too; those are no numbers.
    static func isBoolean(_ n: NSNumber) -> Bool {
        #if canImport(Darwin)
        CFGetTypeID(n) == CFBooleanGetTypeID()
        #else
        String(cString: n.objCType) == "c"  // Linux: booleans are __NSCFBoolean with type "c", numbers "i"/"q"/"d"
        #endif
    }

    /// Arrays of objects in any JSON file (top level or one level down) as tables.
    static func genericTables(_ json: Any) throws -> [Table] {
        func table(_ name: String, _ list: [Any]) throws -> Table? {
            let objects = list.compactMap { $0 as? [String: Any] }
            guard !objects.isEmpty else { return nil }
            var headers: [String] = [], seen = Set<String>()
            for o in objects { for k in o.keys.sorted() where seen.insert(k).inserted { headers.append(k) } }
            guard headers.count <= ExchangeLimit.columns, headers.count * objects.count <= ExchangeLimit.cells else { throw ExchangeError.tooLarge }
            let rows: [[Cell]] = objects.map { o in
                headers.map { h in
                    switch o[h] {
                    case let n as NSNumber where !isBoolean(n): .number(n.doubleValue)
                    case let s as String: s.isEmpty ? .empty : .text(s)
                    default: .empty
                    }
                }
            }
            return Table(name: name, headers: headers, rows: rows)
        }
        if let list = json as? [Any] { return try table("JSON", list).map { [$0] } ?? [] }
        guard let d = json as? [String: Any] else { return [] }
        return try d.keys.sorted().compactMap { k in try (d[k] as? [Any]).flatMap { try table(k, $0) } }
    }

    // MARK: ReefVista's own XML and JSON

    static func readOwnXML(_ root: XMLNode, into file: inout ExchangeFile) {
        let reader = CellReader(decimalComma: false)
        for (i, n) in (root.child("measurements")?.all("measurement") ?? []).enumerated() {
            guard let time = n.attributes["time"].flatMap({ reader.date(.text($0)) }) else {
                file.warn(T("exchange.rowDate", ["row": "measurement \(i + 1)"])); continue
            }
            var rec = MeasurementRecord(time: time)
            rec.source = n.attributes["source"]
            for c in n.children {
                if c.name == "note" { rec.note = c.text.isEmpty ? nil : c.text; continue }
                guard let v = reader.number(.text(c.text)) else { continue }
                if let w = WaterParameter(rawValue: c.name) { rec[w] = v }
                else if AdditionalParameters.keys.contains(c.name) { var a = rec.additional ?? [:]; a[c.name] = v; rec.additional = a }
            }
            file.measurements.append(ExchangeItem(tank: n.attributes["tank"] ?? "", value: rec))
        }
        for (i, n) in (root.child("icpAnalyses")?.all("icpAnalysis") ?? []).enumerated() {
            guard let date = n.attributes["date"].flatMap({ reader.date(.text($0)) }) else {
                file.warn(T("exchange.rowDate", ["row": "icpAnalysis \(i + 1)"])); continue
            }
            let lab = n.attributes["lab"] ?? "ICP"
            let values: [ICPValue] = n.all("element").compactMap { e in
                guard let k = e.attributes["key"] else { return nil }
                let status = ICPValue.Status(rawValue: e.attributes["status"] ?? "") ?? .measured
                var v = ICPValue(element: k, value: status == .measured ? reader.number(.text(e.text)) : nil, status: status)
                v.idealMin = e.attributes["idealMin"].flatMap { reader.number(.text($0)) }
                v.idealMax = e.attributes["idealMax"].flatMap { reader.number(.text($0)) }
                return v
            }
            var a = ICPAnalysis(id: n.attributes["id"] ?? analysisId(lab: lab, number: n.attributes["number"], date: date), lab: lab,
                                analysisNumber: n.attributes["number"], date: date, link: n.attributes["link"],
                                source: n.attributes["source"] ?? "import", values: values, imported: Date().timeIntervalSince1970)
            a.sampleId = n.attributes["sampleId"]
            a.analysisDate = n.attributes["analysisDate"].flatMap { reader.date(.text($0)) }
            a.linkedMeasurementTime = n.attributes["linkedMeasurement"].flatMap { reader.date(.text($0)) }
            file.icp.append(ExchangeItem(tank: n.attributes["tank"] ?? "", value: a))
        }
    }

    static func readOwnJSON(_ d: [String: Any], into file: inout ExchangeFile) {
        for (i, var o) in ((d["measurements"] as? [[String: Any]]) ?? []).enumerated() {
            let tank = o.removeValue(forKey: "tank") as? String ?? ""
            for k in ["id", "tankId", "salinityCalculated", "acalcId"] { o.removeValue(forKey: k) }
            guard let data = try? JSONSerialization.data(withJSONObject: o), var rec = try? JSONDecoder().decode(MeasurementRecord.self, from: data) else {
                file.warn(T("exchange.rowDate", ["row": "measurements \(i + 1)"])); continue
            }
            rec.cleanAdditional()
            file.measurements.append(ExchangeItem(tank: tank, value: rec))
        }
        for (i, var o) in ((d["icpAnalyses"] as? [[String: Any]]) ?? []).enumerated() {
            let tank = o.removeValue(forKey: "tank") as? String ?? ""
            for k in ["tankId", "measurementId", "measurementGenerated", "measurementLinkedByHand"] { o.removeValue(forKey: k) }
            guard let data = try? JSONSerialization.data(withJSONObject: o), let a = try? JSONDecoder().decode(ICPAnalysis.self, from: data) else {
                file.warn(T("exchange.rowDate", ["row": "icpAnalyses \(i + 1)"])); continue
            }
            file.icp.append(ExchangeItem(tank: tank, value: a))
        }
    }
}

// MARK: - Export

enum ExchangeWriter {
    /// Version of the own XML and JSON format: 2 since 2026-11-24 (copper and iron in µg/l instead of mg/l).
    static let formatVersion = 2

    struct Export { var data: Data; var fileName: String; var contentType: String }

    /// Origins kept on a re-import; the notes of the dosing and the salt calculator too (code review 25).
    static let ownSources: Set<String> = ["app", "aquacalculator", "icp", "import", "dosing", "salt"]

    static func dateText(_ t: Double) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = .current; f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.string(from: Date(timeIntervalSince1970: t))
    }

    static func isoText(_ t: Double) -> String {
        let f = ISO8601DateFormatter(); f.timeZone = .current
        return f.string(from: Date(timeIntervalSince1970: t))
    }

    /// Excel serial number in local time.
    static func excelDate(_ t: Double) -> Double {
        (t + Double(TimeZone.current.secondsFromGMT(for: Date(timeIntervalSince1970: t)))) / 86400 + 25569
    }

    static func header(_ name: String, _ unit: String) -> String { unit.isEmpty ? name : "\(name) (\(unit))" }

    static func notDetectableText() -> String { T("exchange.notDetectable") }

    struct Rows { var headers: [String]; var rows: [[Cell]]; var dateColumns: Set<Int>; var widths: [Int: Double] }

    static func measurementRows(_ list: [(String, MeasurementRecord)], excel: Bool) -> Rows {
        let parameters = WaterParameter.allCases.filter { w in list.contains { $0.1[w] != nil } }
        let additional = AdditionalParameters.catalog.filter { a in list.contains { $0.1.additional?[a.key] != nil } }
        var headers = [T("exchange.colTank"), T("exchange.colTime")]
        headers += parameters.map { header(Names.t($0.name), $0.unit) }
        headers += additional.map { header(Names.t($0.name), $0.unit) }
        headers += [T("exchange.colNote"), T("exchange.colSource")]
        let rows: [[Cell]] = list.map { tank, m in
            var r: [Cell] = [.text(tank), excel ? .number(excelDate(m.time)) : .text(dateText(m.time))]
            r += parameters.map { m[$0].map(Cell.number) ?? .empty }
            r += additional.map { m.additional?[$0.key].map(Cell.number) ?? .empty }
            r += [m.note.map(Cell.text) ?? .empty, m.source.map(Cell.text) ?? .empty]
            return r
        }
        return Rows(headers: headers, rows: rows, dateColumns: [1], widths: [0: 14, 1: 17, headers.count - 2: 40])
    }

    static func icpRows(_ list: [(String, ICPAnalysis)], excel: Bool) -> Rows {
        let elements = ICPElements.allItems.filter { e in list.contains { $0.1.value(e.key) != nil && $0.1.value(e.key)?.status != .notMeasured } }
        var headers = [T("exchange.colTank"), T("exchange.colLab"), T("exchange.colSamplingDate"), T("exchange.colAnalysisDate"),
                       T("exchange.colNumber"), T("exchange.colSampleId"), T("exchange.colLink")]
        headers += elements.map { header(Names.t($0.name), $0.unit) }
        func date(_ t: Double?) -> Cell { t.map { excel ? .number(excelDate($0)) : .text(dateText($0)) } ?? .empty }
        let rows: [[Cell]] = list.map { tank, a in
            var r: [Cell] = [.text(tank), .text(a.lab), date(a.date), date(a.analysisDate),
                             a.analysisNumber.map(Cell.text) ?? .empty, a.sampleId.map(Cell.text) ?? .empty, a.link.map(Cell.text) ?? .empty]
            r += elements.map { e in
                guard let v = a.value(e.key) else { return .empty }
                switch v.status {
                case .measured: return v.value.map(Cell.number) ?? .empty
                case .notDetectable: return .text(notDetectableText())
                case .notMeasured: return .empty
                }
            }
            return r
        }
        return Rows(headers: headers, rows: rows, dateColumns: [2, 3], widths: [0: 14, 1: 14, 2: 17, 3: 17, 6: 30])
    }

    static func export(format: ExchangeFormat, content: ExchangeContent, measurements: [(String, MeasurementRecord)],
                       icp: [(String, ICPAnalysis)], fileTag: String) throws -> Export {
        let day = String(dateText(Date().timeIntervalSince1970).prefix(10))
        let what = switch content {
        case .measurements: T("exchange.fileMeasurements")
        case .icp: T("exchange.fileICP")
        case .all: T("exchange.fileAll")
        }
        let fileName = (["ReefVista", what] + (fileTag.isEmpty ? [] : [fileTag]) + [day]).joined(separator: "-") + "." + format.rawValue
        let withMeasurements = content != .icp, withICP = content != .measurements
        let data: Data
        switch format {
        case .csv:
            let semicolon = NumberFormat.decimalComma   // like Excel in the device's region: decimal comma with semicolons (since 2026-12-05)
            let r = content == .icp ? icpRows(icp, excel: false) : measurementRows(measurements, excel: false)
            data = CSV.write(headers: r.headers, rows: r.rows, separator: semicolon ? ";" : ",", decimalComma: semicolon)
        case .xlsx:
            var sheets: [XLSX.Sheet] = []
            if withMeasurements {
                let r = measurementRows(measurements, excel: true)
                sheets.append(.init(name: T("exchange.sheetMeasurements"), headers: r.headers, rows: r.rows, dateColumns: r.dateColumns, widths: r.widths))
            }
            if withICP {
                let r = icpRows(icp, excel: true)
                sheets.append(.init(name: T("exchange.sheetICP"), headers: r.headers, rows: r.rows, dateColumns: r.dateColumns, widths: r.widths))
            }
            data = XLSX.write(sheets)
        case .xml:
            data = Data(xml(measurements: withMeasurements ? measurements : [], icp: withICP ? icp : []).utf8)
        case .json:
            data = try json(measurements: withMeasurements ? measurements : nil, icp: withICP ? icp : nil)
        }
        return Export(data: data, fileName: fileName, contentType: format.contentType)
    }

    static func xml(measurements: [(String, MeasurementRecord)], icp: [(String, ICPAnalysis)]) -> String {
        func a(_ name: String, _ v: String?) -> String { v.map { " \(name)=\"\(XMLText.escape($0))\"" } ?? "" }
        var x = #"<?xml version="1.0" encoding="UTF-8"?>"# + "\n"
        x += #"<reefvista format="\#(ExchangeWriter.formatVersion)"\#(a("version", AppVersion.version))\#(a("exported", isoText(Date().timeIntervalSince1970)))>"# + "\n"
        x += "  <measurements>\n"
        for (tank, m) in measurements {
            x += "    <measurement\(a("tank", tank))\(a("time", isoText(m.time)))\(a("source", m.source))>\n"
            for w in WaterParameter.allCases { if let v = m[w] { x += "      <\(w.rawValue)>\(Plain.number(v))</\(w.rawValue)>\n" } }
            for p in AdditionalParameters.catalog { if let v = m.additional?[p.key] { x += "      <\(p.key)>\(Plain.number(v))</\(p.key)>\n" } }
            if let n = m.note { x += "      <note>\(XMLText.escape(n))</note>\n" }
            x += "    </measurement>\n"
        }
        x += "  </measurements>\n  <icpAnalyses>\n"
        for (tank, i) in icp {
            x += "    <icpAnalysis\(a("id", i.id))\(a("tank", tank))\(a("lab", i.lab))\(a("date", isoText(i.date)))"
            x += "\(a("analysisDate", i.analysisDate.map(isoText)))\(a("number", i.analysisNumber))\(a("sampleId", i.sampleId))"
            x += "\(a("link", i.link))\(a("source", i.source))\(a("linkedMeasurement", i.linkedMeasurementTime.map(isoText)))>\n"
            for v in i.values {
                let unit = ICPElements.allItems.first { $0.key == v.element }?.unit
                x += "      <element\(a("key", v.element))\(a("unit", unit))\(a("status", v.status.rawValue))"
                x += "\(a("idealMin", v.idealMin.map(Plain.number)))\(a("idealMax", v.idealMax.map(Plain.number)))>"
                x += "\(v.value.map(Plain.number) ?? "")</element>\n"
            }
            x += "    </icpAnalysis>\n"
        }
        x += "  </icpAnalyses>\n</reefvista>\n"
        return x
    }

    static func json(measurements: [(String, MeasurementRecord)]?, icp: [(String, ICPAnalysis)]?) throws -> Data {
        var d: [String: Any] = ["format": "reefvista", "formatVersion": formatVersion, "version": AppVersion.version,
                                "exported": isoText(Date().timeIntervalSince1970)]
        if let measurements {
            d["measurements"] = try measurements.map { tank, m in
                var o = try Store.dictionary(m)
                for k in ["id", "tankId", "salinityCalculated"] { o.removeValue(forKey: k) }
                o["tank"] = tank
                o["timeISO"] = isoText(m.time)
                return o
            }
        }
        if let icp {
            d["icpAnalyses"] = try icp.map { tank, a in
                var o = try Store.dictionary(a)
                for k in ["tankId", "measurementId", "measurementGenerated", "measurementLinkedByHand"] { o.removeValue(forKey: k) }
                o["tank"] = tank
                o["dateISO"] = isoText(a.date)
                if let t = a.linkedMeasurementTime { o["linkedMeasurementISO"] = isoText(t) }
                return o
            }
        }
        return try JSONSerialization.data(withJSONObject: d, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }
}

// MARK: - Preview and import

public struct ExchangePreview: Codable, Sendable, ResponseEncodable {
    enum CodingKeys: String, CodingKey { case format, measurements, icp, tanks, columns, warnings, warningCount }
    public struct Part: Codable, Sendable {
        enum CodingKeys: String, CodingKey { case count, duplicates, first, last }
        var count: Int
        /// Already present with the suggested tanks (skipped on import).
        var duplicates: Int
        var first: Double?
        var last: Double?
    }
    public struct TankEntry: Codable, Sendable {
        enum CodingKeys: String, CodingKey { case name, measurementCount, icpCount, suggestedTankId }
        /// Name in the file; empty = rows without tank.
        var name: String
        var measurementCount: Int
        var icpCount: Int
        /// Suggested ReefVista tank; nil = create a new tank with this name.
        var suggestedTankId: Int?
    }
    var format: String
    var measurements: Part
    var icp: Part
    var tanks: [TankEntry]
    var columns: [ExchangeColumnInfo]
    var warnings: [String]
    var warningCount: Int
}

public struct ExchangeOptions: Codable, Sendable {
    enum CodingKeys: String, CodingKey { case measurements, icp, tanks }
    public struct TankChoice: Codable, Sendable {
        enum CodingKeys: String, CodingKey { case name, tankId }
        var name: String
        /// nil = new tank.
        var tankId: Int?
    }
    var measurements: Bool?
    var icp: Bool?
    var tanks: [TankChoice]?
}

public struct ExchangeResult: Codable, Sendable, ResponseEncodable {
    enum CodingKeys: String, CodingKey { case measurementsCreated, measurementsSkipped, icpCreated, icpSkipped, tanksCreated, warnings, warningCount }
    var measurementsCreated = 0
    var measurementsSkipped = 0
    var icpCreated = 0
    var icpSkipped = 0
    var tanksCreated: [String] = []
    var warnings: [String] = []
    var warningCount = 0
}

extension Store {
    /// Tank for a name in the file: same name; for the empty name the current tank; otherwise the unused tank of a new
    /// installation (only tank, no data, default name) – each at most once (`used`).
    func exchangeSuggestion(_ name: String, current: Int, used: inout Set<Int>) throws -> Int? {
        if name.isEmpty { return current }
        if let id = try db.query("SELECT id FROM tank WHERE name = ? COLLATE NOCASE", [.text(name)]).first?["id"]?.int { used.insert(id); return id }
        let all = try tanks()
        if all.count == 1, let only = all.first, only.measurementCount == 0, only.icpCount == 0, !used.contains(only.id),
           AppSettings.isDefaultName(only.name) {
            used.insert(only.id)
            return only.id
        }
        return nil
    }

    func tankNames(_ file: ExchangeFile) throws -> [String] {
        var names: [String] = [], seen = Set<String>()
        for n in file.measurements.map(\.tank) + file.icp.map(\.tank) where seen.insert(n.lowercased()).inserted {
            names.append(n)
            guard names.count <= ExchangeLimit.tanks else { throw ExchangeError.tooManyTanks }
        }
        return names
    }

    func existingTimes(tank: Int) throws -> [Double] {
        try db.query("SELECT time FROM measurement WHERE tankId = ? ORDER BY time", [.integer(Int64(tank))]).compactMap { $0["time"]?.double }
    }

    /// An entry within a minute of `t` in the sorted list (binary search: a linear one made big imports slow).
    static func contains(_ sorted: [Double], near t: Double, within: Double = 60) -> Bool {
        var lo = 0, hi = sorted.count
        while lo < hi { let mid = (lo + hi) / 2; if sorted[mid] < t - within { lo = mid + 1 } else { hi = mid } }
        return lo < sorted.count && sorted[lo] <= t + within
    }

    /// ICP measurement of an earlier version that is a mere copy of an analysis already stored in `tank` (at most a day apart).
    func labCopyOfStored(_ m: MeasurementRecord, tank: Int) throws -> Bool {
        guard m.source == "icp" else { return false }
        return try icpAnalyses(tank: tank).contains { abs($0.date - m.time) <= 86400 && $0.isLabCopy(m) }
    }

    func exchangePreview(_ file: ExchangeFile, current: Int) throws -> ExchangePreview {
        var used = Set<Int>()
        var map: [String: Int?] = [:]
        var entries: [ExchangePreview.TankEntry] = []
        var counts: [String: (measurements: Int, icp: Int)] = [:]
        for m in file.measurements { counts[m.tank.lowercased(), default: (0, 0)].measurements += 1 }
        for i in file.icp { counts[i.tank.lowercased(), default: (0, 0)].icp += 1 }
        for n in try tankNames(file) {
            let s = try exchangeSuggestion(n, current: current, used: &used)
            map[n.lowercased()] = s
            let c = counts[n.lowercased()] ?? (0, 0)
            entries.append(.init(name: n, measurementCount: c.measurements, icpCount: c.icp, suggestedTankId: s))
        }
        var times: [Int: [Double]] = [:]
        var duplicates = 0
        for m in file.measurements {
            guard let tank = map[m.tank.lowercased()] ?? nil else { continue }
            if times[tank] == nil { times[tank] = try existingTimes(tank: tank) }
            if try Self.contains(times[tank]!, near: m.value.time) || labCopyOfStored(m.value, tank: tank) { duplicates += 1 }
        }
        var icpDuplicates = 0
        for i in file.icp {
            guard let tank = map[i.tank.lowercased()] ?? nil else { continue }
            var a = i.value; a.tankId = tank
            if try icpSame(a) != nil { icpDuplicates += 1 }
        }
        let mt = file.measurements.map(\.value.time), it = file.icp.map(\.value.date)
        return ExchangePreview(format: file.format.rawValue,
                               measurements: .init(count: file.measurements.count, duplicates: duplicates, first: mt.min(), last: mt.max()),
                               icp: .init(count: file.icp.count, duplicates: icpDuplicates, first: it.min(), last: it.max()),
                               tanks: entries, columns: file.columns, warnings: file.warnings, warningCount: file.warningCount)
    }

    /// Everything or nothing: an error in the middle leaves no half import behind (code review 2026-12-24).
    func exchangeImport(_ file: ExchangeFile, options: ExchangeOptions, current: Int) throws -> ExchangeResult {
        try db.transaction { try importAll(file, options: options, current: current) }
    }

    private func importAll(_ file: ExchangeFile, options: ExchangeOptions, current: Int) throws -> ExchangeResult {
        var result = ExchangeResult(warnings: file.warnings, warningCount: file.warningCount)
        // Tanks: the user's choice, otherwise the suggestion; nil = new tank
        var used = Set<Int>()
        var map: [String: Int] = [:]
        let known = Set(try tanks().map(\.id))
        for n in try tankNames(file) {
            let choice = options.tanks?.first { $0.name.caseInsensitiveCompare(n) == .orderedSame }
            var target: Int? = choice != nil ? choice!.tankId : try exchangeSuggestion(n, current: current, used: &used)
            if let t = target, !known.contains(t) { target = nil }
            if let t = target {
                // The unused tank of a new installation takes over the name from the file
                var e = try settings(tank: t)
                if !n.isEmpty, AppSettings.isDefaultName(e.tankName), let info = try tanks().first(where: { $0.id == t }),
                   info.measurementCount == 0, info.icpCount == 0 {
                    e.tankName = n
                    try setSettings(e, tank: t)
                }
                map[n.lowercased()] = t
            } else {
                let name = n.isEmpty ? T("tank.defaultName") : n
                map[n.lowercased()] = try createTank(AppSettings.newTank(name: name, volume: 100, template: try settings(tank: current)))
                result.tanksCreated.append(name)
            }
        }
        if options.measurements ?? true {
            // compared with what the tank had before: entries of the same file may be less than a minute apart (a water change and a
            // measurement recorded one after the other); within the file only an identical entry is a duplicate
            var times: [Int: [Double]] = [:], seen: [Int: [MeasurementRecord]] = [:]
            for item in file.measurements.sorted(by: { $0.value.time < $1.value.time }) {
                guard let tank = map[item.tank.lowercased()] else { continue }
                if times[tank] == nil { times[tank] = try existingTimes(tank: tank) }
                if try Self.contains(times[tank]!, near: item.value.time) || labCopyOfStored(item.value, tank: tank) {
                    result.measurementsSkipped += 1; continue
                }
                // an ICP measurement of an earlier version with values of its own comes in as own measurement
                var m = item.value.source == "icp" ? ICPAnalysis.ownAgain(item.value) : item.value
                m.id = nil
                m.tankId = tank
                m.acalcId = nil
                m.salinityCalculated = nil
                m.cleanAdditional()
                if !(m.source.map(ExchangeWriter.ownSources.contains) ?? false) { m.source = "import" }
                // sorted by time: only the entries of the same second can be the same
                if seen[tank]?.first?.time != m.time { seen[tank] = [] }
                if seen[tank]!.contains(m) { result.measurementsSkipped += 1; continue }
                seen[tank]!.append(m)
                _ = try createMeasurement(m)
                result.measurementsCreated += 1
            }
        }
        if options.icp ?? true {
            for item in file.icp.sorted(by: { $0.value.date < $1.value.date }) {
                guard let tank = map[item.tank.lowercased()] else { continue }
                var a = item.value
                a.tankId = tank
                a.measurementId = nil
                a.measurementGenerated = nil
                a.measurementLinkedByHand = nil
                a.values = a.values.filter { v in ICPElements.allItems.contains { $0.key == v.element } }
                guard !a.values.isEmpty else { continue }
                if try icpSame(a) != nil { result.icpSkipped += 1; continue }
                let linkTime = a.linkedMeasurementTime
                let saved = try importICP(a).analysis
                // the link set by hand on the exporting server: the measurement at the same time (± 1 minute) in this tank
                if let t = linkTime, let m = try measurements(tank: tank, since: t - 60).last(where: { $0.time <= t + 60 && $0.source != "icp" }),
                   let mid = m.id {
                    _ = try linkICP(id: saved.id, measurementId: mid)
                }
                result.icpCreated += 1
            }
        }
        return result
    }
}

// MARK: - HTTP

enum ExchangeAPI {
    static func httpError(_ e: Error) -> HTTPError {
        switch e {
        case ExchangeError.empty: HTTPError(.badRequest, message: T("exchange.empty"))
        case ExchangeError.oldExcel: HTTPError(.badRequest, message: T("exchange.oldExcel"))
        case ExchangeError.numbers: HTTPError(.badRequest, message: T("exchange.numbers"))
        case ExchangeError.noData(let why): HTTPError(.badRequest, message: T("exchange.noData") + (why.map { " " + $0 } ?? ""))
        case ExchangeError.unreadable(let what): HTTPError(.badRequest, message: T("exchange.unreadable", ["format": what]))
        case ExchangeError.tooLarge:
            HTTPError(.badRequest, message: T("exchange.tooLarge", ["cells": "\(ExchangeLimit.cells)", "columns": "\(ExchangeLimit.columns)"]))
        case ExchangeError.tooManyTanks: HTTPError(.badRequest, message: T("exchange.tooManyTanks", ["count": "\(ExchangeLimit.tanks)"]))
        case let e as HTTPError: e
        default: HTTPError(.badRequest, message: T("exchange.unreadable", ["format": "\(e)"]))
        }
    }

    static func read(_ req: Request) async throws -> ExchangeFile {
        let body = try await req.body.collect(upTo: 50 * 1024 * 1024)
        let name = req.uri.queryParameters.get("name") ?? ""
        do { return try ExchangeReader.read(Data(buffer: body), name: name) } catch { throw httpError(error) }
    }

    /// File name for Content-Disposition: ASCII fallback plus RFC 5987 form.
    static func disposition(_ name: String) -> String {
        let ascii = String(name.unicodeScalars.map { $0.isASCII && $0 != "\"" ? Character($0) : "_" })
        let encoded = name.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(["-", ".", "_"])) ?? ascii
        return "attachment; filename=\"\(ascii)\"; filename*=UTF-8''\(encoded)"
    }

    static func add(to api: RouterGroup<ReefRequestContext>, store: Store) {
        api.get("export") { req, _ -> Response in
            let q = req.uri.queryParameters
            guard let format = q.get("format").flatMap(ExchangeFormat.init(rawValue:)) else {
                throw HTTPError(.badRequest, message: T("exchange.unknownFormat"))
            }
            let content = q.get("content").flatMap(ExchangeContent.init(rawValue:)) ?? .measurements
            if format == .csv && content == .all { throw HTTPError(.badRequest, message: T("exchange.csvOneTable")) }
            let allTanks = try await store.tanks()
            let current = try await API.tankId(store, req)
            let chosen = q.get("scope") == "all" ? allTanks : allTanks.filter { $0.id == current }
            var measurements: [(String, MeasurementRecord)] = []
            var icp: [(String, ICPAnalysis)] = []
            for t in chosen {
                if content != .icp { measurements += try await store.measurements(tank: t.id).map { (t.name, $0) } }
                if content != .measurements { icp += try await store.icpAnalysesForExport(tank: t.id).map { (t.name, $0) } }
            }
            measurements.sort { $0.1.time < $1.1.time }
            icp.sort { $0.1.date < $1.1.date }
            let tag = q.get("scope") != "all" && allTanks.count > 1
                ? chosen.first.map { ColumnNames.normalized($0.name).isEmpty ? "" : $0.name.filter { $0.isLetter || $0.isNumber } } ?? "" : ""
            let e = try ExchangeWriter.export(format: format, content: content, measurements: measurements, icp: icp, fileTag: tag)
            return Response(status: .ok, headers: [.contentType: e.contentType, .contentDisposition: disposition(e.fileName),
                                                   .cacheControl: "no-store"],
                            body: .init(byteBuffer: ByteBuffer(bytes: e.data)))
        }
        api.post("import/file/preview") { req, _ -> ExchangePreview in
            let file = try await read(req)
            let current = try await API.tankId(store, req)
            do { return try await store.exchangePreview(file, current: current) } catch ExchangeError.tooManyTanks { throw httpError(ExchangeError.tooManyTanks) }
        }
        api.post("import/file") { req, _ -> ExchangeResult in
            let file = try await read(req)
            var options = ExchangeOptions()
            if let o = req.uri.queryParameters.get("options") {
                guard let parsed = try? JSONDecoder().decode(ExchangeOptions.self, from: Data(o.utf8)) else {
                    throw HTTPError(.badRequest, message: T("exchange.badOptions"))
                }
                options = parsed
            }
            // imports may fill a dissolved tank with its history (since 2026-12-11)
            let current = try await API.writeTankId(store, req, allowDissolved: true)
            do { return try await store.exchangeImport(file, options: options, current: current) } catch ExchangeError.tooManyTanks { throw httpError(ExchangeError.tooManyTanks) }
        }
    }
}

// MARK: - ATI lab export

/// CSV export of the ATI lab („analysis-<number>.csv“, since 2026-12-08), unlike the other labs one row per element:
/// a header block `User; Tank ID; Tank Name; Analysis ID; Analysis Type; Date; Barcode` with one row, an empty row, then
/// `Element; Symbol; Value; Ideal value; Difference; Unit; Status` – semicolons, decimal comma, Windows-1252 (µg/l, °dKH).
/// - Elements by their symbol (`Al.` with a dot); salinity (`Sal. total`) and KH are no ICP elements and are left out.
/// - `PO4` is P × 3.066 (total phosphate of the ICP measurement, like `po4er` at Tropic Marin), not orthophosphate.
/// - `Si` is silicon in µg/l (stored in mg/l like the other labs).
/// - `n.n.` (or 0): not detectable; with an ideal value of 0 as well the element was not part of the analysis (e.g. nitrate,
///   fluoride and KH in the base salt water analysis) – except contaminants, whose ideal value is 0.
/// - ATI gives one ideal value, no range: the values carry no lab range (the app's target ranges rate them, `ICPIdealRanges`).
/// - `Date` is the date of the analysis; the sampling date is not in the file. `Barcode` is the ID on the sample tube.
/// - Link: the analysis in the ATI account (`/view/<analysis ID>`, opens after the ATI login); the share link has a token that is
///   not in the file.
enum ATIExport {
    static let labName = "ATI"
    static let headerColumns = ["user", "tankid", "tankname", "analysisid", "analysistype", "date", "barcode"]
    static let elementColumns = ["element", "symbol", "value", "idealvalue", "difference", "unit", "status"]

    static func matches(_ t: Table) -> Bool {
        Set(t.headers.map(ColumnNames.normalized)).isSuperset(of: headerColumns)
            && t.rows.contains { row in Set(row.compactMap { $0.text.map(ColumnNames.normalized) }).isSuperset(of: elementColumns) }
    }

    static func add(_ t: Table, to file: inout ExchangeFile) {
        let reader = CellReader(decimalComma: t.decimalComma)
        func column(_ name: String, in headers: [String]) -> Int? { headers.firstIndex { ColumnNames.normalized($0) == name } }
        func cell(_ row: [Cell], _ i: Int?) -> Cell { i.flatMap { row.indices.contains($0) ? row[$0] : nil } ?? .empty }
        guard let head = t.rows.first,
              let start = t.rows.firstIndex(where: { row in row.compactMap { $0.text.map(ColumnNames.normalized) }.contains("symbol") }) else {
            file.warn(T("exchange.rowEmpty", ["row": t.name])); return
        }
        let names = t.rows[start].map { $0.text ?? "" }
        let symbolColumn = column("symbol", in: names), valueColumn = column("value", in: names)
        let idealColumn = column("idealvalue", in: names), unitColumn = column("unit", in: names)
        let elementColumn = column("element", in: names), statusColumn = column("status", in: names)
        guard let time = reader.date(cell(head, column("date", in: t.headers))) else {
            file.warn(T("exchange.rowDate", ["row": "\(t.name) 2"])); return
        }
        var values: [ICPValue] = []
        for (r, row) in t.rows[(start + 1)...].enumerated() {
            guard let symbol = cell(row, symbolColumn).text else { continue }
            let rowName = "\(t.name) \(start + r + 3)"
            let unit = cell(row, unitColumn).text.map(ColumnNames.unit)
            let header = [cell(row, elementColumn).text ?? symbol, unit.map { "(\($0))" }].compactMap { $0 }.joined(separator: " ")
            guard let e = ICPElements.toATI(symbol), !values.contains(where: { $0.element == e.key }) else {
                file.columns.append(ExchangeColumnInfo(table: t.name, header: header, target: nil, conversion: nil)); continue
            }
            file.columns.append(ExchangeColumnInfo(table: t.name, header: header, target: ExchangeColumn.element(e.key).label,
                                                   conversion: UnitConversion.note(column: .element(e.key), unit: unit)))
            let value = cell(row, valueColumn)
            let notDetected = ColumnNames.normalized(cell(row, statusColumn).text ?? "") == "nn" || reader.number(value) == 0
            if notDetected {
                let notPart = reader.number(cell(row, idealColumn)) == 0 && e.groupName != ICPElements.contaminants
                values.append(ICPValue(element: e.key, value: nil, status: notPart ? .notMeasured : .notDetectable))
            } else if let v = reader.number(value) {
                values.append(ICPValue(element: e.key, value: UnitConversion.element(v, key: e.key, unit: unit), status: .measured))
            } else if let text = value.text {
                file.warn(T("exchange.rowNumber", ["row": rowName, "column": header, "value": text]))
            }
        }
        guard values.contains(where: { $0.status == .measured }) else { file.warn(T("exchange.rowEmpty", ["row": t.name])); return }
        let number = cell(head, column("analysisid", in: t.headers)).text?.trimmingCharacters(in: .whitespaces)
        var a = ICPAnalysis(id: ExchangeReader.analysisId(lab: labName, number: number, date: time), lab: labName,
                            analysisNumber: number, date: time, link: number.flatMap(ICPImport.atiAccountLink), source: "import", values: values,
                            imported: Date().timeIntervalSince1970)
        a.sampleId = cell(head, column("barcode", in: t.headers)).text?.trimmingCharacters(in: .whitespaces)
        a.analysisDate = time
        file.warn(T("exchange.analysisDateAsDate", ["table": t.name]))
        let tank = cell(head, column("tankname", in: t.headers)).text?.trimmingCharacters(in: .whitespaces) ?? ""
        file.icp.append(ExchangeItem(tank: tank, value: a))
    }
}
