import Foundation

/// Kind of form in which a product is dosed (since 2026-11-27): what goes into the tank, not how it is sold.
/// Tropic Marin describes All-For-Reef powder only as a solution to prepare (no direct dosing, no effect per gram), so its form is
/// „solution from powder“.
public enum DosingFormKind: String, Codable, Sendable, CaseIterable {
    /// Finished solution of the manufacturer, dosed in ml.
    case solution
    /// Solution prepared from powder (recipe of the manufacturer or own grams per liter), dosed in ml.
    case powderMixed
    /// Powder dosed as such (weighed or by measuring spoon; usually dissolved in a little water right before dosing).
    case powderDirect

    public var label: String {
        switch self {
        case .solution: T("form.solution")
        case .powderMixed: T("form.powderMixed")
        case .powderDirect: T("form.powderDirect")
        }
    }
}

/// One component of a product (e.g. Part A, ICP Xtra B; a combined product like All-For-Reef has exactly one).
public struct DosingComponentInfo: Codable, Hashable, Sendable, Identifiable {
    /// Stable within the product across its forms (position "1", "2" … or a letter), referenced by the ongoing dosing.
    public var id: String
    public var name: String
    public var unit: DosingUnit
    /// Values the component raises (empty: no effect on Ca/KH/Mg, e.g. NaCl-free salt – still loggable).
    public var parameter: [Parameter]
    /// Dosed by measuring scoop (since 2026-12-06): weight of a level scoop in g – the user's (`AgentSettings.scoopWeights`) or the
    /// catalog's – and the catalog's alone; nil where unknown.
    public var scoopGrams: Double? = nil
    public var scoopGramsDefault: Double? = nil
    /// The catalog's scoop weight was measured by users, not stated by the manufacturer (`Solution.userMeasured`, since 2026-12-06).
    public var scoopGramsByUsers: Bool? = nil
    /// The calculator works in grams for this component (`AgentSettings.weighedForms` and a scoop weight known, since 2026-12-06).
    public var weighed: Bool? = nil
}

/// One form of a product with its components and the agent the calculator uses per value.
public struct DosingFormInfo: Codable, Hashable, Sendable, Identifiable {
    /// Agent ID of the form (built-in agent, profile ID) or a form of its own (`balling`).
    public var id: String
    public var kind: DosingFormKind
    /// Name of the form in the app language, or the catalog's own name (e.g. „Stammlösung“).
    public var label: String
    /// How the solution is prepared (from the manufacturer or the own statement), if known.
    public var recipe: String?
    /// The form has own values the calculator shows as fields: the recipe of the own Balling batch or a chemical solution, or the
    /// weight of a measuring scoop (`DosingComponentInfo.scoopGrams`).
    public var ownRecipe: Bool
    /// Agent ID of the calculator per value (`Parameter.rawValue`).
    public var agents: [String: String]
    public var components: [DosingComponentInfo]
    /// How to prepare the solution for „Lösung ansetzen“ (since 2026-11-28), if known.
    public var mix: MixRecipe? = nil
    /// Additive beyond Ca/KH/Mg (since 2026-11-28): the calculator works with its effects and guideline instead of `agents`.
    public var additive: Additive? = nil
    /// Presets of an own recipe (since 2026-12-03, own Balling batch: Original, Maximal) with the values they set, and the one the
    /// settings match (nil = own values).
    public var presets: [RecipePreset]? = nil
    public var preset: BallingPreset? = nil
    /// Own Balling: grams per liter of each salt for Part B with the same strength (since 2026-12-03), so the web app converts the field
    /// when the salt changes; keyed by `Chemical.rawValue`.
    public var ballingBEquivalents: [String: Double]? = nil
    /// Note for the tank of the request (since 2026-12-03): water change for Balling without NaCl-free salt
    /// (`DosingProducts.withWaterChangeAdvice`); nil where it does not apply or the tank is unknown.
    public var advice: Message? = nil
}

