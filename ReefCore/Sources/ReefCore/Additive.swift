import Foundation

/// Additive for the dosing calculator beyond calcium, KH and magnesium (since 2026-11-28): nitrate and phosphate raisers and binders,
/// carbon sources, trace elements and phosphate adsorbers from the catalog `Server/Data/additives.json` (manufacturer statements,
/// research 2026-11-28 in `Docu/Zusatzmittel-2026-11-28`), and the user's own additives (`AgentSettings.ownAdditives`).
/// Values are keyed by the app's parameter IDs (`nitrate`, `phosphate`, `potassium`, `iodine`, `sr`, `fe`, …).
public struct Additive: Codable, Hashable, Sendable, Identifiable {
    public enum Category: String, Codable, Sendable, CaseIterable {
        /// Raises nitrate or phosphate (products and pure chemicals).
        case raise
        /// Binds phosphate with a stated capacity (lanthanum products): negative effect.
        case lower
        /// Carbon source or bacteria product, dosed by guideline.
        case carbon
        /// Trace elements, potassium, iodine, strontium …
        case trace
        /// Filter material against phosphate (amount kept in the system).
        case adsorber
        /// The user's own additive.
        case own

        public var groupName: String { T("additive.group" + rawValue.prefix(1).uppercased() + rawValue.dropFirst()) }
    }

    /// Increase of the amount the manufacturer names (since 2026-11-29): per 100 l, in percent of the current amount or in total for
    /// the tank, every `everyDays` days, up to `upTo` per 100 l (and never above the maximum).
    public struct Step: Codable, Hashable, Sendable {
        public var per100l: Double?
        public var percent: Double?
        public var total: Double?
        public var everyDays: Double?
        public var upTo: Double?
        public init(per100l: Double? = nil, percent: Double? = nil, total: Double? = nil, everyDays: Double? = nil, upTo: Double? = nil) {
            self.per100l = per100l; self.percent = percent; self.total = total; self.everyDays = everyDays; self.upTo = upTo
        }
        /// Increase for the tank from the current amount.
        public func increase(current: Double, volume: Double) -> Double {
            (per100l ?? 0) * volume / 100 + (total ?? 0) + current * (percent ?? 0) / 100
        }
    }

    /// Guideline per 100 l: start and maximum per interval („day“, „week“, „once“ = amount kept in the system).
    public struct Dose: Codable, Hashable, Sendable {
        public var start: Double?
        public var max: Double?
        public var interval: String?
        /// Dosed every n days (e.g. every 4 days), if the manufacturer says so.
        public var everyDays: Double?
        /// Increase the manufacturer names, if any.
        public var step: Step?
        public init(start: Double? = nil, max: Double? = nil, interval: String? = nil, everyDays: Double? = nil, step: Step? = nil) {
            self.start = start; self.max = max; self.interval = interval; self.everyDays = everyDays; self.step = step
        }
    }

    /// Kind of tank a table row applies to (since 2026-11-29, setting `tankType` per tank; Red Sea distinguishes these).
    public enum TankType: String, Codable, Sendable, CaseIterable {
        case mixed, sps, ulns, frag
        /// Default when the tank has none.
        public static let standard = TankType.mixed
    }

    /// Pseudo values for table conditions besides measured values: age of the tank in years (from `setupDate`) and the calcium
    /// added per day in mg/l (from the ongoing dosing).
    public static let tankAgeKey = "tankAgeYears", calciumPerDayKey = "calciumPerDay"

    /// Row of a dosing table: condition on measured values (`min` inclusive, `max` exclusive) and the amount per 100 l per day or a
    /// factor on the current dose (e.g. 0.5 = halve).
    /// Since 2026-11-29 also: `tank` (row only for these tank types), `perCalcium` (amount per100l per this many mg/l calcium added per
    /// day, Red Sea Trace-Colors) and `step` (row means „increase the current amount“). A row without any condition is chosen by the user
    /// (phase or nutrient level, e.g. „Tag 1–3“).
    public struct Row: Codable, Hashable, Sendable {
        public var when: LocalizedText
        public var per100l: Double?
        public var factor: Double?
        public var min: [String: Double]?
        public var max: [String: Double]?
        public var tank: [String]?
        public var perCalcium: Double?
        public var step: Step?
        public init(when: LocalizedText, per100l: Double? = nil, factor: Double? = nil, min: [String: Double]? = nil, max: [String: Double]? = nil,
                    tank: [String]? = nil, perCalcium: Double? = nil, step: Step? = nil) {
            self.when = when; self.per100l = per100l; self.factor = factor; self.min = min; self.max = max
            self.tank = tank; self.perCalcium = perCalcium; self.step = step
        }
        var hasValueConditions: Bool { !(min ?? [:]).isEmpty || !(max ?? [:]).isEmpty }
        /// No condition at all: the user chooses the row.
        public var isChoice: Bool { !hasValueConditions && tank == nil && perCalcium == nil }
        /// The row applies to the tank type (rows without `tank` to every type).
        public func applies(to tankType: String?) -> Bool { tank.map { $0.contains(tankType ?? TankType.standard.rawValue) } ?? true }
        /// The row has conditions and all of them are met by `values` (and the tank type).
        public func matches(_ values: [String: Double], tankType: String? = nil) -> Bool {
            guard !isChoice, applies(to: tankType) else { return false }
            if perCalcium != nil { guard let c = values[Additive.calciumPerDayKey], c > 0 else { return false } }
            for (k, v) in min ?? [:] { guard let x = values[k], x >= v else { return false } }
            for (k, v) in max ?? [:] { guard let x = values[k], x < v else { return false } }
            return true
        }
    }

