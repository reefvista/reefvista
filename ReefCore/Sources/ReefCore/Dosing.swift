import Foundation

/// Note or warning on a calculation result.
public struct Message: Hashable, Codable, Sendable {
    enum CodingKeys: String, CodingKey { case level, text }
    public enum Level: String, Codable, Sendable { case info, ok, warning, danger }
    public var level: Level
    public var text: String
    public init(_ level: Level, _ text: String) {
        self.level = level
        self.text = text
    }
}

/// Highest rise per day when the manufacturer gives no limit (Balling, pure chemicals); adjustable in the settings.
/// Defaults calcium 20 mg/l, KH 1,5 °dKH, magnesium 40 mg/l per day: decision of the project owner (2026-11-30), **no manufacturer
/// statement** (code review 37; the former 50 / 1 / 100 had no source either). For comparison Red Sea names at most 20 mg/l calcium,
/// 1,4 °dKH and 10 mg/l magnesium per day (Foundation supplements, user manual, https://g1.redseafish.com/wp-content/uploads/2020/11/
/// 24783_Manual-Foundation-Supplements_GB-DE-FR-NL-SP_v21c-WEB.pdf). Limits of a manufacturer always apply in addition.
public struct DailyLimits: Equatable, Codable, Sendable {
    public var calcium: Double
    public var magnesium: Double
    public var kh: Double
    public init(calcium: Double = 20, magnesium: Double = 40, kh: Double = 1.5) {
        self.calcium = calcium
        self.magnesium = magnesium
        self.kh = kh
    }
    public subscript(p: Parameter) -> Double {
        switch p {
        case .calcium: calcium
        case .magnesium: magnesium
        case .kh: kh
        }
    }
    public static let standard = DailyLimits()
}

/// A water change: liters changed and values of the fresh water.
public struct WaterChange: Equatable, Codable, Sendable {
    enum CodingKeys: String, CodingKey { case liters, freshWater }
    public var liters: Double
    public var freshWater: Double
    public init(liters: Double, freshWater: Double) {
        self.liters = liters
        self.freshWater = freshWater
    }
    /// Value in the tank after the change (complete mixing, volume stays the same).
    public func valueAfter(beforeValue: Double, volume: Double) -> Double {
        let fraction = min(max(liters / volume, 0), 1)
        return beforeValue + fraction * (freshWater - beforeValue)
    }
}

public enum DosingError: Error, Equatable, Sendable {
    case volumeInvalid
    case productHasNoEffect(Parameter)
    case daysInvalid
    case limitExhausted
    /// The daily guideline for the value is 0 or negative (settings → daily limits; code review 29).
    case limitInvalid(Parameter)
}

// MARK: - Correction (actual → target, one-off)

public struct CorrectionResult: Equatable, Codable, Sendable {
    enum CodingKeys: String, CodingKey { case baseValue, increase, totalAmount, days, perDay, maxAmountPerDay, sideEffect, powderGrams, powderGramsPerDay, scoops, scoopsPerDay, sodiumChlorideFreeSaltGrams, messages }
    /// Value from which the correction starts (after an optional water change).
    public var baseValue: Double
    public var increase: Double
    public var totalAmount: Double
    public var days: Int
    public var perDay: Double
    public var maxAmountPerDay: Double
    /// Rise of the other values due to the total amount.
    public var sideEffect: [Parameter: Double]
    public var powderGrams: Double?
    /// Powder dosed by scoop (since 2026-12-06): grams of the amount per day, from the rounded scoops and the scoop weight.
    public var powderGramsPerDay: Double? = nil
    /// Calculated in grams (`Product.inGrams`, since 2026-12-06): the same amounts in scoops, not rounded.
    public var scoops: Double? = nil
    public var scoopsPerDay: Double? = nil
    public var sodiumChlorideFreeSaltGrams: Double?
    public var messages: [Message]
}

