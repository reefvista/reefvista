import Foundation
import ReefCore

// Data models of the JSON API (mirror of the types in Server/Sources/ReefServerLib).
// The Mac app has no database of its own: everything comes from reefserver and goes back to it.

/// A measurement. Contains all fields of the server so that a PUT loses nothing.
nonisolated struct MeasurementRecord: Codable, Equatable, Sendable, Identifiable {
    enum CodingKeys: String, CodingKey { case id, tankId, time, calcium, magnesium, kh, potassium, nitrate, phosphate, temperature, density, relativeDensity, salinity, ph, note, source, salinityCalculated, additional }
    var id: Int?
    /// At least one value (fixed or additional); a note without values is allowed since 2026-11-27.
    var hasValues: Bool { Self.fixedValues.contains { self[field: $0] != nil } || !(additional ?? [:]).isEmpty }
    /// Tank of the measurement; set for queued measurements so they reach the right tank later.
    var tankId: Int?
    /// Unix time in seconds.
    var time: Double
    var calcium: Double?
    var magnesium: Double?
    var kh: Double?
    var potassium: Double?
    var nitrate: Double?
    var phosphate: Double?
    var temperature: Double?
    var density: Double?
    var relativeDensity: Double?
    var salinity: Double?
    var ph: Double?
    var note: String?
    var source: String?
    /// Server output only (computed from density); ignored when saving.
    var salinityCalculated: Double?
    /// Further values from home tests (key from the server's catalog, e.g. "nh4", "sr").
    var additional: [String: Double]?

    /// Fixed values in the order of the form (like FORMWERTE in app.js).
    static let fixedValues = ["calcium", "magnesium", "kh", "potassium", "nitrate", "phosphate", "temperature", "density", "salinity", "relativeDensity", "ph"]

    init(time: Double) { self.time = time }

    /// Stored value (fixed column or additional value).
    subscript(field id: String) -> Double? {
        get {
            switch id {
            case "calcium": calcium
            case "magnesium": magnesium
            case "kh": kh
            case "potassium": potassium
            case "nitrate": nitrate
            case "phosphate": phosphate
            case "temperature": temperature
            case "density": density
            case "relativeDensity": relativeDensity
            case "salinity": salinity
            case "ph": ph
            default: additional?[id]
            }
        }
        set {
            switch id {
            case "calcium": calcium = newValue
            case "magnesium": magnesium = newValue
            case "kh": kh = newValue
            case "potassium": potassium = newValue
            case "nitrate": nitrate = newValue
            case "phosphate": phosphate = newValue
            case "temperature": temperature = newValue
            case "density": density = newValue
            case "relativeDensity": relativeDensity = newValue
            case "salinity": salinity = newValue
            case "ph": ph = newValue
            default:
                var z = additional ?? [:]
                z[id] = newValue
                additional = z.isEmpty ? nil : z
            }
        }
    }

    /// Value for display and history; salinity from density if necessary (computed by the server).
    func value(_ id: String) -> Double? {
        id == "salinity" ? (salinity ?? salinityCalculated) : self[field: id]
    }

    var date: Date { Date(timeIntervalSince1970: time) }
    /// Identifier for lists; queued measurements (without server ID) by timestamp.
    var listId: String { id.map { "m\($0)" } ?? "new-\(time)" }
}

/// Description of a value (name, unit, target range, scale) from `/api/overview`.
nonisolated struct ValueInfo: Codable, Sendable, Identifiable {
    enum CodingKeys: String, CodingKey { case id, name, short, unit, decimals, min, max, scaleMin, scaleMax, additional, active, tests }
    var id: String
    var name: String
    var short: String
    var unit: String
    var decimals: Int
    var min: Double?
    var max: Double?
    var scaleMin: Double?
    var scaleMax: Double?
    var additional: Bool?
    var active: Bool?
    var tests: String?

    /// “Target range 420 to 450 mg/l” or “Target at most …”
    var targetText: String {
        switch (min, max) {
        case let (a?, b?): tr("models.targetRangeFromTo", ["a": fmt(a, decimals), "b": withUnit(b, decimals, unit)])
        case let (nil, b?): tr("models.targetAtMost", ["b": withUnit(b, decimals, unit)])
        case let (a?, nil): tr("models.targetAtLeast", ["a": withUnit(a, decimals, unit)])
        default: tr("models.noTargetRange")
        }
    }

    /// Short form for forms: “Target 420–450”.
    var targetShort: String? {
        switch (min, max) {
        case let (a?, b?): tr("models.targetShortRange", ["a": fmt(a, decimals), "b": fmt(b, decimals)])
        case let (nil, b?): tr("models.targetShortMax", ["b": fmt(b, decimals)])
        case let (a?, nil): tr("models.targetShortMin", ["a": fmt(a, decimals)])
        default: nil
        }
    }
}