    public var id: String
    public var manufacturer: String?
    public var name: String
    public var category: Category
    /// "ml", "g" or "drops".
    public var unit: String
    /// mg of the substance per unit (negative: binds/removes).
    public var effects: [String: Double]?
    /// Values the calculator may aim at (catalog, since 2026-12-02); nil = every value in `effects`. The others only rise along and are
    /// shown as a side effect: potassium nitrate and potassium dihydrogen phosphate are nitrate and phosphate raisers, raising potassium
    /// with them would bring far too much nitrate or phosphate (decision 2026-12-02).
    public var leadParameters: [String]?
    public var maxPer100lPerDay: Double?
    public var dose: Dose?
    public var table: [Row]?
    public var hint: String?
    public var remark: String?
    public var composition: String?
    public var source: String?
    public var sourceDate: String?
    /// Own additive: catalog additive it acts like, and its strength in percent of that one (e.g. 95).
    public var basedOn: String?
    public var strength: Double?
    /// Own additive: how it is prepared („Lösung ansetzen“).
    public var mix: MixRecipe?
    /// Smallest portion in the unit when the manufacturer doses with a spoon or pump stroke (e.g. 1 ml per small spoon), and its name
    /// (since 2026-11-29): amounts are whole portions.
    public var portion: Double?
    public var portionName: LocalizedText?
    /// Hint, remark, composition and name in other languages (catalog, since 2026-12-02): language code (`it`, `en`) → texts; German
    /// in the fields themselves. Served already resolved by `localized()`, without this field.
    public var translations: [String: Translation]?
    /// Own additive: language `name` and `hint` were first written in, nil = German (code review 2026-12-24: a name typed in Italian or
    /// English left only its first letter in the field, the rest went into `translations`).
    public var nameLanguage: String?
    public var hintLanguage: String?
    public struct Translation: Codable, Hashable, Sendable {
        public var hint: String?
        public var remark: String?
        public var composition: String?
        public var name: String?
        public init(hint: String? = nil, remark: String? = nil, composition: String? = nil, name: String? = nil) {
            self.hint = hint; self.remark = remark; self.composition = composition; self.name = name
        }
    }

    public init(id: String, name: String, category: Category, unit: String) {
        self.id = id; self.name = name; self.category = category; self.unit = unit
    }