/// A preset of an own recipe (since 2026-12-03, own Balling batch) with the values it sets, so the web app can apply it.
public struct RecipePreset: Codable, Hashable, Sendable, Identifiable {
    public var id: BallingPreset
    public var label: String
    public var hint: String
    public var ballingAGramsPerLiter, ballingBGramsPerLiter, ballingCGramsPerLiter, ballingDGramsPerLiter, mgChloride, mgSulfate: Double
    public var ballingBSalt: Chemical
    public init(_ e: AgentSettings, _ preset: BallingPreset) {
        var x = e
        x.applyBalling(preset)
        id = preset; label = preset.label; hint = preset.hint
        ballingAGramsPerLiter = x.ballingAGramsPerLiter; ballingBGramsPerLiter = x.ballingBGramsPerLiter; ballingCGramsPerLiter = x.ballingCGramsPerLiter
        ballingDGramsPerLiter = x.ballingDGramsPerLiter; mgChloride = x.mgChloride; mgSulfate = x.mgSulfate; ballingBSalt = x.ballingBSalt
    }
}

/// A product with its forms (since 2026-11-27): one entry per product in the selection, the form chosen after.
public struct DosingProductInfo: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    /// Group in the selection (pure chemicals, Balling solutions, manufacturer, AquaCalculator profiles).
    public var group: String
    /// One component acting on several values (e.g. All-For-Reef: Ca, KH and Mg in one solution).
    public var combi: Bool
    public var forms: [DosingFormInfo]
    /// Remark and source of a catalog product (manufacturer statements), if any.
    public var source: String?
    /// Category for the selection „by category“ (since 2026-11-28): name in the app language and its position
    /// (Ca/KH/Mg, pure chemicals, raise nitrate/phosphate, bind phosphate, carbon, trace elements, adsorbers, own, AquaCalculator).
    public var category: String = ""
    public var categoryRank: Int = 0
    /// A product of the dosing catalog (since 2026-12-02): it can be deleted and restored; nil for all others.
    public var catalog: Bool?
}

/// Positions of the categories in the selection „by category“.
public enum ProductCategory {
    /// Pure chemicals have no category of their own (since 2026-12-02): Ca/KH/Mg salts count to Ca/KH/Mg, nitrate and phosphate
    /// salts to their additive category.
    public static let caKhMg = 0, own = 7, aquaCalculator = 8
    /// Additive categories after Ca/KH/Mg.
    public static func rank(_ c: Additive.Category) -> Int { 2 + (Additive.Category.allCases.firstIndex(of: c) ?? 0) }
    public static var caKhMgName: String { T("category.caKhMg") }
}

/// Builds the products from the built-in agents and the dosing profiles (shared by the server and the Mac app).
public enum DosingProducts {
    /// Product IDs of the former built-in Tropic Marin agents (catalog products since 2026-12-02), for old ongoing dosings.
    public static let allForReef = "tropic-marin-all-for-reef"
    public static let bioMagnesium = "tropic-marin-bio-magnesium"
    public static let balling = "balling-classic"
    static let chemicals: [DosingAgent] = [.caCl2, .nahco3, .na2co3, .mgCl2, .mgSO4, .mgMix]

    /// Product, form and component of an agent ID from the time before products (ongoing dosing up to 2026-11-27).
    public static func legacy(agentId: String) -> (product: String, form: String, component: String)? {
        // former built-in agents, now catalog profiles with the same IDs
        if agentId == "afrSolution" || agentId == "afrPowder" { return (allForReef, agentId, "1") }
        if agentId == "bioMgPowder" || agentId == "bioMgSolution" { return (bioMagnesium, agentId, "1") }
        switch DosingAgent(rawValue: agentId) {
        case .ballingA: return (balling, "balling", "a")
        case .ballingB: return (balling, "balling", "b")
        case .ballingC: return (balling, "balling", "c")
        case .some(let m): return ("chem-\(m.rawValue)", m.rawValue, "1")
        case nil: return nil
        }
    }

