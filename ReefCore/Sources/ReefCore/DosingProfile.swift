import Foundation

/// A Balling/dosing profile from AquaCalculator (table `ZBALLING`, 137 profiles).
///
/// Reading of the fields (derived from the database, checked against All-For-Reef, Tropic Marin Original Balling
/// and H.W. Balling):
/// - `calcium` (`ZCA`): grams of CaCl₂·2H₂O, or calcium equivalent as CaCl₂·2H₂O, per liter of solution.
///   All-For-Reef: 146,72 g/l × 0,2726 = 40,0 g Ca/l = label (20.000 mg per 500 ml).
/// - `alkalinity` (`ZALK`): grams of buffer salt per liter of solution, of which `nahco3Fraction` % NaHCO₃ (mass),
///   the rest Na₂CO₃ (`ZDEF_NAHCO3_RATIO`). All-For-Reef: 169,22 g NaHCO₃/l → 5,65 °dKH·l per ml (label 5,6).
/// - `magnesium` (`ZMG`): grams of magnesium salt per liter of solution, of which `mgcl2Fraction` % MgCl₂·6H₂O (mass),
///   the rest MgSO₄·7H₂O (`ZDEF_MGCL2_RATIO`).
/// - Containers (`ZCONTLETTERCA/ALK/MG`): the same letters, or an empty letter with an amount present,
///   mean „in the same container as calcium“ (All-For-Reef: Ca „C/A“, KH empty).
/// AquaCalculator stores no manufacturer limits; the daily guideline values (`DailyLimits`) apply.
///
/// Profiles of the own catalog (`Server/Data/dosing-profiles.json`, manufacturer statements) instead carry `solutions`
/// with the effect per ml or g as stated by the manufacturer, plus manufacturer, source and the manufacturer's daily
/// maximum per solution; the gram fields stay 0 there.
public struct DosingProfile: Codable, Hashable, Sendable, Identifiable {
    enum CodingKeys: String, CodingKey { case id, name, calcium, alkalinity, nahco3Fraction, magnesium, mgcl2Fraction, containerCalcium, containerKH, containerMagnesium, nameCalcium, nameKH, nameMagnesium, hint, deprecated, dryDosable, manufacturer, solutions, source, sourceDate, remark, category, product, productName, form, formLabel, recipe, mix, leadParameters, translations }

    /// One solution (or powder) of a catalog profile, values from the manufacturer.
    public struct Solution: Codable, Hashable, Sendable {
        enum CodingKeys: String, CodingKey { case name, unit, calcium, kh, magnesium, maxPer100lPerDay, startPer100lPerDay, weeklyStepPer100l,
                                             powderGramsPerUnit, statement, userMeasured }
        public var name: String
        /// `ml` or `g`.
        public var unit: DosingUnit
        /// Per unit, absolute: mg calcium, °dKH·l, mg magnesium (`nil` = none).
        public var calcium: Double?
        public var kh: Double?
        public var magnesium: Double?
        /// Manufacturer's daily maximum and start dose per 100 l, if stated.
        public var maxPer100lPerDay: Double?
        public var startPer100lPerDay: Double?
        /// Recommended weekly increase per 100 l, if the manufacturer states one (since 2026-12-02, e.g. All-For-Reef 2,5 ml).
        public var weeklyStepPer100l: Double?
        /// Grams of powder per unit, for showing the powder a dose needs (e.g. 0,16 g per ml of a solution from 160 g on 1 l). For a
        /// measuring scoop the default weight; the user's own weight (`AgentSettings.scoopWeights`) comes first.
        public var powderGramsPerUnit: Double?
        /// Manufacturer statement the values come from, in own words (with the conversion if any).
        public var statement: String?
        /// Fields measured by users instead of stated by the manufacturer (since 2026-12-06: confirmed by three users in one issue, or
        /// the maintainer's decision; the issue is the source), e.g. `["powderGramsPerUnit"]`; the apps mark these values.
        public var userMeasured: [String]?

