import Foundation

/// Stoichiometric basics for Balling and pure chemicals.
///
/// All molar masses are composed from the standard atomic weights so that the
/// derivation stays traceable in the code.
/// Source of atomic weights: IUPAC, „Standard atomic weights of the elements 2021“
/// (Pure Appl. Chem. 2022), conventional values.
public enum Chemistry {
    // MARK: Atomic weights (g/mol), source: IUPAC 2021
    public static let H = 1.008
    public static let C = 12.011
    public static let O = 15.999
    public static let Na = 22.98977
    public static let Mg = 24.305
    public static let S = 32.06
    public static let Cl = 35.453
    public static let Ca = 40.078

    // MARK: Molar masses (g/mol), derived from the atomic weights
    public static let water = 2 * H + O                                  // H₂O ≈ 18,015
    public static let calciumChlorideDihydrate = Ca + 2 * Cl + 2 * water   // CaCl₂·2H₂O ≈ 147,01
    public static let sodiumBicarbonate = Na + H + C + 3 * O        // NaHCO₃ ≈ 84,01
    public static let sodiumCarbonate = 2 * Na + C + 3 * O                // Na₂CO₃ ≈ 105,99
    public static let magnesiumChlorideHexahydrate = Mg + 2 * Cl + 6 * water   // MgCl₂·6H₂O ≈ 203,30
    public static let magnesiumSulfateHeptahydrate = Mg + S + 4 * O + 7 * water // MgSO₄·7H₂O ≈ 246,47
    public static let sodiumChloride = Na + Cl                            // NaCl ≈ 58,44
    public static let calciumOxide = Ca + O                                // CaO ≈ 56,08

    /// Milliequivalents of alkalinity per °dKH and liter.
    /// Derivation: 1 °dKH ≙ 10 mg CaO per liter (DIN definition of German hardness);
    /// CaO is divalent → 10 mg / 56,077 mg/mmol × 2 = 0,3566 meq/l.
    public static let meqPerDKH = 10.0 / calciumOxide * 2.0

    /// °dKH per meq/l (reciprocal, ≈ 2,804). Derived.
    public static let dkhPerMeq = 1.0 / meqPerDKH

    /// Mass fraction of calcium in CaCl₂·2H₂O (≈ 0,2726). Derived.
    public static let calciumFractionCaCl2Dihydrate = Ca / calciumChlorideDihydrate
    /// Mass fraction of magnesium in MgCl₂·6H₂O (≈ 0,1196). Derived.
    public static let magnesiumFractionMgCl2Hexahydrate = Mg / magnesiumChlorideHexahydrate
    /// Mass fraction of magnesium in MgSO₄·7H₂O (≈ 0,0986). Derived.
    public static let magnesiumFractionMgSO4Heptahydrate = Mg / magnesiumSulfateHeptahydrate

    /// Ratio of „all other sea salt constituents“ to NaCl (mass), ≈ 0,283.
    ///
    /// Derived from the reference composition of seawater
    /// (Millero et al. 2008, Deep-Sea Research I 55: 50–72, Table 4, S = 35,16504 g/kg):
    /// Na⁺ 10,7838 g/kg → 0,46907 mol → expressed as NaCl 27,413 g;
    /// remainder = 35,16504 − 27,413 = 7,752 g → 7,752 / 27,413 ≈ 0,283.
    /// Used for the ion balance with NaCl-free salt in classic Balling:
    /// for every gram of NaCl left behind in the tank when Ca and KH are consumed, this proportion
    /// of NaCl-free salt is added so that the ion ratios are preserved.
    public static let residualSaltPerGramNaCl: Double = {
        let salinity = 35.16504
        let sodium = 10.7838
        let sodiumChlorideMass = sodium / Na * sodiumChloride
        return (salinity - sodiumChlorideMass) / sodiumChlorideMass
    }()

