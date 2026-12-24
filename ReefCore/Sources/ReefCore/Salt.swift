import Foundation

/// Which data set of a salt profile the calculators use.
public enum SaltDataSet: String, Codable, CaseIterable, Sendable {
    /// Values printed by the manufacturer (label, website, data sheet).
    case manufacturer
    /// Values measured by someone (lab, ICP, hobby test, or the import from AquaCalculator).
    case measured
}

/// One data set of a salt: Ca, Mg and KH of the prepared water and the grams of salt per liter,
/// all at `referenceSalinity` (as the source gives them, e.g. a label at density 1,024 ≈ 31,9 ‰).
/// Since 2026-11-20 each value may be missing (`nil`) when the source does not state it (e.g. a manufacturer that only
/// gives the dosage); `SaltProfile.resolved` then takes the value from the other data set and says so.
public struct SaltData: Codable, Hashable, Sendable {
    enum CodingKeys: String, CodingKey { case calcium, magnesium, kh, gramsPerLiter, referenceSalinity, source, date, remark, remarkLanguage, remarkTranslations, saltFactor }
    /// The four values of a data set (JSON keys), e.g. for „taken from the other data set“.
    public enum Field: String, Codable, CaseIterable, Sendable { case calcium, magnesium, kh, gramsPerLiter }
    /// mg/l at `referenceSalinity`.
    public var calcium: Double?
    /// mg/l at `referenceSalinity`.
    public var magnesium: Double?
    /// °dKH at `referenceSalinity`.
    public var kh: Double?
    /// Grams of salt per liter of water for `referenceSalinity`.
    public var gramsPerLiter: Double?
    /// Salinity (‰) the values refer to; 35 if the source does not say otherwise.
    public var referenceSalinity: Double
    /// Where the values come from (e.g. „AquaCalculator“, „Etikett“, a URL).
    public var source: String?
    /// Date of the measurement or of the retrieval (ISO, e.g. "2026-11-20"); `nil` = unknown.
    public var date: String?
    /// Free text, e.g. the ranges printed on the label.
    public var remark: String?
    /// Language of `remark` (`nil` = German) and its versions in other languages (`TextVersions`, since 2026-12-06); stored, served
    /// resolved by `SaltProfile.localized(catalog:)`.
    public var remarkLanguage: String?
    public var remarkTranslations: [String: String]?
    /// Salinity per g/l as stored in AquaCalculator (`ZSALFACT`); only taken over by the import, not used.
    public var saltFactor: Double?

    public init(calcium: Double?, magnesium: Double?, kh: Double?, gramsPerLiter: Double?,
                referenceSalinity: Double = SaltCalculator.referenceSalinity, source: String? = nil, date: String? = nil,
                remark: String? = nil, saltFactor: Double? = nil) {
        self.calcium = calcium
        self.magnesium = magnesium
        self.kh = kh
        self.gramsPerLiter = gramsPerLiter
        self.referenceSalinity = referenceSalinity
        self.source = source
        self.date = date
        self.remark = remark
        self.saltFactor = saltFactor
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        calcium = try c.decodeIfPresent(Double.self, forKey: .calcium)
        magnesium = try c.decodeIfPresent(Double.self, forKey: .magnesium)
        kh = try c.decodeIfPresent(Double.self, forKey: .kh)
        gramsPerLiter = try c.decodeIfPresent(Double.self, forKey: .gramsPerLiter)
        referenceSalinity = try c.decodeIfPresent(Double.self, forKey: .referenceSalinity) ?? SaltCalculator.referenceSalinity
        source = try c.decodeIfPresent(String.self, forKey: .source)
        date = try c.decodeIfPresent(String.self, forKey: .date)
        remark = try c.decodeIfPresent(String.self, forKey: .remark)
        remarkLanguage = try c.decodeIfPresent(String.self, forKey: .remarkLanguage)
        remarkTranslations = try c.decodeIfPresent([String: String].self, forKey: .remarkTranslations)
        saltFactor = try c.decodeIfPresent(Double.self, forKey: .saltFactor)
    }

