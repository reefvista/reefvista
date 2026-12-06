import Foundation

/// Ideal ranges of ICP analyses where the lab gives none (e.g. the labs' CSV export, older AquaCalculator analyses,
/// elements a lab shows without a range): the target ranges from Settings → Test parameters (since 2026-11-24). Elements with a
/// fixed or home-test value use its target range (calcium, magnesium, potassium, nitrate, phosphate, strontium, iodine, boron,
/// nitrite, silicate, copper, iron); every other element is an additional value of its own (`AdditionalParameters.labOnly`)
/// whose default target range is defined here. They are added when the analyses are delivered (`/api/icp`, MCP) and never
/// stored, so a lab range stays recognisable (`ICPValue.idealSource` = "lab" or "app").
///
/// Defaults of the lab-only elements, mixed basis (decision 2026-11-24 after comparing lab ranges with natural seawater):
/// - **Major elements** (`seawater`): natural seawater at salinity 35 as the centre, ± half the narrower width of the
///   two lab ranges (derived). Natural values: Millero, Feistel, Wright, McDougall (2008), The composition of Standard
///   Seawater and the definition of the Reference-Composition Salinity Scale, Deep-Sea Research I 55, 50–72
///   (TEOS-10 manual, table D.3), mg/kg × 1.0247 kg/l.
/// - **Nutrients and trace elements** (`lab`): the ideal range of Fauna Marin, where it gives one, otherwise that of
///   Tropic Marin (shown on the labs' share pages of an analysis, as of 2025/2026). Natural surface seawater is far
///   below many of them (e.g. zinc 0.36 µg/l vs 3–8 µg/l); the labs' ranges are targets for reef aquariums.
/// - **Without any lab range** (`seawaterLimit`): 0 up to natural seawater (upper end of the open-ocean range of
///   Bruland & Lohan 2003, Treatise on Geochemistry 6.02, table 1; otherwise the mean of the MBARI summary table).
public enum ICPIdealRanges {
    public enum Basis: String, Codable, Sendable { case seawater, lab, seawaterLimit }

    public struct Range: Sendable, Equatable {
        public var min: Double
        public var max: Double
        public var basis: Basis
        init(_ min: Double, _ max: Double, _ basis: Basis) { self.min = min; self.max = max; self.basis = basis }
    }

    /// ICP elements measured as fixed values (`WaterParameter`); their target range applies. Only orthophosphate equals the
    /// phosphate of the home tests (both measure dissolved PO₄ photometrically). Total phosphate is calculated from the ICP
    /// phosphorus (P × 3.066) and includes organic phosphate, so it is a lab-only value of its own (decision 2026-11-24,
    /// correcting the earlier one that counted it as phosphate).
    static let fixedParameter: [String: WaterParameter] = ["ca": .calcium, "mg": .magnesium, "k": .potassium, "no3": .nitrate,
                                                           "po4": .phosphate]

    /// The labs' "silicate" is Si × 2.14, i.e. SiO₂ (all seven analyses of 2026-11-24), while the app's silicate is SiO₄: a SiO₄ target
    /// range is converted with M(SiO₂)/M(SiO₄) = 60.08/96.08 = 0.625 (derived) before it rates the lab value.
    static let sio2PerSio4 = 60.08 / 96.08

    /// Short names of the lab-only values (formula or element symbol).
    static let symbols: [String: String] = ["so4": "SO₄", "po4ges": "ΣPO₄"]