    /// All products in the order of the selection „by manufacturer“: pure chemicals, Balling solutions, manufacturers alphabetically
    /// (built-in Tropic Marin products first within Tropic Marin, additives after the Ca/KH/Mg products), own additives, AquaCalculator
    /// profiles last. Each product also carries its category for the selection „by category“. `group` names the group of a dosing profile.
    public static func all(settings e: AgentSettings, profiles: [DosingProfile], additives: [Additive] = [],
                           group: (DosingProfile) -> String) -> [DosingProductInfo] {
        let usable = profiles.filter { !$0.parameter.isEmpty }
        let byName: (DosingProfile, DosingProfile) -> Bool = { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        let chem = chemicals.map(chemical)
        var ballingGroup = [ballingProduct(e)]
        var byManufacturer: [String: [DosingProductInfo]] = [:]
        // Catalog: profiles with the same `product` become one product (order of the first profile by name)
        var seen = Set<String>()
        for d in usable.filter(\.isCatalog).sorted(by: byName) {
            let key = d.product ?? d.id
            guard !seen.contains(key) else { continue }
            seen.insert(key)
            let members = usable.filter { $0.isCatalog && ($0.product ?? $0.id) == key }
            let p = catalogProduct(key, members, e, group: group(d))
            if d.category == "balling" { ballingGroup.append(p) } else { byManufacturer[p.group, default: []].append(p) }
        }
        let imported = usable.filter { !$0.isCatalog }.map { d in
            let comps = d.profileComponents.map { DosingComponentInfo(id: $0.containerLetter, name: $0.name, unit: $0.dosingProduct.unit, parameter: $0.parameter) }
            let form = DosingFormInfo(id: d.id, kind: .solution, label: DosingFormKind.solution.label, recipe: d.hint?.text, ownRecipe: false,
                                      agents: agents(d.parameter, d.id), components: comps)
            return DosingProductInfo(id: d.id, name: d.name, group: group(d), combi: isCombi(comps), forms: [form])
        }
        // Additives by manufacturer too (since 2026-11-28): pure chemicals to the chemicals (by category in their effect's category), the others into their manufacturer's group
        // after its Ca/KH/Mg products; own additives before the imported AquaCalculator profiles, which stay last.
        func ranked(_ p: DosingProductInfo, _ rank: Int, _ name: String) -> DosingProductInfo { var p = p; p.categoryRank = rank; p.category = name; return p }
        var chemicals = chem.map { ranked($0, ProductCategory.caKhMg, ProductCategory.caKhMgName) }
        let chemGroup = DosingAgent.caCl2.groupName
        for g in byManufacturer.keys { byManufacturer[g] = byManufacturer[g]!.map { ranked($0, ProductCategory.caKhMg, ProductCategory.caKhMgName) } }
        ballingGroup = ballingGroup.map { ranked($0, ProductCategory.caKhMg, ProductCategory.caKhMgName) }
        var own: [DosingProductInfo] = []
        for (a, p) in additiveProducts(additives, own: e.ownAdditives, settings: e) {
            if a.category == .own {
                // own additive with a manufacturer of its own (e.g. „ReefVista“): a product of that manufacturer, also by category in the
                // category of the additive it acts like (since 2026-11-29); otherwise „Eigene Mittel“
                if let m = a.manufacturer?.trimmingCharacters(in: .whitespaces), !m.isEmpty {
                    var q = p; q.group = m
                    let c = a.basedOn.flatMap { b in additives.first { $0.id == b }?.category } ?? .own
                    byManufacturer[m, default: []].append(ranked(q, ProductCategory.rank(c), c.groupName))
                } else { own.append(ranked(p, ProductCategory.own, a.category.groupName)) }
                continue
            }
            if a.isPureChemical {
                var q = p; q.group = chemGroup
                chemicals.append(ranked(q, ProductCategory.rank(a.category), a.category.groupName)); continue
            }
            var q = p
            q.group = a.manufacturer.flatMap { $0.isEmpty ? nil : $0 } ?? a.category.groupName
            byManufacturer[q.group, default: []].append(ranked(q, ProductCategory.rank(a.category), a.category.groupName))
        }
        let groups = byManufacturer.keys.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        let importedRanked = imported.map { ranked($0, ProductCategory.aquaCalculator, $0.group) }
        return chemicals + ballingGroup + groups.flatMap { byManufacturer[$0] ?? [] } + own + importedRanked
    }

    /// Additives as products (since 2026-11-28): one form each, by name; own additives last, resolved against the catalog. Pure nitrate
    /// and phosphate chemicals also as „Lösung aus Pulver“ with the concentration of the settings (since 2026-12-02, first form).
    static func additiveProducts(_ catalog: [Additive], own: [Additive], settings e: AgentSettings = AgentSettings()) -> [(Additive, DosingProductInfo)] {
        let all = catalog.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending } + own.map { $0.localized().resolved(in: catalog) }
        return Additive.Category.allCases.flatMap { c in
            all.filter { $0.category == c }.map { a in
                let unit: DosingUnit = a.unit == "g" ? .g : a.unit == "drops" ? .drops : .ml
                let comp = DosingComponentInfo(id: "1", name: a.displayName, unit: unit, parameter: [])
                let form = DosingFormInfo(id: a.id, kind: a.unit == "g" && c != .adsorber ? .powderDirect : .solution,
                                          label: c == .adsorber ? T("additive.formAdsorber") : (a.unit == "g" ? DosingFormKind.powderDirect.label : DosingFormKind.solution.label),
                                          recipe: a.hint, ownRecipe: c == .own, agents: [:], components: [comp],
                                          mix: (a.mix?.parts.contains { !$0.items.isEmpty } ?? false) ? a.mix : nil, additive: a)
                var forms = [form]
                if let g = a.defaultSolutionGramsPerLiter {
                    let s = a.solution(gramsPerLiter: e.chemicalSolutions[a.id].flatMap { $0 > 0 ? $0 : nil } ?? g)
                    forms.insert(DosingFormInfo(id: s.id, kind: .powderMixed, label: DosingFormKind.powderMixed.label, recipe: s.hint, ownRecipe: true,
                                                agents: [:], components: [DosingComponentInfo(id: "1", name: a.displayName, unit: .ml, parameter: [])],
                                                mix: s.mix, additive: s), at: 0)
                }
                var p = DosingProductInfo(id: "additive-" + a.id, name: a.displayName, group: c.groupName, combi: false, forms: forms, source: a.source)
                // catalog additives can be deleted and restored (since 2026-12-02), pure chemicals not (basic material, like CaCl₂)
                if c != .own, !a.isPureChemical { p.catalog = true }
                return (a, p)
            }
        }
    }