nonisolated struct ValueStatus: Codable, Sendable {
    enum CodingKeys: String, CodingKey { case value, time }
    var value: Double
    var time: Double
}

/// One component of an ongoing dosing with its own amount and rhythm (like `DosingPart` on the server, since 2026-11-27).
nonisolated struct DosingPart: Codable, Sendable, Hashable {
    enum CodingKeys: String, CodingKey { case component, name, amount, unit, rhythm }
    /// ID of the component in the product (`DosingComponentInfo.id`), `nil` for a free product.
    var component: String?
    var name: String
    var amount: Double?
    var unit: String
    /// "day" or "week" ("as needed" removed 2026-11-28; the server turns it into "day" without an amount).
    var rhythm: String

    /// “60 ml per day”, “5 ml per week” (like dosingText in app.js).
    var text: String {
        let m = amount.map { x -> String in
            let st = x.rounded() == x ? 0 : (x * 10).rounded() == x * 10 ? 1 : 2
            return unit.isEmpty ? fmt(x, st) : "\(fmt(x, st)) \(CurrentDosing.unitDisplay(unit))"
        }
        let r = rhythm == "week" ? tr("common.perWeek") : tr("common.perDay")
        return m.map { "\($0) \(r)".trimmingCharacters(in: .whitespaces) } ?? r
    }
}

/// A product of the ongoing dosing (Settings → Ongoing dosing): since 2026-11-27 product and form of the dosing catalog with
/// a line per component (like `CurrentDosing` on the server); `product == nil` is a free product.
nonisolated struct CurrentDosing: Codable, Sendable, Hashable {
    enum CodingKeys: String, CodingKey { case agent, product, form, parts, remark, remarkLanguage, remarkTranslations, agentId, amount, unit, rhythm }
    var agent: String
    var product: String?
    var form: String?
    var parts: [DosingPart]
    var remark: String?
    var remarkLanguage: String?
    var remarkTranslations: [String: String]?

    init(agent: String, product: String? = nil, form: String? = nil, parts: [DosingPart], remark: String? = nil) {
        self.agent = agent; self.product = product; self.form = form; self.parts = parts; self.remark = remark
    }

    /// Entries up to 2026-11-27 (one amount, agent ID) become one part, a known agent its product and form.
    init(from decoder: Decoder) throws {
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
            parts = [DosingPart(component: legacy?.component, name: agent, amount: try c.decodeIfPresent(Double.self, forKey: .amount),
                                unit: try c.decodeIfPresent(String.self, forKey: .unit) ?? "", rhythm: try c.decodeIfPresent(String.self, forKey: .rhythm) ?? "day")]
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(agent, forKey: .agent)
        try c.encodeIfPresent(product, forKey: .product)
        try c.encodeIfPresent(form, forKey: .form)
        try c.encode(parts, forKey: .parts)
        try c.encodeIfPresent(remark, forKey: .remark)
        try c.encodeIfPresent(remarkLanguage, forKey: .remarkLanguage)
        try c.encodeIfPresent(remarkTranslations, forKey: .remarkTranslations)
    }

    /// Unit for display: drops, scoops and capsules are stored as ID (`DosingUnitWord`), displayed in the app language.
    static func unitDisplay(_ e: String) -> String {
        switch DosingUnitWord.normalized(e) {
        case "drops": tr("common.drops")
        case "scoops": tr("models.scoops")
        case "capsules": tr("models.capsules")
        default: e
        }
    }

    /// Unit of a component for saving (ID for scoops; ml and g as they are).
    static func unitStored(_ u: DosingUnit) -> String { u == .measuringScoop ? "scoops" : u.rawValue }   // drops stays "drops"
}

