import Foundation

/// The three regulated water values.
public enum Parameter: String, CaseIterable, Codable, CodingKeyRepresentable, Sendable, Identifiable {
    case calcium, magnesium, kh
    public var id: String { rawValue }
    public var name: String {
        switch self {
        case .calcium: T("parameter.calcium")
        case .magnesium: T("parameter.magnesium")
        case .kh: "KH"
        }
    }
    public var unit: String { self == .kh ? "°dKH" : "mg/l" }
    /// Decimal places for display.
    public var decimals: Int { self == .kh ? 1 : 0 }
}

/// Amount introduced per dosing unit, absolute (not per liter of tank):
/// calcium and magnesium in mg, KH in °dKH·l (°dKH by which 1 liter of water would rise).
/// Divided by the tank volume this gives the rise in the tank.
public struct Effect: Equatable, Codable, Sendable {
    public var calcium: Double
    public var magnesium: Double
    public var kh: Double

    public init(calcium: Double = 0, magnesium: Double = 0, kh: Double = 0) {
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

    public static func * (w: Effect, f: Double) -> Effect {
        Effect(calcium: w.calcium * f, magnesium: w.magnesium * f, kh: w.kh * f)
    }
}

public enum DosingUnit: String, Codable, Sendable {
    case ml, g, measuringScoop, drops
    public var symbol: String {
        switch self {
        case .ml: "ml"
        case .g: "g"
        case .measuringScoop: T("unit.scoops")
        case .drops: T("unit.drops")
        }
    }
    /// Dosed only in whole units (measuring scoops, since 2026-11-27): the calculator rounds amounts and states the actual rise.
    public var wholeUnits: Bool { self == .measuringScoop || self == .drops }
}

/// A dosable agent with its effect per unit and the manufacturer's daily maximum.
public struct Product: Equatable, Codable, Sendable, Identifiable {
    enum CodingKeys: String, CodingKey { case id, name, unit, effect, maxPer100lPerDay, weeklyStepPer100l, powderGramsPerUnit, gramsPerScoop, sodiumMeqPerUnit, hint }
    public var id: String
    public var name: String
    public var unit: DosingUnit
    public var effect: Effect
    /// Daily maximum per manufacturer per 100 l of tank (total, incl. ongoing dosing). `nil` = not specified.
    public var maxPer100lPerDay: Double?
    /// Recommended weekly increase per 100 l (All-For-Reef only).
    public var weeklyStepPer100l: Double?
    /// Grams of powder per unit (for displaying the powder requirement), otherwise `nil`.
    public var powderGramsPerUnit: Double?
    /// Weight of one scoop for a powder dosed by scoop, else nil: grams per day are shown only where the powder itself is dosed.
    public var scoopGrams: Double? { unit == .measuringScoop ? powderGramsPerUnit : nil }
    /// A powder dosed by scoop calculated in grams (`inGrams`): the weight of one scoop, to show the scoops as well.
    public var gramsPerScoop: Double? = nil
    /// meq alkalinity from sodium salts per unit (for the ion balance with NaCl-free salt).
    public var sodiumMeqPerUnit: Double
    public var hint: String?

    public init(id: String, name: String, unit: DosingUnit, effect: Effect,
                maxPer100lPerDay: Double? = nil, weeklyStepPer100l: Double? = nil,
                powderGramsPerUnit: Double? = nil, sodiumMeqPerUnit: Double = 0, hint: String? = nil) {
        self.id = id
        self.name = name
        self.unit = unit
        self.effect = effect
        self.maxPer100lPerDay = maxPer100lPerDay
        self.weeklyStepPer100l = weeklyStepPer100l
        self.powderGramsPerUnit = powderGramsPerUnit
        self.sodiumMeqPerUnit = sodiumMeqPerUnit
        self.hint = hint
    }

    /// Rise in the tank per unit (mg/l or °dKH).
    public func rise(_ p: Parameter, volume: Double) -> Double { effect[p] / volume }