    static func agents(_ ps: [Parameter], _ id: String) -> [String: String] {
        Dictionary(uniqueKeysWithValues: ps.map { ($0.rawValue, id) })
    }
    static func isCombi(_ comps: [DosingComponentInfo]) -> Bool { comps.count == 1 && comps[0].parameter.count > 1 }

    static func chemical(_ m: DosingAgent) -> DosingProductInfo {
        let p = m.dosingProduct()
        let comp = DosingComponentInfo(id: "1", name: m.name, unit: p.unit, parameter: m.parameter)
        let form = DosingFormInfo(id: m.rawValue, kind: .powderDirect, label: DosingFormKind.powderDirect.label, recipe: nil, ownRecipe: false,
                                  agents: agents(m.parameter, m.rawValue), components: [comp])
        return DosingProductInfo(id: "chem-\(m.rawValue)", name: m.name, group: m.groupName, combi: false, forms: [form])
    }

    /// Form of the own Balling recipe without NaCl-free salt (since 2026-12-03, like Fauna Marin's Balling Light): A, B, C as powder, each
    /// part dosed by its own consumption, the water change makes up the other sea-salt ions. (A form „solutions A, B, C“ existed for an hour
    /// and was dropped: it calculated exactly like the A–D solutions; the A–D form now notes that Part D can be left out.)
    public static let ballingPowder = "ballingPowder"

