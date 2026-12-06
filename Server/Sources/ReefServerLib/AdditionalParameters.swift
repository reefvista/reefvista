import Foundation
import Hummingbird

/// Additional water values that can be determined with home tests (drop tests, Hanna Checker, probes), plus every ICP element
/// that only a lab measures (`labOnly`, since 2026-11-24: sodium, barium, molybdenum …, defaults from `ICPIdealRanges`).
/// Each can be activated in the settings; target range and scale adjustable. The target range is also the ideal range of
/// ICP analyses where the lab gives none.
///
/// Default target ranges (adjustable) with source:
/// - Ammonium, nitrite: not detectable in a reef tank; limit 0.05 mg/l = lower detection limit of common home tests
///   (e.g. Salifert NH4 / NO2), below Holmes-Farley's limits of 0.1 mg/l NH₄ and 0.2 mg/l NO₂ (Reefkeeping 2004-05,
///   http://reefkeeping.com/issues/2004-05/rhf/index.php).
/// - Silicate: ≤ 0.5 mg/l SiO₄; Tropic Marin lab report ideal range silicon 0.1–0.2 mg/l
///   ≈ 0.3–0.7 mg/l silicate (factor SiO₄/Si = 3.42, derived); upper limit conservatively 0.5.
/// - Strontium 7–10 mg/l: Tropic Marin Lab, explanation of strontium („Ideal sind Konzentrationen von 7–10 mg/l“).
/// - Iodine 0.05–0.09 mg/l: Tropic Marin lab report, ideal range iodine.
/// - Boron 3.8–5.5 mg/l: Tropic Marin lab report, ideal range boron.
/// - Copper ≤ 6 µg/l: Tropic Marin lab report, ideal range 2–6 µg/l.
/// - Iron ≤ 0.6 µg/l: Tropic Marin lab report, ideal range 0.05–0.6 µg/l (home tests mostly show only „nicht nachweisbar“).
/// - Copper and iron in µg/l like the ICP analyses (since 2026-11-24, schema version 17; before mg/l): the home tests read in
///   mg/l (their instructions convert with `inputFactor` 1000). Scale (display only, derived): copper 0 to twice the upper
///   limit like the lab-only values; iron 0–3 µg/l, so that Fauna Marin's ideal range 0–2.5 µg/l fits.
/// - Oxygen ≥ 6 mg/l: saturation of seawater at 25 °C and 35 ‰ approx. 6.7 mg/l (Garcia & Gordon 1992); guideline.
/// - Redox potential 250–400 mV: Hanna Instruments, „Saltwater Aquarium Water Parameters Guidelines“
///   (https://pages.hannainst.com/hubfs/006-finished-content/Aquarium/Saltwater-Aquarium-Water-Parameters-Guidelines-1.pdf).
/// - Conductivity 51.7–54.4 mS/cm at 25 °C: derived from the default salinity 34–36 ‰ (PSS-78; since 2026-12-01, before
///   52–55 from Fauna Marin Lab, which corresponds to 34.2–36.4 ‰).
///
/// Home tests (`tests`), checked on 2026-11-13 on the manufacturers' pages; only kits that the manufacturer offers for seawater
/// or explicitly names. Comma-separated, one entry per kit (links in the settings).
/// - Salifert (category „Reef/Marine“, https://www.salifert.com/exmplmenu_var.js): NH4 /pt/am.htm, NO2 /pt/ni.htm,
///   SiO4 /pt/si.htm, Sr /pt/st.htm, I /pt/io.htm, B /pt/bo.htm, Cu /pt/co.htm, O2 /pt/ox.htm (B and Cu: manufacturer page
///   „Under construction“, sold by retailers, e.g. qualitymarine.com, bulkreefsupply.com). No iron test.
/// - Red Sea: Ammonia Marine Test Kit, Nitrate/Nitrite Marine Test Kit, Iodine Pro Test Kit, Trace-Colors Pro Multi Test Kit
///   (I/K/Fe) — https://redseafish.com/reef-care-program/ (first-cycle, algae-management, trace-elements).
/// - Hanna Checker HC: HI784 Marine Ammonia, HI764 Nitrite ULR Marine, HI767 Marine Nitrite LR, HI702 Copper HR
///   („Compatible with fresh or saltwater“) — https://hannainst.com/. Not included: HI715 (freshwater only),
///   HI718 (iodine 0–12.5 ppm, pool/drinking water), HI705/HI770, HI747, HI721/HI746 (seawater not stated).
/// - Tropic Marin: NH4+/NH3-Test, NO2/NO3-Test Professional — https://www.tropic-marin.com/analyse.
///   No home test for Sr, SiO4, I, B, Cu, Fe (ICP only).
/// - Fauna Marin: AquaHomeTest NO2+NO3 — https://www.faunamarin.de/category/produkte/labor-wassersets/aqht-wassertests/.
///   Otherwise only Ca+Mg, K, KH, PO4; boron etc. only via ICP.
/// - Aquaforest: no home test for these values (https://aquaforest.eu/en/products_/seawater/water-tests/).
public struct AdditionalParameter: Codable, Sendable, Equatable {
    enum CodingKeys: String, CodingKey { case key, name, short, unit, decimals, tests, active, order, min, max, scaleMin, scaleMax, icp, labOnly, defaults }
    public var key: String
    public var name: String
    public var short: String
    public var unit: String
    public var decimals: Int
    /// Examples of home tests.
    public var tests: String
    public var active: Bool
    public var order: Int
    public var min: Double?
    public var max: Double?
    public var scaleMin: Double?
    public var scaleMax: Double?
    /// Element of the ICP analyses (`ICPElement.key`) that this value corresponds to; its target range is the ideal range of
    /// ICP analyses where the lab gives none, and the history shows the ICP values.
    public var icp: String? = nil
    /// Value measured only by a lab (ICP element without home test); the settings list these separately.
    public var labOnly: Bool? = nil
    /// Catalogue defaults of target range and scale, only in deliveries (for „reset to default“).
    public var defaults: RangeDefaults? = nil
}

