import Foundation

/// Presets of the own Balling batch (since 2026-12-03, „Vorlage“ in the dosing calculator).
public enum BallingPreset: String, Codable, Sendable, CaseIterable, Identifiable {
    case original, maximal
    public var id: String { rawValue }
    public var label: String { self == .original ? T("balling.presetOriginal") : T("balling.presetMaximal") }
    public var hint: String { self == .original ? T("balling.presetOriginalHint") : T("balling.presetMaximalHint", ["percent": NumberFormat.de(Products.ballingMaximalShare * 100, 0)]) }
}

/// Adjustable quantities from which the products are built (defaults with sources in `Products`).
public struct AgentSettings: Equatable, Codable, Sendable {
    enum CodingKeys: String, CodingKey { case scoopWeights, weighedForms, ballingAGramsPerLiter, ballingBGramsPerLiter, ballingBSalt, ballingCGramsPerLiter, ballingDGramsPerLiter, mgChloride, mgSulfate, purityPercent, batchLiters, ownAdditives, doseStepMl, chemicalSolutions }
    /// Weight of a level measuring scoop in g per product dosed by scoop (since 2026-12-06, set in the dosing calculator at the form, all
    /// devices): `scoopKey(form:component:)` → g; missing = the catalog's (`DosingProfile.Solution.powderGramsPerUnit`), if any. Only for
    /// showing the grams of a dose: the effect per scoop stays the manufacturer's. Before, one weight for Bio-Magnesium (`scoopGrams`).
    public var scoopWeights: [String: Double] = [:]
    public static func scoopKey(form: String, component: String) -> String { "\(form)/\(component)" }
    /// Forms of a powder dosed by scoop the calculator works in grams for (since 2026-12-06, „Genau rechnen“ in the dosing
    /// calculator, all devices): exact amounts to 0,1 g for weighing instead of whole scoops; needs a scoop weight.
    public var weighedForms: [String] = []
    public var ballingAGramsPerLiter: Double = Products.ballingADefaultGramsPerLiter
    public var ballingBGramsPerLiter: Double = Products.ballingBDefaultGramsPerLiter
    public var ballingBSalt: Chemical = .sodiumBicarbonate
    /// Part C: grams of magnesium mixture (ratio `mgChloride : mgSulfate`) per liter of solution.
    public var ballingCGramsPerLiter: Double = Products.ballingCDefaultGramsPerLiter
    /// Part D (since 2026-12-02): grams of NaCl-free salt per liter of solution; no effect on Ca, Mg or KH.
    public var ballingDGramsPerLiter: Double = Products.ballingDDefaultGramsPerLiter
    public var mgChloride: Double = Products.magnesiumMixDefaultChloride
    public var mgSulfate: Double = Products.magnesiumMixDefaultSulfate
    /// Changes the salt of Part B and converts its grams per liter so that Part B keeps its KH per ml (since 2026-12-03): derived from
    /// the KH per gram of both salts (`Chemical.effectPerGram`, purity left out as it applies to both), e.g. 84 g sodium bicarbonate
    /// ≙ about 53 g sodium carbonate.
    public mutating func setBallingBSalt(_ salt: Chemical) {
        ballingBGramsPerLiter = ballingBGrams(for: salt)
        ballingBSalt = salt
    }
    /// Grams per liter of `salt` that give Part B the same KH per ml as the current salt and grams.
    public func ballingBGrams(for salt: Chemical) -> Double {
        let now = ballingBSalt.effectPerGram.kh, other = salt.effectPerGram.kh
        return salt == ballingBSalt || now <= 0 || other <= 0 ? ballingBGramsPerLiter : ballingBGramsPerLiter * now / other
    }