    /// Own Balling recipe, two forms: solutions A, B, C and D (NaCl-free salt, no effect, since 2026-12-02) with the grams per liter from the
    /// settings; A, B, C as powder dosed directly (calcium chloride dihydrate, the salt of Part B, the magnesium mixture of Part C).
    static func ballingProduct(_ e: AgentSettings) -> DosingProductInfo {
        let a = DosingComponentInfo(id: "a", name: T("common.ballingA"), unit: .ml, parameter: [.calcium])
        let b = DosingComponentInfo(id: "b", name: T("common.ballingB"), unit: .ml, parameter: [.kh])
        let c = DosingComponentInfo(id: "c", name: T("common.ballingC"), unit: .ml, parameter: [.magnesium])
        let d = DosingComponentInfo(id: "d", name: T("common.ballingD"), unit: .ml, parameter: [])
        // 0 g/l Part D = without NaCl-free salt („Balling-Light“, preset Maximal, since 2026-12-03): no container D, water-change note
        let withD = e.ballingDGramsPerLiter > 0
        let ratio = "\(NumberFormat.de(e.mgChloride, 1)) : \(NumberFormat.de(e.mgSulfate, 1))"
        let values = ["a": NumberFormat.de(e.ballingAGramsPerLiter, 1), "b": NumberFormat.de(e.ballingBGramsPerLiter, 1),
                      "salt": e.ballingBSalt.formula, "c": NumberFormat.de(e.ballingCGramsPerLiter, 1),
                      "d": NumberFormat.de(e.ballingDGramsPerLiter, 1), "ratio": ratio]
        let solutions = [Parameter.calcium.rawValue: DosingAgent.ballingA.rawValue, Parameter.kh.rawValue: DosingAgent.ballingB.rawValue,
                         Parameter.magnesium.rawValue: DosingAgent.ballingC.rawValue]
        // powder directly: the pure chemicals of the parts (Part B by the salt chosen, Part C the magnesium mixture of the settings' ratio)
        let saltB: DosingAgent = e.ballingBSalt == .sodiumCarbonate ? .na2co3 : .nahco3
        let powders = [Parameter.calcium.rawValue: DosingAgent.caCl2.rawValue, Parameter.kh.rawValue: saltB.rawValue,
                       Parameter.magnesium.rawValue: DosingAgent.mgMix.rawValue]
        let pa = DosingComponentInfo(id: "a", name: T("common.ballingA"), unit: .g, parameter: [.calcium])
        let pb = DosingComponentInfo(id: "b", name: T("common.ballingB"), unit: .g, parameter: [.kh])
        let pc = DosingComponentInfo(id: "c", name: T("common.ballingC"), unit: .g, parameter: [.magnesium])
        return DosingProductInfo(id: balling, name: T("product.ballingClassic"), group: DosingAgent.ballingA.groupName, combi: false, forms: [
            DosingFormInfo(id: "balling", kind: .powderMixed, label: T(withD ? "form.ballingABCD" : "form.ballingABC"),
                           recipe: T(withD ? "recipe.balling" : "recipe.ballingWithoutD", values), ownRecipe: true,
                           agents: solutions, components: withD ? [a, b, c, d] : [a, b, c], mix: ballingMix(e),
                           presets: BallingPreset.allCases.map { RecipePreset(e, $0) }, preset: e.ballingPreset,
                           ballingBEquivalents: Dictionary(uniqueKeysWithValues: [Chemical.sodiumBicarbonate, .sodiumCarbonate].map { ($0.rawValue, e.ballingBGrams(for: $0)) })),
            DosingFormInfo(id: ballingPowder, kind: .powderDirect, label: T("form.ballingPowder"),
                           recipe: T("recipe.ballingPowder", ["salt": e.ballingBSalt.formula, "ratio": ratio]), ownRecipe: true,
                           agents: powders, components: [pa, pb, pc]),
        ])
    }

    /// Weekly water change Fauna Marin advises for Balling Light, its Balling variant without NaCl-free salt: „Wir raten dazu, 10% der
    /// Bruttomenge des Aquariums pro Woche auszuwechseln.“ (Fauna Marin, „Einfacher Wechsel zum Balling Light System“, HTU 11/2024,
    /// faunamarin.de/wp-content/uploads/2024/11/FM_HTU_Wechsel_zu_Balling_Light_System_DE_NEU_041124.pdf; likewise HTU Balling Light
    /// 10/2023: „Wasserwechsel von ca 10 % pro Woche“, with regular salinity checks). Percent of the gross volume per week.
    public static let naclFreeWaterChangePercentPerWeek = 10.0