    /// A powder dosed by scoop calculated in grams (since 2026-12-06, „Genau rechnen“ in the dosing calculator): effect per gram and
    /// limits in grams from the weight of a level scoop (derived: per scoop ÷ grams per scoop); the calculator then rounds to 0,1 g
    /// instead of whole scoops. The effect per scoop stays the manufacturer's.
    public func inGrams(scoopGrams g: Double) -> Product {
        guard unit == .measuringScoop, g > 0 else { return self }
        var p = self
        p.unit = .g
        p.effect = effect * (1 / g)
        p.maxPer100lPerDay = maxPer100lPerDay.map { $0 * g }
        p.weeklyStepPer100l = weeklyStepPer100l.map { $0 * g }
        p.sodiumMeqPerUnit = sodiumMeqPerUnit / g
        p.powderGramsPerUnit = nil
        p.gramsPerScoop = g
        return p
    }

    /// An amount of the ongoing dosing (stored unit ID such as „scoops“ or „g“) in the unit of this product: a powder dosed by scoop may
    /// be noted in scoops or in grams, whichever way the calculator works (since 2026-12-06). Grams of a scoop product without a scoop
    /// weight cannot be converted and count as 0, never as scoops.
    public func amount(_ a: Double, storedUnit: String?) -> Double {
        let u = storedUnit.map(DosingUnitWord.normalized)
        if unit == .g, u == "scoops", let g = gramsPerScoop { return a * g }
        if unit == .measuringScoop, u == "g" { return (powderGramsPerUnit ?? 0) > 0 ? a / powderGramsPerUnit! : 0 }
        return a
    }
}

/// Finished products and recipes. Every number with a source.
public enum Products {
    // Tropic Marin All-For-Reef and Bio-Magnesium are catalog products since 2026-12-02 (`Server/Data/dosing-profiles.json`; the scoop
    // weight of Bio-Magnesium powder, 9 g derived, is the catalog's `powderGramsPerUnit` since 2026-12-06).

    // MARK: Balling Part A/B (solutions)

    /// Default Part A: 73,5 g CaCl₂·2H₂O per liter. Derived: 0,5 mol/l = 1 eq/l calcium,
    /// so that equal amounts of A and B are equivalent (1 eq Ca ↔ 1 eq alkalinity, as with lime consumption).
    public static let ballingADefaultGramsPerLiter = 0.5 * Chemistry.calciumChlorideDihydrate
    /// Default Part B: 84 g NaHCO₃ per liter = 1 mol/l = 1 eq/l. Derived as for Part A;
    /// below the solubility of NaHCO₃ (approx. 96 g/l at 20 °C, CRC Handbook).
    public static let ballingBDefaultGramsPerLiter = 1.0 * Chemistry.sodiumBicarbonate

    /// Balling Part A (calcium) from CaCl₂·2H₂O, `gramsPerLiter` g per liter of solution.
    public static func ballingA(gramsPerLiter: Double = ballingADefaultGramsPerLiter, purity: Double = 1) -> Product {
        let gPerMl = gramsPerLiter / 1000 * purity
        return Product(id: "balling-a", name: T("common.ballingA"), unit: .ml,
                       effect: Chemical.calciumChlorideDihydrate.effectPerGram * gPerMl,
                       powderGramsPerUnit: gramsPerLiter / 1000)
    }

    /// Balling Part B (KH) from NaHCO₃ or Na₂CO₃, `gramsPerLiter` g per liter of solution.
    public static func ballingB(gramsPerLiter: Double = ballingBDefaultGramsPerLiter,
                                salt: Chemical = .sodiumBicarbonate, purity: Double = 1) -> Product {
        let gPerMl = gramsPerLiter / 1000 * purity
        return Product(id: "balling-b", name: T("common.ballingB"), unit: .ml,
                       effect: salt.effectPerGram * gPerMl,
                       powderGramsPerUnit: gramsPerLiter / 1000,
                       sodiumMeqPerUnit: salt.sodiumMeqPerGram * gPerMl)
    }