/// The settings as far as the Mac app needs them (changes only via `ReefAPI.changeSettings`).
nonisolated struct BasicSettings: Codable, Sendable {
    enum CodingKeys: String, CodingKey { case tankName, volume, defaultSalt, saltDataSet, waterChangeLiters, batchLiters, waterChangeIntervalDays, targetSalinity, maxSalinityPerDay, favoriteTests, favoriteProducts, tileOrder, dosings, icpRangeSource, logTestResults }
    var tankName: String
    var volume: Double
    var defaultSalt: String
    /// Data set of the salt profiles for the calculators (missing in older settings = manufacturer statements).
    var saltDataSet: SaltDataSet?
    var waterChangeLiters: Double
    var batchLiters: Double
    var waterChangeIntervalDays: Double?
    var targetSalinity: Double
    var maxSalinityPerDay: Double
    var favoriteTests: [String]?
    /// Dosing products marked as favourites (since 2026-12-11), group at the top of the product menu.
    var favoriteProducts: [String]?
    var tileOrder: [String]?
    var dosings: [CurrentDosing]?
    /// Range that rates ICP values (missing in older settings = the lab's).
    var icpRangeSource: ICPRangeSource?
    /// The test used goes into the note when a test result is adopted (all tanks, default on; switch in the result card).
    var logTestResults: Bool?

    /// Share of the water-change volume in the effective volume in %.
    var waterChangeShare: Double? {
        volume > 0 && waterChangeLiters > 0 ? waterChangeLiters / volume * 100 : nil
    }

    /// “every 2 weeks”, “every week”, “every 10 days”
    var intervalText: String {
        guard let t = waterChangeIntervalDays, t > 0 else { return "" }
        if t.truncatingRemainder(dividingBy: 7) == 0 { return t == 7 ? tr("models.everyWeek") : tr("models.everyNWeeks", ["n": fmt(t / 7, 0)]) }
        return t == 1 ? tr("models.daily") : tr("models.everyNDays", ["n": fmt(t, 0)])
    }
}

nonisolated struct Overview: Codable, Sendable {
    enum CodingKeys: String, CodingKey { case tankId, tanks, settings, parameters, latest, latestPerValue, measurementCount }
    /// Tank shown (missing with an older server) and all tanks for the switcher.
    var tankId: Int?
    var tanks: [TankInfo]?
    var settings: BasicSettings
    var parameters: [ValueInfo]
    var latest: MeasurementRecord?
    var latestPerValue: [String: ValueStatus]
    var measurementCount: Int
}

/// A product of the dosing calculator (built-in or dosing profile from AquaCalculator).
nonisolated struct AgentInfo: Codable, Sendable, Identifiable, Hashable {
    enum CodingKeys: String, CodingKey { case id, name, groupName = "group", unit, parameter, maxPer100lPerDay, hint, solutions, checkNotes, deprecated, units, limits, source, sourceDate }
    var id: String
    var name: String
    var groupName: String
    var unit: String
    var parameter: [Parameter]
    var maxPer100lPerDay: Double?
    var hint: String?
    var solutions: [String: String]?
    var checkNotes: [String]?
    var deprecated: Bool?
    /// Catalog systems: unit and manufacturer's daily maximum per value (per solution), source links and date.
    var units: [String: String]?
    var limits: [String: Double]?
    var source: String?
    var sourceDate: String?

    func unit(for p: Parameter) -> String { units?[p.rawValue] ?? unit }
    func limit(for p: Parameter) -> Double? { limits.map { $0[p.rawValue] } ?? maxPer100lPerDay }
}

/// Response of `/api/calculate/correction` and `/api/calculate/consumption`.
nonisolated struct Calculation<E: Decodable & Sendable>: Decodable, Sendable {
    enum CodingKeys: String, CodingKey { case volume, result, failure = "error" }
    var volume: Double
    var result: E?
    var failure: String?
}