    public subscript(p: Parameter) -> Double? {
        switch p {
        case .calcium: calcium
        case .magnesium: magnesium
        case .kh: kh
        }
    }

    public subscript(field: Field) -> Double? {
        get {
            switch field {
            case .calcium: calcium
            case .magnesium: magnesium
            case .kh: kh
            case .gramsPerLiter: gramsPerLiter
            }
        }
        set {
            switch field {
            case .calcium: calcium = newValue
            case .magnesium: magnesium = newValue
            case .kh: kh = newValue
            case .gramsPerLiter: gramsPerLiter = newValue
            }
        }
    }

    /// Usable for calculations (salt amount and reference salinity positive).
    public var isUsable: Bool { (gramsPerLiter ?? 0) > 0 && referenceSalinity > 0 }

    /// Values the source does not state.
    public var missing: [Field] { Field.allCases.filter { self[$0] == nil } }

    /// The same data converted to the reference salinity of the calculators (35 ‰): all values and the
    /// grams per liter scale with the salt content per liter, `SaltCalculator.factor`. Derived.
    public var normalized: SaltData {
        let f = SaltCalculator.factor(salinity: referenceSalinity)
        guard f > 0, abs(f - 1) > 1e-12 else { return self }
        var d = self
        for k in Field.allCases { d[k] = self[k].map { $0 / f } }
        d.referenceSalinity = SaltCalculator.referenceSalinity
        return d
    }
}

/// A sea salt with up to two data sets: manufacturer statements and measured values.
/// Until 2026-11-20 a profile had only one set of values (from AquaCalculator, measurement date unknown);
/// old JSON (values at the top level) is read as the measured data set.
public struct SaltProfile: Codable, Hashable, Sendable, Identifiable {
    enum CodingKeys: String, CodingKey { case id, name, manufacturer, measured, comment, commentLanguage, commentTranslations, isCustom, translations, catalog }
    enum LegacyKeys: String, CodingKey { case calcium, magnesium, kh, gramsPerLiter, saltFactor }
    public var id: String
    public var name: String
    public var manufacturer: SaltData?
    public var measured: SaltData?
    public var comment: String?
    /// Language of `comment` and its versions in other languages (like `SaltData.remark`, since 2026-12-06).
    public var commentLanguage: String?
    public var commentTranslations: [String: String]?
    /// Self-created or editable profile.
    public var isCustom: Bool
    /// Comment and the manufacturer's remark and source in other languages (catalog `salts.json`, since 2026-12-02): language code →
    /// texts; German in the fields themselves. Not stored: `localized(catalog:)` applies them when serving.
    public var translations: [String: Translation]?
    /// A salt of the shipped catalog: its manufacturer statements come from the catalog and cannot be changed (since 2026-12-04).
    /// Set by the server when serving, never stored; nil otherwise.
    public var catalog: Bool?
    public struct Translation: Codable, Hashable, Sendable {
        public var comment: String?
        public var remark: String?
        public var source: String?
        public init(comment: String? = nil, remark: String? = nil, source: String? = nil) {
            self.comment = comment; self.remark = remark; self.source = source
        }
    }

    /// The texts in the current language (missing: English, then German) where they are still the catalog's German text; texts
    /// the user changed stay as they are.
    public func localized(catalog: SaltProfile?) -> SaltProfile {
        var s = catalogLocalized(catalog: catalog)
        // own versions of the texts (since 2026-12-06): the one of the current language wins, the versions are not served
        s.comment = TextVersions.shown(s.comment, commentTranslations)
        s.commentLanguage = nil; s.commentTranslations = nil
        for k in [\SaltProfile.manufacturer, \SaltProfile.measured] {
            guard var d = s[keyPath: k] else { continue }
            d.remark = TextVersions.shown(d.remark, self[keyPath: k]?.remarkTranslations)
            d.remarkLanguage = nil; d.remarkTranslations = nil
            s[keyPath: k] = d
        }
        return s
    }