public enum DosingCalculator {
    /// Smallest amount that can be dosed (since 2026-11-29): whole measuring scoops and drops; ml in the user's dosing step
    /// (`AgentSettings.doseStepMl`: 0,1 / 0,5 / 1 ml, what the dosing pump or syringe can do); g in 0,1 g (kitchen scale). nil = exact.
    public static func quantum(_ u: DosingUnit, step: Double?) -> Double? {
        if u.wholeUnits { return 1 }
        guard let s = step, s > 0 else { return nil }
        return u == .g ? 0.1 : s
    }
    /// Rounds to a multiple of `q` (nearest, or down), without floating-point noise.
    public static func quantize(_ x: Double, _ q: Double, down: Bool = false, up: Bool = false) -> Double {
        let n = down ? (x / q + 1e-9).rounded(.down) : up ? (x / q - 1e-9).rounded(.up) : (x / q).rounded()
        return (n * q * 1e6).rounded() / 1e6
    }

    /// Days for `x` daily portions, rounded up, at least 1. Capped: `Int()` of a huge or non-finite number would stop the whole program
    /// (code review 2026-12-24).
    public static func wholeDays(_ x: Double) -> Int {
        guard x.isFinite else { return maxDays }
        return Int(min(max((x - 1e-9).rounded(.up), 1), Double(maxDays)))
    }
    static let maxDays = 100_000

    /// A total in steps of `q`, spread over as few days as `highest` (a multiple of `q`) allows: the same amount each day, the
    /// last day the rest (code review 30: rounding each day used to add up to far more than the target).
    public static func spread(_ total: Double, highest: Double, q: Double) -> (days: Int, perDay: Double, lastDay: Double) {
        let days = wholeDays(total / highest)
        let perDay = min(highest, quantize(total / Double(days), q, up: true))
        let n = wholeDays(total / perDay)
        return (n, perDay, quantize(total - perDay * Double(n - 1), q))
    }

    /// An amount with as many decimals as it needs: whole units and amounts from 10 without, below 1 with two
    /// („0,4 ml“ instead of „0 ml“; code review 35).
    public static func amountText(_ x: Double, whole: Bool = false) -> String {
        NumberFormat.de(x, whole || x >= 10 ? 0 : x >= 1 ? 1 : 2)
    }

    /// An amount as entered or stored: up to two decimals, only as many as it has („146,2 ml“, „60 ml“).
    static func plainText(_ x: Double) -> String {
        let d = (0...2).first { let p = pow(10, Double($0)); return abs((x * p).rounded() / p - x) < 1e-9 } ?? 2
        return NumberFormat.de(x, d)
    }
    /// A limit in a message, rounded down so that the text never names more than allowed („14,6 ml“, not „15 ml“).
    static func limitText(_ x: Double, whole: Bool = false) -> String {
        let p = pow(10, Double(whole ? 0 : x >= 1 ? 1 : 2))
        return plainText((x * p + 1e-6).rounded(.down) / p)
    }

