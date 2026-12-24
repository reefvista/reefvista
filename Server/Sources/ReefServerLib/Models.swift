import Foundation
import ReefCore

/// Recorded water values. Raw value = JSON field = column in the table `measurement`.
public enum WaterParameter: String, CaseIterable, Codable, Sendable {
    case calcium, magnesium, kh, potassium, nitrate, phosphate, temperature, density, relativeDensity, salinity, ph

    public var name: String {
        switch self {
        case .calcium: "parameter.calcium"
        case .magnesium: "parameter.magnesium"
        case .kh: "parameter.kh"
        case .potassium: "parameter.potassium"
        case .nitrate: "parameter.nitrate"
        case .phosphate: "parameter.phosphate"
        case .temperature: "parameter.temperature"
        case .density: "parameter.density"
        case .relativeDensity: "parameter.relativeDensity"
        case .salinity: "parameter.salinity"
        case .ph: "parameter.ph"
        }
    }

    public var short: String {
        switch self {
        case .calcium: "Ca"
        case .magnesium: "Mg"
        case .kh: "parameterShort.kh"
        case .potassium: "K"
        case .nitrate: "NO₃"
        case .phosphate: "PO₄"
        case .temperature: "parameterShort.temperature"
        case .density: "parameterShort.density"
        case .relativeDensity: "parameterShort.relativeDensity"
        case .salinity: "parameterShort.salinity"
        case .ph: "parameterShort.ph"
        }
    }

    public var unit: String {
        switch self {
        case .calcium, .magnesium, .potassium, .nitrate, .phosphate: "mg/l"
        case .kh: "°dKH"
        case .temperature: "°C"
        case .density: "kg/l"
        case .relativeDensity, .ph: ""
        case .salinity: "‰"
        }
    }

    public var decimals: Int {
        switch self {
        case .calcium, .magnesium, .potassium: 0
        case .kh, .temperature, .salinity, .ph, .nitrate: 1
        case .phosphate: 3
        case .density, .relativeDensity: 4
        }
    }

    /// Default target range of a new installation (adjustable; since 2026-12-01 each with a source, chosen per value by the
    /// maintainer from published ranges for a mixed reef aquarium; all sources found are compared in the maintainer's notes):
    /// - Calcium 400–450 mg/l (decision of the maintainer, 2026-12-01): lower limit Fauna Marin Lab and Tropic Marin Lab ICP ideal
    ///   ranges (400–440 resp. 400–480, https://lab.faunamarin.de/en/share/analysis/590); upper limit Randy Holmes-Farley,
    ///   „Optimal Parameters for a Coral Reef Aquarium“ (380–450, target 420; Reefkeeping 2004-05,
    ///   http://reefkeeping.com/issues/2004-05/rhf/index.php; read in a repost, the original was not reachable) and Red Sea's
    ///   target 450 for a mixed reef (Complete Reef Care manual V24A,
    ///   https://g1.redseafish.com/wp-content/uploads/2024/03/24964_Complete-Reef-Care-Manual_FED_V24A-WEB.pdf).
    /// - Magnesium 1,250–1,350 mg/l: Holmes-Farley, same article.
    /// - KH 7–10 °dKH (decision of the maintainer, 2026-12-01): lower limit Triton FAQ (7–9, https://www.triton.de/en/faq) and
    ///   Holmes-Farley, same article (2.5–4 meq/l = 7–11.2 °dKH, × 2.8, derived); upper limit 10 lies inside Holmes-Farley and
    ///   Red Sea (SPS dominant 7–12, Complete Reef Care manual V24A), between Triton and Holmes-Farley.
    /// - Potassium 380–440 mg/l (decision of the maintainer, 2026-12-01): lower limit Fauna Marin Lab, Tropic Marin Lab and
    ///   Holmes-Farley (380–420); upper limit within Triton Lab's ICP setpoint 380–480 (showroom example,
    ///   https://www.triton-lab.de/en/showroom/icp-oes/178216). Above Tropic Marin's 430 (keep potassium slightly below calcium,
    ///   https://www.tropic-marin-smartinfo.com/potassium?lang=en).
    /// - Nitrate 2–10 mg/l NO₃: Aquaforest, soft corals/LPS („How to set up marine aquarium“,
    ///   https://aquaforest.eu/wp-content/uploads/2024/07/How-to-set-up-marine-aquarium.pdf).
    /// - Phosphate 0.02–0.1 mg/l PO₄: Fauna Marin Lab ideal range (https://lab.faunamarin.de/en/share/analysis/590; given there for
    ///   the total phosphate of the ICP analysis, home tests measure orthophosphate, which is usually a little lower).
    /// - Temperature 24–27 °C (decision of the maintainer, 2026-12-01): inside Red Sea, MAX 250 manual 24–28 °C
    ///   (https://g1.redseafish.com/max250-temperature-control/; heater set to 26 °C, stability matters more than the exact value)
    ///   and Holmes-Farley 24.4–28.3 °C (76–83 °F); Aquaforest recommends 25 °C
    ///   (https://aquaforest.eu/en/knowledge-base/fish-tank-heater-control-made-easy-expert-tips/).
    /// - Salinity 34–36 ‰: Holmes-Farley, same article (natural seawater 34–36 ‰, target 35).
    /// - Density 1.0226–1.0241 kg/l: derived from salinity 34–36 ‰ at 25 °C (EOS-80, `Density.densityKgPerLiter`; test
    ///   `defaultDensityFollowsSalinity`).
    /// - pH 7.8–8.5: Holmes-Farley, acceptable range (same article as calcium; 8.1–8.3 better).
    public var targetDefault: (min: Double, max: Double)? {
        switch self {
        case .calcium: (400, 450)
        case .magnesium: (1250, 1350)
        case .kh: (7, 10)
        case .nitrate: (2, 10)
        case .phosphate: (0.02, 0.1)
        case .potassium: (380, 440)
        case .temperature: (24, 27)
        case .density: (1.0226, 1.0241)
        case .salinity: (34, 36)
        case .ph: (7.8, 8.5)
        case .relativeDensity: nil
        }
    }