    /// The edited salt `edited` (texts in the current language, as served) onto this stored one: a changed comment or remark in
    /// another language than its own becomes a version of that language, the stored versions stay (`TextVersions`).
    public func takingTexts(of edited: SaltProfile) -> SaltProfile {
        var s = edited
        var (text, language, versions) = (comment, commentLanguage, commentTranslations)
        TextVersions.edit(edited.comment, text: &text, textLanguage: &language, versions: &versions)
        (s.comment, s.commentLanguage, s.commentTranslations) = (text, language, versions)
        for k in [\SaltProfile.manufacturer, \SaltProfile.measured] {
            guard var d = s[keyPath: k] else { continue }
            let old = self[keyPath: k]
            var (r, l, v) = (old?.remark, old?.remarkLanguage, old?.remarkTranslations)
            TextVersions.edit(d.remark, text: &r, textLanguage: &l, versions: &v)
            (d.remark, d.remarkLanguage, d.remarkTranslations) = (r, l, v)
            s[keyPath: k] = d
        }
        return s
    }

    private func catalogLocalized(catalog: SaltProfile?) -> SaltProfile {
        var s = self
        s.translations = nil
        guard Language.current != .de, let catalog,
              let t = catalog.translations?[Language.current.rawValue] ?? catalog.translations?["en"] else { return s }
        if let c = t.comment, comment == catalog.comment { s.comment = c }
        if let r = t.remark, s.manufacturer != nil, manufacturer?.remark == catalog.manufacturer?.remark { s.manufacturer?.remark = r }
        if let q = t.source, s.manufacturer != nil, manufacturer?.source == catalog.manufacturer?.source { s.manufacturer?.source = q }
        return s
    }

    /// The reverse of `localized(catalog:)` before saving: texts still showing the catalog's translation in the current language
    /// go back to the catalog's German text, so a salt edited in Italian or English keeps its catalog texts in every language.
    public func delocalized(catalog: SaltProfile?) -> SaltProfile {
        guard Language.current != .de, let catalog,
              let t = catalog.translations?[Language.current.rawValue] ?? catalog.translations?["en"] else { return self }
        var s = self
        if let c = t.comment, comment == c { s.comment = catalog.comment }
        if let r = t.remark, s.manufacturer?.remark == r { s.manufacturer?.remark = catalog.manufacturer?.remark }
        if let q = t.source, s.manufacturer?.source == q { s.manufacturer?.source = catalog.manufacturer?.source }
        return s
    }

    public init(id: String = UUID().uuidString, name: String, manufacturer: SaltData? = nil, measured: SaltData? = nil,
                comment: String? = nil, isCustom: Bool = false) {
        self.id = id
        self.name = name
        self.manufacturer = manufacturer
        self.measured = measured
        self.comment = comment
        self.isCustom = isCustom
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? ""
        name = try c.decode(String.self, forKey: .name)
        manufacturer = try c.decodeIfPresent(SaltData.self, forKey: .manufacturer)
        measured = try c.decodeIfPresent(SaltData.self, forKey: .measured)
        comment = try c.decodeIfPresent(String.self, forKey: .comment)
        commentLanguage = try c.decodeIfPresent(String.self, forKey: .commentLanguage)
        commentTranslations = try c.decodeIfPresent([String: String].self, forKey: .commentTranslations)
        isCustom = try c.decodeIfPresent(Bool.self, forKey: .isCustom) ?? false
        translations = try c.decodeIfPresent([String: Translation].self, forKey: .translations)
        catalog = try c.decodeIfPresent(Bool.self, forKey: .catalog)
        // Old format (until 2026-11-20): values at the top level → measured data set
        let l = try decoder.container(keyedBy: LegacyKeys.self)
        if manufacturer == nil, measured == nil, let g = try l.decodeIfPresent(Double.self, forKey: .gramsPerLiter) {
            // missing values stay empty, not 0 (code review 34)
            measured = SaltData(calcium: try l.decodeIfPresent(Double.self, forKey: .calcium),
                                magnesium: try l.decodeIfPresent(Double.self, forKey: .magnesium),
                                kh: try l.decodeIfPresent(Double.self, forKey: .kh), gramsPerLiter: g,
                                source: isCustom ? nil : SaltProfile.aquaCalculatorSource,
                                saltFactor: try l.decodeIfPresent(Double.self, forKey: .saltFactor))
        }
    }