/// Response of `/api/calculate/fresh-water` and `/api/calculate/salt-correction`.
nonisolated struct SaltCalculation<E: Decodable & Sendable>: Decodable, Sendable {
    enum CodingKeys: String, CodingKey { case salt, dataSet, data, borrowed, volume, salinityActual, result, failure = "error" }
    var salt: SaltProfile
    /// Data set used and its values at 35 ‰ (like the server); values it lacks came from the other set.
    var dataSet: SaltDataSet? = nil
    var data: SaltData? = nil
    var borrowed: [SaltData.Field]? = nil
    var volume: Double
    var salinityActual: Double?
    var result: E?
    var failure: String?
}

/// Instructions of a water test.
nonisolated struct TestInstruction: Codable, Sendable, Identifiable, Hashable {
    enum CodingKeys: String, CodingKey { case id, manufacturer, name, parameter, measuringRange, source, steps, uncertain, safety, care, verified, own = "custom", colorFrom = "startColor", colorTo = "endColor", inputUnit, inputFactor, readingTable, translations, followUpTest, templateChanged, templateUpdated }
    nonisolated struct Step: Codable, Sendable, Hashable {
    enum CodingKeys: String, CodingKey { case text, durationSeconds, pictogram, short, reagent, sample }
        var text: String
        var durationSeconds: Int?
        var pictogram: String?
        /// Key figure for the test card („2 ml“, „5 ×“); `nil` = derived from the text (`TestPictogram.keyDetail`).
        var short: String?
        /// Reagent for the label of the test card; `nil` = detected from the text (`TestPictogram.reagent`), „-“ = none.
        var reagent: String?
        /// Sample color after the step (`start`, `end`, `colorless`, `same`, „#rrggbb“); `nil` = derived from the text.
        var sample: String?
    }
    var id: String
    var manufacturer: String
    var name: String
    var parameter: String
    var measuringRange: String?
    var source: String?
    var steps: [Step]
    var uncertain: String?
    /// Manufacturer's safety notes (warning box at the end of the page).
    var safety: String?
    /// Cleaning and shelf life (separate section at the end of the page).
    var care: String?
    var verified: Bool?
    var own: Bool?
    var colorFrom: String?
    var colorTo: String?
    /// Result unit of the instructions (e.g. „ppm“) and factor to the app unit; `nil` = no conversion (like the server).
    var inputUnit: String?
    var inputFactor: Double?
    /// Conversion table of the instructions (value read off → result, since 2026-11-27; `ReadingTable` in ReefCore).
    var readingTable: ReadingTable?
    /// Translations per language („it“, „en“); image type and color progression always from the German text.
    var translations: [String: Translation]?
    /// Combi test: ID of the test that continues with the same sample (like the server)
    var followUpTest: String?
    /// From the server (since 2026-12-04): an edited or checked catalog test differs from its template („↺ Template“ in the editor),
    /// and the template changed since the own version (note in the test).
    var templateChanged: Bool?
    var templateUpdated: Bool?

    nonisolated struct Translation: Codable, Sendable, Hashable {
    enum CodingKeys: String, CodingKey { case name, measuringRange, source, uncertain, safety, care, steps }
        var name: String?
        var measuringRange: String?
        /// Only for a source in words (package leaflet); a web address needs none.
        var source: String?
        var uncertain: String?
        var safety: String?
        var care: String?
        var steps: [String]
    }

    /// Translation in the app language (only if the number of steps matches).
    private var translation: Translation? {
        guard let u = translations?[Language.current.rawValue], u.steps.count == steps.count else { return nil }
        return u
    }
    /// Texts in the app language, otherwise German.
    var displayName: String { translation?.name ?? name }
    var displayMeasuringRange: String? { translation.map { $0.measuringRange ?? measuringRange } ?? measuringRange }
    var displaySource: String? { translation?.source ?? source }
    var displayUncertain: String? { translation.map { $0.uncertain ?? uncertain } ?? uncertain }
    var displayCare: String? { translation.map { $0.care ?? care } ?? care }
    var displaySafety: String? { translation.map { $0.safety ?? safety } ?? safety }
    func displayText(_ i: Int) -> String { translation?.steps[i] ?? steps[i].text }
    /// Instructions are available in the app language (for the notice “only available in German”).
    var translated: Bool { Language.current == .de || translation != nil }
}