    /// Preset of the own Balling batch the settings match (since 2026-12-03), nil = own values.
    public var ballingPreset: BallingPreset? {
        BallingPreset.allCases.first { p in var x = self; x.applyBalling(p); return x == self }
    }
    /// Fills the own Balling batch from a preset; everything else (scoop weights, purity, batches, own additives …) stays.
    /// Original: H.-W. Balling's batch (`Products.balling…Default…`) with sodium bicarbonate and Mg ratio 2 : 1.
    /// Maximal: per part `Products.ballingMaximalShare` of the solubility at 20 °C (`Chemical.maxGramsPerLiter`, for Part C both
    /// magnesium salts by the ratio chosen), rounded down to whole grams; the salt of Part B and the ratio stay; no Part D (0 g/l,
    /// „Balling-Light“: no solubility of NaCl-free salt is known, and it would have to rise with Part A).
    public mutating func applyBalling(_ preset: BallingPreset) {
        switch preset {
        case .original:
            let d = AgentSettings()
            ballingAGramsPerLiter = d.ballingAGramsPerLiter; ballingBGramsPerLiter = d.ballingBGramsPerLiter; ballingBSalt = d.ballingBSalt
            ballingCGramsPerLiter = d.ballingCGramsPerLiter; ballingDGramsPerLiter = d.ballingDGramsPerLiter
            mgChloride = d.mgChloride; mgSulfate = d.mgSulfate
        case .maximal:
            let share = Products.ballingMaximalShare
            let total = mgChloride + mgSulfate
            let chlorideShare = total > 0 ? mgChloride / total : 1
            let perGramC = Chemical.saturation([(.magnesiumChlorideHexahydrate, chlorideShare), (.magnesiumSulfateHeptahydrate, 1 - chlorideShare)])
            ballingAGramsPerLiter = (share * Chemical.calciumChlorideDihydrate.maxGramsPerLiter()).rounded(.down)
            ballingBGramsPerLiter = (share * ballingBSalt.maxGramsPerLiter()).rounded(.down)
            ballingCGramsPerLiter = (share / perGramC).rounded(.down)
            ballingDGramsPerLiter = 0
        }
    }
    /// Purity of the chemicals in percent.
    public var purityPercent: Double = 100
    /// Batch volume per container in liters for „Lösung ansetzen“ (since 2026-11-28): form ID → liters; missing = the manufacturer's.
    public var batchLiters: [String: Double] = [:]
    /// The user's own additives (since 2026-11-28, Settings → Agents): e.g. a home-made carbon source acting like a catalog additive.
    public var ownAdditives: [Additive] = []
    /// Dosing step in ml (since 2026-11-29, Settings → Agents, all devices): what the dosing pump or syringe can dose (0,1 / 0,5 / 1 ml).
    /// The calculators round ml amounts to it; g to 0,1 g, measuring scoops, drops and capsules to whole units.
    public var doseStepMl: Double = 0.1
    /// Pure nitrate and phosphate chemicals dosed as a solution (since 2026-12-02): additive ID → grams per liter of solution; missing =
    /// `Additive.defaultSolutionGramsPerLiter`.
    public var chemicalSolutions: [String: Double] = [:]
    public static let doseSteps: [Double] = [0.1, 0.5, 1]

    public init() {}

    /// Stored until 2026-12-06: the scoop weight of Bio-Magnesium powder (catalog form `bioMgPowder`, component 1).
    enum LegacyKeys: String, CodingKey { case scoopGrams }

    // Missing keys (older saved states) get the default.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let v = AgentSettings()
        scoopWeights = (try c.decodeIfPresent([String: Double].self, forKey: .scoopWeights) ?? [:]).filter { $0.value.isFinite && $0.value > 0 }
        weighedForms = try c.decodeIfPresent([String].self, forKey: .weighedForms) ?? []
        let bioMg = Self.scoopKey(form: "bioMgPowder", component: "1")
        if scoopWeights[bioMg] == nil, let g = try decoder.container(keyedBy: LegacyKeys.self).decodeIfPresent(Double.self, forKey: .scoopGrams),
           g.isFinite, g > 0, g != 9 {   // 9 g was the default, now the catalog's
            scoopWeights[bioMg] = g
        }
        ballingAGramsPerLiter = try c.decodeIfPresent(Double.self, forKey: .ballingAGramsPerLiter) ?? v.ballingAGramsPerLiter
        ballingBGramsPerLiter = try c.decodeIfPresent(Double.self, forKey: .ballingBGramsPerLiter) ?? v.ballingBGramsPerLiter
        ballingBSalt = try c.decodeIfPresent(Chemical.self, forKey: .ballingBSalt) ?? v.ballingBSalt
        ballingCGramsPerLiter = try c.decodeIfPresent(Double.self, forKey: .ballingCGramsPerLiter) ?? v.ballingCGramsPerLiter
        ballingDGramsPerLiter = try c.decodeIfPresent(Double.self, forKey: .ballingDGramsPerLiter) ?? v.ballingDGramsPerLiter
        mgChloride = try c.decodeIfPresent(Double.self, forKey: .mgChloride) ?? v.mgChloride
        mgSulfate = try c.decodeIfPresent(Double.self, forKey: .mgSulfate) ?? v.mgSulfate
        purityPercent = try c.decodeIfPresent(Double.self, forKey: .purityPercent) ?? v.purityPercent
        batchLiters = try c.decodeIfPresent([String: Double].self, forKey: .batchLiters) ?? [:]
        ownAdditives = try c.decodeIfPresent([Additive].self, forKey: .ownAdditives) ?? []
        chemicalSolutions = try c.decodeIfPresent([String: Double].self, forKey: .chemicalSolutions) ?? [:]
        doseStepMl = (try c.decodeIfPresent(Double.self, forKey: .doseStepMl)).flatMap { $0 > 0 ? $0 : nil } ?? v.doseStepMl
    }
}