    /// Source of the values imported from AquaCalculator (no measurement date there).
    public static let aquaCalculatorSource = "AquaCalculator"

    public func data(_ set: SaltDataSet) -> SaltData? {
        switch set {
        case .manufacturer: manufacturer
        case .measured: measured
        }
    }

    /// Values for the calculation, converted to 35 ‰: from the preferred data set; each value it lacks comes from
    /// the other set (`borrowed`). `set` is the preferred set, or the other one if the preferred is missing or has no
    /// value at all. `nil` if neither set gives the grams per liter.
    public func resolved(_ preferred: SaltDataSet) -> ResolvedSalt? {
        let other: SaltDataSet = preferred == .manufacturer ? .measured : .manufacturer
        let a = data(preferred).flatMap { $0.missing.count < SaltData.Field.allCases.count && $0.referenceSalinity > 0 ? $0.normalized : nil }
        let b = data(other).flatMap { $0.referenceSalinity > 0 ? $0.normalized : nil }
        guard let main = a ?? b else { return nil }
        var merged = main
        var borrowed: [SaltData.Field] = []
        if a != nil, let b {
            for k in SaltData.Field.allCases where merged[k] == nil && b[k] != nil {
                merged[k] = b[k]
                borrowed.append(k)
            }
        }
        guard merged.isUsable else { return nil }
        return ResolvedSalt(set: a != nil ? preferred : other, data: merged, borrowed: borrowed)
    }
}

/// Values of a salt for the calculators (always at 35 ‰), with the data set they come from.
public struct ResolvedSalt: Hashable, Sendable {
    /// Data set the values come from (the preferred one, or the other one if the preferred is missing).
    public var set: SaltDataSet
    /// Values converted to 35 ‰ (`referenceSalinity` = 35).
    public var data: SaltData
    /// Values the data set `set` lacks; taken from the other data set.
    public var borrowed: [SaltData.Field]
}

public enum SaltCalculator {
    /// Reference salinity of the salt profiles in ‰: manufacturers state their dosage and values for natural seawater
    /// at 35 ‰ (e.g. Red Sea Coral Pro manual: 38,2 g/l for 35 ‰), unless a profile names another one.
    public static let referenceSalinity = 35.0
    /// Temperature at which salt amounts are calculated (°C). Assumption, influence < 0,3 %.
    public static let referenceTemperature = 25.0
    /// Guideline: at most 1 ‰ salinity change per day. Common recommendation, not a manufacturer statement; adjustable.
    public static let maxChangePerDayDefault = 1.0

    /// Relative salt content per liter of solution compared to the reference: ρ(S)·S / (ρ(35)·35).
    /// Salinity is mass per kilogram, but salt is weighed per liter; hence the density. Derived.
    public static func factor(salinity s: Double) -> Double {
        let t = referenceTemperature
        return Density.seawater(salinity: s, temperature: t) * s
            / (Density.seawater(salinity: referenceSalinity, temperature: t) * referenceSalinity)
    }

    /// Grams of salt for `liters` of finished water at salinity `s`.
    public static func grams(liters: Double, salinity s: Double, salt: SaltData) -> Double {
        liters * (salt.normalized.gramsPerLiter ?? 0) * factor(salinity: s)
    }

    /// Salinity (‰) that `grams` of salt gives in `liters` of water. `nil` if outside 0–50 ‰.
    public static func salinity(grams: Double, liters: Double, salt: SaltData) -> Double? {
        guard let g35 = salt.normalized.gramsPerLiter, liters > 0, g35 > 0 else { return nil }
        let target = grams / liters / g35
        return Density.invert { factor(salinity: $0) - target }
    }

    /// Ca, Mg, KH of the prepared water at salinity `s` (proportional to the salt content); values the salt
    /// does not state are left out.
    public static func values(salt: SaltData, salinity s: Double) -> [Parameter: Double] {
        let f = factor(salinity: s), n = salt.normalized
        return Dictionary(uniqueKeysWithValues: Parameter.allCases.compactMap { p in n[p].map { (p, $0 * f) } })
    }

