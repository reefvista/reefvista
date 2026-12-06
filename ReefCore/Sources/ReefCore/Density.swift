import Foundation

/// Conversion density ↔ salinity using the international equation of state
/// for seawater at atmospheric pressure (UNESCO/EOS-80).
///
/// Source: Millero, F. J. & Poisson, A. (1981): International one-atmosphere equation of state
/// of seawater. Deep-Sea Research 28A, 625–629; adopted in UNESCO Technical Papers in
/// Marine Science 36 (1981) and 44 (Fofonoff & Millard 1983).
/// Valid for 0–42 ‰ and −2 to 40 °C. The temperature is formally IPTS-68; the difference from
/// ITS-90 (factor 1,00024) is negligible for aquarium use.
/// Salinity in ‰ (practical salinity, ≈ g/kg), density in kg/m³.
public enum Density {
    /// Density of pure water (SMOW) in kg/m³ at `t` °C. Source: Millero & Poisson 1981, Eq. (1).
    public static func pureWater(temperature t: Double) -> Double {
        999.842594 + 6.793952e-2 * t - 9.095290e-3 * t * t + 1.001685e-4 * pow(t, 3)
            - 1.120083e-6 * pow(t, 4) + 6.536332e-9 * pow(t, 5)
    }

    /// Density of seawater in kg/m³ at salinity `s` (‰) and temperature `t` (°C).
    /// Source: Millero & Poisson 1981, Eq. (2) with coefficients A, B, C.
    public static func seawater(salinity s: Double, temperature t: Double) -> Double {
        let a = 8.24493e-1 - 4.0899e-3 * t + 7.6438e-5 * t * t - 8.2467e-7 * pow(t, 3) + 5.3875e-9 * pow(t, 4)
        let b = -5.72466e-3 + 1.0227e-4 * t - 1.6546e-6 * t * t
        let c = 4.8314e-4
        return pureWater(temperature: t) + a * s + b * pow(s, 1.5) + c * s * s
    }

    /// Relative density (specific gravity) ρ(S, t) / ρ_water(t_ref).
    /// Default is t_ref = t (sample and reference water at the same temperature).
    public static func relativeDensity(salinity s: Double, temperature t: Double, referenceTemperature: Double? = nil) -> Double {
        seawater(salinity: s, temperature: t) / pureWater(temperature: referenceTemperature ?? t)
    }

    /// Salinity (‰) from the density in kg/l (e.g. 1,0231) at measurement temperature `t`.
    /// Inversion by bisection; `nil` if outside 0–50 ‰.
    public static func salinity(densityKgPerLiter: Double, temperature t: Double) -> Double? {
        let target = densityKgPerLiter * 1000
        return invert { seawater(salinity: $0, temperature: t) - target }
    }

    /// Salinity (‰) from the relative density at measurement temperature `t`.
    public static func salinity(relativeDensity: Double, temperature t: Double, referenceTemperature: Double? = nil) -> Double? {
        invert { self.relativeDensity(salinity: $0, temperature: t, referenceTemperature: referenceTemperature) - relativeDensity }
    }

    /// Density in kg/l from salinity and temperature.
    public static func densityKgPerLiter(salinity s: Double, temperature t: Double) -> Double {
        seawater(salinity: s, temperature: t) / 1000
    }

    /// Root of a function monotonically increasing in S on 0…50 ‰ (bisection, 60 steps).
    static func invert(_ f: (Double) -> Double) -> Double? {
        var lo = 0.0, hi = 50.0
        guard f(lo) <= 0, f(hi) >= 0 else { return nil }
        for _ in 0..<60 {
            let mid = (lo + hi) / 2
            if f(mid) < 0 { lo = mid } else { hi = mid }
        }
        return (lo + hi) / 2
    }
}
