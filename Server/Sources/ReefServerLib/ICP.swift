import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking  // URLSession on Linux
#endif
import Hummingbird
import ReefCore

// MARK: - Elements

/// An element or value of an ICP analysis with display unit and mapping to the sources.
///
/// Units: macro elements and nutrients in mg/l, trace elements in µg/l – that is how both labs display them.
/// AquaCalculator stores everything in mg/l (e.g. barium 0.124 mg/l = 124 µg/l at Fauna Marin, analysis of 21.08.2026).
public struct ICPElement: Codable, Sendable {
    enum CodingKeys: String, CodingKey { case key, name, unit, groupName = "group", acalc, tm, fm }
    public var key: String
    public var name: String
    public var unit: String
    public var groupName: String
    /// Column in AquaCalculator (`ZMEASUREMENT`), values there in mg/l.
    var acalc: String?
    /// Key on the Tropic Marin share page (call of the history button).
    var tm: String?
    /// Anchor on the Fauna Marin share page.
    var fm: String?

    var traces: Bool { unit == "µg/l" }
}

public enum ICPElements {
    static let macro = "icpGroup.macro"
    static let nutrients = "icpGroup.nutrients"
    static let traces = "icpGroup.traces"
    static let contaminants = "icpGroup.contaminants"

    public static let allItems: [ICPElement] = [
        .init(key: "na", name: "icp.na", unit: "mg/l", groupName: macro, acalc: "ZSODIUM", tm: "na", fm: "Sodium"),
        .init(key: "cl", name: "icp.cl", unit: "mg/l", groupName: macro, acalc: "ZCHLORIDE", tm: "chloride", fm: "Chloride"),
        .init(key: "mg", name: "icp.mg", unit: "mg/l", groupName: macro, acalc: "ZMAGNESIUM", tm: "mg", fm: "Magnesium"),
        .init(key: "ca", name: "icp.ca", unit: "mg/l", groupName: macro, acalc: "ZCALCIUM", tm: "ca", fm: "Calcium"),
        .init(key: "k", name: "icp.k", unit: "mg/l", groupName: macro, acalc: "ZPOTASSIUM", tm: "k", fm: "Potassium"),
        .init(key: "sr", name: "icp.sr", unit: "mg/l", groupName: macro, acalc: "ZSTRONTIUM", tm: "sr", fm: "Strontium"),
        .init(key: "s", name: "icp.s", unit: "mg/l", groupName: macro, acalc: "ZSULFUR", tm: "s", fm: "Sulfur"),
        .init(key: "so4", name: "icp.so4", unit: "mg/l", groupName: macro, acalc: "ZSULFATE", tm: "sulfate", fm: "Sulfate"),
        .init(key: "b", name: "icp.b", unit: "mg/l", groupName: macro, acalc: "ZBORON", tm: "b", fm: "Boron"),
        .init(key: "br", name: "icp.br", unit: "mg/l", groupName: macro, acalc: "ZBROMINE", tm: "br", fm: "Bromine"),
        .init(key: "f", name: "icp.f", unit: "mg/l", groupName: macro, acalc: "ZFLUORIDE", tm: "fluoride", fm: "Fluoride"),
        .init(key: "i", name: "icp.i", unit: "mg/l", groupName: macro, acalc: "ZIOD", tm: "i", fm: "Iodine"),
        .init(key: "no3", name: "icp.no3", unit: "mg/l", groupName: nutrients, acalc: "ZNITRATE", tm: "nitrate", fm: "Nitrate"),
        .init(key: "no2", name: "icp.no2", unit: "mg/l", groupName: nutrients, acalc: "ZNITRITE", tm: "nitrite", fm: "Nitrite"),
        .init(key: "p", name: "icp.p", unit: "mg/l", groupName: nutrients, acalc: "ZPHOSPHORUS", tm: "p", fm: "Phosphor"),
        .init(key: "po4ges", name: "icp.po4ges", unit: "mg/l", groupName: nutrients, acalc: nil, tm: "po4er", fm: "Totalphosphate"),
        .init(key: "po4", name: "icp.po4", unit: "mg/l", groupName: nutrients, acalc: "ZORTHOPHOSPHATE", tm: "po4g", fm: "OrthoPhosphat"),
        // AquaCalculator keeps the lab's silicon (Si) in ZSILICATE (e.g. 0.23 = Si of the analysis), not silicate
        .init(key: "si", name: "icp.si", unit: "mg/l", groupName: nutrients, acalc: "ZSILICATE", tm: "si", fm: "Silicon"),
        .init(key: "sio4", name: "icp.sio4", unit: "mg/l", groupName: nutrients, acalc: nil, tm: nil, fm: "Silicate"),
        .init(key: "zn", name: "icp.zn", unit: "µg/l", groupName: traces, acalc: "ZZINC", tm: "zn", fm: "Zinc"),
        .init(key: "mn", name: "icp.mn", unit: "µg/l", groupName: traces, acalc: "ZMANGANESE", tm: "mn", fm: "Manganese"),
        .init(key: "fe", name: "icp.fe", unit: "µg/l", groupName: traces, acalc: "ZIRON", tm: "fe", fm: "Iron"),
        .init(key: "mo", name: "icp.mo", unit: "µg/l", groupName: traces, acalc: "ZMOLYBDEN", tm: "mo", fm: "Molybdenum"),
        .init(key: "v", name: "icp.v", unit: "µg/l", groupName: traces, acalc: "ZVANADIUM", tm: "v", fm: "Vanadium"),
        .init(key: "cu", name: "icp.cu", unit: "µg/l", groupName: traces, acalc: "ZCOPPER", tm: "cu", fm: "Copper"),
        .init(key: "ni", name: "icp.ni", unit: "µg/l", groupName: traces, acalc: "ZNICKEL", tm: "ni", fm: "Nickel"),
        .init(key: "co", name: "icp.co", unit: "µg/l", groupName: traces, acalc: "ZCOBALT", tm: "co", fm: "Cobalt"),
        .init(key: "cr", name: "icp.cr", unit: "µg/l", groupName: traces, acalc: "ZCHROME", tm: "cr", fm: "Chromium"),
        .init(key: "li", name: "icp.li", unit: "µg/l", groupName: contaminants, acalc: "ZLITHIUM", tm: "li", fm: "Lithium"),
        .init(key: "ba", name: "icp.ba", unit: "µg/l", groupName: contaminants, acalc: "ZBARIUM", tm: "ba", fm: "Barium"),
        .init(key: "al", name: "icp.al", unit: "µg/l", groupName: contaminants, acalc: "ZALUMINIUM", tm: "al", fm: "Aluminum"),
        .init(key: "se", name: "icp.se", unit: "µg/l", groupName: contaminants, acalc: "ZSELEN", tm: "se", fm: "Selenium"),
        .init(key: "sn", name: "icp.sn", unit: "µg/l", groupName: contaminants, acalc: "ZTIN", tm: "sn", fm: "Tin"),
        .init(key: "sb", name: "icp.sb", unit: "µg/l", groupName: contaminants, acalc: "ZANTIMONY", tm: "sb", fm: "Antimony"),
        .init(key: "as", name: "icp.as", unit: "µg/l", groupName: contaminants, acalc: "ZARSENIC", tm: "as", fm: "Arsenic"),
        .init(key: "be", name: "icp.be", unit: "µg/l", groupName: contaminants, acalc: "ZBERYLLIUM", tm: "be", fm: "Beryllium"),
        .init(key: "cd", name: "icp.cd", unit: "µg/l", groupName: contaminants, acalc: "ZCADMIUM", tm: "cd", fm: "Cadmium"),
        .init(key: "pb", name: "icp.pb", unit: "µg/l", groupName: contaminants, acalc: "ZLEAD", tm: "pb", fm: "Lead"),
        .init(key: "hg", name: "icp.hg", unit: "µg/l", groupName: contaminants, acalc: "ZMERCURY", tm: "hg", fm: "Mercury"),
        .init(key: "ag", name: "icp.ag", unit: "µg/l", groupName: contaminants, acalc: "ZARGENTUM", tm: "ag", fm: "Silver"),
        .init(key: "la", name: "icp.la", unit: "µg/l", groupName: contaminants, acalc: "ZLANTHANUM", tm: "la", fm: "Lanthanum"),
        .init(key: "ti", name: "icp.ti", unit: "µg/l", groupName: contaminants, acalc: "ZTITANIUM", tm: "ti", fm: "Titanium"),
        .init(key: "w", name: "icp.w", unit: "µg/l", groupName: contaminants, acalc: "ZTUNGSTEN", tm: "w", fm: "Wolfram"),
        .init(key: "zr", name: "icp.zr", unit: "µg/l", groupName: contaminants, acalc: "ZZIRCONIUM", tm: "zr", fm: "Zirconium"),
        .init(key: "sc", name: "icp.sc", unit: "µg/l", groupName: contaminants, acalc: "ZSCANDIUM", tm: "sc", fm: "Scandium"),
        .init(key: "rb", name: "icp.rb", unit: "µg/l", groupName: contaminants, acalc: "ZRUBIDIUM", tm: "rb", fm: "Rubidium"),
        .init(key: "tl", name: "icp.tl", unit: "µg/l", groupName: contaminants, acalc: "ZTHALLIUM", tm: "tl", fm: "Thallium"),
        .init(key: "bi", name: "icp.bi", unit: "µg/l", groupName: contaminants, acalc: "ZBISMUTH", tm: "bi", fm: nil),
        .init(key: "te", name: "icp.te", unit: "µg/l", groupName: contaminants, acalc: "ZTELLUR", tm: "te", fm: "Tellur"),
    ]

