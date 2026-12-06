import Foundation
import Testing
@testable import ReefCore

/// Calculation findings of the code review of 2026-11-30 (invented values).
@Suite("Code review fixes")
struct ReviewFixTests {
    /// A portion larger than the daily maximum is named as a danger (31).
    @Test func portionAboveTheDailyMaximumIsNamed() {
        Language.$overridden.withValue(.de) {
            var a = Additive(id: "p", name: "P", category: .raise, unit: "ml")
            a.effects = ["nitrate": 1000]; a.maxPer100lPerDay = 0.5; a.portion = 1
            let r = AdditiveCalculator.correction(a, key: "nitrate", actual: 1, target: 25, volume: 100)
            #expect(r.messages.contains { $0.level == .danger })
        }
    }

    /// Steps of the dose grow with a weaker own solution (36).
    @Test func weakerSolutionScalesTheSteps() {
        var base = Additive(id: "base", name: "Base", category: .carbon, unit: "ml")
        base.effects = ["nitrate": -100]
        base.dose = .init(start: 1, max: 4, interval: "day", step: .init(per100l: 0.5, everyDays: 7))
        var own = Additive(id: "own-x", name: "X", category: .own, unit: "ml")
        own.basedOn = "base"
        own.mix = MixRecipe(parts: [.init(component: "1", name: LocalizedText(["de": "X"]), liters: 1, basis: .solution,
                                          items: [.init(name: LocalizedText(["de": "A"]), amount: 1500, unit: "ml")])])
        let r = own.resolved(in: [base])
        let fit = own.mix!.fitFactor
        #expect(fit < 1)
        #expect(abs((r.dose?.step?.per100l ?? 0) - 0.5 / fit) < 1e-9)
    }

    /// Old salt JSON: a missing value stays empty, not 0 (34).
    @Test func oldSaltJSONKeepsMissingValuesEmpty() throws {
        let s = try JSONDecoder().decode(SaltProfile.self, from: Data(#"{"id":"x","name":"X","calcium":420,"gramsPerLiter":36}"#.utf8))
        #expect(s.measured?.calcium == 420 && s.measured?.magnesium == nil && s.measured?.kh == nil)
    }

    /// An empty table row and a recipe with 0 l do not crash or give infinite amounts (38).
    @Test func emptyRowsAndZeroLiters() {
        let t = ReadingTable(unit: "ml", rows: [[], [0.1, 10], [0.2, 20]])
        #expect(t.nearestRow(to: 0.18) == 2)
        let m = MixRecipe(parts: [.init(component: "1", name: LocalizedText(["de": "Null"]), liters: 0, basis: .solution,
                                        items: [.init(name: LocalizedText(["de": "Salz"]), amount: 100)]),
                                  .init(component: "2", name: LocalizedText(["de": "Eins"]), liters: 1, basis: .solution,
                                        items: [.init(name: LocalizedText(["de": "Salz"]), amount: 100)])])
        let sheet = m.sheet(liters: nil)
        #expect(sheet.parts.count == 1 && sheet.parts[0].lines.allSatisfy { !$0.contains("inf") && !$0.contains("∞") })
    }
}

/// The purity of the chemicals applies to the own Balling solutions too (decision 2026-11-30, code review 33).
@Suite("Balling purity")
struct BallingPurityTests {
    @Test func purityLowersTheEffect() {
        var e = AgentSettings(); e.purityPercent = 90
        for a in [DosingAgent.ballingA, .ballingB, .ballingC] {
            let pure = a.dosingProduct(AgentSettings()).effect, less = a.dosingProduct(e).effect
            for p in Parameter.allCases where pure[p] > 0 { #expect(abs(less[p] - pure[p] * 0.9) < 1e-9) }
        }
    }
}

/// Target warnings from the user's target range; defaults of the daily limits (decision 2026-11-30, code review 37).
@Suite("Target warnings and limits")
struct TargetWarningTests {
    @Test func warnsAboveTheTargetRange() throws {
        Language.$overridden.withValue(.de) {
            #expect(DosingCalculator.targetWarnings(.calcium, target: 460, targetMax: 450).first?.level == .warning)
            #expect(DosingCalculator.targetWarnings(.calcium, target: 440, targetMax: 450).isEmpty)
            #expect(DosingCalculator.targetWarnings(.kh, target: 12, targetMax: nil).isEmpty)
            #expect(DosingCalculator.targetWarnings(.magnesium, target: 1650, targetMax: 1350).first?.level == .danger)
        }
        #expect(DailyLimits.standard == DailyLimits(calcium: 20, magnesium: 40, kh: 1.5))
    }
}