    /// One-off correction of a value from `actual` to `target`, spread over as many days
    /// as needed so that neither the manufacturer limit (incl. `currentDailyAmount`) nor the daily guideline value
    /// for the rise is exceeded.
    public static func correction(parameter p: Parameter, actual: Double, target: Double, volume: Double,
                                 dosingProduct: Product, currentDailyAmount: Double = 0,
                                 waterChange: WaterChange? = nil,
                                 limits: DailyLimits = .standard, doseStep: Double? = nil,
                                 targetMax: Double? = nil) throws(DosingError) -> CorrectionResult {
        guard volume > 0 else { throw .volumeInvalid }
        let e = dosingProduct.rise(p, volume: volume)
        guard e > 0 else { throw .productHasNoEffect(p) }

        let start = waterChange?.valueAfter(beforeValue: actual, volume: volume) ?? actual
        var messages = targetWarnings(p, target: target, targetMax: targetMax)
        let increase = target - start
        guard increase > 0 else {
            messages.insert(Message(.ok, T("dosing.noAdditionNeeded")), at: 0)
            return CorrectionResult(baseValue: start, increase: 0, totalAmount: 0, days: 0, perDay: 0,
                                     maxAmountPerDay: 0, sideEffect: [:], powderGrams: nil,
                                     sodiumChlorideFreeSaltGrams: nil, messages: messages)
        }

        guard limits[p] > 0, limits[p].isFinite else { throw .limitInvalid(p) }
        var total = increase / e
        var highest = limits[p] / e
        if let max = dosingProduct.maxPer100lPerDay {
            let manufacturerRemainder = max * volume / 100 - currentDailyAmount
            guard manufacturerRemainder > 0 else { throw .limitExhausted }
            // less than one dosing step is left beside the ongoing dose: even one step would be above the limit (code review 2026-12-24)
            if currentDailyAmount > 0, let q = quantum(dosingProduct.unit, step: doseStep), manufacturerRemainder < q * (1 - 1e-9) { throw .limitExhausted }
            highest = min(highest, manufacturerRemainder)
        }
        var days = wholeDays(total / highest)
        var perDay = total / Double(days)
        var achieved = increase
        let whole = dosingProduct.unit.wholeUnits
        if let q = quantum(dosingProduct.unit, step: doseStep) {
            // Whole units (measuring scoops) or the dosing step (ml, g): amount per day in steps within the limit, the rise follows
            // the rounded total. Rounding is stated for whole units only (for ml it is a matter of the pump).
            let exact = total
            let unit = dosingProduct.unit.symbol
            if highest < q * (1 - 1e-9) {
                messages.append(whole ? Message(.danger, T("dosing.wholeUnitAboveLimit", ["max": NumberFormat.de(highest, 2), "unit": unit]))
                                      : Message(.danger, T("dosing.stepAboveLimit", ["step": NumberFormat.de(q, q < 1 ? 1 : 0), "max": NumberFormat.de(highest, 2), "unit": unit])))
            }
            highest = max(q, quantize(highest, q, down: true))
            // the whole amount to the nearest step (at most half a step above the target), then spread over the days
            total = quantize(exact, q)
            achieved = total * e
            if total == 0 {
                messages.insert(Message(.ok, T("dosing.belowHalfUnit", ["unit": unit, "exact": NumberFormat.de(exact, 2)])), at: 0)
                return CorrectionResult(baseValue: start, increase: 0, totalAmount: 0, days: 0, perDay: 0,
                                         maxAmountPerDay: highest, sideEffect: [:], powderGrams: nil,
                                         sodiumChlorideFreeSaltGrams: nil, messages: messages)
            }
            let s = spread(total, highest: highest, q: q)
            days = s.days; perDay = s.perDay
            if days > 1, s.lastDay < perDay - 1e-9 {
                // as many decimals as the dosing step has (32,5 g, not 32 g)
                messages.append(Message(.info, T("dosing.lastDayLess", ["amount": NumberFormat.de(s.lastDay, q >= 1 ? 0 : q >= 0.1 ? 1 : 2), "unit": unit])))
            }
            if whole && abs(total - exact) > 1e-9 {
                messages.append(Message(.info, T("dosing.roundedToWholeUnits", [
                    "total": NumberFormat.de(total, 0), "exact": NumberFormat.de(exact, 2), "unit": unit, "parameter": p.name,
                    "rise": NumberFormat.de(achieved, p.decimals + 1), "planned": NumberFormat.de(increase, p.decimals + 1),
                    "value": NumberFormat.de(start + achieved, p.decimals), "parameterUnit": p.unit])))
            }
        }

        var sideEffects: [Parameter: Double] = [:]
        for q in Parameter.allCases where q != p {
            let rise = total * dosingProduct.rise(q, volume: volume)
            if rise > 0 { sideEffects[q] = rise }
        }

        if days > 1 {
            messages.append(Message(.warning,
                T("dosing.spreadOverDays", ["days": "\(days)", "max": limitText(highest, whole: dosingProduct.unit.wholeUnits),
                                           "unit": dosingProduct.unit.symbol])))
        }
        if currentDailyAmount > 0 {
            messages.append(Message(.info, T("dosing.inAdditionToDaily", ["amount": plainText(currentDailyAmount), "unit": dosingProduct.unit.symbol])))
        }
        if let h = dosingProduct.hint { messages.append(Message(.info, h)) }

        let meq = total * dosingProduct.sodiumMeqPerUnit
        return CorrectionResult(
            baseValue: start, increase: achieved, totalAmount: total, days: days, perDay: perDay,
            maxAmountPerDay: highest, sideEffect: sideEffects,
            powderGrams: dosingProduct.powderGramsPerUnit.map { $0 * total },
            powderGramsPerDay: dosingProduct.scoopGrams.map { $0 * perDay },
            scoops: dosingProduct.gramsPerScoop.map { total / $0 }, scoopsPerDay: dosingProduct.gramsPerScoop.map { perDay / $0 },
            sodiumChlorideFreeSaltGrams: meq > 0 ? Chemistry.sodiumChlorideFreeSaltGrams(fromMeq: meq) : nil,
            messages: messages)
    }