    static let byKey = Dictionary(uniqueKeysWithValues: allItems.map { ($0.key, $0) })
    static func toTM(_ k: String) -> ICPElement? { allItems.first { $0.tm == k } }
    static func toFM(_ a: String) -> ICPElement? { allItems.first { $0.fm == a } }
    /// Element of an ATI symbol (share page and CSV export): the symbol is the key (`Al.` and `La.` with a dot); `PO4` is
    /// P × 3.066, the total phosphate of the ICP measurement, not orthophosphate. KH and salinity are no ICP elements.
    static func toATI(_ symbol: String) -> ICPElement? {
        let s = ColumnNames.normalized(symbol)
        return byKey[s == "po4" ? "po4ges" : s]
    }

    /// Conversion to the element's display unit (mg/l ↔ µg/l).
    static func convertUnit(_ x: Double, from unit: String, for e: ICPElement) -> Double {
        let sourceMicro = unit.lowercased().hasPrefix("µg") || unit.lowercased().hasPrefix("ug")
        let r: Double = switch (sourceMicro, e.traces) {
        case (false, true): x * 1000
        case (true, false): x / 1000
        default: x
        }
        return (r * 1e9).rounded() / 1e9   // remove floating-point residue from the conversion (47.800000000000004 → 47.8)
    }
}

// MARK: - Analysis