    /// Dosed in whole units only (drops, or whole portions).
    public var wholeUnits: Bool { unit == "drops" }
    /// Smallest amount (since 2026-11-29): the portion, whole drops, the dosing step for ml, 0,1 g; nil = exact (no step given).
    public func quantum(doseStep: Double?) -> Double? {
        if let p = portion, p > 0 { return p }
        if wholeUnits { return 1 }
        guard let s = doseStep, s > 0 else { return nil }
        return unit == "g" ? 0.1 : s
    }
    /// „3 × kleiner Löffel“: the number of portions, if the additive has them.
    public func portionsText(_ amount: Double) -> String? {
        guard let p = portion, p > 0, let n = portionName?.text, !n.isEmpty else { return nil }
        return "\(NumberFormat.de((amount / p).rounded(), 0)) × \(n)"
    }
    /// Name and hint as the editor of an own additive shows and changes them (since 2026-12-06): the first language written in the fields
    /// themselves (`nameLanguage`, `hintLanguage`), other languages in `translations`; editing in another language adds that language.
    public var nameInLanguage: String {
        get { shown(\.name, name, nameLanguage) ?? name }
        set {
            guard newValue != nameInLanguage else { return }
            let language = Language.current.rawValue
            if name.isEmpty { nameLanguage = language == "de" ? nil : language }
            if language == nameLanguage ?? "de" { name = newValue } else { changeTranslation { $0.name = newValue } }
        }
    }
    public var hintInLanguage: String? {
        get { shown(\.hint, hint, hintLanguage) }
        set {
            guard newValue != hintInLanguage else { return }
            // emptied in any language: gone in all of them (code review 2026-12-06)
            guard let newValue, !newValue.isEmpty else {
                hint = nil; hintLanguage = nil
                translations = translations?.mapValues { var t = $0; t.hint = nil; return t }
                return
            }
            let language = Language.current.rawValue
            if (hint ?? "").isEmpty { hintLanguage = language == "de" ? nil : language }
            if language == hintLanguage ?? "de" { hint = newValue } else { changeTranslation { $0.hint = newValue } }
        }
    }
    /// A text in the current language, else in English, else as written (`base`, in `baseLanguage`, nil = German).
    private func shown(_ key: KeyPath<Translation, String?>, _ base: String?, _ baseLanguage: String?) -> String? {
        let language = Language.current.rawValue
        if language == baseLanguage ?? "de" { return base }
        return translations?[language]?[keyPath: key] ?? (baseLanguage == "en" ? nil : translations?["en"]?[keyPath: key]) ?? base
    }
    private mutating func changeTranslation(_ change: (inout Translation) -> Void) {
        var all = translations ?? [:]
        change(&all[Language.current.rawValue, default: Translation()])
        translations = all
    }

    /// Hint and remark in the current language (missing: English, then German), without the translations.
    public func localized() -> Additive {
        var a = self
        a.translations = nil; a.nameLanguage = nil; a.hintLanguage = nil
        a.hint = shown(\.hint, hint, hintLanguage)
        a.remark = shown(\.remark, remark, nil)
        a.composition = shown(\.composition, composition, nil)
        a.name = shown(\.name, name, nameLanguage) ?? name
        return a
    }
    /// A remark about uncertain figures starts with „Unsicher:“ (catalog; Italian „Incerto:“, English „Uncertain:“): shown as a warning.
    public static func isUncertainRemark(_ remark: String) -> Bool {
        ["Unsicher", "Incerto", "Uncertain"].contains { remark.hasPrefix($0) }
    }
    /// A pure chemical of the catalog (manufacturer „Chemikalie“): basic material like the built-in Ca/Mg/KH chemicals, so it cannot be
    /// deleted (since 2026-12-02).
    public var isPureChemical: Bool { manufacturer == "Chemikalie" }
    /// Unit in the app language.
    public var unitSymbol: String { unit == "drops" ? T("unit.drops") : unit }
    /// Values the calculator can aim at: those the additive changes (by its effects), limited to `leadParameters`.
    public var parameters: [String] {
        (effects ?? [:]).filter { $0.value != 0 && leadParameters?.contains($0.key) != false }.keys.sorted()
    }

    /// What the dosing table depends on (since 2026-11-29), so that the calculator asks for exactly that.
    public struct Inputs: Codable, Hashable, Sendable {
        public var tankType = false
        public var tankAge = false
        public var calcium = false
        /// Measured values in the conditions (nitrate, phosphate …).
        public var values: [String] = []
        /// Indices of the rows the user chooses (rows without a condition).
        public var choices: [Int] = []
    }
    public var inputs: Inputs {
        var i = Inputs()
        var keys: [String] = []
        for (n, r) in (table ?? []).enumerated() {
            if r.tank != nil { i.tankType = true }
            if r.perCalcium != nil { i.calcium = true }
            if r.isChoice { i.choices.append(n) }
            for k in Array((r.min ?? [:]).keys) + Array((r.max ?? [:]).keys) {
                if k == Self.tankAgeKey { i.tankAge = true } else if k == Self.calciumPerDayKey { i.calcium = true } else if !keys.contains(k) { keys.append(k) }
            }
        }
        i.values = keys.sorted { ["nitrate", "phosphate"].firstIndex(of: $0) ?? 9 < ["nitrate", "phosphate"].firstIndex(of: $1) ?? 9 }
        return i
    }

    /// An own additive with the figures of its catalog additive, scaled by the strength: at 95 % one needs 1 / 0,95 of the amount,
    /// limits and guideline amounts grow accordingly, effects per unit shrink. Without `basedOn` the additive as it is.
    /// Name in lists and notes: an own additive with a manufacturer is named like a catalog additive, „Maker – Name“ (also a product on
    /// sale that is not in the catalog yet); the stored name stays as entered.
    public var displayName: String {
        guard category == .own, let m = manufacturer?.trimmingCharacters(in: .whitespaces), !m.isEmpty,
              !name.lowercased().hasPrefix(m.lowercased()) else { return name }
        return "\(m) – \(name)"
    }