    // MARK: Preparing fresh water

    public struct FreshWater: Equatable, Codable, Sendable {
    enum CodingKeys: String, CodingKey { case grams, salinityInBatch, roTopUp, values, messages, freshSalinity, tankSalinityBefore, tankSalinityAfter, tankValues, tankChange }
        public var grams: Double
        /// Water change that also adjusts the tank's salinity (since 2026-11-29): salinity of the fresh water, of the tank before and
        /// after the change. Missing for a plain water change.
        public var freshSalinity: Double?
        public var tankSalinityBefore: Double?
        public var tankSalinityAfter: Double?
        /// Ca, Mg, KH of the tank the change is reckoned from (latest measurements) and how much the water change changes them
        /// (since 2026-11-29; negative = lowers). Missing without tank values or volume.
        public var tankValues: [Parameter: Double]?
        public var tankChange: [Parameter: Double]?
        /// Salinity in the mixing container when prepared in less water and topped up later with RO water.
        public var salinityInBatch: Double?
        public var roTopUp: Double
        /// Values of the finished water at target salinity.
        public var values: [Parameter: Double]
        public var messages: [Message]
    }

    /// Salinity in the mixing container from which the calculator warns (since 2026-11-29): above 38 ‰. No manufacturer names a limit:
    /// Tropic Marin advises to add the salt to the full amount of water only, a concentrated mix lets calcium carbonate precipitate
    /// (FAQ, http://www.tropicmarin-usa.com/faqs.html); Red Sea advises not to overshoot the salinity, too much salt makes the water
    /// cloudy with calcium carbonate (https://g1.redseafish.com/how-to-mix-salt/). The 38 ‰ is the user's choice (a little above usual
    /// targets of 33–35 ‰), not a manufacturer statement.
    public static let batchWarningSalinity = 38.0
    /// Above this the mix counts as far too concentrated (danger): from hobbyists only, who report mixes up to about 45 ‰ diluted afterwards
    /// without visible precipitation (no manufacturer statement, no measurements).
    public static let batchDangerSalinity = 45.0

    /// Change of Ca, Mg, KH in the tank by a water change (since 2026-11-29): `liters` of tank water are replaced by fresh water with
    /// `fresh` values, so each value moves by liters / volume × (fresh − tank) (mixing, derived). Values missing on one side are left out.
    public static func waterChangeEffect(liters: Double, tankVolume: Double, fresh: [Parameter: Double], tank: [Parameter: Double]) -> [Parameter: Double] {
        guard tankVolume > 0, liters > 0 else { return [:] }
        let share = min(1, liters / tankVolume)
        return Dictionary(uniqueKeysWithValues: Parameter.allCases.compactMap { p in
            guard let f = fresh[p], let t = tank[p] else { return nil }
            return (p, share * (f - t))
        })
    }

    /// Adds the change of Ca, Mg, KH in the tank to a fresh water result (needs the tank's latest values and its volume).
    public static func withTankChange(_ r: FreshWater, liters: Double, tankVolume: Double, tankValues: [Parameter: Double]) -> FreshWater {
        let change = waterChangeEffect(liters: liters, tankVolume: tankVolume, fresh: r.values, tank: tankValues)
        guard !change.isEmpty else { return r }
        var x = r
        x.tankValues = tankValues.filter { change[$0.key] != nil }
        x.tankChange = change
        return x
    }