public struct ICPValue: Codable, Sendable, Equatable {
    enum CodingKeys: String, CodingKey { case element, value, status, idealMin, idealMax, idealSource, labMin, labMax }
    public enum Status: String, Codable, Sendable { case measured, notDetectable, notMeasured }
    public var element: String
    /// In the element's display unit; `nil` if not detectable or not measured.
    public var value: Double?
    public var status: Status
    /// Ideal range according to the lab (in the display unit), if given.
    public var idealMin: Double?
    public var idealMax: Double?
    /// Only in deliveries (`Store.icpAnalysesWithIdealRanges`): "lab" = range from the lab, "app" = target range from the
    /// test parameters (`ICPIdealRanges`). Never stored.
    public var idealSource: String?
    /// Only in deliveries with `AppSettings.icpRangeSource` = target: the lab's range, shown as information while `idealMin`/
    /// `idealMax` hold the target range that rates the value. Never stored.
    public var labMin: Double?
    public var labMax: Double?
}

extension ICPAnalysis {
    /// `phosphate` is this analysis's total phosphate taken over as phosphate (AquaCalculator stored P × 3.066 so): the analysis
    /// has no orthophosphate and the value matches its total phosphate within ± 0.5 % (like the linking of measurements).
    func isTotalPhosphate(_ phosphate: Double?) -> Bool {
        guard let p = phosphate, value("po4")?.status != .measured,
              let t = value("po4ges"), t.status == .measured, let total = t.value else { return false }
        return abs(p - total) <= abs(total) * 0.005 + 1e-9
    }

    /// Lab values earlier imports copied into a measurement (ICP element → fixed value).
    static let copiedValues: [(String, WaterParameter)] = [("ca", .calcium), ("mg", .magnesium), ("k", .potassium), ("no3", .nitrate)]

    /// Measurement `m` holds nothing but values of this analysis (since 2026-12-08): every value it has is the analysis's
    /// (± 0.5 %, like the earlier linking; phosphate may be the total phosphate AquaCalculator stored), and its note has only
    /// origin lines. Such copies came from earlier imports and from AquaCalculator; the analysis now stands in the measurement
    /// list itself, so a copy would show the sample twice.
    func isLabCopy(_ m: MeasurementRecord) -> Bool {
        let same = { (x: Double, key: String, factor: Double) -> Bool in
            guard let w = value(key), w.status == .measured, let v = w.value else { return false }
            return abs(x - v * factor) <= abs(v * factor) * 0.005 + 1e-9
        }
        var any = false
        for p in WaterParameter.allCases {
            guard let x = m[p] else { continue }
            any = true
            if p == .phosphate { if isTotalPhosphate(x) || same(x, "po4", 1) { continue } else { return false } }
            guard let key = Self.copiedValues.first(where: { $0.1 == p })?.0, same(x, key, 1) else { return false }
        }
        for (k, x) in m.additional ?? [:] {
            any = true
            // further values: keyed like the ICP element (lab-only values) or linked to it (`icp`), µg/l of the lab → mg/l
            let key = AdditionalParameters.catalog.first { $0.key == k }?.icp ?? k
            let unit = AdditionalParameters.catalog.first { $0.key == k }?.unit
            let factor = ICPElements.byKey[key]?.unit == "µg/l" && unit != nil && unit != "µg/l" ? 0.001 : 1
            if !same(x, key, factor) { return false }
        }
        let lines = (m.note ?? "").split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return any && lines.allSatisfy { Self.isOriginLine($0, lab: lab) }
    }

    /// Note line that earlier versions wrote as origin of an ICP measurement („ICP-Analyse <lab>[, Analyse <n>][, Probe <id>]“,
    /// `Store.icpNote`) or the AquaCalculator hint; an own line that merely begins with „ICP-Analyse“ is not one.
    static func isOriginLine(_ line: String, lab: String? = nil) -> Bool {
        let t = line.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix(AquaCalculator.legacyNoteHint) { return true }
        guard t.hasPrefix("ICP-Analyse ") else { return false }
        let rest = t.dropFirst("ICP-Analyse ".count)
        let labs = ([lab] + ICPImport.Lab.allCases.map { Optional($0.name) }).compactMap { $0 }.filter { !$0.isEmpty }
        return labs.contains { l in
            guard rest.hasPrefix(l) else { return false }
            let tail = rest.dropFirst(l.count)
            return tail.isEmpty || tail.hasPrefix(", Analyse ") || tail.hasPrefix(", Probe ")
        }
    }

    /// A measurement that was turned into an ICP measurement but has values of its own becomes an own measurement again:
    /// origin lines out of the note, source as before (AquaCalculator or app). Values overwritten back then cannot be restored.
    static func ownAgain(_ m: MeasurementRecord, lab: String? = nil) -> MeasurementRecord {
        var m = m
        let lines = (m.note ?? "").split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            .filter { !isOriginLine($0, lab: lab) }
        let note = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        m.note = note.isEmpty ? nil : note
        if m.source == "icp" { m.source = m.acalcId != nil ? "aquacalculator" : "app" }
        return m
    }
}