    public func resolved(in catalog: [Additive]) -> Additive {
        guard let ref = basedOn, let base = catalog.first(where: { $0.id == ref }) else { return self }
        let s = max(0.01, (strength ?? 100) / 100)
        var a = base
        a.id = id; a.name = name; a.category = .own; a.basedOn = ref; a.strength = strength; a.mix = mix
        a.manufacturer = manufacturer   // own manufacturer (e.g. „ReefVista“), not the one of the catalog additive
        a.source = nil
        a.sourceDate = nil; a.composition = composition
        a.effects = base.effects?.mapValues { $0 * s }
        a.maxPer100lPerDay = base.maxPer100lPerDay.map { $0 / s }
        func scaled(_ st: Step?) -> Step? {
            st.map { Step(per100l: $0.per100l.map { $0 / s }, percent: $0.percent, total: $0.total.map { $0 / s }, everyDays: $0.everyDays, upTo: $0.upTo.map { $0 / s }) }
        }
        a.dose = base.dose.map { Dose(start: $0.start.map { $0 / s }, max: $0.max.map { $0 / s }, interval: $0.interval, everyDays: $0.everyDays, step: scaled($0.step)) }
        a.table = base.table?.map { r in var r = r; r.per100l = r.per100l.map { $0 / s }; r.step = scaled(r.step); return r }
        // a recipe whose ingredients are weaker than planned (no room left in the volume) makes a weaker solution
        let fit = mix?.fitFactor ?? 1
        if fit < 1 {
            a.effects = a.effects?.mapValues { $0 * fit }
            a.maxPer100lPerDay = a.maxPer100lPerDay.map { $0 / fit }
            a.dose = a.dose.map { d in var d = d; d.start = d.start.map { $0 / fit }; d.max = d.max.map { $0 / fit }; return d }
            // steps of the dose grow with the weaker solution too (code review 36)
            func weaker(_ st: Step?) -> Step? {
                st.map { Step(per100l: $0.per100l.map { $0 / fit }, percent: $0.percent, total: $0.total.map { $0 / fit }, everyDays: $0.everyDays, upTo: $0.upTo.map { $0 / fit }) }
            }
            a.dose = a.dose.map { d in var d = d; d.step = weaker(d.step); return d }
            a.table = a.table?.map { r in var r = r; r.per100l = r.per100l.map { $0 / fit }; r.step = weaker(r.step); return r }
        }
        let own = T("additive.basedOn", ["name": base.name, "strength": NumberFormat.de((strength ?? 100) * fit, 0)])
        // with a manufacturer and an own recipe it is listed like a product: say that it is a recipe, not something for sale
        // (an own additive without a recipe may well be a product on sale that is not in the catalog)
        let hasRecipe = mix?.parts.contains { !$0.items.isEmpty } ?? false
        let suggestion = (manufacturer?.trimmingCharacters(in: .whitespaces).isEmpty == false && hasRecipe) ? T("additive.recipeSuggestion") : nil
        a.hint = [suggestion, own, hint, base.hint].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " ")
        a.remark = remark
        return a
    }
}

/// Correction of one value with an additive (raise, or lower with a binder).
public struct AdditiveCorrection: Codable, Equatable, Sendable {
    public var baseValue: Double
    /// Change of the value by the amount (negative: lowered).
    public var change: Double
    public var totalAmount: Double
    public var days: Int
    public var perDay: Double
    public var maxAmountPerDay: Double?
    /// Change of the other values by the total amount (key → change in their unit).
    public var sideEffects: [String: Double]
    public var messages: [Message]
}

/// Guideline amounts for the tank (per interval).
public struct AdditiveGuideline: Codable, Equatable, Sendable {
    public struct Row: Codable, Hashable, Sendable {
        /// Index in the additive's table (for choosing a row).
        public var index: Int
        public var when: String
        /// Amount for the tank (nil for a factor or step row without a current dose).
        public var amount: Double?
        public var factor: Double?
        public var matches: Bool
        /// Chosen by the user (row without a condition).
        public var choice: Bool
        public var selected: Bool
    }
    public var start: Double?
    public var max: Double?
    public var interval: String?
    public var everyDays: Double?
    /// Rows for the tank type (rows of other tank types are left out).
    public var rows: [Row]
    /// Amount for the tank from the matching or chosen row (or the start amount), if any.
    public var recommended: Double?
    /// Current amount increased by the manufacturer's step (never above the maximum), if the manufacturer names one.
    public var nextStep: Double?
    public var stepEveryDays: Double?
    /// Manufacturer's daily limit for the tank, if any.
    public var dailyLimit: Double?
    /// What the table depends on.
    public var inputs: Additive.Inputs
    public var messages: [Message]
}