nonisolated struct ICPElement: Codable, Sendable, Identifiable {
    enum CodingKeys: String, CodingKey { case key, name, unit, groupName = "group" }
    var key: String
    var name: String
    var unit: String
    var groupName: String
    var id: String { key }
}

nonisolated struct ICPValue: Codable, Sendable, Hashable {
    enum CodingKeys: String, CodingKey { case element, value, status, idealMin, idealMax, idealSource, labMin, labMax }
    var element: String
    var value: Double?
    /// "measured", "notDetectable" or "notMeasured".
    var status: String
    var idealMin: Double?
    var idealMax: Double?
    /// Where the ideal range comes from: "lab" or "app" (ReefVista default, if the lab gives none; set by the server).
    var idealSource: String?
    /// Setting `icpRangeSource` = target: the lab's range for information; `idealMin`/`idealMax` then hold the target range.
    var labMin: Double?
    var labMax: Double?

    var measured: Bool { status == "measured" && value != nil }
    /// Position relative to the ideal range (lab or ReefVista default); "not detectable" counts as 0 (like icpRangePosition in
    /// app.js: below the detection limit is rated like 0, the text stays), not measured has no position.
    var rangePosition: RangePosition {
        guard let w = status == "notDetectable" ? 0 : measured ? value : nil else { return .noRange }
        if let a = idealMin, w < a { return nearRange(w, idealMin, idealMax) ? .nearLow : .low }
        if let b = idealMax, w > b { return nearRange(w, idealMin, idealMax) ? .nearHigh : .high }
        return idealMin != nil || idealMax != nil ? .ok : .noRange
    }
}

nonisolated struct ICPAnalysis: Codable, Sendable, Identifiable, Hashable {
    enum CodingKeys: String, CodingKey { case id, lab, analysisNumber = "number", date, link, source, values, measurementId, sampleId, analysisDate }
    var id: String
    var lab: String
    var analysisNumber: String?
    /// Sampling date (Unix time), if known.
    var date: Double
    var link: String?
    /// "freigabelink" or "aquacalculator".
    var source: String
    var values: [ICPValue]
    var measurementId: Int?
    var sampleId: String?
    var analysisDate: Double?

    func value(_ key: String) -> ICPValue? { values.first { $0.element == key } }
}

nonisolated struct ICPResult: Codable, Sendable {
    enum CodingKeys: String, CodingKey { case analysis, replaced }
    var analysis: ICPAnalysis
    var replaced: Bool
}

/// Range that rates a value (target range of the test parameters, or the lab's ideal range for a value from an ICP analysis).
nonisolated struct ValueRange: Sendable, Hashable {
    var min: Double?
    var max: Double?
    var isEmpty: Bool { min == nil && max == nil }
}

/// Which range rates values from ICP analyses (setting `icpRangeSource`, all tanks; like `ICPRangeSource` on the server).
nonisolated enum ICPRangeSource: String, Codable, Sendable { case lab, target }

/// Value just outside its range (since 2026-12-01, like `nearRange` in app.js): at most `nearShare` of the range width beyond the bound;
/// with one bound only, that share of the bound itself. Shown gold instead of bordeaux.
nonisolated let nearShare = 0.25
nonisolated func nearRange(_ v: Double, _ min: Double?, _ max: Double?) -> Bool {
    let width = if let min, let max { max - min } else { abs(min ?? max ?? 0) }
    let tolerance = width * nearShare
    guard tolerance > 0 else { return false }
    if let min, v < min { return min - v <= tolerance }
    if let max, v > max { return v - max <= tolerance }
    return false
}

/// Position of a value relative to the target range; `nearLow`/`nearHigh` just outside it (`nearRange`).
nonisolated enum RangePosition: Sendable {
    case ok, low, high, nearLow, nearHigh, noRange
    var outside: Bool { self != .ok && self != .noRange }
    var near: Bool { self == .nearLow || self == .nearHigh }
    var text: String {
        switch self {
        case .ok: tr("models.withinTarget")
        case .low, .nearLow: tr("models.belowTarget")
        case .high, .nearHigh: tr("models.aboveTarget")
        case .noRange: ""
        }
    }
}