    /// Note on the water change of a tank for Balling without NaCl-free salt (since 2026-12-03): the NaCl formed by Part A and B and the
    /// missing sea-salt ions are only evened out by water changes. The app compares the share of the effective volume per week (derived:
    /// liters ÷ volume × 7 ÷ interval) with Fauna Marin's share of the gross volume; the effective volume is smaller, so a share below the
    /// advice is surely below it (warning), one above it only probably (info).
    public static func waterChangeAdvice(volume: Double, waterChangeLiters: Double, intervalDays: Double) -> Message {
        let advised = NumberFormat.de(naclFreeWaterChangePercentPerWeek, 0)
        guard let percent = weeklyWaterChangePercent(volume: volume, waterChangeLiters: waterChangeLiters, intervalDays: intervalDays) else {
            return Message(.warning, T("balling.waterChangeNone", ["advised": advised]))
        }
        let values = ["percent": NumberFormat.de(percent, 1), "advised": advised]
        return percent < naclFreeWaterChangePercentPerWeek ? Message(.warning, T("balling.waterChangeLow", values))
                                                           : Message(.info, T("balling.waterChangeOk", values))
    }

    /// Note on the A–D solutions (since 2026-12-03): Part D can be left out („Balling-Light“, without naming a manufacturer – wish of the
    /// maintainer), then the water change has to even out the table salt; with the tank's weekly share. Only information, Part D is part of this form.
    public static func partDOptionalAdvice(volume: Double, waterChangeLiters: Double, intervalDays: Double) -> Message {
        let advised = NumberFormat.de(naclFreeWaterChangePercentPerWeek, 0)
        guard let percent = weeklyWaterChangePercent(volume: volume, waterChangeLiters: waterChangeLiters, intervalDays: intervalDays) else {
            return Message(.info, T("balling.partDOptionalNone", ["advised": advised]))
        }
        return Message(.info, T("balling.partDOptional", ["percent": NumberFormat.de(percent, 1), "advised": advised]))
    }

    /// Water change per week in percent of the effective volume (derived: liters ÷ volume × 7 ÷ interval); nil without a water change.
    static func weeklyWaterChangePercent(volume: Double, waterChangeLiters: Double, intervalDays: Double) -> Double? {
        guard volume > 0, waterChangeLiters > 0, intervalDays > 0 else { return nil }
        return waterChangeLiters / volume * 100 * 7 / intervalDays
    }

    /// Water-change note of a form of the own Balling recipe for one tank: solutions with Part D – it can be left out (information);
    /// solutions without Part D (0 g/l) and the powder – compared with the advice (warning below it).
    public static func advice(form: DosingFormInfo, volume: Double, waterChangeLiters: Double, intervalDays: Double) -> Message? {
        let withD = form.components.contains { $0.id == "d" }
        switch form.id {
        case "balling" where withD: return partDOptionalAdvice(volume: volume, waterChangeLiters: waterChangeLiters, intervalDays: intervalDays)
        case "balling", ballingPowder: return waterChangeAdvice(volume: volume, waterChangeLiters: waterChangeLiters, intervalDays: intervalDays)
        default: return nil
        }
    }

    /// The products with the water-change notes of the own Balling recipe, for one tank.
    public static func withWaterChangeAdvice(_ products: [DosingProductInfo], volume: Double, waterChangeLiters: Double,
                                             intervalDays: Double) -> [DosingProductInfo] {
        products.map { p in
            guard p.id == balling else { return p }
            var p = p
            p.forms = p.forms.map { f in
                var f = f
                f.advice = advice(form: f, volume: volume, waterChangeLiters: waterChangeLiters, intervalDays: intervalDays)
                return f
            }
            return p
        }
    }