extension AdditionalParameter: ResponseEncodable {}

public enum AdditionalParameters {
    public static let catalog: [AdditionalParameter] = [
        .init(key: "nh4", name: "additional.nh4", short: "NH₄", unit: "mg/l", decimals: 3, tests: "Salifert NH4, Red Sea Ammonia Marine, Hanna HI784, Tropic Marin NH4+/NH3, JBL ProAquaTest NH4",
              active: false, order: 1, min: nil, max: 0.05, scaleMin: 0, scaleMax: 0.5),
        .init(key: "no2", name: "additional.no2", short: "NO₂", unit: "mg/l", decimals: 3, tests: "Salifert NO2, Red Sea Nitrate/Nitrite Marine, Hanna HI764, Hanna HI767, Tropic Marin NO2/NO3 Pro, Fauna Marin AquaHomeTest NO2 + NO3, JBL ProAquaTest NO2",
              active: false, order: 2, min: nil, max: 0.05, scaleMin: 0, scaleMax: 0.5, icp: "no2"),
        .init(key: "sio4", name: "additional.sio4", short: "SiO₄", unit: "mg/l", decimals: 2, tests: "Salifert SiO4, JBL ProAquaTest SiO2",
              active: false, order: 3, min: nil, max: 0.5, scaleMin: 0, scaleMax: 2, icp: "sio4"),
        .init(key: "sr", name: "additional.sr", short: "Sr", unit: "mg/l", decimals: 1, tests: "Salifert Sr",
              active: false, order: 4, min: 7, max: 10, scaleMin: 4, scaleMax: 16, icp: "sr"),
        .init(key: "iodine", name: "additional.iodine", short: "I", unit: "mg/l", decimals: 3, tests: "Salifert I, Red Sea Iodine Pro",
              active: false, order: 5, min: 0.05, max: 0.09, scaleMin: 0, scaleMax: 0.15, icp: "i"),
        .init(key: "boron", name: "additional.boron", short: "B", unit: "mg/l", decimals: 1, tests: "Salifert B",
              active: false, order: 6, min: 3.8, max: 5.5, scaleMin: 2, scaleMax: 8, icp: "b"),
        .init(key: "cu", name: "additional.cu", short: "Cu", unit: "µg/l", decimals: 2, tests: "Salifert Cu, Hanna HI702, JBL ProAquaTest Cu",
              active: false, order: 7, min: nil, max: 6, scaleMin: 0, scaleMax: 12, icp: "cu"),
        .init(key: "fe", name: "additional.fe", short: "Fe", unit: "µg/l", decimals: 2, tests: "device.redSeaTraceColorsIron, JBL ProAquaTest Fe",
              active: false, order: 8, min: nil, max: 0.6, scaleMin: 0, scaleMax: 3, icp: "fe"),
        .init(key: "o2", name: "additional.o2", short: "O₂", unit: "mg/l", decimals: 1, tests: "Salifert O2, device.probe",
              active: false, order: 9, min: 6, max: nil, scaleMin: 3, scaleMax: 9),
        .init(key: "orp", name: "additional.orp", short: "ORP", unit: "mV", decimals: 0, tests: "device.redoxProbe",
              active: false, order: 10, min: 250, max: 400, scaleMin: 100, scaleMax: 500),
        .init(key: "conductivity", name: "additional.conductivity", short: "additionalShort.conductivity", unit: "mS/cm", decimals: 1, tests: "device.conductivityProbe",
              active: false, order: 11, min: 51.7, max: 54.4, scaleMin: 45, scaleMax: 60),
    ] + labOnly