    /// Default Part C: 450 g magnesium mixture per liter. Taken from the Bio-Magnesium solution of Tropic Marin (450 g powder on
    /// 1 l, manufacturer statement, catalog profile `bioMgSolution`); with the mixture 2 : 1 ≈ 51 mg Mg per ml (derived), close to
    /// Randy Holmes-Farley's magnesium part 3A with about 47.000 mg/l (Reefkeeping 2006-02). Within the solubility of both salts
    /// (MgCl₂·6H₂O approx. 1.670 g/l, MgSO₄·7H₂O approx. 710 g/l at 20 °C, CRC Handbook).
    public static let ballingCDefaultGramsPerLiter = 450.0

    /// Default Part D (since 2026-12-02): 25 g NaCl-free salt per liter, H.-W. Balling's „50 g NaCl-freies Meersalz zu 2 l Lösung“
    /// (talk Sindelfingen 2002, archiv.korallenriff.de/Sindelfingen2002/ref_balling.html), dosed in the same amount as Part A to make up
    /// the other sea-salt ions next to the NaCl formed by Part A and B. Preis Aquaristik names 49 g Mineral-Salz per 2 l (leaflet).
    public static let ballingDDefaultGramsPerLiter = 25.0
    /// Preset „Maximal“ of the own Balling batch (since 2026-12-03): 95 % of the solubility at 20 °C per salt, a margin of 5 % so that
    /// nothing settles out – figure chosen by the maintainer, no source; the solubilities are those of `Chemical.maxGramsPerLiter`.
    public static let ballingMaximalShare = 0.95

    /// Balling Part C (magnesium, since 2026-11-27) from the magnesium mixture (`magnesiumMix`, ratio of the settings),
    /// `gramsPerLiter` g of mixture per liter of solution.
    public static func ballingC(gramsPerLiter: Double = ballingCDefaultGramsPerLiter, chloride: Double = magnesiumMixDefaultChloride,
                                sulfate: Double = magnesiumMixDefaultSulfate, purity: Double = 1) -> Product {
        let gPerMl = gramsPerLiter / 1000
        return Product(id: "balling-c", name: T("common.ballingC"), unit: .ml,
                       effect: magnesiumMix(chloride: chloride, sulfate: sulfate, purity: purity).effect * gPerMl,
                       powderGramsPerUnit: gPerMl)
    }

    // MARK: Pure chemicals (weighed dry, dosed dissolved in RO water)

    /// A pure chemical with purity (0…1), unit gram.
    public static func chemical(_ c: Chemical, purity: Double = 1) -> Product {
        Product(id: "chem-\(c.rawValue)", name: c.formula, unit: .g,
                effect: c.effectPerGram * purity,
                sodiumMeqPerUnit: c.sodiumMeqPerGram * purity,
                hint: T("product.dissolveBeforeDosing"))
    }

    /// Default for the magnesium mixture: MgCl₂·6H₂O : MgSO₄·7H₂O = 2 : 1 (mass).
    /// Common recommendation for classic Balling, not a manufacturer statement — hence adjustable.
    public static let magnesiumMixDefaultChloride = 2.0
    public static let magnesiumMixDefaultSulfate = 1.0

    /// Magnesium mixture of MgCl₂·6H₂O and MgSO₄·7H₂O in the mass ratio `chloride : sulfate`.
    /// Effect per gram of mixture = weighted mean of the Mg fractions. Derived.
    public static func magnesiumMix(chloride: Double = magnesiumMixDefaultChloride,
                                         sulfate: Double = magnesiumMixDefaultSulfate,
                                         purity: Double = 1) -> Product {
        let sum = max(chloride + sulfate, .ulpOfOne)
        let mg = (chloride * Chemical.magnesiumChlorideHexahydrate.effectPerGram.magnesium
                  + sulfate * Chemical.magnesiumSulfateHeptahydrate.effectPerGram.magnesium) / sum
        return Product(id: "chem-mg-mix", name: T("product.mgMixRatio"),
                       unit: .g, effect: Effect(magnesium: mg * purity),
                       hint: T("product.dissolveBeforeDosing"))
    }
}