    /// Default target ranges of the lab-only elements, in the element's display unit (`ICPElement.unit`: mg/l, traces µg/l).
    public static let defaults: [String: Range] = [
        // Major elements, mg/l: natural value ± half the narrower lab width (TM = Tropic Marin, FM = Fauna Marin)
        "na": Range(10250, 11850, .seawater),     // 11048 ± 800 (TM 9400–11000)
        "cl": Range(19100, 20600, .seawater),     // 19831 ± 750 (TM 18000–19500, FM none)
        "s": Range(878, 978, .seawater),          // 928 (from sulfate) ± 50 (FM 850–950)
        "so4": Range(2629, 2929, .seawater),      // 2779 ± 150 (FM 2550–2850)
        "br": Range(59, 79, .seawater),           // 68.9 ± 10 (TM/FM 55–75)
        "f": Range(0.98, 1.68, .seawater),        // 1.33 ± 0.35 (TM 0.9–1.6)
        // Nutrients, mg/l (nitrate, nitrite, orthophosphate, silicate: fixed or home-test values)
        "p": Range(0.006, 0.06, .lab),            // FM (TM 0.016–0.098)
        "po4ges": Range(0.02, 0.1, .lab),         // FM (TM 0.05–0.3)
        "si": Range(0.1, 0.2, .lab),              // TM/FM
        // Trace elements, µg/l
        "zn": Range(3, 8, .lab),                  // TM/FM
        "mn": Range(0.1, 0.25, .lab),             // FM (TM 0.5–1.2)
        "mo": Range(10, 20, .lab),                // TM/FM
        "v": Range(2, 10, .lab),                  // TM/FM
        "ni": Range(3, 6, .lab),                  // TM/FM
        "co": Range(0, 1.9, .lab),                // FM (TM 0.02–1.9)
        "cr": Range(0.05, 2.3, .lab),             // TM/FM
        "li": Range(180, 350, .lab),              // TM/FM
        "ba": Range(5, 20, .lab),                 // TM/FM
        "al": Range(5, 30, .lab),                 // TM/FM
        "se": Range(0.15, 0.3, .lab),             // TM
        "sn": Range(0, 10, .lab),                 // TM
        "sb": Range(0, 10, .lab),                 // TM
        "as": Range(0, 1, .lab),                  // TM/FM
        "be": Range(0.1, 1.4, .lab),              // TM
        "cd": Range(0, 1, .lab),                  // TM
        "ag": Range(0, 10, .lab),                 // TM
        "la": Range(2, 10, .lab),                 // TM/FM
        "ti": Range(0.5, 3.5, .lab),              // TM
        "w": Range(0, 30, .lab),                  // TM
        "zr": Range(1, 2.2, .lab),                // TM
        "sc": Range(0.1, 1, .lab),                // TM
        // No lab range, µg/l: 0 up to natural seawater
        "pb": Range(0, 0.032, .seawaterLimit),    // Bruland & Lohan 0.0011–0.032
        "hg": Range(0, 0.0021, .seawaterLimit),   // Bruland & Lohan 0.00004–0.0021
        "rb": Range(0, 130, .seawaterLimit),      // MBARI mean 123, rounded up to two digits (derived)
        "tl": Range(0, 0.017, .seawaterLimit),    // Bruland & Lohan 0.013–0.017
        "bi": Range(0, 0.00003, .seawaterLimit),  // MBARI mean
        "te": Range(0, 0.00016, .seawaterLimit),  // Bruland & Lohan 0.00007–0.00016
    ]
}

extension Store {
    /// Ideal range per ICP element from the test parameters (`nil` limits stay open; without both limits no range).
    public func icpIdealRanges() throws -> [String: (min: Double?, max: Double?)] {
        var r: [String: (min: Double?, max: Double?)] = [:]
        let targets = Dictionary(try targetRanges().map { ($0.parameter, $0) }, uniquingKeysWith: { a, _ in a })
        for (key, w) in ICPIdealRanges.fixedParameter {
            if let t = targets[w], t.min != nil || t.max != nil { r[key] = (t.min ?? (t.max != nil ? 0 : nil), t.max) }
        }
        for a in try additionalParameters() {
            guard let key = a.icp, let e = ICPElements.byKey[key], a.min != nil || a.max != nil else { continue }
            // Units of home-test values may differ from the analysis (converted if so; since schema version 17 all match)
            let basis = key == "sio4" ? ICPIdealRanges.sio2PerSio4 : 1
            let f = { (x: Double?) in x.map { ICPElements.convertUnit($0, from: a.unit, for: e) * basis } }
            r[key] = (f(a.min) ?? (a.max != nil ? 0 : nil), f(a.max))
        }
        return r
    }

    /// Analyses for delivery (API, MCP): every value with the range that rates it (`AppSettings.icpRangeSource`): the lab's
    /// or the target range from the test parameters. Never store these.
    public func icpAnalysesWithIdealRanges(tank: Int?) throws -> [ICPAnalysis] {
        let ranges = try icpIdealRanges(), source = try settings().icpRangeSource
        return try icpAnalyses(tank: tank).map { $0.withIdealRanges(ranges, source: source) }
    }
}

extension ICPValue {
    /// With the range that rates the value; `idealSource` says where it comes from. `source` lab: the lab's range, the one from
    /// the settings if the lab gives none. `source` target: always the one from the settings, the lab's moves to `labMin`/`labMax`.
    func withIdealRange(_ ranges: [String: (min: Double?, max: Double?)], source: ICPRangeSource = .lab) -> ICPValue {
        var v = self
        if source == .target {
            v.labMin = idealMin; v.labMax = idealMax
            let r = ranges[element]
            v.idealMin = r?.min; v.idealMax = r?.max; v.idealSource = r == nil ? nil : "app"
        } else if v.idealMin != nil || v.idealMax != nil {
            v.idealSource = "lab"
        } else if let r = ranges[element] {
            v.idealMin = r.min; v.idealMax = r.max; v.idealSource = "app"
        }
        return v
    }
}

extension ICPAnalysis {
    /// For delivery: every value with the range that rates it, from the lab or the settings (`Store.icpIdealRanges`). Never store this.
    public func withIdealRanges(_ ranges: [String: (min: Double?, max: Double?)], source: ICPRangeSource = .lab) -> ICPAnalysis {
        var a = self
        a.values = values.map { $0.withIdealRange(ranges, source: source) }
        return a
    }
}