        public init(name: String, unit: DosingUnit = .ml, calcium: Double? = nil, kh: Double? = nil, magnesium: Double? = nil,
                    maxPer100lPerDay: Double? = nil, startPer100lPerDay: Double? = nil, weeklyStepPer100l: Double? = nil,
                    powderGramsPerUnit: Double? = nil, statement: String? = nil, userMeasured: [String]? = nil) {
            self.name = name; self.unit = unit; self.calcium = calcium; self.kh = kh; self.magnesium = magnesium
            self.maxPer100lPerDay = maxPer100lPerDay; self.startPer100lPerDay = startPer100lPerDay; self.weeklyStepPer100l = weeklyStepPer100l
            self.powderGramsPerUnit = powderGramsPerUnit; self.statement = statement; self.userMeasured = userMeasured
        }

        public var effect: Effect { Effect(calcium: calcium ?? 0, magnesium: magnesium ?? 0, kh: kh ?? 0) }
        public var parameter: [Parameter] { Parameter.allCases.filter { effect[$0] > 0 } }
    }

    public var id: String
    public var name: String
    public var calcium: Double
    public var alkalinity: Double
    public var nahco3Fraction: Double
    public var magnesium: Double
    public var mgcl2Fraction: Double
    public var containerCalcium: String?
    public var containerKH: String?
    public var containerMagnesium: String?
    public var nameCalcium: String?
    public var nameKH: String?
    public var nameMagnesium: String?
    /// Preparation notes from AquaCalculator (e.g. „TM Salzloesung A“); in the catalog a note shown with every result, in
    /// several languages if needed (since 2026-12-02; a plain string is German).
    public var hint: LocalizedText?
    public var deprecated: Bool
    public var dryDosable: Bool
    /// Catalog profiles only (manufacturer statements).
    public var manufacturer: String?
    public var solutions: [Solution]?
    /// Source links, date of the statement (ISO) and remark (e.g. „Unvollständig: …“).
    public var source: String?
    public var sourceDate: String?
    public var remark: String?
    /// Catalog only: `balling` = shown with the Balling solutions instead of under the manufacturer (the classic Balling recipe).
    public var category: String?
    /// Catalog only (since 2026-11-27): profiles with the same `product` are forms of one product (e.g. liquid and powder of the
    /// same system), shown as one entry with a form switch (`DosingProducts`). `productName` names the product (otherwise `name`),
    /// `form` is the kind of form (`DosingFormKind`, otherwise derived from the units), `formLabel` a specific name of the form
    /// (e.g. „Stammlösung“) and `recipe` how the solution is prepared.
    public var product: String?
    public var productName: String?
    public var form: DosingFormKind?
    public var formLabel: String?
    public var recipe: LocalizedText?
    /// Structured recipe for „Lösung ansetzen“ (since 2026-11-28), components by position ("1", "2" …).
    public var mix: MixRecipe?
    /// Values selectable as the controlling parameter, if not all the product acts on (since 2026-12-02): All-For-Reef carries only
    /// 1,9 mg Mg per ml (label), so magnesium is only a side effect there.
    public var leadParameters: [Parameter]?
    /// Name, product name, form label and solution names in other languages (catalog, since 2026-12-02): language code → texts;
    /// German in the fields themselves (hint, recipe and mix carry their languages as `LocalizedText`). Resolved by `localized()`.
    public var translations: [String: Translation]?
    public struct Translation: Codable, Hashable, Sendable {
        public var name: String?
        public var productName: String?
        public var formLabel: String?
        /// In the order of `solutions`.
        public var solutionNames: [String]?
        /// The catalog's remark (shown as a warning with every result; since 2026-12-06, code review).
        public var remark: String?
        public init(name: String? = nil, productName: String? = nil, formLabel: String? = nil, solutionNames: [String]? = nil,
                    remark: String? = nil) {
            self.name = name; self.productName = productName; self.formLabel = formLabel; self.solutionNames = solutionNames
            self.remark = remark
        }
    }
    /// Names in the current language (missing: English, then German), without the translations.
    public func localized() -> DosingProfile {
        var d = self
        d.translations = nil
        guard Language.current != .de, let t = translations?[Language.current.rawValue] ?? translations?["en"] else { return d }
        d.name = t.name ?? name
        d.productName = t.productName ?? productName
        d.formLabel = t.formLabel ?? formLabel
        d.remark = t.remark ?? remark
        if let names = t.solutionNames, var s = d.solutions, names.count == s.count {
            for i in s.indices { s[i].name = names[i] }
            d.solutions = s
        }
        return d
    }