public enum AdditiveCalculator {
    /// Rounds an amount to the smallest amount (portion, drop, dosing step), without one to 0,01.
    static func round(_ x: Double, _ a: Additive, _ step: Double? = nil) -> Double {
        a.quantum(doseStep: step).map { DosingCalculator.quantize(x, $0) } ?? (x * 100).rounded() / 100
    }

    /// Actual → target for `key`. `unitFactor` converts mg into the value's unit per liter (1 for mg/l, 1000 for µg/l);
    /// `unitFactors` the same for the side effects. `currentDailyAmount` counts towards the manufacturer's daily limit.
    public static func correction(_ a: Additive, key: String, actual: Double, target: Double, volume: Double,
                                  unitFactor: Double = 1, unitFactors: [String: Double] = [:], currentDailyAmount: Double = 0,
                                  decimals: Int = 2, doseStep: Double? = nil) -> AdditiveCorrection {
        var messages: [Message] = []
        func done(_ m: [Message]) -> AdditiveCorrection {
            AdditiveCorrection(baseValue: actual, change: 0, totalAmount: 0, days: 0, perDay: 0, maxAmountPerDay: nil, sideEffects: [:], messages: m)
        }
        guard volume > 0 else { return done([Message(.danger, T("dosing.checkTankVolume"))]) }
        guard let effect = a.effects?[key], effect != 0 else { return done([Message(.danger, T("additive.noEffect"))]) }
        let perUnit = effect * unitFactor / volume   // change of the value per unit
        let delta = target - actual
        guard delta != 0 else { return done([Message(.ok, T("dosing.noAdditionNeeded"))]) }
        guard delta / perUnit > 0 else {
            return done([Message(.ok, T(effect > 0 ? "additive.alreadyAbove" : "additive.alreadyBelow"))])
        }
        var total = delta / perUnit
        var highest: Double? = nil
        if let m = a.maxPer100lPerDay {
            let remainder = m * volume / 100 - currentDailyAmount
            // also when less than one portion or dosing step is left beside the ongoing dose (code review 2026-12-24)
            let left = currentDailyAmount > 0 ? a.quantum(doseStep: doseStep).map { $0 * (1 - 1e-9) } ?? 0 : 0
            guard remainder > 0, remainder >= left else { return done([Message(.danger, T("dosing.limitExhausted"))]) }
            highest = remainder
        } else {
            messages.append(Message(.warning, T("additive.noLimit")))
        }
        let q = a.quantum(doseStep: doseStep)
        if let q {
            let exact = total
            total = DosingCalculator.quantize(total, q)
            if let h = highest {
                // a single portion, drop or dosing step above the daily maximum: say so instead of dosing it silently (code review 31)
                if h < q * (1 - 1e-9) {
                    messages.append(Message(.danger, T("dosing.stepAboveLimit", ["step": DosingCalculator.amountText(q),
                                                                               "max": DosingCalculator.amountText(h), "unit": a.unitSymbol])))
                }
                highest = Swift.max(q, DosingCalculator.quantize(h, q, down: true))
            }
            if total == 0 {
                return done([Message(.ok, a.unit == "drops" && a.portion == nil ? T("additive.belowHalfUnit", ["exact": NumberFormat.de(exact, 2)])
                                         : T("dosing.belowHalfUnit", ["exact": NumberFormat.de(exact, 2), "unit": a.unitSymbol]))])
            }
        }
        var days = highest.map { DosingCalculator.wholeDays(total / $0) } ?? 1
        var perDay = total / Double(days)
        if let q, let h = highest {
            // the total stays as rounded (at most half a step above the target); the last day gets the rest (code review 30)
            let s = DosingCalculator.spread(total, highest: h, q: q)
            days = s.days; perDay = s.perDay
            if days > 1, s.lastDay < perDay - 1e-9 {
                messages.append(Message(.info, T("dosing.lastDayLess", ["amount": NumberFormat.de(s.lastDay, q >= 1 ? 0 : q >= 0.1 ? 1 : 2), "unit": a.unitSymbol])))
            }
        }
        if days > 1 {
            messages.append(Message(.warning, T("dosing.spreadOverDays", ["days": "\(days)", "max": DosingCalculator.limitText(highest ?? 0),
                                                                           "unit": a.unitSymbol])))
        }
        if currentDailyAmount > 0 {
            messages.append(Message(.info, T("dosing.inAdditionToDaily", ["amount": DosingCalculator.plainText(currentDailyAmount), "unit": a.unitSymbol])))
        }
        var side: [String: Double] = [:]
        for (k, e) in a.effects ?? [:] where k != key && e != 0 {
            side[k] = total * e * (unitFactors[k] ?? 1) / volume
        }
        if let r = a.remark { messages.append(Message(Additive.isUncertainRemark(r) ? .warning : .info, r)) }   // uncertain statements as a warning
        return AdditiveCorrection(baseValue: actual, change: total * perUnit, totalAmount: total, days: days, perDay: perDay,
                                  maxAmountPerDay: highest, sideEffects: side, messages: messages)
    }