    /// Water change that brings the tank to the target salinity at the same time (since 2026-11-29): the fresh water gets the salinity
    /// at which `liters` of it replace as much tank water and leave the tank at the target. Salt mass per litre is proportional to
    /// `factor`, volumes add up (derived): V·f(target) = (V − L)·f(actual) + L·f(fresh). At most `maxPerDay` ‰ change of the tank per
    /// change (the rest with the next change or the correction); the fresh water stays between 0 ‰ (RO water only) and
    /// `batchDangerSalinity`; if that is not enough, the tank ends between and the calculator says so.
    public static func freshWaterAdjusting(liters: Double, targetSalinity: Double, tankVolume: Double, tankSalinity: Double,
                                           salt: SaltData, batchLiters: Double? = nil,
                                           maxPerDay: Double = maxChangePerDayDefault) -> FreshWater {
        guard tankVolume > liters, liters > 0, tankSalinity > 0 else {
            var r = freshWater(liters: liters, targetSalinity: targetSalinity, salt: salt, batchLiters: batchLiters)
            r.messages.insert(Message(.warning, T("salt.adjustNeedsVolume")), at: 0)
            return r
        }
        var messages: [Message] = []
        var aim = targetSalinity
        if maxPerDay > 0, abs(targetSalinity - tankSalinity) > maxPerDay {
            aim = tankSalinity + (targetSalinity > tankSalinity ? maxPerDay : -maxPerDay)
            messages.append(Message(.warning, T("salt.adjustLimited", ["max": NumberFormat.de(maxPerDay, 1), "aim": NumberFormat.de(aim, 2)])))
        }
        let (V, L) = (tankVolume, liters)
        let needed = (V * factor(salinity: aim) - (V - L) * factor(salinity: tankSalinity)) / L
        var fresh: Double
        if needed <= 0 {
            fresh = 0
        } else if needed >= factor(salinity: batchDangerSalinity) {
            fresh = batchDangerSalinity
        } else {
            fresh = Density.invert { factor(salinity: $0) - needed } ?? batchDangerSalinity
        }
        let after = Density.invert { factor(salinity: $0) - ((V - L) * factor(salinity: tankSalinity) + L * factor(salinity: fresh)) / V } ?? aim
        if abs(after - aim) > 0.05 {
            messages.append(Message(.warning, T(fresh == 0 ? "salt.adjustRoOnly" : "salt.adjustTooFar",
                                                ["after": NumberFormat.de(after, 2), "aim": NumberFormat.de(aim, 2)])))
        }
        var r = freshWater(liters: liters, targetSalinity: fresh, salt: salt, batchLiters: fresh > 0 ? batchLiters : nil, freshIsTarget: false)
        r.messages = messages + r.messages
        r.freshSalinity = fresh
        r.tankSalinityBefore = tankSalinity
        r.tankSalinityAfter = after
        return r
    }

    /// Salt for `liters` of change water at target salinity. Optionally it is prepared more concentrated
    /// in `batchLiters` (< liter); the rest follows as RO water (e.g. 68 l barrel + 11 l from the top-off chamber).
    /// A batch larger than the change water makes no sense: warning, calculated with the change water.
    public static func freshWater(liters: Double, targetSalinity s: Double, salt: SaltData,
                                    batchLiters: Double? = nil, freshIsTarget: Bool = true) -> FreshWater {
        let g = grams(liters: liters, salinity: s, salt: salt)
        var messages: [Message] = []
        var sBatch: Double?
        var topUpWater = 0.0
        if let a = batchLiters, a > liters {
            messages.append(Message(.warning, T("salt.batchLargerThanChange", ["batch": UnitSystem.volumeText(a), "liters": UnitSystem.volumeText(liters)])))
        }
        if let a = batchLiters, a > 0, a < liters {
            sBatch = salinity(grams: g, liters: a, salt: salt)
            topUpWater = liters - a
            if let sa = sBatch {
                if sa > batchDangerSalinity {
                    messages.append(Message(.danger, T("salt.mixTooConcentrated", ["salinity": NumberFormat.de(sa, 1)])))
                } else if sa > batchWarningSalinity {
                    messages.append(Message(.warning, T("salt.mixConcentrated", ["salinity": NumberFormat.de(sa, 1)])))
                }
            } else if (salt.normalized.gramsPerLiter ?? 0) > 0 {
                // salinity above the range of the formula (over 50 ‰)
                messages.append(Message(.danger, T("salt.mixTooConcentratedOver50")))
            }
            messages.append(Message(.info, T("salt.topUpWater", ["liters": UnitSystem.volumeText(topUpWater)])))
        } else if !freshIsTarget, s > batchWarningSalinity {
            // fresh water for adjusting the tank: the mix itself is the concentrated one
            messages.append(Message(s > batchDangerSalinity - 1e-9 ? .danger : .warning,
                                    T(s > batchDangerSalinity - 1e-9 ? "salt.mixTooConcentrated" : "salt.mixConcentrated", ["salinity": NumberFormat.de(s, 1)])))
        }
        return FreshWater(grams: g, salinityInBatch: sBatch, roTopUp: topUpWater,
                            values: values(salt: salt, salinity: s), messages: messages)
    }