    /// Warnings about the target value itself (code review 37): above the upper limit of the user's target range (`targetMax`, from the
    /// test parameters) instead of fixed thresholds without a source; magnesium above 1.600 mg/l stays a danger – source Tropic Marin,
    /// https://www.tropic-marin-smartinfo.com/bio-magnesium (“avoid Mg above 1,600 mg/l”).
    static func targetWarnings(_ p: Parameter, target: Double, targetMax: Double? = nil) -> [Message] {
        if p == .magnesium, target > 1600 { return [Message(.danger, T("dosing.mgTargetTooHigh"))] }
        if let m = targetMax, target > m {
            return [Message(.warning, T("dosing.targetAboveRange", ["max": NumberFormat.de(m, p.decimals), "unit": p.unit]))]
        }
        return []
    }

    // MARK: - Daily dose from consumption

    public struct ConsumptionResult: Equatable, Codable, Sendable {
    enum CodingKeys: String, CodingKey { case changePerDay, consumptionPerDay, maintenanceAmount, recommendedDailyAmount, powderGramsPerDay, scoopsPerDay, maxAmountPerDay, sideEffectPerDay, messages }
        /// Change of the value per day between the measurements.
        public var changePerDay: Double
        /// Consumption of the tank per day (mg/l or °dKH).
        public var consumptionPerDay: Double
        /// Amount per day that holds the value.
        public var maintenanceAmount: Double
        /// Recommended daily amount (adjusted towards the target, limited).
        public var recommendedDailyAmount: Double
        /// Powder dosed by scoop (since 2026-12-06): grams of the recommended daily amount (rounded scoops × scoop weight).
        public var powderGramsPerDay: Double? = nil
        /// Calculated in grams (since 2026-12-06): the recommended daily amount in scoops, not rounded.
        public var scoopsPerDay: Double? = nil
        public var maxAmountPerDay: Double?
        /// Input of the other values per day at the recommended amount.
        public var sideEffectPerDay: [Parameter: Double]
        public var messages: [Message]
    }