    /// Default scale for display (gauge in the overview, bars in the measurement list).
    /// Not a calculation constant: target range with a margin on both sides, chosen so that usual
    /// deviations stay visible (e.g. nitrate 30 with target 2–10). Changeable in the settings.
    public var scaleDefault: (min: Double, max: Double)? {
        switch self {
        case .calcium: (340, 500)
        case .magnesium: (1150, 1500)
        case .kh: (5, 13)
        case .nitrate: (0, 40)
        case .phosphate: (0, 0.6)
        case .potassium: (300, 520)
        case .temperature: (22, 30)
        case .density: (1.0200, 1.0260)
        case .salinity: (32, 38)
        case .ph: (7.0, 9.0)
        case .relativeDensity: nil
        }
    }

    /// Home tests or measuring devices (note in the settings). Test kits researched as in `Data/test-instructions.json`;
    /// pH: Salifert https://www.salifert.com/pt/ph.htm, Tropic Marin „pH-Test“ (https://www.tropic-marin.com/analyse), checked 2026-11-13.
    public var homeTests: String {
        switch self {
        case .calcium: "Salifert Ca, Fauna Marin AquaHomeTest Ca + Mg, Aquaforest TestPro, Red Sea Calcium Pro, Hanna HI758, Tropic Marin Ca/Mg Combitest, JBL ProAquaTest Ca, JBL ProAquaTest Mg-Ca"
        case .magnesium: "Salifert Mg, Fauna Marin AquaHomeTest Ca + Mg, Aquaforest TestPro, Red Sea Magnesium Pro, Hanna HI783, Tropic Marin Ca/Mg Combitest, JBL ProAquaTest Mg-Ca"
        case .kh: "Salifert KH, Fauna Marin AquaHomeTest KH, Aquaforest TestPro, Red Sea KH/Alkalinity Pro, Hanna HI772, Tropic Marin KH/Alkalinity-Test, NYOS Alkalinity Reefer, JBL ProAquaTest KH"
        case .potassium: "Salifert K, Fauna Marin AquaHomeTest K, Tropic Marin K+ Test, JBL ProAquaTest K"
        case .nitrate: "Salifert NO3, Fauna Marin AquaHomeTest NO2 + NO3, Aquaforest TestPro, Red Sea Nitrate Pro, Hanna HI781, Hanna HI782, Tropic Marin Nitrite/Nitrate-Test, NYOS Nitrate Reefer, JBL ProAquaTest NO3"
        case .phosphate: "Salifert PO4, Fauna Marin AquaHomeTest PO4, Aquaforest TestPro, Red Sea Phosphate Pro, Hanna HI774, Hanna HI736, Tropic Marin PO4-Test, NYOS Phosphate Reefer, JBL ProAquaTest PO4"
        case .temperature: "device.thermometer, device.temperatureProbe"
        case .density: "device.hydrometer"
        case .relativeDensity: "device.refractometerDensity"
        case .salinity: "device.refractometer, device.conductivityProbe"
        case .ph: "Salifert pH, Tropic Marin pH-Test, JBL ProAquaTest pH, device.phProbe"
        }
    }
}