    /// Own Balling batch per 1 l of solution with the grams from the settings; Part C split into chloride and sulfate by the ratio.
    static func ballingMix(_ e: AgentSettings) -> MixRecipe {
        let total = e.mgChloride + e.mgSulfate
        let chloride = total > 0 ? e.ballingCGramsPerLiter * e.mgChloride / total : e.ballingCGramsPerLiter
        return MixRecipe(parts: [
            .init(component: "a", name: LocalizedText(["de": T("common.ballingA")]), liters: 1, basis: .solution,
                  items: [.init(name: LocalizedText(["de": Chemical.calciumChlorideDihydrate.name]), amount: e.ballingAGramsPerLiter)]),
            .init(component: "b", name: LocalizedText(["de": T("common.ballingB")]), liters: 1, basis: .solution,
                  items: [.init(name: LocalizedText(["de": e.ballingBSalt.name]), amount: e.ballingBGramsPerLiter)]),
            .init(component: "c", name: LocalizedText(["de": T("common.ballingC")]), liters: 1, basis: .solution,
                  items: [.init(name: LocalizedText(["de": Chemical.magnesiumChlorideHexahydrate.name]), amount: chloride),
                          .init(name: LocalizedText(["de": Chemical.magnesiumSulfateHeptahydrate.name]), amount: e.ballingCGramsPerLiter - chloride)]
                    .filter { $0.amount > 0 }),
            .init(component: "d", name: LocalizedText(["de": T("common.ballingD")]), liters: 1, basis: .solution,
                  items: [.init(name: LocalizedText(["de": T("common.naclFreeSalt")]), amount: e.ballingDGramsPerLiter)]),
        ].filter { $0.component != "d" || e.ballingDGramsPerLiter > 0 },
           notes: (e.ballingDGramsPerLiter > 0 ? [T("mix.ballingDLikeA"), T("mix.roomTemperature")] + [ballingDNote(e)].compactMap { $0 }
                                               : [T("mix.withoutPartD"), T("mix.roomTemperature")]).map { LocalizedText(["de": $0]) },
           warnings: solubilityWarnings(e).map { LocalizedText(["de": $0]) })
    }

    /// Note when Part D holds more NaCl-free salt than Balling's batch (since 2026-12-03): no manufacturer names a solubility, and the
    /// salts differ (some with CaCl₂ and NaHCO₃ next to sulfate, where lime or gypsum settle out). Balling and Preis Aquaristik dissolve
    /// 24.5–25 g/l (`Products.ballingDDefaultGramsPerLiter`), so above it there is only a note, no warning like Part A–C.
    static func ballingDNote(_ e: AgentSettings) -> String? {
        let balling = Products.ballingDDefaultGramsPerLiter
        guard e.ballingDGramsPerLiter > balling else { return nil }
        let g = e.ballingDGramsPerLiter
        return T("mix.ballingDAboveBalling", ["amount": NumberFormat.de(g, g == g.rounded() ? 0 : 1), "balling": NumberFormat.de(balling, 0)])
    }

    /// Warnings when a part of the own Balling recipe does not dissolve (since 2026-12-02): over the solubility at 20 °C. Storage in the
    /// cold gets only the general note `mix.roomTemperature` (decision 2026-12-02). Part D (NaCl-free salt) has no known solubility
    /// (see `ballingDNote`).
    static func solubilityWarnings(_ e: AgentSettings) -> [String] {
        let total = e.mgChloride + e.mgSulfate
        let chloride = total > 0 ? e.ballingCGramsPerLiter * e.mgChloride / total : e.ballingCGramsPerLiter
        let parts: [(String, [(Chemical, Double)])] = [
            (T("common.ballingA"), [(.calciumChlorideDihydrate, e.ballingAGramsPerLiter)]),
            (T("common.ballingB"), [(e.ballingBSalt, e.ballingBGramsPerLiter)]),
            (T("common.ballingC"), [(.magnesiumChlorideHexahydrate, chloride), (.magnesiumSulfateHeptahydrate, e.ballingCGramsPerLiter - chloride)]),
        ]
        return parts.compactMap { name, salts in
            let share = Chemical.saturation(salts)
            return share > 1 ? T("mix.overSolubility", ["part": name, "percent": NumberFormat.de(share * 100, 0)]) : nil
        }
    }