    /// Maintenance dose from two measurements: consumption = input of the previous dose
    /// + water change effect − observed rise. With a target, the distance
    /// to the target is additionally spread over `adjustmentDays` (default 7 days, as in the web prototype).
    public static func consumption(parameter p: Parameter, firstMeasurement w1: Double, lastMeasurement w2: Double,
                                 days: Double, previousDailyAmount: Double, volume: Double, dosingProduct: Product,
                                 waterChange: WaterChange? = nil, target: Double? = nil,
                                 adjustmentDays: Double = 7, doseStep: Double? = nil,
                                 limits: DailyLimits? = nil) throws(DosingError) -> ConsumptionResult {
        guard volume > 0 else { throw .volumeInvalid }
        guard days > 0, adjustmentDays > 0 else { throw .daysInvalid }
        let e = dosingProduct.rise(p, volume: volume)
        guard e > 0 else { throw .productHasNoEffect(p) }

        let history = (w2 - w1) / days
        // Water change between the measurements: effect approximated with the mean of both measurements.
        let wcEffect = waterChange.map { $0.valueAfter(beforeValue: (w1 + w2) / 2, volume: volume) - (w1 + w2) / 2 } ?? 0
        let consumption = previousDailyAmount * e + wcEffect / days - history
        let maintenance = consumption / e

        var messages: [Message] = []
        var recommended = maintenance, limited = false
        if let target { recommended = (consumption + (target - w2) / adjustmentDays) / e }
        // The daily guideline for the rise also holds here (code review 32): above the consumption the value may rise by at most
        // the limit per day; the way to the target then takes longer.
        if let limits {
            guard limits[p] > 0, limits[p].isFinite else { throw .limitInvalid(p) }
            let most = (max(consumption, 0) + limits[p]) / e
            if recommended > most {
                recommended = most; limited = true
                messages.append(Message(.warning, T("dosing.riseLimitedPerDay", ["limit": NumberFormat.de(limits[p], p.decimals), "unit": p.unit, "parameter": p.name])))
            }
        }
        if consumption < 0 {
            messages.append(Message(.warning, T("dosing.risingMoreThanDose")))
        }
        let highest = dosingProduct.maxPer100lPerDay.map { $0 * volume / 100 }
        if let highest, recommended > highest {
            messages.append(Message(.danger, T("dosing.aboveManufacturerLimit", ["limit": limitText(highest, whole: dosingProduct.unit.wholeUnits), "unit": dosingProduct.unit.symbol])))
            recommended = highest; limited = true
        }
        recommended = max(recommended, 0)
        var maintenanceAmount = maintenance
        var highestShown = highest
        if let q = quantum(dosingProduct.unit, step: doseStep) {
            // Whole units (measuring scoops) or the dosing step (ml, g): round the daily amount (never above the limit); the resulting
            // change is stated for whole units.
            let exact = recommended
            recommended = quantize(exact, q)
            if let highest, recommended > highest { recommended = quantize(highest, q, down: true) }
            maintenanceAmount = quantize(max(maintenance, 0), q)
            highestShown = highest.map { quantize($0, q, down: true) }
            if dosingProduct.unit.wholeUnits && abs(recommended - exact) > 1e-9 {
                let change = recommended * e - consumption
                messages.append(Message(.info, T("dosing.roundedDailyToWholeUnits", [
                    "amount": NumberFormat.de(recommended, 0), "exact": NumberFormat.de(exact, 2), "unit": dosingProduct.unit.symbol,
                    "parameter": p.name, "change": (change >= 0 ? "+" : "") + NumberFormat.de(change, p.decimals + 1), "parameterUnit": p.unit])))
            }
        }
        if let ws = dosingProduct.weeklyStepPer100l {
            let step = ws * volume / 100
            if abs(recommended - previousDailyAmount) > step {
                messages.insert(Message(.warning, T("dosing.largeChange", ["step": plainText((step * 10).rounded() / 10 > 0 ? (step * 10).rounded() / 10 : step), "unit": dosingProduct.unit.symbol])), at: 0)
            } else {
                messages.insert(Message(.ok, T("dosing.withinWeeklyStep")), at: 0)
            }
        }
        // not when a limit holds the dose back: then the target is reached later or not at all
        if target != nil, !limited, recommended > 0 {
            messages.append(Message(.info, T("dosing.targetReachedIn", ["days": NumberFormat.de(adjustmentDays, 0)])))
        }

        var sideEffects: [Parameter: Double] = [:]
        for q in Parameter.allCases where q != p {
            let a = recommended * dosingProduct.rise(q, volume: volume)
            if a > 0 { sideEffects[q] = a }
        }
        return ConsumptionResult(changePerDay: history, consumptionPerDay: consumption, maintenanceAmount: maintenanceAmount,
                                 recommendedDailyAmount: recommended, powderGramsPerDay: dosingProduct.scoopGrams.map { $0 * recommended },
                                 scoopsPerDay: dosingProduct.gramsPerScoop.map { recommended / $0 },
                                 maxAmountPerDay: highestShown,
                                 sideEffectPerDay: sideEffects, messages: messages)
    }

    /// Input of a daily amount into the tank (for the overview “What the daily dose delivers”).
    public static func inputPerDay(amount: Double, dosingProduct: Product, volume: Double) -> [Parameter: Double] {
        guard volume > 0 else { return [:] }
        var r: [Parameter: Double] = [:]
        for p in Parameter.allCases { r[p] = amount * dosingProduct.rise(p, volume: volume) }
        return r
    }
}