    /// Sodium chloride (g) left behind when the alkalinity (meq) introduced with sodium salts
    /// is consumed: every meq from NaHCO₃ or Na₂CO₃ brings 1 mmol Na⁺,
    /// which stays in the water as NaCl together with the Cl⁻ from CaCl₂/MgCl₂. Derived.
    public static func sodiumChlorideGrams(fromMeq meq: Double) -> Double {
        meq / 1000.0 * sodiumChloride
    }

    /// Recommended amount of NaCl-free salt (g) to compensate `meq` alkalinity from sodium salts. Derived.
    public static func sodiumChlorideFreeSaltGrams(fromMeq meq: Double) -> Double {
        sodiumChlorideGrams(fromMeq: meq) * residualSaltPerGramNaCl
    }
}

/// Pure chemicals for classic Balling. Contents stoichiometric from `Chemistry`.
public enum Chemical: String, CaseIterable, Codable, Sendable, Identifiable {
    case calciumChlorideDihydrate
    case sodiumBicarbonate
    case sodiumCarbonate
    case magnesiumChlorideHexahydrate
    case magnesiumSulfateHeptahydrate

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .calciumChlorideDihydrate: T("chemical.calciumChlorideDihydrate")
        case .sodiumBicarbonate: T("chemical.sodiumBicarbonate")
        case .sodiumCarbonate: T("chemical.sodiumCarbonate")
        case .magnesiumChlorideHexahydrate: T("chemical.magnesiumChlorideHexahydrate")
        case .magnesiumSulfateHeptahydrate: T("chemical.magnesiumSulfateHeptahydrate")
        }
    }

    /// The name without the formula in brackets („Natriumhydrogencarbonat“), for labels that show the formula apart (since 2026-12-03).
    public var plainName: String {
        let n = name
        guard n.hasSuffix(")"), let open = n.range(of: " (", options: .backwards) else { return n }
        return String(n[..<open.lowerBound])
    }

    public var formula: String {
        switch self {
        case .calciumChlorideDihydrate: "CaCl₂·2H₂O"
        case .sodiumBicarbonate: "NaHCO₃"
        case .sodiumCarbonate: "Na₂CO₃"
        case .magnesiumChlorideHexahydrate: "MgCl₂·6H₂O"
        case .magnesiumSulfateHeptahydrate: "MgSO₄·7H₂O"
        }
    }

    /// Effect per gram at 100 % purity. Derived (stoichiometry):
    /// - CaCl₂·2H₂O: 1000 mg × Ca fraction ≈ 272,6 mg Ca
    /// - NaHCO₃: 1 g = 11,90 mmol = 11,90 meq (monovalent) × 2,804 ≈ 33,4 °dKH·l
    /// - Na₂CO₃: 1 g = 9,435 mmol = 18,87 meq (divalent) × 2,804 ≈ 52,9 °dKH·l
    /// - MgCl₂·6H₂O: ≈ 119,6 mg Mg; MgSO₄·7H₂O: ≈ 98,6 mg Mg
    public var effectPerGram: Effect {
        switch self {
        case .calciumChlorideDihydrate:
            Effect(calcium: 1000 * Chemistry.calciumFractionCaCl2Dihydrate)
        case .sodiumBicarbonate:
            Effect(kh: sodiumMeqPerGram * Chemistry.dkhPerMeq)
        case .sodiumCarbonate:
            Effect(kh: sodiumMeqPerGram * Chemistry.dkhPerMeq)
        case .magnesiumChlorideHexahydrate:
            Effect(magnesium: 1000 * Chemistry.magnesiumFractionMgCl2Hexahydrate)
        case .magnesiumSulfateHeptahydrate:
            Effect(magnesium: 1000 * Chemistry.magnesiumFractionMgSO4Heptahydrate)
        }
    }

    /// meq alkalinity (= mmol Na⁺) per gram; 0 for salts without sodium. Derived.
    public var sodiumMeqPerGram: Double {
        switch self {
        case .sodiumBicarbonate: 1000 / Chemistry.sodiumBicarbonate
        case .sodiumCarbonate: 2 * 1000 / Chemistry.sodiumCarbonate
        default: 0
        }
    }
}