    // MARK: Correcting salinity in the tank

    public enum Correction: Equatable, Codable, Sendable {
        /// Add salt (dissolved in tank water).
        case addSalt(grams: Double, days: Int, gramsPerDay: Double, entry: [Parameter: Double])
        /// Replace tank water with RO water.
        case roExchange(liters: Double, days: Int, litersPerDay: Double)
        case noChange
        enum CodingKeys: String, CodingKey { case addSalt, roExchange, noChange }
        enum AddSaltCodingKeys: String, CodingKey { case grams, days, gramsPerDay, entry }
        enum RoExchangeCodingKeys: String, CodingKey { case liters, days, litersPerDay }
        enum NoChangeCodingKeys: CodingKey {}
    }

    public struct CorrectionResult: Equatable, Codable, Sendable {
    enum CodingKeys: String, CodingKey { case correction, messages }
        public var correction: Correction
        public var messages: [Message]
    }

    /// Bring salinity from `actual` to `target`, at most `maxPerDay` ‰ per day.
    /// Raising: g = V × g/l × (f(target) − f(actual)); the input of Ca/Mg/KH is the share of the profile.
    /// Lowering: replace liters of tank water with RO water, V × (1 − f(target)/f(actual)). Derived.
    public static func correction(volume: Double, actualSalinity actual: Double, targetSalinity target: Double,
                                 salt: SaltData, maxPerDay: Double = maxChangePerDayDefault) -> CorrectionResult {
        let profile = salt.normalized
        let gramsPerLiter = profile.gramsPerLiter ?? 0
        // an input that allows no calculation is no „on target“ (code review 2026-12-24)
        guard volume > 0, actual > 0, maxPerDay > 0, gramsPerLiter > 0 else {
            return CorrectionResult(correction: .noChange, messages: [Message(.danger, T("salt.checkInputs"))])
        }
        guard abs(target - actual) > 0.05 else {
            return CorrectionResult(correction: .noChange, messages: [Message(.ok, T("salt.onTarget"))])
        }
        let days = DosingCalculator.wholeDays(abs(target - actual) / maxPerDay)
        var messages: [Message] = []
        if days > 1 {
            messages.append(Message(.warning, T("salt.spreadOverDays", ["days": "\(days)", "max": NumberFormat.de(maxPerDay, 1)])))
        }
        if target > actual {
            let g = volume * gramsPerLiter * (factor(salinity: target) - factor(salinity: actual))
            let fraction = g / gramsPerLiter / volume   // fraction of one reference fill
            let entry = Dictionary(uniqueKeysWithValues: Parameter.allCases.compactMap { p in profile[p].map { (p, $0 * fraction) } })
            messages.append(Message(.info, T("salt.dissolveFirst")))
            return CorrectionResult(correction: .addSalt(grams: g, days: days, gramsPerDay: g / Double(days), entry: entry),
                                     messages: messages)
        } else {
            let ratio = factor(salinity: target) / factor(salinity: actual)
            // With several days each exchange acts on already diluted water:
            // per day V × (1 − q^(1/n)), so that exactly the target is reached after n days.
            let perDay = volume * (1 - pow(ratio, 1 / Double(days)))
            messages.append(Message(.info, T("salt.replaceWithRoWater")))
            return CorrectionResult(correction: .roExchange(liters: perDay * Double(days), days: days, litersPerDay: perDay),
                                     messages: messages)
        }
    }
}