public struct ICPAnalysis: Codable, Sendable, Equatable {
    enum CodingKeys: String, CodingKey { case id, tankId, lab, analysisNumber = "number", date, link, source, values, imported, measurementId, sampleId, analysisDate, measurementGenerated, measurementLinkedByHand, linkedMeasurementTime }
    public var id: String
    /// Tank the water sample comes from (column `icp.tankId`).
    public var tankId: Int?
    public var lab: String
    public var analysisNumber: String?
    /// Date of the analysis (Unix time).
    public var date: Double
    public var link: String?
    /// "shareLink" or "aquacalculator".
    public var source: String
    public var values: [ICPValue]
    public var imported: Double
    /// Measurement of the same sample: an ICP measurement with the lab's Ca, Mg, K and NO₃ (AquaCalculator, earlier imports),
    /// or an own measurement linked by hand (`measurementLinkedByHand`).
    public var measurementId: Int?
    /// Sample ID (number on the tube; Fauna Marin). AquaCalculator stores this number for newer analyses.
    public var sampleId: String?
    /// Analysis date of the lab; `date` is the sampling date, as far as known.
    public var analysisDate: Double?
    /// The measurement was created by an import (before 2026-12-08): a copy of the lab values, deleted with the analysis.
    public var measurementGenerated: Bool?
    /// The measurement was linked by hand: an own measurement whose values a later import never changes.
    public var measurementLinkedByHand: Bool?
    /// Only in own exports and while importing them, never stored: time of the measurement linked by hand, so the link survives
    /// export and import (the measurement IDs of another server differ).
    public var linkedMeasurementTime: Double?

    public func value(_ key: String) -> ICPValue? { values.first { $0.element == key } }
}

extension ICPAnalysis: ResponseEncodable {}

// MARK: - Reading share links

public enum ICPError: Error, CustomStringConvertible {
    case linkInvalid, atiLoginPage, atiLinkGone, atiShareLinkOnly, fetchFailed(String), noValues
    public var description: String {
        switch self {
        case .linkInvalid: T("icp.invalidLink")
        case .atiLoginPage: T("icp.atiLoginPage")
        case .atiLinkGone: T("icp.atiLinkGone")
        case .atiShareLinkOnly: T("icp.atiShareLinkOnly")
        case .fetchFailed(let m): T("icp.loadFailed", ["error": m])
        case .noValues: T("icp.noValuesFound")
        }
    }
}

/// Refused manual link between an analysis and a measurement.
public enum ICPLinkError: Error, CustomStringConvertible {
    case measurementNotFound, icpMeasurement
    public var description: String {
        switch self {
        case .measurementNotFound: T("icp.linkMeasurementNotFound")
        case .icpMeasurement: T("icp.linkIcpMeasurement")
        }
    }
}

public enum ICPImport {
    public enum Lab: String, Sendable, CaseIterable {
        case tropicMarin = "lab.tropic-marin.com"
        case faunaMarin = "lab.faunamarin.de"
        case ati = "lab.atiaquaristik.com"
        var name: String {
            switch self { case .tropicMarin: "Tropic Marin"; case .faunaMarin: "Fauna Marin"; case .ati: "ATI" }
        }
        var short: String {
            switch self { case .tropicMarin: "tm"; case .faunaMarin: "fm"; case .ati: "ati" }
        }
    }