    /// Profile of the own catalog (values from the manufacturer), not from AquaCalculator.
    public var isCatalog: Bool { solutions != nil }

    /// Catalog profile.
    public init(id: String, name: String, manufacturer: String, solutions: [Solution], hint: LocalizedText? = nil,
                source: String? = nil, sourceDate: String? = nil, remark: String? = nil, deprecated: Bool = false) {
        self.init(id: id, name: name, calcium: 0, alkalinity: 0, magnesium: 0, hint: hint, deprecated: deprecated)
        self.manufacturer = manufacturer
        self.solutions = solutions
        self.source = source
        self.sourceDate = sourceDate
        self.remark = remark
    }

    // Catalog entries need neither the gram fields nor the flags.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        calcium = try c.decodeIfPresent(Double.self, forKey: .calcium) ?? 0
        alkalinity = try c.decodeIfPresent(Double.self, forKey: .alkalinity) ?? 0
        nahco3Fraction = try c.decodeIfPresent(Double.self, forKey: .nahco3Fraction) ?? 100
        magnesium = try c.decodeIfPresent(Double.self, forKey: .magnesium) ?? 0
        mgcl2Fraction = try c.decodeIfPresent(Double.self, forKey: .mgcl2Fraction) ?? 100
        containerCalcium = try c.decodeIfPresent(String.self, forKey: .containerCalcium)
        containerKH = try c.decodeIfPresent(String.self, forKey: .containerKH)
        containerMagnesium = try c.decodeIfPresent(String.self, forKey: .containerMagnesium)
        nameCalcium = try c.decodeIfPresent(String.self, forKey: .nameCalcium)
        nameKH = try c.decodeIfPresent(String.self, forKey: .nameKH)
        nameMagnesium = try c.decodeIfPresent(String.self, forKey: .nameMagnesium)
        hint = try c.decodeIfPresent(LocalizedText.self, forKey: .hint)
        deprecated = try c.decodeIfPresent(Bool.self, forKey: .deprecated) ?? false
        dryDosable = try c.decodeIfPresent(Bool.self, forKey: .dryDosable) ?? false
        manufacturer = try c.decodeIfPresent(String.self, forKey: .manufacturer)
        solutions = try c.decodeIfPresent([Solution].self, forKey: .solutions)
        source = try c.decodeIfPresent(String.self, forKey: .source)
        sourceDate = try c.decodeIfPresent(String.self, forKey: .sourceDate)
        remark = try c.decodeIfPresent(String.self, forKey: .remark)
        category = try c.decodeIfPresent(String.self, forKey: .category)
        product = try c.decodeIfPresent(String.self, forKey: .product)
        productName = try c.decodeIfPresent(String.self, forKey: .productName)
        form = try c.decodeIfPresent(DosingFormKind.self, forKey: .form)
        formLabel = try c.decodeIfPresent(String.self, forKey: .formLabel)
        recipe = try c.decodeIfPresent(LocalizedText.self, forKey: .recipe)
        mix = try c.decodeIfPresent(MixRecipe.self, forKey: .mix)
        leadParameters = try c.decodeIfPresent([Parameter].self, forKey: .leadParameters)
        translations = try c.decodeIfPresent([String: Translation].self, forKey: .translations)
    }

    public init(id: String, name: String, calcium: Double, alkalinity: Double, nahco3Fraction: Double = 100,
                magnesium: Double, mgcl2Fraction: Double = 100, containerCalcium: String? = nil,
                containerKH: String? = nil, containerMagnesium: String? = nil, nameCalcium: String? = nil,
                nameKH: String? = nil, nameMagnesium: String? = nil, hint: LocalizedText? = nil,
                deprecated: Bool = false, dryDosable: Bool = false) {
        self.id = id
        self.name = name
        self.calcium = calcium
        self.alkalinity = alkalinity
        self.nahco3Fraction = nahco3Fraction
        self.magnesium = magnesium
        self.mgcl2Fraction = mgcl2Fraction
        self.containerCalcium = containerCalcium
        self.containerKH = containerKH
        self.containerMagnesium = containerMagnesium
        self.nameCalcium = nameCalcium
        self.nameKH = nameKH
        self.nameMagnesium = nameMagnesium
        self.hint = hint
        self.deprecated = deprecated
        self.dryDosable = dryDosable
    }

    // MARK: Effect per ml of solution (stoichiometric, derived)

    /// mg calcium per ml.
    public var calciumPerMl: Double { calcium * Chemistry.calciumFractionCaCl2Dihydrate }
    /// meq alkalinity per ml: mixture of NaHCO₃ (1 eq/mol) and Na₂CO₃ (2 eq/mol).
    public var meqPerMl: Double {
        let a = min(max(nahco3Fraction, 0), 100) / 100
        return alkalinity * (a * Chemical.sodiumBicarbonate.sodiumMeqPerGram
                               + (1 - a) * Chemical.sodiumCarbonate.sodiumMeqPerGram) / 1000
    }
    /// °dKH·l per ml.
    public var khPerMl: Double { meqPerMl * Chemistry.dkhPerMeq }
    /// mg magnesium per ml: mixture of MgCl₂·6H₂O and MgSO₄·7H₂O.
    public var magnesiumPerMl: Double {
        let a = min(max(mgcl2Fraction, 0), 100) / 100
        return magnesium * (a * Chemistry.magnesiumFractionMgCl2Hexahydrate + (1 - a) * Chemistry.magnesiumFractionMgSO4Heptahydrate)
    }

    // MARK: Containers

    /// One solution (one container) of the profile with its effect per ml.
    public struct Component: Equatable, Sendable {
        public var containerLetter: String
        public var name: String
        public var parameter: [Parameter]
        public var dosingProduct: Product
    }

    static func letter(_ s: String?) -> String? {
        guard let t = s?.trimmingCharacters(in: .whitespaces), !t.isEmpty, t != "-" else { return nil }
        return t
    }

    /// Container with the values it holds. Empty letter with an amount present = container of calcium.
    /// Catalog profiles: one component per solution, with the manufacturer's values and daily maximum.
    public var profileComponents: [Component] {
        if let solutions {
            return solutions.enumerated().compactMap { i, l in
                let ps = l.parameter
                guard !ps.isEmpty else { return nil }
                let p = Product(id: "\(id):\(i + 1)", name: l.name, unit: l.unit, effect: l.effect,
                                maxPer100lPerDay: l.maxPer100lPerDay, weeklyStepPer100l: l.weeklyStepPer100l,
                                powderGramsPerUnit: l.powderGramsPerUnit, hint: hint?.text)
                return Component(containerLetter: String(i + 1), name: l.name, parameter: ps, dosingProduct: p)
            }
        }
        let caB = Self.letter(containerCalcium) ?? "Ca"
        var parts: [(Parameter, String, String?)] = []
        if calcium > 0 { parts.append((.calcium, caB, nameCalcium)) }
        if alkalinity > 0 { parts.append((.kh, Self.letter(containerKH) ?? (calcium > 0 ? caB : "KH"), nameKH)) }
        if magnesium > 0 { parts.append((.magnesium, Self.letter(containerMagnesium) ?? (calcium > 0 ? caB : "Mg"), nameMagnesium)) }

        var order: [String] = []
        var groups: [String: [(Parameter, String?)]] = [:]
        for (p, b, n) in parts {
            if groups[b] == nil { order.append(b) }
            groups[b, default: []].append((p, n))
        }
        return order.map { b in
            let innerContent = groups[b] ?? []
            let ps = innerContent.map(\.0)
            var w = Effect()
            if ps.contains(.calcium) { w.calcium = calciumPerMl }
            if ps.contains(.kh) { w.kh = khPerMl }
            if ps.contains(.magnesium) { w.magnesium = magnesiumPerMl }
            let partName = innerContent.compactMap { $0.1?.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty }
                ?? T("profile.solutionLetter", ["letter": b])
            let p = Product(id: "\(id):\(b)", name: partName, unit: .ml, effect: w, hint: hint?.text)
            return Component(containerLetter: b, name: partName, parameter: ps, dosingProduct: p)
        }
    }

    /// Solution that acts on `p`.
    /// Catalog profiles: the solution with the largest effect on `p` (Brightwell Reef Code A carries a little Mg besides
    /// Magnesion – the magnesium correction must use Magnesion).
    public func component(for p: Parameter) -> Component? {
        let all = profileComponents.filter { $0.parameter.contains(p) }
        return isCatalog ? all.max { $0.dosingProduct.effect[p] < $1.dosingProduct.effect[p] } : all.first
    }

    public var parameter: [Parameter] { Parameter.allCases.filter { component(for: $0) != nil && leadParameters?.contains($0) != false } }

    // MARK: Plausibility

    /// Notes on values that should be checked against the label.
    /// - Below 30 g/l calcium or magnesium salt or 20 g/l buffer salt: unusually dilute
    ///   (Balling solutions are usually 70–100 g/l, concentrates above that).
    /// - Name mentions Na₂CO₃, but pure NaHCO₃ is stored (`nahco3Fraction` 100 %): the KH effect would be
    ///   calculated too low by a factor of 1,26 (53 g Na₂CO₃ = 1 eq, 53 g NaHCO₃ = 0,63 eq).
    /// Unequal Ca and KH concentrations are no reason for a check: many systems deliberately dose the components
    /// in different amounts (see `equivalenceRatio`).
    public var checkNotes: [String] {
        var h: [String] = []
        if calcium > 0 && calcium < 30 {
            h.append(T("profile.dilutedCalcium", ["concentration": NumberFormat.de(calcium, 1)]))
        }
        if magnesium > 0 && magnesium < 30 {
            h.append(T("profile.dilutedMagnesium", ["concentration": NumberFormat.de(magnesium, 1)]))
        }
        if alkalinity > 0 && alkalinity < 20 {
            h.append(T("profile.dilutedAlkalinity", ["concentration": NumberFormat.de(alkalinity, 1)]))
        }
        let n = name.lowercased()
        if alkalinity > 0 && nahco3Fraction >= 99.9 && (n.contains("na2co3") || n.contains("na₂co₃") || n.contains("soda")) {
            h.append(T("profile.nameSaysCarbonate"))
        }
        return h
    }

    /// meq calcium per meq alkalinity when Ca and KH are in separate solutions (1 = equal amounts cancel out).
    public var equivalenceRatio: Double? {
        guard !isCatalog, let ca = component(for: .calcium), let kh = component(for: .kh), ca.containerLetter != kh.containerLetter, meqPerMl > 0 else { return nil }
        return (calcium / Chemistry.calciumChlorideDihydrate * 2) / meqPerMl
    }

    public var uncertain: Bool { !checkNotes.isEmpty }
}
