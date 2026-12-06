import Foundation
import Testing
import ReefCore
@testable import ReefServerLib

/// Default target ranges of a new installation (since 2026-12-01 each with a source, `WaterParameter.targetDefault`).
@Suite("Default target ranges")
struct DefaultRangeTests {
    /// Density and salinity describe the same water: the density range is the salinity range at 25 °C (EOS-80).
    @Test func defaultDensityFollowsSalinity() throws {
        let salinity = try #require(WaterParameter.salinity.targetDefault), density = try #require(WaterParameter.density.targetDefault)
        let low = Density.densityKgPerLiter(salinity: salinity.min, temperature: 25)
        let high = Density.densityKgPerLiter(salinity: salinity.max, temperature: 25)
        #expect(abs(low - density.min) < 0.00005 && abs(high - density.max) < 0.00005)
    }

    /// Every fixed value with a range has one inside its default scale, so the gauge shows the target zone.
    @Test func rangesLieInsideTheirScales() throws {
        for p in WaterParameter.allCases {
            guard let r = p.targetDefault else { continue }
            let s = try #require(p.scaleDefault, "\(p)")
            #expect(s.min <= r.min && r.min < r.max && r.max <= s.max, "\(p)")
        }
    }
}