    /// Guideline amounts for the tank; table rows matched against the measured `values` (plus the pseudo values tank age and calcium
    /// per day) and the tank type; `choice` = table index of the row the user chose; factor and step rows use `currentAmount`
    /// (amount per interval of the additive).
    public static func guideline(_ a: Additive, volume: Double, values: [String: Double], currentDailyAmount currentAmount: Double? = nil,
                                 tankType: String? = nil, choice: Int? = nil, doseStep: Double? = nil) -> AdditiveGuideline {
        func round(_ x: Double, _ a: Additive) -> Double { AdditiveCalculator.round(x, a, doseStep) }
        let f = volume / 100
        let current = currentAmount.flatMap { $0 > 0 ? $0 : nil }
        // maximum per interval: the dose's own and the manufacturer's daily limit, whichever is lower (code review 2026-12-24: amounts
        // from a table were never held to the daily limit)
        let dailyCap = a.dose?.interval == "once" ? nil : a.maxPer100lPerDay.map { $0 * f * (a.dose?.interval == "week" ? 7 : 1) }
        let maxAmount = [a.dose?.max.map { $0 * f }, dailyCap].compactMap { $0 }.min()
        // rounding to the dosing step never goes above the maximum
        func capped(_ x: Double?) -> Double? {
            guard let x, let m = maxAmount, x > m + 1e-9, let q = a.quantum(doseStep: doseStep) else { return x }
            return Swift.min(x, DosingCalculator.quantize(m, q, down: true))
        }
        func stepped(_ st: Additive.Step?) -> Double? {
            guard let st, let c = current else { return nil }
            var v = c + st.increase(current: c, volume: volume)
            if let u = st.upTo { v = Swift.min(v, Swift.max(c, u * f)) }
            if let m = maxAmount { v = Swift.min(v, Swift.max(c, m)) }
            let r = round(v, a)
            // never above the maximum by rounding
            if let m = maxAmount, r > m + 1e-9, let q = a.quantum(doseStep: doseStep) { return DosingCalculator.quantize(m, q, down: true) }
            return r
        }
        let table = a.table ?? []
        let chosen = choice.flatMap { $0 >= 0 && $0 < table.count && table[$0].isChoice ? $0 : nil }
        /// Amount of a table row before rounding and limits (nil for a step row or without the value it needs).
        func exact(_ r: Additive.Row) -> Double? {
            if let p = r.perCalcium, let base = r.per100l { return values[Additive.calciumPerDayKey].flatMap { $0 > 0 ? base * f * $0 / p : nil } }
            return r.per100l.map { $0 * f } ?? r.factor.flatMap { k in current.map { $0 * k } }
        }
        let rows = table.enumerated().filter { $0.element.applies(to: tankType) }.map { n, r -> AdditiveGuideline.Row in
            var amount = exact(r).map { round($0, a) }
            if amount == nil, r.step != nil { amount = stepped(r.step) }
            amount = capped(amount)
            return .init(index: n, when: r.when.text, amount: amount, factor: r.factor, matches: r.matches(values, tankType: tankType),
                         choice: r.isChoice, selected: n == chosen)
        }
        let q = a.quantum(doseStep: doseStep)
        let start = capped(a.dose?.start.map { round($0 * f, a) })
        let max = a.dose?.max == nil ? nil : maxAmount.map { x in q.map { DosingCalculator.quantize(x, $0, down: true) } ?? round(x, a) }   // maximum rounded down
        // the chosen row decides, else the first matching row; a factor or step row without the current amount recommends nothing
        let match = rows.first(where: \.selected) ?? rows.first(where: \.matches)
        let recommended = match.map { $0.amount } ?? start
        var messages: [Message] = []
        if let m = match, m.amount == nil, m.factor != nil || table[m.index].step != nil {
            messages.append(Message(.warning, T("additive.enterCurrentDose", ["when": m.when])))
        }
        let unrounded = match.map { exact(table[$0.index]) } ?? a.dose?.start.map { $0 * f }
        if let x = unrounded, let cap = dailyCap, x > cap + 1e-9 {
            messages.append(Message(.warning, T("additive.cappedAtDailyLimit", ["amount": DosingCalculator.plainText((x * 10).rounded() / 10), "max": DosingCalculator.limitText(cap),
                                                                                "unit": a.unitSymbol])))
        }
        if let x = unrounded, x > 0, recommended == 0 {
            messages.append(Message(.warning, T("additive.belowOneStep", ["amount": NumberFormat.de(x, 2), "unit": a.unitSymbol])))
        }
        if a.inputs.calcium, values[Additive.calciumPerDayKey].map({ $0 <= 0 }) ?? true { messages.append(Message(.info, T("additive.enterCalcium"))) }
        if let m = a.maxPer100lPerDay, a.dose?.max == nil {
            messages.append(Message(.info, T("additive.dailyLimit", ["amount": DosingCalculator.limitText(q.map { DosingCalculator.quantize(m * f, $0, down: true) } ?? m * f), "unit": a.unitSymbol])))
        }
        if let r = a.remark { messages.append(Message(Additive.isUncertainRemark(r) ? .warning : .info, r)) }   // uncertain statements as a warning
        return AdditiveGuideline(start: start, max: max, interval: a.dose?.interval, everyDays: a.dose?.everyDays, rows: rows,
                                 recommended: recommended, nextStep: stepped(a.dose?.step), stepEveryDays: a.dose?.step?.everyDays,
                                 dailyLimit: a.maxPer100lPerDay.map { x in q.map { DosingCalculator.quantize(x * f, $0, down: true) } ?? round(x * f, a) },
                                 inputs: a.inputs, messages: messages)
    }

