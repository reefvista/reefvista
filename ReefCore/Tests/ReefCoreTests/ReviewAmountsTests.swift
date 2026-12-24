import Foundation
import Testing
@testable import ReefCore

/// Amounts and limits from the code review of 2026-12-24.
@Suite("Amounts and limits (review December 2026)")
struct ReviewAmountsTests {
    private func inGerman<R>(_ body: () throws -> R) rethrows -> R {
        try Language.$overridden.withValue(.de) { try NumberFormat.$overriddenLocale.withValue(Locale(identifier: "de_DE")) { try body() } }
    }
    private func additive(unit: String = "ml", limit: Double? = nil, dose: Additive.Dose? = nil, table: [Additive.Row]? = nil) -> Additive {
        var a = Additive(id: "t", name: "Test", category: .trace, unit: unit)
        a.maxPer100lPerDay = limit; a.dose = dose; a.table = table
        return a
    }
    private let powder = Product(id: "s", name: "Scoops", unit: .measuringScoop, effect: Effect(magnesium: 1000), maxPer100lPerDay: 2)

    @Test func noCorrectionWhenLessThanOneStepIsLeft() throws {
        // limit 11,7 scoops for 585 l, 11 already dosed: one more scoop would be above the limit
        #expect(throws: DosingError.limitExhausted) {
            try DosingCalculator.correction(parameter: .magnesium, actual: 1200, target: 1300, volume: 585, dosingProduct: powder, currentDailyAmount: 11)
        }
        let x = try DosingCalculator.correction(parameter: .magnesium, actual: 1200, target: 1300, volume: 585, dosingProduct: powder, currentDailyAmount: 10)
        #expect(x.perDay + 10 <= 11.7)
    }

    @Test func hugeNumbersDoNotCrash() throws {
        let x = try DosingCalculator.correction(parameter: .magnesium, actual: 1200, target: 1e30, volume: 585, dosingProduct: powder)
        #expect(x.days == DosingCalculator.maxDays)
        #expect(DosingCalculator.wholeDays(.infinity) == DosingCalculator.maxDays && DosingCalculator.wholeDays(.nan) == DosingCalculator.maxDays)
        #expect(DosingCalculator.wholeDays(0) == 1 && DosingCalculator.wholeDays(2.0000000001) == 2 && DosingCalculator.wholeDays(2.1) == 3)
        let s = SaltCalculator.correction(volume: 500, actualSalinity: 30, targetSalinity: 35, salt: SaltData(calcium: 420, magnesium: 1300, kh: 8, gramsPerLiter: 38), maxPerDay: 1e-300)
        if case .addSalt(_, let days, _, _) = s.correction { #expect(days == DosingCalculator.maxDays) } else { Issue.record("salt expected") }
    }

    @Test func limitsInTextsAreNeverRoundedUp() {
        inGerman {
            #expect(DosingCalculator.limitText(14.625) == "14,6" && DosingCalculator.limitText(11.99, whole: true) == "11")
            #expect(DosingCalculator.limitText(0.375) == "0,37" && DosingCalculator.limitText(60) == "60")
            #expect(DosingCalculator.plainText(146.2) == "146,2" && DosingCalculator.plainText(0.4) == "0,4")
        }
    }

    @Test func noTargetDateWhenTheDoseIsCapped() throws {
        try inGerman {
            let p = Product(id: "w", name: "Weak", unit: .ml, effect: Effect(kh: 5), maxPer100lPerDay: 25)
            let x = try DosingCalculator.consumption(parameter: .kh, firstMeasurement: 9, lastMeasurement: 6, days: 1, previousDailyAmount: 0, volume: 58.5,
                                                     dosingProduct: p, target: 8, doseStep: 1)
            #expect(x.recommendedDailyAmount == 14)
            #expect(x.messages.contains { $0.text.contains("14,6 ml") })
            #expect(!x.messages.contains { $0.text.contains("Ziel in ca.") })
        }
    }

    @Test func tableAmountsStayWithinTheDailyLimit() {
        inGerman {
            let a = additive(limit: 1, table: [.init(when: "", per100l: 1, perCalcium: 20)])
            let g = AdditiveCalculator.guideline(a, volume: 585, values: [Additive.calciumPerDayKey: 30], doseStep: 0.1)
            #expect(g.recommended == 5.8)   // 8,8 ml by the table, 5,85 ml allowed
            #expect(g.messages.contains { $0.level == .warning && $0.text.contains("5,8 ml") })
            // only the rounding would pass the limit: no warning, but no more than the limit either
            let r = AdditiveCalculator.guideline(a, volume: 585, values: [Additive.calciumPerDayKey: 19], doseStep: 1)
            #expect(r.recommended == 5 && !r.messages.contains { $0.level == .warning })
        }
    }

    @Test func weeklyMaximumIsNoDanger() {
        let a = additive(limit: 0.75, dose: .init(start: 2, max: 5.25, interval: "week"))
        let g = AdditiveCalculator.guideline(a, volume: 50, values: [:], doseStep: 0.1)
        #expect(g.max == 2.6)
        #expect(AdditiveCalculator.check(2.6, a, volume: 50, doseStep: 0.1).isEmpty)
        #expect(!AdditiveCalculator.check(2.7, a, volume: 50, doseStep: 0.1).isEmpty)
    }

    @Test func amountBelowOneStepIsExplained() {
        inGerman {
            let a = additive(dose: .init(start: 0.5, max: 2, interval: "day"))
            let g = AdditiveCalculator.guideline(a, volume: 50, values: [:], doseStep: 1)
            #expect(g.recommended == 0 && g.messages.contains { $0.text.contains("0,25 ml") })
        }
    }

    @Test func smallBatches() {
        inGerman {
            #expect(MixRecipe.startWater(0.05) == 0.03 && MixRecipe.startWater(0.1) == 0.06 && MixRecipe.startWater(0.25) == 0.15)
            #expect(MixRecipe.startWater(1, grams: 10, liquids: 0.7) == 0.1)   // room for 0,19 l, in steps of 0,1 l
            #expect(MixRecipe.startWater(1, grams: 10, liquids: 0.95) == 0 || MixRecipe.startWater(1, liquids: 0.95) == 0)
            #expect(MixRecipe.amountText(0.14, "g") == "0,14 g" && MixRecipe.amountText(0.07, "g") == "0,07 g" && MixRecipe.amountText(7.5, "g") == "7,5 g")
            #expect(MixRecipe.amountText(147, "g") == "147 g" && MixRecipe.amountText(34.04, "g") == "34 g")
            let m = MixRecipe(parts: [.init(component: "1", name: "X", liters: 1, basis: .solution, items: [.init(name: "KH₂PO₄", amount: 1.4, unit: "g")])])
            let s = m.sheet(liters: 0.05)
            #expect(s.steps.contains { $0.picture == "water" && $0.key == "30 ml" })
            #expect(s.notes.contains { $0.contains("Feinwaage") } && !m.sheet(liters: 1).notes.contains { $0.contains("Feinwaage") })
        }
    }

    /// No room for start water: the liquids come first, the powder dissolves in them.
    @Test func powderIntoTheLiquids() {
        let m = MixRecipe(parts: [.init(component: "1", name: "X", liters: 1, basis: .solution, items: [.init(name: "NaNO₃", amount: 20), .init(name: "Vodka", amount: 900, unit: "ml")])])
        #expect(m.steps(liters: nil).map(\.picture).filter { ["water", "liquid", "powder", "dissolve"].contains($0) } == ["liquid", "powder", "dissolve"])
    }

    @Test func saltWarnings() {
        inGerman {
            let salt = SaltData(calcium: 420, magnesium: 1300, kh: 8, gramsPerLiter: 38)
            let x = SaltCalculator.correction(volume: 500, actualSalinity: 30, targetSalinity: 35, salt: salt, maxPerDay: 0)
            #expect(x.messages.first?.level == .danger)
            let f = SaltCalculator.freshWater(liters: 50, targetSalinity: 43.7, salt: salt, batchLiters: 60, freshIsTarget: false)
            #expect(f.messages.count == 2)   // batch larger than the change, and the concentrated mix
        }
    }
}