// MARK: - Settings (complete, for editing)

/// A part of the tank (display tank, technical tank, chamber, refugium …), like `TankPart` on the server.
nonisolated struct TankPart: Codable, Sendable, Hashable {
    enum CodingKeys: String, CodingKey { case name, fromDimensions, volume, partLength = "length", breadth = "width", fillHeight, outerDimensions, wallThickness, dividers, deductionPercent, counts, remark, remarkLanguage, remarkTranslations, nameLanguage, nameTranslations }
    var name = ""
    /// `true`: volume from the dimensions (ReefCore.TankVolume); `false`: water volume entered by hand.
    var fromDimensions = false
    var volume: Double?
    /// Dimensions in cm; `fillHeight` = water level (inner water depth).
    var partLength: Double?
    var breadth: Double?
    var fillHeight: Double?
    var outerDimensions = false
    /// Pane thickness in mm.
    var wallThickness: Double?
    var dividers: Int?
    /// Flat deduction for rock, substrate, equipment in % (estimate).
    var deductionPercent: Double?
    var counts = true
    var remark: String?
    var remarkLanguage: String?
    var remarkTranslations: [String: String]?
    var nameLanguage: String?
    var nameTranslations: [String: String]?
    /// The name in the app language (versions as for the note, since 2026-12-06).
    var nameShown: String {
        get { TextVersions.shown(name, nameTranslations) ?? "" }
        set {
            var n: String? = name
            TextVersions.edit(newValue, text: &n, textLanguage: &nameLanguage, versions: &nameTranslations)
            name = n ?? ""
        }
    }

    var calculation: TankVolume.VolumeResult? {
        guard fromDimensions else { return nil }
        return TankVolume.calculate(partLength: partLength, breadth: breadth, waterLevel: fillHeight, outerDimensions: outerDimensions,
                                     wallThicknessMm: wallThickness, dividers: dividers, deductionPercent: deductionPercent)
    }
    var volumeEffective: Double? { fromDimensions ? calculation?.net : volume }
    var volumeGross: Double? { fromDimensions ? calculation?.gross : volume }
}

/// All settings the Mac app edits. Saved field by field via `ReefAPI.changeSettings`,
/// so that fields the app does not know (e.g. `favoriteTests`, `tileOrder`) remain unchanged.
nonisolated struct FullSettings: Codable, Sendable, Equatable {
    enum CodingKeys: String, CodingKey { case tankName, volume, volumeCalculated, tankParts, dosings, waterChangeLiters, waterChangeIntervalDays, batchLiters, targetSalinity, defaultSalt, agent, limits, maxSalinityPerDay, tankType, setupDate }
    var tankName: String
    var volume: Double
    var volumeCalculated: Bool
    var tankParts: [TankPart]
    var dosings: [CurrentDosing]
    var waterChangeLiters: Double
    var waterChangeIntervalDays: Double
    var batchLiters: Double
    var targetSalinity: Double
    var defaultSalt: String
    var agent: AgentSettings
    var limits: DailyLimits
    var maxSalinityPerDay: Double
    /// Tank type for the dosing tables of some additives and the set-up date (ISO date) of the tank (since 2026-11-29); nil = mixed reef / no date.
    var tankType: String?
    var setupDate: String?

    /// Age of the tank in years from `setupDate`.
    var tankAgeYears: Double? {
        guard let s = setupDate, let d = FullSettings.isoDate.date(from: String(s.prefix(10))) else { return nil }
        return max(0, Date().timeIntervalSince(d) / (365.25 * 86400))
    }
    /// Calendar day „2026-12-24“ in local time, like the date picker (in UTC the day was off by one west of it; code review 2026-12-24).
    nonisolated static let isoDate: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.calendar = Calendar(identifier: .gregorian); f.dateFormat = "yyyy-MM-dd"; return f
    }()

    /// Sum of the counting parts in l (`nil` if no part has a volume); like `volumeFromParts` on the server.
    var volumeFromParts: Double? {
        let v = tankParts.filter(\.counts).compactMap(\.volumeEffective)
        return v.isEmpty ? nil : v.reduce(0, +)
    }
}