    /// Checks an amount per interval of the additive against the manufacturer's maximum and daily limit (since 2026-11-29, before it is
    /// adopted into the ongoing dosing).
    public static func check(_ amount: Double, _ a: Additive, volume: Double, doseStep: Double? = nil) -> [Message] {
        let f = volume / 100, u = a.unitSymbol, q = a.quantum(doseStep: doseStep)
        func n(_ x: Double) -> String { NumberFormat.de(x, a.wholeUnits || x.rounded() == x ? 0 : (x * 10).rounded() == x * 10 ? 1 : 2) }   // 30, 17,8
        /// Limit for the tank in dosable steps (rounded down), so that the largest allowed step does not count as above it.
        func limit(_ x: Double) -> Double { q.map { DosingCalculator.quantize(x, $0, down: true) } ?? x }
        var out: [Message] = []
        if let m = a.dose?.max, amount > limit(m * f) + 1e-6 {
            out.append(Message(.danger, T("additive.aboveMax", ["amount": n(amount), "max": n(limit(m * f)), "unit": u])))
        }
        // the daily limit only where it says more than the maximum (a daily maximum equal to it would be the same warning twice)
        let sameAsMax = a.dose?.interval == "day" && a.dose?.max.map { $0 <= (a.maxPer100lPerDay ?? 0) } == true
        if let m = a.maxPer100lPerDay, a.dose?.interval != "once", !sameAsMax {
            // a weekly amount is compared as its daily average, which is no dose of its own: the limit is not rounded to dosing steps
            let weekly = a.dose?.interval == "week", daily = weekly ? amount / 7 : amount, most = weekly ? m * f : limit(m * f)
            if daily > most + 1e-6 {
                out.append(Message(.danger, T("additive.aboveDailyLimit", ["amount": n((daily * 100).rounded() / 100), "max": weekly ? DosingCalculator.limitText(most) : n(most), "unit": u])))
            }
        }
        return out
    }
}

/// Pure nitrate and phosphate chemicals as a solution (since 2026-12-02): weighing a few hundredths of a gram for a small
/// tank is hard, a solution is dosed in ml.
public extension Additive {
    /// Default grams per liter of solution, derived: 1 ml per 100 l raises nitrate by 1 mg/l or phosphate by 0,01 mg/l (like the usual
    /// liquid raisers, e.g. Reef Zlements Z-PhosPlus 1 ml/100 l ≈ +0,01 mg/l). 1 ml holds c/1000 g, in 100 l that is c × effect / 100 000
    /// mg/l, so c = rise × 100 000 / effect, rounded to two significant digits (NaNO₃ 140 g/l, KNO₃ 160 g/l, NaH₂PO₄ 1,3 g/l).
    /// nil for everything else.
    var defaultSolutionGramsPerLiter: Double? {
        guard isPureChemical, unit == "g", category == .raise else { return nil }
        for (key, rise) in [("nitrate", 1.0), ("phosphate", 0.01)] {
            guard let effect = effects?[key], effect > 0 else { continue }
            let c = rise * 100_000 / effect
            // two significant digits; below 10 g/l divided by a power of ten (14 × 0,1 would give 1,4000000000000001)
            let exponent = floor(log10(c)) - 1
            return exponent >= 0 ? (c / pow(10, exponent)).rounded() * pow(10, exponent) : (c * pow(10, -exponent)).rounded() / pow(10, -exponent)
        }
        return nil
    }