    /// A catalog product from one or more profiles (its forms): only the forms of the manufacturer, no own solutions from catalog
    /// powders (decisions 2026-11-27 and 2026-12-02).
    static func catalogProduct(_ key: String, _ members: [DosingProfile], _ e: AgentSettings, group: String) -> DosingProductInfo {
        var forms: [DosingFormInfo] = []
        for d in members {
            let sol = d.solutions ?? []
            let comps = sol.enumerated().map { i, l in
                var c = DosingComponentInfo(id: String(i + 1), name: l.name, unit: l.unit, parameter: l.parameter)
                if l.unit == .measuringScoop {   // weight of a scoop, changed in the calculator (since 2026-12-06)
                    c.scoopGramsDefault = l.powderGramsPerUnit
                    if l.powderGramsPerUnit != nil, l.userMeasured?.contains("powderGramsPerUnit") == true { c.scoopGramsByUsers = true }
                    c.scoopGrams = e.scoopWeights[AgentSettings.scoopKey(form: d.id, component: c.id)] ?? l.powderGramsPerUnit
                    if e.weighedForms.contains(d.id), (c.scoopGrams ?? 0) > 0 { c.weighed = true }
                }
                return c
            }
            let kind = d.form ?? (sol.allSatisfy { $0.unit != .ml } ? .powderDirect : .solution)
            forms.append(DosingFormInfo(id: d.id, kind: kind, label: d.formLabel ?? kind.label, recipe: d.recipe?.text,
                                        ownRecipe: comps.contains { $0.unit == .measuringScoop },
                                        agents: agents(d.parameter, d.id), components: comps, mix: d.mix))
        }
        let order: [DosingFormKind] = [.solution, .powderMixed, .powderDirect]
        forms.sort { (order.firstIndex(of: $0.kind) ?? 0) < (order.firstIndex(of: $1.kind) ?? 0) }
        let first = members[0]
        let name = first.productName ?? (members.count == 1 ? first.name : first.name.replacingOccurrences(of: #"\s*\([^)]*\)$"#, with: "", options: .regularExpression))
        var p = DosingProductInfo(id: key, name: name, group: group, combi: isCombi(forms[0].components), forms: forms, source: first.source)
        p.catalog = true
        return p
    }
}

extension DosingProducts {
    /// One amount of the ongoing dosing for `calciumPerDay`: form ID, component ID and amount per day.
    public struct DailyPart: Sendable {
        public var form: String
        public var component: String?
        public var perDay: Double
        /// Unit ID the amount is noted in („scoops“, „g“ …), so scoops and grams of the same powder both count (since 2026-12-06).
        public var unit: String?
        public init(form: String, component: String?, perDay: Double, unit: String? = nil) {
            self.form = form; self.component = component; self.perDay = perDay; self.unit = unit
        }
    }

    /// Calcium the ongoing dosing adds per day in mg/l (since 2026-11-29, for Red Sea Trace-Colors: amount per 20 mg/l calcium added);
    /// nil if nothing with calcium is dosed. Effect per unit like the dosing calculator (`AgentSelection`).
    public static func calciumPerDay(_ parts: [DailyPart], products: [DosingProductInfo], profiles: [DosingProfile],
                                     settings: AgentSettings, volume: Double) -> Double? {
        guard volume > 0 else { return nil }
        let forms = products.flatMap(\.forms)
        var total = 0.0, any = false
        for p in parts where p.perDay > 0 {
            guard let f = forms.first(where: { $0.id == p.form }), f.additive == nil, let agent = f.agents[Parameter.calcium.rawValue] else { continue }
            if let c = f.components.first(where: { $0.id == p.component }), !c.parameter.contains(.calcium) { continue }
            let profile = AgentSelection.profileId(agent).flatMap { id in profiles.first { $0.id == id } }
            guard let x = AgentSelection.dosingProduct(id: agent, parameter: .calcium, settings: settings, profile: profile), x.dosingProduct.effect.calcium > 0 else { continue }
            total += x.dosingProduct.amount(p.perDay, storedUnit: p.unit) * x.dosingProduct.effect.calcium
            any = true
        }
        return any ? total / volume : nil
    }
}