public struct MeasurementRecord: Codable, Sendable, Equatable {
    enum CodingKeys: String, CodingKey { case id, tankId, time, calcium, magnesium, kh, potassium, nitrate, phosphate, temperature, density, relativeDensity, salinity, ph, note, source, acalcId, salinityCalculated, additional }
    public var id: Int?
    /// Tank the measurement belongs to (`tank.id`). On creation: from the body, otherwise the tank of the request.
    public var tankId: Int?
    /// Unix time in seconds.
    public var time: Double
    public var calcium: Double?
    public var magnesium: Double?
    public var kh: Double?
    public var potassium: Double?
    public var nitrate: Double?
    public var phosphate: Double?
    public var temperature: Double?
    public var density: Double?
    public var relativeDensity: Double?
    public var salinity: Double?
    public var ph: Double?
    public var note: String?
    /// Origin, e.g. "aquacalculator" or "app".
    public var source: String?
    /// Z_PK in AquaCalculator, so a repeated import creates no duplicates. Internal: only written into seed files
    /// (encoder `userInfo[.withAquaCalculatorIds] = true`), never into API responses; read when present.
    public var acalcId: Int?
    /// Output only: salinity, computed from density or relative density and temperature, if not measured.
    public var salinityCalculated: Double?
    /// Additional values from home tests (keys from `AdditionalParameters.catalog`, e.g. "nh4", "sr", "iod").
    public var additional: [String: Double]?

    public init(id: Int? = nil, time: Double) {
        self.id = id
        self.time = time
    }

    public subscript(w: WaterParameter) -> Double? {
        get {
            switch w {
            case .calcium: calcium
            case .magnesium: magnesium
            case .kh: kh
            case .potassium: potassium
            case .nitrate: nitrate
            case .phosphate: phosphate
            case .temperature: temperature
            case .density: density
            case .relativeDensity: relativeDensity
            case .salinity: salinity
            case .ph: ph
            }
        }
        set {
            switch w {
            case .calcium: calcium = newValue
            case .magnesium: magnesium = newValue
            case .kh: kh = newValue
            case .potassium: potassium = newValue
            case .nitrate: nitrate = newValue
            case .phosphate: phosphate = newValue
            case .temperature: temperature = newValue
            case .density: density = newValue
            case .relativeDensity: relativeDensity = newValue
            case .salinity: salinity = newValue
            case .ph: ph = newValue
            }
        }
    }

    /// Salinity: measured, otherwise from density or relative density (temperature, otherwise 25 °C assumed).
    public var salinityEffective: Double? {
        if let s = salinity { return s }
        let t = temperature ?? 25
        if let d = density { return Density.salinity(densityKgPerLiter: d, temperature: t) }
        if let r = relativeDensity { return Density.salinity(relativeDensity: r, temperature: t) }
        return nil
    }