    /// Values stored in mg/l up to schema version 16 and in µg/l since version 17 (migration and import of older exports × 1000).
    static let microgramsSinceVersion17: Set<String> = ["cu", "fe"]

    /// All ICP elements without a fixed or home-test value, as additional values (switched off; target range = ReefVista default
    /// from `ICPIdealRanges`, unit as in the ICP analyses). Scale: around the range for values based on natural seawater,
    /// otherwise 0 to twice the upper limit (display only).
    static let labOnly: [AdditionalParameter] = ICPElements.allItems.enumerated().compactMap { i, e in
        guard let r = ICPIdealRanges.defaults[e.key] else { return nil }
        let width = r.max - r.min
        let decimals = r.max >= 100 ? 0 : r.max >= 10 ? 1 : r.max >= 1 ? 2 : r.max >= 0.1 ? 3 : r.max >= 0.001 ? 4 : 5
        let scale = r.basis == .seawater ? (Swift.max(0, r.min - width), r.max + width) : (0, r.max * 2)
        return AdditionalParameter(key: e.key, name: e.name, short: ICPIdealRanges.symbols[e.key] ?? e.key.capitalized, unit: e.unit,
                                   decimals: decimals, tests: "", active: false, order: 100 + i, min: r.min == 0 ? nil : r.min, max: r.max,
                                   scaleMin: scale.0, scaleMax: scale.1, icp: e.key, labOnly: true)
    }
    public static let keys = Set(catalog.map(\.key))
}

extension Store {
    /// Catalogue with the stored settings (active, order, target, scale).
    public func additionalParameters() throws -> [AdditionalParameter] {
        let saved = Dictionary(uniqueKeysWithValues: try db.query("SELECT * FROM additionalParameter").compactMap { z -> (String, [String: SQLValue])? in
            z["key"]?.string.map { ($0, z) }
        })
        return AdditionalParameters.catalog.map { k in
            var z = k
            z.defaults = RangeDefaults(min: k.min, max: k.max, scaleMin: k.scaleMin, scaleMax: k.scaleMax)
            guard let g = saved[k.key] else { return z }
            z.active = (g["active"]?.int ?? 0) != 0
            z.order = g["sortOrder"]?.int ?? k.order
            z.min = g["min"]?.double; z.max = g["max"]?.double
            z.scaleMin = g["scaleMin"]?.double ?? k.scaleMin
            z.scaleMax = g["scaleMax"]?.double ?? k.scaleMax
            return z
        }.sorted { $0.order < $1.order }
    }

    public func setAdditionalParameter(_ z: AdditionalParameter) throws {
        guard AdditionalParameters.keys.contains(z.key) else { return }
        try db.query("INSERT OR REPLACE INTO additionalParameter (key, active, sortOrder, min, max, scaleMin, scaleMax) VALUES (?, ?, ?, ?, ?, ?, ?)",
                       [.text(z.key), .integer(z.active ? 1 : 0), .integer(Int64(z.order)), z.min.sql, z.max.sql, z.scaleMin.sql, z.scaleMax.sql])
    }
}