/// Units of the ongoing dosing that are stored as an ID and shown in the app language (drops, scoops, capsules).
/// Other units (ml, g, free text) stay as entered.
public enum DosingUnitWord {
    public static let ids = ["drops", "scoops", "capsules"]
    /// Words in the three app languages (singular and plural) and the German words stored until 2026-11-16 → ID.
    static let words: [String: String] = [
        "tropfen": "drops", "gocce": "drops", "goccia": "drops", "drops": "drops", "drop": "drops",
        "messlöffel": "scoops", "misurini": "scoops", "misurino": "scoops", "scoops": "scoops", "scoop": "scoops",
        "kapseln": "capsules", "kapsel": "capsules", "capsule": "capsules", "capsules": "capsules",
    ]
    /// ID for a known unit word in any app language, otherwise the text unchanged.
    public static func normalized(_ unit: String) -> String {
        words[unit.trimmingCharacters(in: .whitespaces).lowercased()] ?? unit
    }
    /// Dosed only in whole units (drops, scoops, capsules; since 2026-11-27): amounts without decimals.
    public static func isWhole(_ unit: String) -> Bool { ids.contains(normalized(unit)) }
}

/// Agents the calculator builds itself: the own Balling solutions and the pure chemicals. Products of manufacturers live in the
/// dosing catalog (`Server/Data/dosing-profiles.json`; All-For-Reef and Bio-Magnesium since 2026-12-02).
public enum DosingAgent: String, CaseIterable, Codable, Sendable, Identifiable {
    case ballingA, ballingB, ballingC
    case caCl2, nahco3, na2co3, mgCl2, mgSO4, mgMix

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .ballingA: T("common.ballingA")
        case .ballingB: T("common.ballingB")
        case .ballingC: T("common.ballingC")
        // pure chemicals with name and formula (since 2026-12-02, before only the formula)
        case .caCl2: Chemical.calciumChlorideDihydrate.name
        case .nahco3: Chemical.sodiumBicarbonate.name
        case .na2co3: Chemical.sodiumCarbonate.name
        case .mgCl2: Chemical.magnesiumChlorideHexahydrate.name
        case .mgSO4: Chemical.magnesiumSulfateHeptahydrate.name
        case .mgMix: T("agent.mgMix")
        }
    }

    public var groupName: String {
        switch self {
        case .ballingA, .ballingB, .ballingC: T("agent.ballingSolutions")
        default: T("agent.pureChemicals")
        }
    }

    public func dosingProduct(_ e: AgentSettings = AgentSettings()) -> Product {
        let r = e.purityPercent / 100
        var p: Product = switch self {
        // the own Balling solutions are made from the same chemicals: their purity applies too (decision 2026-11-30, code review 33)
        case .ballingA: Products.ballingA(gramsPerLiter: e.ballingAGramsPerLiter, purity: r)
        case .ballingB: Products.ballingB(gramsPerLiter: e.ballingBGramsPerLiter, salt: e.ballingBSalt, purity: r)
        case .ballingC: Products.ballingC(gramsPerLiter: e.ballingCGramsPerLiter, chloride: e.mgChloride, sulfate: e.mgSulfate, purity: r)
        case .caCl2: Products.chemical(.calciumChlorideDihydrate, purity: r)
        case .nahco3: Products.chemical(.sodiumBicarbonate, purity: r)
        case .na2co3: Products.chemical(.sodiumCarbonate, purity: r)
        case .mgCl2: Products.chemical(.magnesiumChlorideHexahydrate, purity: r)
        case .mgSO4: Products.chemical(.magnesiumSulfateHeptahydrate, purity: r)
        case .mgMix: Products.magnesiumMix(chloride: e.mgChloride, sulfate: e.mgSulfate, purity: r)
        }
        p.id = rawValue
        p.name = name
        return p
    }

    /// Values selectable as the controlling parameter.
    public var parameter: [Parameter] {
        let w = dosingProduct().effect
        return Parameter.allCases.filter { w[$0] > 0 }
    }
}

extension DosingError {
    /// Message for the UI.
    public var text: String {
        switch self {
        case .volumeInvalid: T("dosing.checkTankVolume")
        case .productHasNoEffect(let p): T("dosing.noEffectOn", ["parameter": p.name])
        case .daysInvalid: T("dosing.enterDays")
        case .limitExhausted: T("dosing.limitExhausted")
        case .limitInvalid(let p): T("dosing.limitInvalid", ["parameter": p.name])
        }
    }
}