// MARK: Solubility (since 2026-12-02)

extension Chemical {
    /// Solubility in water in g of the anhydrous salt per 100 ml of water at 20 °C. Source: Wikipedia „Solubility table“
    /// (en.wikipedia.org/wiki/Solubility_table, data after the CRC Handbook), read 2026-12-02; for MgCl₂ at 20 °C the lower value of the
    /// compound page (54.3 instead of 54.6, en.wikipedia.org/wiki/Magnesium_chloride).
    var solubilityPer100ml: Double {
        switch self {
        case .calciumChlorideDihydrate: 74.5
        case .sodiumBicarbonate: 9.6
        case .sodiumCarbonate: 21.5
        case .magnesiumChlorideHexahydrate: 54.3
        case .magnesiumSulfateHeptahydrate: 35.1
        }
    }

    /// Density of the anhydrous solid in g/cm³ (Wikipedia pages of the compounds, read 2026-12-02): CaCl₂ 2.15, NaHCO₃ 2.20,
    /// Na₂CO₃ 2.54, MgCl₂ 2.32, MgSO₄ 2.66.
    var anhydrousDensity: Double {
        switch self {
        case .calciumChlorideDihydrate: 2.15
        case .sodiumBicarbonate: 2.20
        case .sodiumCarbonate: 2.54
        case .magnesiumChlorideHexahydrate: 2.32
        case .magnesiumSulfateHeptahydrate: 2.66
        }
    }

    /// Grams of the salt as weighed (with its water of crystallisation) per gram of anhydrous salt. Derived from the molar masses.
    var hydratePerAnhydrous: Double {
        switch self {
        case .calciumChlorideDihydrate: Chemistry.calciumChlorideDihydrate / (Chemistry.calciumChlorideDihydrate - 2 * Chemistry.water)
        case .magnesiumChlorideHexahydrate: Chemistry.magnesiumChlorideHexahydrate / (Chemistry.magnesiumChlorideHexahydrate - 6 * Chemistry.water)
        case .magnesiumSulfateHeptahydrate: Chemistry.magnesiumSulfateHeptahydrate / (Chemistry.magnesiumSulfateHeptahydrate - 7 * Chemistry.water)
        case .sodiumBicarbonate, .sodiumCarbonate: 1
        }
    }

    /// Most grams of the salt as weighed that dissolve in 1 l of solution at 20 °C. Derived: with s g per 100 ml of water
    /// and the dissolved salt taking the volume of its solid (S/ρ), 1 l holds W ml of water and S = W·s/100 g with W + S/ρ = 1000,
    /// so S = 1000 / (100/s + 1/ρ). Real solutions shrink when salt dissolves, so the true limit is somewhat higher: the check warns
    /// a little early, never late (e.g. NaHCO₃ at 20 °C: 92 g/l).
    public func maxGramsPerLiter() -> Double {
        Chemistry.maxGramsPerLiter(per100ml: solubilityPer100ml, density: anhydrousDensity, hydrate: hydratePerAnhydrous)
    }

    /// Solubility check of a solution with these salts per liter, as a share of the limit (1 = saturated). Salts with a common ion
    /// (MgCl₂ and MgSO₄ in Part C) dissolve less together; the shares are added as an approximation (derived).
    public static func saturation(_ grams: [(Chemical, Double)]) -> Double {
        grams.reduce(0) { $0 + max($1.1, 0) / $1.0.maxGramsPerLiter() }
    }
}

public extension Chemistry {
    /// Most grams of a salt as weighed per liter of solution from its solubility `s` (g anhydrous salt per 100 ml water), the density
    /// of the anhydrous solid and the factor salt as weighed / anhydrous salt. Derived like `Chemical.maxGramsPerLiter()`:
    /// S = 1000 / (100/s + 1/ρ) × hydrate (warns a little early, never late).
    static func maxGramsPerLiter(per100ml s: Double, density: Double, hydrate: Double = 1) -> Double {
        1000 / (100 / s + 1 / density) * hydrate
    }
}
