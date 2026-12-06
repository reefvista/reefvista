import Foundation

/// Water volume of a tank part (display tank, sump, chamber, refugium) computed from its dimensions.
///
/// Derivation (cuboid, derived):
/// - Inner dimensions: for outer dimensions, length and width are each reduced by 2 × wall thickness (side panes).
///   Height does not matter: the calculation uses the water level (inner water depth, measured from the inner floor),
///   so neither floor nor lid thickness enters.
/// - Baffles (across the length) shorten the usable length by 1 × wall thickness each, for inner and outer dimensions alike.
/// - Gross = length × width × water level (cm³) / 1000 = l.
/// - Net = gross × (1 − deduction / 100). The deduction is a flat estimate for what displaces water
///   (reef rock, substrate, pumps, filters). Guideline, not a measured value.
///
/// Check example (display tank):
/// 150 × 60 cm outer, acrylic 10 mm → inner 148 × 58 cm; water level 50 cm → 429,2 l gross;
/// 15 % rock → approx. 364,8 l net.
public enum TankVolume {
    public struct VolumeResult: Sendable, Equatable {
        /// Inner dimensions in cm (after subtracting walls and baffles).
        public var lengthInner: Double
        public var breadthInner: Double
        /// Volume in l.
        public var gross: Double
        public var net: Double
    }

    /// `nil` if dimensions are missing or nothing remains after subtracting the walls.
    /// - Parameters:
    ///   - partLength, breadth: in cm, measured outside or inside depending on `outerDimensions`.
    ///   - waterLevel: inner water depth in cm.
    ///   - wallThicknessMm: pane thickness in mm (for outer dimensions and baffles).
    ///   - dividers: number of baffles across the length.
    ///   - deductionPercent: flat deduction for rock/equipment, 0–95 %.
    public static func calculate(partLength: Double?, breadth: Double?, waterLevel: Double?, outerDimensions: Bool,
                               wallThicknessMm: Double?, dividers: Int?, deductionPercent: Double?) -> VolumeResult? {
        guard let l = partLength, let b = breadth, let h = waterLevel, l > 0, b > 0, h > 0 else { return nil }
        let w = max(0, wallThicknessMm ?? 0) / 10                    // mm → cm
        let n = Double(max(0, dividers ?? 0))
        let li = l - (outerDimensions ? 2 * w : 0) - n * w
        let bi = b - (outerDimensions ? 2 * w : 0)
        guard li > 0, bi > 0 else { return nil }
        let gross = li * bi * h / 1000
        let deduction = min(95, max(0, deductionPercent ?? 0))
        return VolumeResult(lengthInner: li, breadthInner: bi, gross: gross, net: gross * (1 - deduction / 100))
    }
}