    /// The chemical dissolved with `c` g per liter: dosed in ml, effects per ml, recipe for „Lösung ansetzen“ (ID „<id>@solution“).
    func solution(gramsPerLiter c: Double) -> Additive {
        let perMl = c / 1000
        var a = self
        a.id = id + "@solution"; a.unit = "ml"; a.portion = nil; a.portionName = nil
        a.effects = effects?.mapValues { $0 * perMl }
        a.maxPer100lPerDay = maxPer100lPerDay.map { $0 / perMl }
        a.dose = dose.map { d in var d = d; d.start = d.start.map { $0 / perMl }; d.max = d.max.map { $0 / perMl }; d.step = nil; return d }
        a.table = table?.map { r in var r = r; r.per100l = r.per100l.map { $0 / perMl }; r.step = nil; return r }
        let symbols = ["nitrate": "NO₃", "phosphate": "PO₄", "potassium": "K"]
        let rise = (a.effects ?? [:]).filter { $0.value > 0 }.sorted { $0.key > $1.key }
            .map { "+\(NumberFormat.de($0.value / 100, $0.value / 100 < 0.1 ? 3 : 1)) mg/l \(symbols[$0.key] ?? $0.key)" }.joined(separator: ", ")
        let grams = NumberFormat.de(c, abs(c - c.rounded()) < 1e-9 ? 0 : abs(c * 10 - (c * 10).rounded()) < 1e-9 ? 1 : 2)
        a.hint = [T("recipe.chemicalSolution", ["grams": grams, "formula": composition ?? name, "rise": rise]), hint].compactMap { $0 }.joined(separator: " ")
        let share = solutionLimit.map { c / $0 } ?? 0
        let tooMuch = T("mix.overSolubility", ["part": composition ?? name, "percent": NumberFormat.de(share * 100, 0)])
        a.mix = MixRecipe(parts: [.init(component: "1", name: LocalizedText(["de": name]), liters: 1, basis: .solution,
                                        items: [.init(name: LocalizedText(["de": composition ?? name]), amount: c)])],
                          notes: [LocalizedText(["de": T("mix.roomTemperature")])],
                          warnings: share > 1 ? [LocalizedText(["de": tooMuch])] : [])
        return a
    }

    /// Most grams per liter of solution at 20 °C (since 2026-12-02), nil if unknown. Solubility in g anhydrous salt per 100 ml water at
    /// 20 °C from Wikipedia „Solubility table“ (after CRC, read 2026-12-02; KNO₃ and KH₂PO₄ also so in the compounds' infoboxes, NaNO₃
    /// between the infobox values 73 at 0 °C and 91,2 at 25 °C, NaH₂PO₄ only in the table); density of the anhydrous solid from the
    /// infoboxes (NaNO₃ 2,257, KNO₃ 2,109, KH₂PO₄ 2,338, NaH₂PO₄ 2,36 g/cm³). Derived limits: NaNO₃ ≈ 631, KNO₃ ≈ 275, KH₂PO₄ ≈ 206,
    /// NaH₂PO₄ ≈ 635, NaH₂PO₄·2H₂O ≈ 826 g/l (dihydrate factor 156,01 / 119,98 from the molar masses).
    var solutionLimit: Double? {
        switch composition {
        case "NaNO₃": Chemistry.maxGramsPerLiter(per100ml: 87.6, density: 2.257)
        case "KNO₃": Chemistry.maxGramsPerLiter(per100ml: 31.6, density: 2.109)
        case "KH₂PO₄": Chemistry.maxGramsPerLiter(per100ml: 22.6, density: 2.338)
        case "NaH₂PO₄": Chemistry.maxGramsPerLiter(per100ml: 86.9, density: 2.36)
        case "NaH₂PO₄·2H₂O": Chemistry.maxGramsPerLiter(per100ml: 86.9, density: 2.36, hydrate: 156.01 / 119.98)
        default: nil
        }
    }
}