    public var hasValues: Bool { WaterParameter.allCases.contains { self[$0] != nil } || !(additional ?? [:]).isEmpty }
    /// A note without values may be saved on its own (since 2026-11-27): logs of dosing changes and other notes.
    public var hasNote: Bool { !(note ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// Keep only values from the catalogue; an empty collection becomes `nil`.
    public mutating func cleanAdditional() {
        let z = (additional ?? [:]).filter { AdditionalParameters.keys.contains($0.key) && $0.value.isFinite }
        additional = z.isEmpty ? nil : z
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(id, forKey: .id)
        try c.encodeIfPresent(tankId, forKey: .tankId)
        try c.encode(time, forKey: .time)
        for w in WaterParameter.allCases { try c.encodeIfPresent(self[w], forKey: CodingKeys(rawValue: w.rawValue)!) }
        try c.encodeIfPresent(note, forKey: .note)
        try c.encodeIfPresent(source, forKey: .source)
        if encoder.userInfo[.withAquaCalculatorIds] as? Bool == true { try c.encodeIfPresent(acalcId, forKey: .acalcId) }
        try c.encodeIfPresent(salinityCalculated, forKey: .salinityCalculated)
        try c.encodeIfPresent(additional, forKey: .additional)
    }
}

/// Default target range and scale of a test parameter, delivered so the apps can offer „reset to default“ (ignored on saving).
public struct RangeDefaults: Codable, Sendable, Equatable {
    public var min: Double?
    public var max: Double?
    public var scaleMin: Double?
    public var scaleMax: Double?
}

public struct TargetRange: Codable, Sendable, Equatable {
    enum CodingKeys: String, CodingKey { case parameter, min, max, scaleMin, scaleMax, active, defaults }
    public var parameter: WaterParameter
    public var min: Double?
    public var max: Double?
    /// Display scale (gauge, bars); `nil` on saving = default.
    public var scaleMin: Double?
    public var scaleMax: Double?
    /// Shown and recordable in the app; `nil` = yes. Switched-off values stay stored in the measurements.
    public var active: Bool?
    /// Defaults (`WaterParameter.targetDefault`/`scaleDefault`), only in deliveries.
    public var defaults: RangeDefaults? = nil
    public init(parameter: WaterParameter, min: Double?, max: Double?, scaleMin: Double? = nil, scaleMax: Double? = nil, active: Bool? = nil) {
        self.active = active
        self.parameter = parameter
        self.min = min
        self.max = max
        self.scaleMin = scaleMin
        self.scaleMax = scaleMax
    }
    /// Equal settings; the delivered `defaults` do not count.
    public static func == (a: TargetRange, b: TargetRange) -> Bool {
        a.parameter == b.parameter && a.min == b.min && a.max == b.max && a.scaleMin == b.scaleMin && a.scaleMax == b.scaleMax && a.active == b.active
    }
}

/// Description of a value for the web app (name, unit, decimal places, target range).
public struct ValueInfo: Codable, Sendable {
    enum CodingKeys: String, CodingKey { case id, name, short, unit, decimals, min, max, scaleMin, scaleMax, additional, active, tests }
    public var id: String
    public var name: String
    public var short: String
    public var unit: String
    public var decimals: Int
    public var min: Double?
    public var max: Double?
    public var scaleMin: Double?
    public var scaleMax: Double?
    /// Additional value from home tests (not built in).
    public var additional: Bool? = nil
    /// `false` = switched off in the settings (only for fixed values; additional values appear only when active).
    public var active: Bool? = nil
    /// Home tests or measuring devices for this value.
    public var tests: String? = nil
}

/// A part of the tank (display tank, technical tank, refugium …) with volume and optional dimensions.
public struct TankPart: Codable, Sendable, Equatable {
    enum CodingKeys: String, CodingKey { case name, fromDimensions, volume, partLength = "length", breadth = "width", fillHeight, outerDimensions, wallThickness, dividers, deductionPercent, counts, remark, remarkLanguage, remarkTranslations, nameLanguage, nameTranslations }
    public var name: String
    /// `true`: compute the volume from the dimensions (`ReefCore.TankVolume`); `false`: `volume` entered by hand.
    public var fromDimensions: Bool
    /// Entered effective water volume in l (when `fromDimensions == false`).
    public var volume: Double?
    /// Dimensions in cm: length, width (inside or outside, see `outerDimensions`) and water level (water depth inside; key `fillHeight`).
    public var partLength: Double?
    public var breadth: Double?
    public var fillHeight: Double?
    public var outerDimensions: Bool
    /// Glass thickness in mm (for outside dimensions and dividers).
    public var wallThickness: Double?
    public var dividers: Int?
    /// Flat deduction for rock, substrate, equipment in % (estimate).
    public var deductionPercent: Double?
    /// Counts towards the system's total volume (e.g. not for the top-off chamber or the RO reservoir).
    public var counts: Bool
    public var remark: String?
    /// Language the note was written in (`nil` = German, older notes) and its versions in other languages (since 2026-12-06): the apps
    /// show the version of their language, otherwise the note as written; editing in another language adds that version.
    public var remarkLanguage: String? = nil
    public var remarkTranslations: [String: String]? = nil
    /// The name in the same way (since 2026-12-06): language it was written in and versions in other languages.
    public var nameLanguage: String? = nil
    public var nameTranslations: [String: String]? = nil

    public init(name: String, volume: Double? = nil, fromDimensions: Bool = false, partLength: Double? = nil, breadth: Double? = nil,
                fillHeight: Double? = nil, outerDimensions: Bool = false, wallThickness: Double? = nil, dividers: Int? = nil,
                deductionPercent: Double? = nil, counts: Bool = true, remark: String? = nil) {
        self.name = name; self.fromDimensions = fromDimensions; self.volume = volume
        self.partLength = partLength; self.breadth = breadth; self.fillHeight = fillHeight; self.outerDimensions = outerDimensions
        self.wallThickness = wallThickness; self.dividers = dividers; self.deductionPercent = deductionPercent
        self.counts = counts; self.remark = remark
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        volume = try c.decodeIfPresent(Double.self, forKey: .volume)
        partLength = try c.decodeIfPresent(Double.self, forKey: .partLength)
        breadth = try c.decodeIfPresent(Double.self, forKey: .breadth)
        fillHeight = try c.decodeIfPresent(Double.self, forKey: .fillHeight)
        outerDimensions = try c.decodeIfPresent(Bool.self, forKey: .outerDimensions) ?? false
        wallThickness = try c.decodeIfPresent(Double.self, forKey: .wallThickness)
        dividers = try c.decodeIfPresent(Int.self, forKey: .dividers)
        deductionPercent = try c.decodeIfPresent(Double.self, forKey: .deductionPercent)
        counts = try c.decodeIfPresent(Bool.self, forKey: .counts) ?? true
        remark = try c.decodeIfPresent(String.self, forKey: .remark)
        remarkLanguage = try c.decodeIfPresent(String.self, forKey: .remarkLanguage)
        remarkTranslations = try c.decodeIfPresent([String: String].self, forKey: .remarkTranslations)
        nameLanguage = try c.decodeIfPresent(String.self, forKey: .nameLanguage)
        nameTranslations = try c.decodeIfPresent([String: String].self, forKey: .nameTranslations)
        // Older entries without the switch: compute if there is no volume but dimensions are entered
        fromDimensions = try c.decodeIfPresent(Bool.self, forKey: .fromDimensions) ?? (volume == nil && partLength != nil)
    }

    /// Result of the calculation from the dimensions (only with `fromDimensions`).
    public var calculation: TankVolume.VolumeResult? {
        guard fromDimensions else { return nil }
        return TankVolume.calculate(partLength: partLength, breadth: breadth, waterLevel: fillHeight, outerDimensions: outerDimensions,
                                     wallThicknessMm: wallThickness, dividers: dividers, deductionPercent: deductionPercent)
    }
    /// Effective (net) volume of this part in l.
    public var volumeEffective: Double? { fromDimensions ? calculation?.net : volume }
    /// Gross volume in l (without deduction); for an entered volume, that volume itself.
    public var volumeGross: Double? { fromDimensions ? calculation?.gross : volume }

    /// Neutral start for a new installation: one part with 100 l (changeable in the settings).
    static var defaults: [TankPart] { [defaultPart(volume: 100)] }

    /// The one part of a new tank, named „Tank“ in the language of the request and in the other two as versions (since 2026-12-06).
    static func defaultPart(volume: Double) -> TankPart {
        var p = TankPart(name: T("tank.defaultPartName"), volume: volume)
        p.nameLanguage = Language.current.rawValue
        p.nameTranslations = Dictionary(uniqueKeysWithValues: Language.allCases.filter { $0 != Language.current }
            .map { l in (l.rawValue, Language.$overridden.withValue(l) { T("tank.defaultPartName") }) })
        return p
    }
}

/// One component of an ongoing dosing with its own amount and rhythm (since 2026-11-27): Part A, ICP Xtra B, …;
/// a combined product or a free product without components has exactly one.
public struct DosingPart: Codable, Sendable, Equatable {
    enum CodingKeys: String, CodingKey { case component, name, amount, unit, rhythm }
    /// ID of the component in the product (`DosingComponentInfo.id`), `nil` for a free product.
    public var component: String?
    public var name: String
    public var amount: Double?
    public var unit: String
    /// "day" or "week". The former "asNeeded" (until 2026-11-28) becomes "day" without an amount: the dosing calculator
    /// takes the daily amount from the ongoing dosing, a dose only when needed has no daily amount.
    public var rhythm: String
    public init(component: String? = nil, name: String, amount: Double?, unit: String, rhythm: String) {
        self.component = component; self.name = name; self.amount = rhythm == "asNeeded" ? nil : amount; self.unit = unit
        self.rhythm = rhythm == "week" ? "week" : "day"
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(component: try c.decodeIfPresent(String.self, forKey: .component), name: try c.decodeIfPresent(String.self, forKey: .name) ?? "",
                  amount: try c.decodeIfPresent(Double.self, forKey: .amount), unit: try c.decodeIfPresent(String.self, forKey: .unit) ?? "ml",
                  rhythm: try c.decodeIfPresent(String.self, forKey: .rhythm) ?? "day")
    }

    /// Amount per day: a weekly amount divided by 7; `nil` without an amount.
    public var dailyAmount: Double? { amount.map { rhythm == "week" ? $0 / 7 : $0 } }
}

/// A product that is dosed continuously (Settings → Ongoing dosing). Since 2026-11-27 one entry per product
/// and form with a line per component, so the log says whether powder, solution or a combined product is dosed.
public struct CurrentDosing: Codable, Sendable, Equatable {
    enum CodingKeys: String, CodingKey { case agent, product, form, parts, remark, remarkLanguage, remarkTranslations, agentId, amount, unit, rhythm }
    /// Name: the product's name from the catalog or freely chosen (e.g. „Red Sea NO3:PO4-X“).
    public var agent: String
    /// Product and form of the dosing catalog (`DosingProductInfo.id`, `DosingFormInfo.id`); `nil` = free product.
    public var product: String?
    public var form: String?
    public var parts: [DosingPart]
    /// Free text: how often, how distributed, pump, time of day …
    public var remark: String?
    /// As for `TankPart.remark` (since 2026-12-06).
    public var remarkLanguage: String? = nil
    public var remarkTranslations: [String: String]? = nil

    public init(agent: String, product: String? = nil, form: String? = nil, parts: [DosingPart], remark: String? = nil) {
        self.agent = agent; self.product = product; self.form = form; self.parts = parts; self.remark = remark
    }

    /// Entries up to 2026-11-27 had one amount and an agent ID of the calculator: they become one part, a known agent
    /// its product and form (e.g. afrSolution → All-For-Reef, finished solution).
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        agent = try c.decodeIfPresent(String.self, forKey: .agent) ?? ""
        remark = try c.decodeIfPresent(String.self, forKey: .remark)
        remarkLanguage = try c.decodeIfPresent(String.self, forKey: .remarkLanguage)
        remarkTranslations = try c.decodeIfPresent([String: String].self, forKey: .remarkTranslations)
        product = try c.decodeIfPresent(String.self, forKey: .product)
        form = try c.decodeIfPresent(String.self, forKey: .form)
        if let p = try c.decodeIfPresent([DosingPart].self, forKey: .parts) {
            parts = p
        } else {
            let legacy = try c.decodeIfPresent(String.self, forKey: .agentId).flatMap { DosingProducts.legacy(agentId: $0) }
            if let legacy { product = legacy.product; form = legacy.form }
            parts = [DosingPart(component: legacy?.component, name: agent,
                                amount: try c.decodeIfPresent(Double.self, forKey: .amount),
                                unit: try c.decodeIfPresent(String.self, forKey: .unit) ?? "",
                                rhythm: try c.decodeIfPresent(String.self, forKey: .rhythm) ?? "day")]
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(agent, forKey: .agent)
        try c.encodeIfPresent(product, forKey: .product)
        try c.encodeIfPresent(form, forKey: .form)
        try c.encode(parts, forKey: .parts)
        try c.encodeIfPresent(remark, forKey: .remark)
        try c.encodeIfPresent(remarkLanguage, forKey: .remarkLanguage)
        try c.encodeIfPresent(remarkTranslations, forKey: .remarkTranslations)
    }

    /// A new installation starts without ongoing dosing.
    static let defaults: [CurrentDosing] = []
}

/// App settings (one JSON document in the table `setting`).
public struct AppSettings: Codable, Sendable, Equatable {
    enum CodingKeys: String, CodingKey { case tankName, volume, agent, limits, maxSalinityPerDay, defaultSalt, saltDataSet, waterChangeLiters, batchLiters, waterChangeIntervalDays, targetSalinity, favoriteTests, favoriteProducts, tileOrder, dosings, tankParts, volumeCalculated, icpRangeSource, logTestResults, tankType, setupDate, dissolvedOn }
    /// Neutral defaults of a new installation (no personal values in the code): one tank with 100 l, weekly 10 l water
    /// change, no ongoing dosing. Not calculation constants; everything is changed in the settings.
    public var tankName = T("tank.defaultName")
    /// Effective volume in l.
    public var volume = 100.0
    public var agent = AgentSettings()
    public var limits = DailyLimits.standard
    public var maxSalinityPerDay = SaltCalculator.maxChangePerDayDefault
    /// Salt for the water change (ID of a salt profile); default Red Sea Coral Pro.
    public var defaultSalt = "red-sea-coral-pro"
    /// Data set of the salt profiles the calculators use (if the salt lacks it, the other one).
    public var saltDataSet = SaltDataSet.manufacturer
    /// Water change in l and the amount prepared at once (less = rest topped up with RO water).
    public var waterChangeLiters = 10.0
    public var batchLiters = 10.0
    /// Interval between water changes in days.
    public var waterChangeIntervalDays = 7.0
    public var targetSalinity = 35.0
    /// IDs of the test instructions marked as favourites (in this order at the top of the list).
    public var favoriteTests: [String] = []
    /// IDs of the dosing products marked as favourites (since 2026-12-11): group „Favourites“ at the top of the product menu; for all tanks.
    public var favoriteProducts: [String] = []
    /// Order of the tiles in the overview (value IDs); empty = default. Values not listed follow after.
    public var tileOrder: [String] = []
    /// Ongoing dosing (any number of agents). If the field is missing (older settings), `CurrentDosing.defaults` applies.
    public var dosings: [CurrentDosing]
    /// Parts of the tank (display tank, technical tank, refugium …).
    public var tankParts: [TankPart] = TankPart.defaults
    /// `true`: `volume` = sum of the parts that count; `false`: `volume` entered by hand.
    public var volumeCalculated = true
    /// Range that rates values from ICP analyses (all tanks; Settings → Test parameters, since 2026-11-24):
    /// lab = the lab's ideal range where the lab gives one (otherwise the target range), also in the measurement list,
    /// overview and history; target = always the target range from the test parameters, the lab's range only as information.
    public var icpRangeSource = ICPRangeSource.lab
    /// The test used goes into the note of a measurement when a test result is adopted (all tanks, since 2026-11-27, default on;
    /// switch in the result card of the tests).
    public var logTestResults = true
    /// Kind of tank for the dosing tables of some additives (`Additive.TankType`: mixed, sps, ulns, frag; nil = mixed reef) and the date
    /// the tank was set up (ISO date, for tables by tank age). Per tank, since 2026-11-29.
    public var tankType: String?
    public var setupDate: String?
    /// Day the tank was dissolved (ISO date, per tank, since 2026-12-11); nil = in use. A dissolved tank stays visible but read-only
    /// until this is removed again.
    public var dissolvedOn: String?

    public init() { dosings = CurrentDosing.defaults }

    /// Age of the tank in years from `setupDate` (nil without a date).
    public func tankAgeYears(now: Date = Date()) -> Double? {
        guard let s = setupDate, let d = ISO8601DateFormatter.dateOnly.date(from: String(s.prefix(10))) else { return nil }
        return Swift.max(0, now.timeIntervalSince(d) / (365.25 * 86400))
    }

    /// Name of a tank (or tank part) as created by default, in any of the app languages (the default tank is created
    /// in the language of the server start, the import may run in another one).
    static func isDefaultName(_ name: String, part: Bool = false) -> Bool {
        guard let t = serverTexts[part ? "tank.defaultPartName" : "tank.defaultName"] else { return false }
        return [t.de, t.it, t.en].contains(name)
    }

    /// Fields that belong to one tank (stored in `tank.settings`); all others apply to every tank (`setting` 'app').
    public static let tankKeys = ["tankName", "volume", "tankParts", "volumeCalculated", "dosings",
                                  "waterChangeLiters", "batchLiters", "waterChangeIntervalDays", "targetSalinity", "defaultSalt",
                                  "tankType", "setupDate", "dissolvedOn"]

    /// Settings of a new tank: one part with the given volume, no ongoing dosing; water change, target salinity
    /// and salt as in `template` (the tank selected so far), so a new tank starts with the usual habits.
    public static func newTank(name: String, volume: Double, template: AppSettings) -> AppSettings {
        var e = template
        e.tankName = name
        e.tankParts = [TankPart.defaultPart(volume: volume)]
        e.volumeCalculated = true
        e.dosings = []
        e.setupDate = nil   // the new tank's own date; the tank type stays like the template
        e.dissolvedOn = nil
        e.reconcile()
        return e
    }

    /// Sum of the parts that count in l (`nil` if no part has a volume).
    public var volumeFromParts: Double? {
        let v = tankParts.filter(\.counts).compactMap(\.volumeEffective)
        return v.isEmpty ? nil : v.reduce(0, +)
    }

    /// Keeps derived values in line: the calculated volume and the dosing units. (Until 2026-12-02 also `currentDailyAmount`, the
    /// All-For-Reef solution per day; both calculators take the daily amount from the ongoing dosing themselves.)
    public mutating func reconcile() {
        waterChangeIntervalDays = Self.interval(waterChangeIntervalDays)
        // Calculated total volume rounded to whole litres (dimensions and deduction are estimates anyway)
        if volumeCalculated { volume = (volumeFromParts ?? 0).rounded() }
        // Drops, scoops, capsules as ID (the web app sends the word in the app language)
        for i in dosings.indices { for k in dosings[i].parts.indices { dosings[i].parts[k].unit = DosingUnitWord.normalized(dosings[i].parts[k].unit) } }
        limitNames()
    }

    /// Days between water changes within a range every calculation and the calendar can handle (a huge number stopped the server).
    static func interval(_ days: Double) -> Double { days.isFinite ? min(max(days, 0), 3650) : 0 }

    /// Cuts the names users type to `TextLimit` (since 2026-12-05): tank, tank parts, ongoing dosing, own additives.
    public mutating func limitNames() {
        tankName = TextLimit.cut(tankName, TextLimit.tankName)
        for i in tankParts.indices {
            tankParts[i].name = TextLimit.cut(tankParts[i].name, TextLimit.tankName)
            tankParts[i].nameTranslations = tankParts[i].nameTranslations?.mapValues { TextLimit.cut($0, TextLimit.tankName) }
        }
        for i in dosings.indices {
            dosings[i].agent = TextLimit.cut(dosings[i].agent, TextLimit.productName)
            for k in dosings[i].parts.indices { dosings[i].parts[k].name = TextLimit.cut(dosings[i].parts[k].name, TextLimit.productName) }
        }
        for i in agent.ownAdditives.indices {
            agent.ownAdditives[i].name = TextLimit.cut(agent.ownAdditives[i].name, TextLimit.name)
            agent.ownAdditives[i].manufacturer = agent.ownAdditives[i].manufacturer.map { TextLimit.cut($0, TextLimit.manufacturer) }
            if var x = agent.ownAdditives[i].mix {   // names of the ingredients (since 2026-12-24)
                for p in x.parts.indices { for k in x.parts[p].items.indices {
                    x.parts[p].items[k].name.texts = x.parts[p].items[k].name.texts.mapValues { TextLimit.cut($0, TextLimit.name) }
                } }
                agent.ownAdditives[i].mix = x
            }
            if var t = agent.ownAdditives[i].translations {   // the name in other languages (since 2026-12-06)
                for l in Array(t.keys) { if let n = t[l]?.name { t[l]?.name = TextLimit.cut(n, TextLimit.name) } }
                agent.ownAdditives[i].translations = t
            }
        }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let v = AppSettings()
        tankName = try c.decodeIfPresent(String.self, forKey: .tankName) ?? v.tankName
        volume = try c.decodeIfPresent(Double.self, forKey: .volume) ?? v.volume
        agent = try c.decodeIfPresent(AgentSettings.self, forKey: .agent) ?? v.agent
        limits = try c.decodeIfPresent(DailyLimits.self, forKey: .limits) ?? v.limits
        maxSalinityPerDay = try c.decodeIfPresent(Double.self, forKey: .maxSalinityPerDay) ?? v.maxSalinityPerDay
        defaultSalt = try c.decodeIfPresent(String.self, forKey: .defaultSalt) ?? v.defaultSalt
        saltDataSet = (try? c.decodeIfPresent(SaltDataSet.self, forKey: .saltDataSet)) ?? v.saltDataSet
        waterChangeLiters = try c.decodeIfPresent(Double.self, forKey: .waterChangeLiters) ?? v.waterChangeLiters
        batchLiters = try c.decodeIfPresent(Double.self, forKey: .batchLiters) ?? v.batchLiters
        waterChangeIntervalDays = try c.decodeIfPresent(Double.self, forKey: .waterChangeIntervalDays) ?? v.waterChangeIntervalDays
        targetSalinity = try c.decodeIfPresent(Double.self, forKey: .targetSalinity) ?? v.targetSalinity
        favoriteTests = try c.decodeIfPresent([String].self, forKey: .favoriteTests) ?? v.favoriteTests
        favoriteProducts = try c.decodeIfPresent([String].self, forKey: .favoriteProducts) ?? v.favoriteProducts
        tileOrder = try c.decodeIfPresent([String].self, forKey: .tileOrder) ?? v.tileOrder
        dosings = try c.decodeIfPresent([CurrentDosing].self, forKey: .dosings)
            ?? CurrentDosing.defaults
        tankParts = try c.decodeIfPresent([TankPart].self, forKey: .tankParts) ?? v.tankParts
        // Older settings without the flag: computed if they have tank parts
        volumeCalculated = try c.decodeIfPresent(Bool.self, forKey: .volumeCalculated)
            ?? c.contains(.tankParts)
        icpRangeSource = (try? c.decodeIfPresent(ICPRangeSource.self, forKey: .icpRangeSource)) ?? v.icpRangeSource
        logTestResults = try c.decodeIfPresent(Bool.self, forKey: .logTestResults) ?? v.logTestResults
        tankType = (try c.decodeIfPresent(String.self, forKey: .tankType)).flatMap { Additive.TankType(rawValue: $0)?.rawValue }
        setupDate = (try c.decodeIfPresent(String.self, forKey: .setupDate)).flatMap { ISO8601DateFormatter.dateOnly.date(from: String($0.prefix(10))) != nil ? String($0.prefix(10)) : nil }
        dissolvedOn = (try c.decodeIfPresent(String.self, forKey: .dissolvedOn)).flatMap { ISO8601DateFormatter.dateOnly.date(from: String($0.prefix(10))) != nil ? String($0.prefix(10)) : nil }
    }
}

/// Which range rates values from ICP analyses (`AppSettings.icpRangeSource`).
public enum ICPRangeSource: String, Codable, Sendable {
    /// The lab's ideal range, where the lab gives one (default).
    case lab
    /// The target range from Settings → Test parameters.
    case target
}

/// Result of the import from AquaCalculator; also the format of the seed file.
public struct Seed: Codable, Sendable {
    enum CodingKeys: String, CodingKey { case source, createdAt, tankName, tankAcalcId, tankVolume, measurements, salts, dosingProfiles, icp }
    public var source: String
    public var createdAt: Double
    /// Tank the measurements and ICP analyses belong to: found via `tankAcalcId`, then by name, otherwise created.
    public var tankName: String
    /// Z_PK of the tank in AquaCalculator (missing in older seed files).
    public var tankAcalcId: Int?
    /// Volume of the tank in AquaCalculator in l (only used when the tank is created).
    public var tankVolume: Double?
    public var measurements: [MeasurementRecord]
    public var salts: [SaltProfile]
    /// Balling/dosing profiles (from the import version with ZBALLING; missing in older seed files).
    public var dosingProfiles: [DosingProfile]?
    /// ICP analyses (AquaCalculator: measurements with `ZORIGIN = 1`, all from Fauna Marin).
    public var icp: [ICPAnalysis]?
}

/// A tank in the list of tanks (`GET /api/tanks`, `tanks` in the overview).
public struct Tank: Codable, Sendable, Equatable {
    enum CodingKeys: String, CodingKey { case id, name, sortOrder, volume, measurementCount, icpCount, dissolvedOn }
    public var id: Int
    public var name: String
    public var sortOrder: Int
    /// Effective volume in l.
    public var volume: Double
    public var measurementCount: Int
    public var icpCount: Int
    /// ISO date the tank was dissolved (since 2026-12-11); nil = in use.
    public var dissolvedOn: String? = nil
}

extension CodingUserInfoKey {
    /// Seed files keep the AquaCalculator numbers of measurements (`MeasurementRecord.acalcId`); API responses never do.
    public static let withAquaCalculatorIds = CodingUserInfoKey(rawValue: "withAquaCalculatorIds")!
}

extension ISO8601DateFormatter {
    /// yyyy-MM-dd in UTC.
    nonisolated(unsafe) static let dateOnly: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withFullDate]; return f
    }()
}