/// Target range of a fixed value (`/api/target-ranges`); `active == nil` means switched on.
/// Default target range and scale of a test parameter (delivered by the server for „reset to default“).
nonisolated struct RangeDefaults: Codable, Sendable, Equatable {
    var min: Double?
    var max: Double?
    var scaleMin: Double?
    var scaleMax: Double?
}

nonisolated struct TargetRange: Codable, Sendable, Equatable {
    enum CodingKeys: String, CodingKey { case parameter, min, max, scaleMin, scaleMax, active, defaults }
    var parameter: String
    var min: Double?
    var max: Double?
    var scaleMin: Double?
    var scaleMax: Double?
    var active: Bool?
    var defaults: RangeDefaults? = nil
}

/// Further value from home tests (`/api/additional-parameters`).
nonisolated struct AdditionalParameter: Codable, Sendable, Equatable {
    enum CodingKeys: String, CodingKey { case key, name, short, unit, decimals, tests, active, order, min, max, scaleMin, scaleMax, icp, labOnly, defaults }
    var key: String
    var name: String
    var short: String
    var unit: String
    var decimals: Int
    var tests: String
    var active: Bool
    var order: Int
    var min: Double?
    var max: Double?
    var scaleMin: Double?
    var scaleMax: Double?
    /// ICP element of this value; its target range is the ideal range of ICP analyses without a lab range.
    var icp: String? = nil
    /// Measured only by a lab (ICP element without home test); listed separately in the settings.
    var labOnly: Bool? = nil
    var defaults: RangeDefaults? = nil
}

/// A tank in the list of tanks (`GET /api/tanks`, `tanks` in the overview).
nonisolated struct TankInfo: Codable, Sendable, Identifiable, Hashable {
    enum CodingKeys: String, CodingKey { case id, name, sortOrder, volume, measurementCount, icpCount, dissolvedOn }
    var id: Int
    var name: String
    var sortOrder: Int
    var volume: Double
    var measurementCount: Int
    var icpCount: Int
    /// ISO day the tank was dissolved (since 2026-12-11): read-only and listed last; nil = in use (also on older servers).
    var dissolvedOn: String?
    /// Name with „(dissolved)“ for pickers.
    var label: String { dissolvedOn == nil ? name : "\(name) (\(tr("tanks.dissolvedShort")))" }
}


/// A note written in one language with versions for other languages (notes of tank parts and ongoing dosings, since 2026-12-06):
/// the app shows the version of its language, otherwise the note as written (`remarkLanguage`, older notes German); editing in another
/// language adds that version, editing in the note's own language changes the note.
protocol TranslatableRemark {
    var remark: String? { get set }
    var remarkLanguage: String? { get set }
    var remarkTranslations: [String: String]? { get set }
}

extension TranslatableRemark {
    var remarkShown: String? { remarkTranslations?[Language.current.rawValue] ?? remark }
    mutating func setRemarkShown(_ text: String?) {
        let v = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text
        let lang = Language.current.rawValue
        guard v != remarkShown else { return }
        // emptied in any language: the note is gone with all its versions (code review 2026-12-06)
        guard v != nil else { remark = nil; remarkLanguage = nil; remarkTranslations = nil; return }
        if (remark ?? "").isEmpty || lang == (remarkLanguage ?? "de") {
            remark = v
            remarkLanguage = v == nil ? nil : lang
        } else {
            var t = remarkTranslations ?? [:]
            t[lang] = v
            remarkTranslations = t.isEmpty ? nil : t
        }
    }
    /// The note with all its versions from another entry (a new product or form keeps the note).
    mutating func takeRemark(of other: some TranslatableRemark) {
        remark = other.remark; remarkLanguage = other.remarkLanguage; remarkTranslations = other.remarkTranslations
    }
}

extension TankPart: TranslatableRemark {}
extension CurrentDosing: TranslatableRemark {}