    /// Checks the share link and builds the address to fetch itself
    /// (only these labs, only share pages – the server does not fetch arbitrary addresses).
    /// ATI: `https://lab.atiaquaristik.com/share/<token>` – the user creates the link in the ATI account and can delete it again;
    /// the token is no analysis number (that comes from the page), so ATI has no link from lab + analysis ID.
    public static func check(_ text: String) throws -> (Lab, String, URL) {
        guard let u = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)), u.scheme == "https",
              let host = u.host?.lowercased(), let lab = Lab(rawValue: host) else { throw ICPError.linkInvalid }
        let parts = u.path.split(separator: "/").map(String.init)
        if lab == .ati {
            if parts.first == "view" { throw ICPError.atiLoginPage }
            guard parts.count == 2, parts[0] == "share", let token = parts.last, (8...64).contains(token.count),
                  token.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { throw ICPError.linkInvalid }
            return (lab, token, URL(string: "https://\(lab.rawValue)/share/\(token)")!)
        }
        guard parts.count == 4, parts[1] == "share", parts[2] == "analysis",
              let nr = parts.last, !nr.isEmpty, nr.count <= 12, nr.allSatisfy(\.isASCIIDigit) else { throw ICPError.linkInvalid }
        return (lab, nr, URL(string: "https://\(lab.rawValue)/de/share/analysis/\(nr)")!)
    }

    /// Web address for a stored link, or nil: only http(s) with a host (imported files may carry any text in the link column).
    public static func webLink(_ s: String?) -> String? {
        guard let t = s?.trimmingCharacters(in: .whitespacesAndNewlines), let u = URL(string: t), let scheme = u.scheme?.lowercased(),
              scheme == "http" || scheme == "https", u.host != nil else { return nil }
        return t
    }

    /// Share link from lab and analysis ID (pattern of both labs: …/de/share/analysis/<analysis ID>).
    public static func link(lab: Lab, analysisNumber: String) throws -> String {
        guard lab != .ati else { throw ICPError.atiShareLinkOnly }
        let nr = analysisNumber.trimmingCharacters(in: .whitespaces)
        guard !nr.isEmpty, nr.count <= 12, nr.allSatisfy(\.isASCIIDigit) else { throw ICPError.linkInvalid }
        return "https://\(lab.rawValue)/de/share/analysis/\(nr)"
    }

    /// Page of an ATI analysis in the user's account (needs the ATI login, so not loaded by the server): the link of CSV imports.
    static func atiAccountLink(_ analysisNumber: String) -> String? {
        let nr = analysisNumber.trimmingCharacters(in: .whitespaces)
        guard !nr.isEmpty, nr.count <= 12, nr.allSatisfy(\.isASCIIDigit) else { return nil }
        return "https://\(Lab.ati.rawValue)/view/\(nr)"
    }

    /// A share page has about 300 KB (ATI about 1 MB); more is no lab page.
    static let maxPageBytes = 10_000_000

    public static func load(_ link: String) async throws -> ICPAnalysis {
        let (lab, nr, url) = try check(link)
        var pendingRequest = URLRequest(url: url, timeoutInterval: 20)
        pendingRequest.setValue("reefserver (private)", forHTTPHeaderField: "User-Agent")
        let (data, httpResponse) = try await URLSession.shared.data(for: pendingRequest, delegate: SameHostRedirects(host: lab.rawValue))
        guard let h = httpResponse as? HTTPURLResponse, h.statusCode == 200 else {
            throw ICPError.fetchFailed("HTTP \((httpResponse as? HTTPURLResponse)?.statusCode ?? 0)")
        }
        // the page must come from the lab (also checked here in case a platform did not ask `SameHostRedirects`) and be of a page's size
        guard h.url?.scheme == "https", h.url?.host?.lowercased() == lab.rawValue else { throw ICPError.fetchFailed("redirect") }
        guard data.count <= maxPageBytes else { throw ICPError.fetchFailed("size") }
        let page = String(decoding: data, as: UTF8.self)
        return try read(page, lab: lab, analysisNumber: nr, link: url.absoluteString)
    }

    public static func read(_ page: String, lab: Lab, analysisNumber: String, link: String?) throws -> ICPAnalysis {
        if lab == .ati { return try ati(page, link: link) }
        let values = lab == .tropicMarin ? tropicMarin(page) : faunaMarin(page)
        guard values.contains(where: { $0.status == .measured }) else { throw ICPError.noValues }
        // Fauna Marin states sample ID, sampling and analysis date; Tropic Marin only the analysis date in the title.
        let text = visibleText(page)
        let sample = captures(#"Proben-ID:[\s|]*(\d+)"#, text)?[1]
        let sampling = captures(#"Entnahmedatum:[\s|]*(\d{2}\.\d{2}\.\d{4})"#, text).flatMap { date($0[1]) }
        let analysis = captures(#"Analysedatum:[\s|]*(\d{2}\.\d{2}\.\d{4})"#, text).flatMap { date($0[1]) }
            ?? captures(#"Analyse \d+ - (\d{2}\.\d{2}\.\d{4})"#, text).flatMap { date($0[1]) }
        return ICPAnalysis(id: "\(lab.short)-\(analysisNumber)", lab: lab.name, analysisNumber: analysisNumber,
                          date: sampling ?? analysis ?? date(page) ?? Date().timeIntervalSince1970, link: link,
                          source: "shareLink", values: values, imported: Date().timeIntervalSince1970, measurementId: nil,
                          sampleId: sample, analysisDate: analysis)
    }

    // MARK: Helpers

    static func captures(_ regexPattern: String, _ text: String) -> [String]? {
        guard let r = try? NSRegularExpression(pattern: regexPattern, options: [.dotMatchesLineSeparators]),
              let m = r.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (0..<m.numberOfRanges).map { i in Range(m.range(at: i), in: text).map { String(text[$0]) } ?? "" }
    }

    static func visibleText(_ html: String) -> String {
        var t = html.replacingOccurrences(of: "<script[^>]*>.*?</script>", with: " ", options: [.regularExpression, .caseInsensitive])
        t = t.replacingOccurrences(of: "<style[^>]*>.*?</style>", with: " ", options: [.regularExpression, .caseInsensitive])
        t = t.replacingOccurrences(of: "<[^>]+>", with: " | ", options: .regularExpression)
        for (a, b) in [("&nbsp;", " "), ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"), ("&#181;", "µ"), ("&micro;", "µ")] {
            t = t.replacingOccurrences(of: a, with: b)
        }
        return t.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
    }

    /// Blocks per anchor `<a class="anchor" name="…"></a>`.
    static func blocks(_ page: String) -> [(String, String)] {
        guard let r = try? NSRegularExpression(pattern: #"<a class="anchor" name="([^"]+)"></a>"#) else { return [] }
        let ms = r.matches(in: page, range: NSRange(page.startIndex..., in: page))
        return ms.enumerated().compactMap { i, m in
            guard let name = Range(m.range(at: 1), in: page), let start = Range(m.range, in: page)?.upperBound else { return nil }
            let endPos = i + 1 < ms.count ? Range(ms[i + 1].range, in: page)!.lowerBound : page.endIndex
            return (String(page[name]), String(page[start..<endPos]))
        }
    }

    /// Number formatted the German way on the lab pages ("10.582", "0,0584", "92,9").
    static func parseNumber(_ s: String) -> Double? {
        var t = s.trimmingCharacters(in: .whitespaces)
        if t.contains(",") { t = t.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".") }
        else if t.range(of: #"^\d{1,3}(\.\d{3})+$"#, options: .regularExpression) != nil { t = t.replacingOccurrences(of: ".", with: "") }
        return Double(t)
    }

    static func status(_ text: String) -> ICPValue.Status? {
        if text.contains("Nicht nachweisbar") || text.contains("unter der Nachweisgrenze") { return .notDetectable }
        if text.contains("Nicht gemessen") { return .notMeasured }
        return nil
    }

    static func date(_ page: String) -> Double? {
        let t = page.contains("<") ? visibleText(page) : page
        guard let m = captures(#"(\d{2})\.(\d{2})\.(\d{4})"#, t), let d = Int(m[1]), let mo = Int(m[2]), let j = Int(m[3]) else { return nil }
        var k = DateComponents()
        k.year = j; k.month = mo; k.day = d; k.hour = 12
        return Calendar(identifier: .gregorian).date(from: k)?.timeIntervalSince1970
    }

    // MARK: Tropic Marin
    // Per element: `var pointerValue = 10650;` (measured value) and the history button
    // `('…', 'na', 1234567, 9400, 11000)` (key, analysis, ideal range). Units as on the page:
    // macro elements and nutrients mg/l, trace elements µg/l (section headings of the page).

    static func tropicMarin(_ page: String) -> [ICPValue] {
        var r: [ICPValue] = []
        for (anchorText, blk) in blocks(page) {
            let buttonMatch = captures(#"'([a-z0-9_]+)',\s*\d+,\s*(-?[\d.]+),\s*(-?[\d.]+)\)"#, blk)
            let e = buttonMatch.flatMap { ICPElements.toTM($0[1]) } ?? (anchorText == "Silicat" ? ICPElements.byKey["sio4"] : nil)
            guard let e, !r.contains(where: { $0.element == e.key }) else { continue }
            let text = visibleText(blk).components(separatedBy: "Deine Entwicklung").first ?? ""
            let lo = buttonMatch.flatMap { Double($0[2]) }, hi = buttonMatch.flatMap { Double($0[3]) }
            if let v = captures(#"var pointerValue\s*=\s*(-?[\d.eE+]+)"#, blk).flatMap({ Double($0[1]) }), status(text) == nil {
                r.append(ICPValue(element: e.key, value: v, status: .measured, idealMin: lo, idealMax: hi))
            } else if let s = status(text) {
                r.append(ICPValue(element: e.key, value: nil, status: s, idealMin: lo, idealMax: hi))
            }
        }
        return r
    }

    // MARK: Fauna Marin
    // Per element visible as „Natrium: | 10.582 mg/l“; ideal range = green zone of the dial gauge
    // (`strokeStyle: "#38C172", min: 400, max: 440`), in the same unit as the displayed value.

    static func faunaMarin(_ page: String) -> [ICPValue] {
        var r: [ICPValue] = []
        for (anchorText, blk) in blocks(page) {
            guard let e = ICPElements.toFM(anchorText), !r.contains(where: { $0.element == e.key }) else { continue }
            let text = visibleText(blk)
            let headerContent = text.components(separatedBy: "Deine Entwicklung").first ?? text
            let greenRange = captures(##"strokeStyle:\s*"#38C172",\s*min:\s*(-?[\d.]+),\s*max:\s*(-?[\d.]+)"##, blk)
            if let s = status(headerContent) {
                r.append(ICPValue(element: e.key, value: nil, status: s, idealMin: nil, idealMax: nil))
                continue
            }
            guard let m = captures(#":\s*\|\s*(?:\|\s*)*([<>]?)\s*([\d.,]+)\s*(mg/l|µg/l|mg/L|µg/L|ug/l)"#, headerContent) else { continue }
            let unit = m[3]
            func convert(_ x: Double?) -> Double? { x.map { ICPElements.convertUnit($0, from: unit, for: e) } }
            if m[1] == "<" {
                r.append(ICPValue(element: e.key, value: nil, status: .notDetectable, idealMin: nil, idealMax: nil))
            } else if let v = parseNumber(m[2]) {
                r.append(ICPValue(element: e.key, value: convert(v), status: .measured,
                                 idealMin: convert(greenRange.flatMap { Double($0[1]) }), idealMax: convert(greenRange.flatMap { Double($0[2]) })))
            }
        }
        return r
    }
}

// MARK: - ATI

extension ICPImport {
    // The share page holds the analysis as JSON in a script: `var viewData = { data: {"0": {…}, …}, tank: {…}, analysis: {…}, … }`.
    // Per element in `data`: `elements_value` (null = not detectable), `elementUnit.symbol`, `element.symbol`,
    // `ref_norm_value_low_1`/`_high_1` = ideal range (inside it ATI shows „o“; below 0 means 0), `_low_2`/`_high_2` the outer band.
    // Elements outside the analysis (KH, nitrate, fluoride in the base salt water analysis) have value 0 and no upper limit.
    // `analysis`: `id` (analysis ID), `date_arrived` (sample arrived in the lab), `date_analysed`, `voucher.voucher` (barcode of the
    // sample tube). Nothing else of the page (owner, tank, addresses) is read.

    static func ati(_ page: String, link: String?) throws -> ICPAnalysis {
        // a share link deleted at ATI leads to a page without the analysis
        guard let start = page.range(of: "var viewData = {")?.upperBound else { throw ICPError.atiLinkGone }
        guard let (data, dataEnd) = jsonObject(in: page, key: "data", from: start), let elements = data as? [String: Any],
              let (analysisValue, _) = jsonObject(in: page, key: "analysis", from: dataEnd),
              let analysis = analysisValue as? [String: Any] else { throw ICPError.noValues }
        func number(_ x: Any?) -> Double? { (x as? NSNumber).map(\.doubleValue).flatMap { $0.isFinite ? $0 : nil } }
        var values: [ICPValue] = []
        for (_, item) in elements.sorted(by: { (Int($0.key) ?? 0) < (Int($1.key) ?? 0) }) {
            guard let x = item as? [String: Any], let symbol = (x["element"] as? [String: Any])?["symbol"] as? String,
                  let e = ICPElements.toATI(symbol), !values.contains(where: { $0.element == e.key }) else { continue }
            let unit = (x["elementUnit"] as? [String: Any])?["symbol"] as? String ?? e.unit
            func convert(_ v: Double?) -> Double? { v.map { ICPElements.convertUnit($0, from: unit, for: e) } }
            let high = number(x["ref_norm_value_high_1"]), low = number(x["ref_norm_value_low_1"]).map { max(0, $0) }
            switch number(x["elements_value"]) {
            case 0? where high == nil: values.append(ICPValue(element: e.key, value: nil, status: .notMeasured))
            case nil, 0?:
                values.append(ICPValue(element: e.key, value: nil, status: .notDetectable, idealMin: convert(low), idealMax: convert(high)))
            case let v?:
                values.append(ICPValue(element: e.key, value: convert(v), status: .measured, idealMin: convert(low), idealMax: convert(high)))
            }
        }
        guard values.contains(where: { $0.status == .measured }), let id = number(analysis["id"]).flatMap({ Int(exactly: $0) }).map(String.init) else {
            throw ICPError.noValues
        }
        let arrived = (analysis["date_arrived"] as? String).flatMap(atiDate)
        let analysed = (analysis["date_analysed"] as? String).flatMap(atiDate)
        let barcode = (analysis["voucher"] as? [String: Any])?["voucher"] as? String
        // the report link is the page in the ATI account, not the share link: the user can delete that at ATI (since 2026-12-08)
        return ICPAnalysis(id: "ati-\(id)", lab: Lab.ati.name, analysisNumber: id,
                          date: arrived ?? analysed ?? Date().timeIntervalSince1970, link: atiAccountLink(id) ?? link, source: "shareLink", values: values,
                          imported: Date().timeIntervalSince1970, measurementId: nil,
                          sampleId: barcode.map { String($0.prefix(64)) }, analysisDate: analysed)
    }

    /// „2026-01-31 14:44:10“ in the server's time zone.
    static func atiDate(_ s: String) -> Double? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = .current; f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f.date(from: s)?.timeIntervalSince1970
    }

    /// JSON object after `key:` (a key of a JavaScript object literal, not quoted) from `from` on, and the end of the object.
    /// Braces inside strings are skipped; the slice is parsed by JSONSerialization.
    static func jsonObject(in page: String, key: String, from: String.Index) -> (Any, String.Index)? {
        guard let r = page.range(of: #"(^|[\s{,])"# + key + #"\s*:\s*\{"#, options: .regularExpression, range: from..<page.endIndex) else {
            return nil
        }
        // bytes, not characters: a quote followed by a combining mark would otherwise be one grapheme and go unseen
        let bytes = page.utf8, open = page.index(before: r.upperBound)
        var depth = 0, inString = false, escaped = false
        var i = open
        while i < bytes.endIndex {
            let c = bytes[i]
            if inString {
                if escaped { escaped = false } else if c == UInt8(ascii: "\\") { escaped = true } else if c == UInt8(ascii: "\"") { inString = false }
            } else if c == UInt8(ascii: "\"") { inString = true }
            else if c == UInt8(ascii: "{") { depth += 1 }
            else if c == UInt8(ascii: "}") {
                depth -= 1
                if depth == 0 {
                    let end = bytes.index(after: i)
                    guard let v = try? JSONSerialization.jsonObject(with: Data(bytes[open..<end])) else { return nil }
                    return (v, end)
                }
            }
            i = bytes.index(after: i)
        }
        return nil
    }
}

// MARK: - Storage

extension Store {
    /// Analyses of tank `tank` (all tanks for `nil`), newest first.
    public func icpAnalyses(tank: Int? = nil) throws -> [ICPAnalysis] {
        var sql = "SELECT data, tankId FROM icp"
        var p: [SQLValue] = []
        if let tank { sql += " WHERE tankId = ?"; p.append(.integer(Int64(tank))) }
        return try db.query(sql + " ORDER BY date DESC", p).compactMap { z in
            guard var a = z["data"]?.string.flatMap({ try? JSONDecoder().decode(ICPAnalysis.self, from: Data($0.utf8)) }) else { return nil }
            a.tankId = z["tankId"]?.int
            return a
        }
    }

    /// Analyses of a tank for an export: a link set by hand carries the time of its measurement (`linkedMeasurementTime`).
    func icpAnalysesForExport(tank: Int) throws -> [ICPAnalysis] {
        try icpAnalyses(tank: tank).map { a in
            var a = a
            if a.measurementLinkedByHand == true, let mid = a.measurementId { a.linkedMeasurementTime = try measurement(id: mid)?.time }
            return a
        }
    }

    /// Returns the analysis as stored: its ID differs from the given one when another tank already has it (code review 2026-12-24).
    @discardableResult
    func saveICP(_ a: ICPAnalysis) throws -> ICPAnalysis {
        let tank = try a.tankId ?? defaultTankId()
        var a = a
        a.tankId = tank
        a.linkedMeasurementTime = nil
        a.link = ICPImport.webLink(a.link)   // only http(s): a link from an imported file must not become „javascript:…“
        // the same analysis in another tank keeps its own row instead of replacing that tank's (code review 12)
        let base = a.id
        var n = 1
        while let other = try db.query("SELECT tankId FROM icp WHERE id = ?", [.text(a.id)]).first?["tankId"]?.int, other != tank {
            n += 1; a.id = "\(base)-\(n)"
        }
        let json = String(decoding: try JSONEncoder().encode(a), as: UTF8.self)
        try db.query("INSERT OR REPLACE INTO icp (id, lab, date, data, tankId) VALUES (?, ?, ?, ?, ?)",
                       [.text(a.id), .text(a.lab), .real(a.date), .text(json), .integer(Int64(tank))])
        return a
    }

    /// Delete an analysis; a measurement linked to it stays (it is an own measurement).
    public func deleteICP(id: String) throws -> Bool {
        try db.query("DELETE FROM icp WHERE id = ?", [.text(id)])
        return db.changed > 0
    }

    /// The same analysis: same ID, or same lab and a common number (AquaCalculator stores the sample ID for
    /// newer Fauna Marin analyses, the analysis ID for older ones). Only without any number: same
    /// lab and at most 3 days between sampling dates.
    func icpSame(_ a: ICPAnalysis) throws -> ICPAnalysis? {
        let numbersA = Set([a.analysisNumber, a.sampleId].compactMap { $0 })
        return try icpAnalyses(tank: a.tankId ?? defaultTankId()).first { b in
            if b.id == a.id { return true }
            guard b.lab == a.lab else { return false }
            let numbersB = Set([b.analysisNumber, b.sampleId].compactMap { $0 })
            if !numbersA.isEmpty && !numbersB.isEmpty { return !numbersA.isDisjoint(with: numbersB) }
            return abs(b.date - a.date) <= 3 * 86400
        }
    }

    public struct ICPResult: Codable, Sendable {
    enum CodingKeys: String, CodingKey { case analysis, replaced, measurementCreated }
        public var analysis: ICPAnalysis
        public var replaced: Bool
        /// Always false since 2026-12-08 (no measurement is created any more); still sent for Mac apps that expect it.
        public var measurementCreated = false
    }

    /// Stores an analysis from a share link. If the same one already exists (e.g. from AquaCalculator), it is replaced and keeps
    /// its link. No measurement is created or changed (decision 2026-12-08): the analysis appears in the measurement list itself,
    /// and a link to an own measurement of the same sample (`linkICP`) only serves the comparison home test ↔ lab.
    public func importICP(_ new: ICPAnalysis) throws -> ICPResult {
        try db.transaction {
            var a = new
            var replaced = false
            if let old = try icpSame(a) {
                a.measurementId = old.measurementId
                a.measurementLinkedByHand = old.measurementLinkedByHand
                if old.id != a.id { try db.query("DELETE FROM icp WHERE id = ?", [.text(old.id)]) }
                replaced = true
            }
            a.measurementGenerated = nil
            return ICPResult(analysis: try saveICP(a), replaced: replaced)
        }
    }

    /// Link analysis `id` to measurement `measurementId` of the same tank for the comparison home test ↔ lab, or remove the
    /// link (`nil`). The measurement is not changed. Returns nil if the analysis does not exist.
    public func linkICP(id: String, measurementId: Int?) throws -> ICPAnalysis? {
        try db.transaction {
            guard var a = try icpAnalyses().first(where: { $0.id == id }) else { return nil }
            if let mid = measurementId {
                let tank = try defaultTankId()
                guard let m = try measurement(id: mid), (m.tankId ?? tank) == (a.tankId ?? tank) else {
                    throw ICPLinkError.measurementNotFound
                }
                guard m.source != "icp" else { throw ICPLinkError.icpMeasurement }
            }
            a.measurementId = measurementId
            a.measurementGenerated = nil
            a.measurementLinkedByHand = measurementId == nil ? nil : true
            try saveICP(a)
            return a
        }
    }

    /// A measurement of the same sample that came with an analysis (AquaCalculator, file of an older version): a mere copy of
    /// the lab values is deleted, a measurement with values of its own stays as own measurement linked for the comparison.
    func takeOver(measurement mid: Int, for a: inout ICPAnalysis) throws {
        a.measurementGenerated = nil
        guard var m = try measurement(id: mid) else { a.measurementId = nil; return }
        if a.isLabCopy(m) {
            _ = try deleteMeasurement(id: mid)
            a.measurementId = nil
            a.measurementLinkedByHand = nil
            return
        }
        m = ICPAnalysis.ownAgain(m, lab: a.lab)
        if a.isTotalPhosphate(m.phosphate) { m.phosphate = nil }   // AquaCalculator stored P × 3.066 as phosphate
        _ = try updateMeasurement(id: mid, m)
        a.measurementId = mid
        a.measurementLinkedByHand = true
    }

    /// Note line that marks a measurement as an ICP measurement.
    static func icpNote(_ a: ICPAnalysis) -> String {
        "ICP-Analyse \(a.lab)" + (a.analysisNumber.map { ", Analyse \($0)" } ?? "") + (a.sampleId.map { ", Probe \($0)" } ?? "")
    }

    /// Take over analyses from AquaCalculator: only if no identical one exists. The already imported row of the analysis
    /// (`acalcId`) is a copy of the lab values and goes, unless it has values of its own (`takeOver`).
    func icpFromAquaCalculator(_ list: [ICPAnalysis], tank: Int) throws -> Int {
        var n = 0
        for var a in list {
            a.tankId = tank
            if try icpSame(a) != nil { continue }
            a.measurementId = nil
            if let pk = Self.acalcNumber(a.id, prefix: "acalc-") {
                if let mid = try db.query("SELECT id FROM measurement WHERE acalcId = ?", [.integer(Int64(pk))]).first?["id"]?.int {
                    try takeOver(measurement: mid, for: &a)
                }
                // ID like a share-link import („fm-<number>“), not the AquaCalculator key (transfer format only)
                a.id = "fm-" + (a.analysisNumber ?? String(Int(a.date)))
            }
            try saveICP(a)
            n += 1
        }
        return n
    }

}

extension Store.ICPResult: ResponseEncodable {}

extension Character {
    /// 0–9 only (`isNumber` also accepts other scripts' digits such as „٣“).
    var isASCIIDigit: Bool { isASCII && isNumber }
}

/// Follows redirects only within the lab's host over HTTPS; the server fetches nothing else (no detour to other addresses).
final class SameHostRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    let host: String
    init(host: String) { self.host = host }
    // completion-handler form: also called by swift-corelibs-foundation on Linux
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        guard let u = request.url, u.scheme == "https", u.host?.lowercased() == host else { return completionHandler(nil) }
        completionHandler(request)
    }
}
