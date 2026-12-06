import Testing
import Foundation
@testable import ReefCore

/// „Lösung ansetzen“ (since 2026-11-28). Invented recipe.
@Suite("Mix recipe")
struct MixRecipeTests {
    let recipe = MixRecipe(parts: [
        .init(component: "1", name: "Teil 1", liters: 1, basis: .solution, items: [.init(name: "Pulver X", amount: 160, scoops: 6), .init(name: "Zusatz", amount: 5, unit: "ml")]),
        .init(component: "2", name: "Teil 2", liters: 1, basis: .solution, items: [.init(name: "Pulver Y", amount: 82.5)]),
    ])

    @Test func scalesWithTheBatchVolume() {
        Language.$overridden.withValue(.de) {
            let s = recipe.scaled(liters: 5)
            #expect(s[0].lines == ["800 g Pulver X (≈ 30 Messlöffel)", "25 ml Zusatz"] && s[0].liters == 5)
            #expect(s[1].lines == ["413 g Pulver Y"])
            #expect(recipe.scaled(liters: nil)[1].lines == ["82,5 g Pulver Y"])   // manufacturer's volume
            #expect(recipe.scaled(liters: 0.5)[0].lines == ["80 g Pulver X (≈ 3 Messlöffel)", "2,5 ml Zusatz"])
            #expect(recipe.defaultLiters == 1)
        }
    }

    @Test func stepsFollowTheBasis() {
        Language.$overridden.withValue(.de) {
            let st = recipe.steps(liters: 5)
            #expect(st.map(\.picture) == ["containers", "water", "powder", "dissolve", "liquid", "fillUp", "label"])
            #expect(st[0].count == 2 && st[1].count == nil)   // the containers pictogram draws one canister per container
            #expect(st[0].key == "2 ×" && st[1].key == "3 l" && st[2].key == "800 g" && st[4].key == "25 ml" && st[5].key == "5 l")
            #expect(st[2].text == "Das Pulver nach und nach zugeben: Teil 1: 800 g Pulver X; Teil 2: 413 g Pulver Y.")
            #expect(st[4].text == "Die flüssigen Zusätze zugeben: Teil 1: 25 ml Zusatz.")
            var mixed = recipe
            mixed.parts[1].basis = .water
            mixed.parts[1].liters = 2
            let m = mixed.steps(liters: nil)
            #expect(m.contains { $0.text == "Teil 2: 2 l Osmosewasser abmessen und in den Behälter geben." && $0.picture == "measureWater" })
            #expect(m.contains { $0.text == "Teil 1: etwa 600 ml Osmosewasser in den Behälter geben." })
            #expect(m.contains { $0.text == "Teil 1: mit Osmosewasser auf 1 l auffüllen und gut mischen." && $0.picture == "fillUp" })
            #expect(!m.contains { $0.text.hasPrefix("Teil 2: mit Osmosewasser") })
        }
    }

    @Test func productsCarryRecipes() {
        let all = DosingProducts.all(settings: AgentSettings(), profiles: TestCatalog.profiles, group: { _ in "" })
        let afr = all.first { $0.id == DosingProducts.allForReef }!.forms.first { $0.kind == .powderMixed }!
        #expect(afr.mix?.parts.first?.items.first?.amount == 160)
        let balling = all.first { $0.id == DosingProducts.balling }!.forms[0].mix!
        #expect(balling.parts.map(\.component) == ["a", "b", "c", "d"])
        #expect(abs(balling.parts[2].items.map(\.amount).reduce(0, +) - Products.ballingCDefaultGramsPerLiter) < 1e-9)
    }
}

@Suite struct LiquidMixTests {
    /// Invented recipe from two liquids that make up the volume: no water, no powder, no dissolving.
    /// A liquid-only first container does not split the start water of the containers with powder (code review 2026-12-06).
    @Test func startWaterIgnoresALiquidFirstContainer() {
        let r = MixRecipe(parts: [
            .init(component: "1", name: "Teil 1", liters: 1, basis: .solution, items: [.init(name: "Zusatz", amount: 100, unit: "ml")]),
            .init(component: "2", name: "Teil 2", liters: 1, basis: .solution, items: [.init(name: "Pulver X", amount: 700)]),
            .init(component: "3", name: "Teil 3", liters: 1, basis: .solution, items: [.init(name: "Pulver Y", amount: 700)]),
        ])
        let steps = Language.$overridden.withValue(.de) { r.steps(liters: 1) }
        #expect(steps.filter { $0.picture == "water" }.count == 1)
    }

    @Test func liquidsOnlyGetNoWater() {
        let r = MixRecipe(parts: [.init(component: "1", name: "Kohlenstoff", liters: 1, basis: .solution,
                                        items: [.init(name: "Alkohol", amount: 800, unit: "ml"), .init(name: "Essig", amount: 200, unit: "ml")])])
        let steps = Language.$overridden.withValue(.de) { r.steps(liters: 5) }
        #expect(steps.map(\.picture) == ["liquid", "dissolve", "label"])
        #expect(steps[0].text.contains("4.000 ml Alkohol"))
        #expect(!steps.contains { $0.text.contains("Osmosewasser") })
    }

    /// Liquids below the volume: filled up with water, but still no start water and no powder step.
    @Test func liquidsBelowVolumeAreFilledUp() {
        let r = MixRecipe(parts: [.init(component: "1", name: "Kohlenstoff", liters: 1, basis: .solution,
                                        items: [.init(name: "Alkohol", amount: 350, unit: "ml"), .init(name: "Essig", amount: 160, unit: "ml")])])
        #expect(r.steps(liters: nil).map(\.picture) == ["liquid", "fillUp", "label"])
    }
}

/// Contents of the ingredients (since 2026-11-29): amounts converted, water as an ingredient, weaker solution when it does not fit.
@Suite struct MixContentTests {
    static func recipe(_ alcohol: Double?, _ acid: Double?) -> MixRecipe {
        MixRecipe(parts: [.init(component: "1", name: "Kohlenstoff", liters: 1, basis: .solution, items: [
            .init(name: "Alkohol", amount: 800, unit: "ml", percent: 40, actualPercent: alcohol),
            .init(name: "Essig", amount: 200, unit: "ml", percent: 20, actualPercent: acid)])])
    }

    @Test func strongerIngredientsNeedWater() {
        Language.$overridden.withValue(.de) {
            // 80 % alcohol: 400 ml, 20 % acid: 200 ml → 400 ml water to top up
            let s = Self.recipe(80, nil).sheet(liters: nil)
            #expect(s.parts[0].lines == ["400 ml Alkohol 80 %", "200 ml Essig 20 %", "400 ml Osmosewasser (zum Auffüllen)"])
            #expect(s.steps.map(\.picture) == ["liquid", "fillUp", "label"] && s.steps[1].key == "400 ml" && s.fitFactor == 1)
        }
    }

    @Test func weakerIngredientsMakeAWeakerSolution() {
        // 32 % alcohol: 1000 ml + 200 ml = 1200 ml → scaled to 1 l, solution 5/6 as strong
        let r = Self.recipe(32, nil)
        #expect(abs(r.fitFactor - 1000.0 / 1200) < 1e-9)
        let s = Language.$overridden.withValue(.de) { r.sheet(liters: nil) }
        #expect(s.notes.first?.contains("83 %") == true && s.steps.map(\.picture) == ["liquid", "dissolve", "label"])
        var base = Additive(id: "base", name: "Base", category: .carbon, unit: "ml")
        base.dose = .init(start: 2, interval: "day")
        var own = Additive(id: "own", name: "Own", category: .own, unit: "ml")
        own.basedOn = "base"; own.strength = 100; own.mix = r; own.manufacturer = "Hersteller"
        let x = Language.$overridden.withValue(.de) { own.resolved(in: [base]) }
        #expect(abs((x.dose?.start ?? 0) - 2.4) < 1e-9 && x.hint?.hasPrefix("Rezeptvorschlag") == true)
    }
}

@Suite struct MixWarningTests {
    @Test func warningsAndRecipeNotes() {
        var r = MixContentTests.recipe(nil, nil)
        r.warnings = ["ätzend"]; r.recipeNotes = ["nur beim Rezept"]; r.notes = ["immer"]
        var s = r.sheet(liters: nil)
        #expect(s.warnings == ["ätzend"] && s.notes == ["immer", "nur beim Rezept"])
        r.parts[0].items[0].actualPercent = 50
        s = r.sheet(liters: nil)
        #expect(s.notes == ["immer"])
        // round trip: old JSON without the new fields still decodes
        let old = try! JSONDecoder().decode(MixRecipe.self, from: Data(#"{"parts":[],"notes":["a"]}"#.utf8))
        #expect(old.warnings.isEmpty && old.recipeNotes.isEmpty)
    }
}

/// Solubility of the own Balling parts (since 2026-12-02): over the limit at 20 °C a clear warning; storage only as a general note.
@Suite struct BallingSolubilityTests {
    /// Start water by the powder of each container (since 2026-12-03): Balling's batch keeps about 60 %; the preset Maximal gets less
    /// where much salt goes in, one step per container, and start water plus powder never pass 90 % of the volume.
    @Test func startWaterFollowsThePowder() {
        let original = DosingProducts.ballingMix(AgentSettings()).steps(liters: nil)
        #expect(original.filter { $0.picture == "water" }.map(\.key) == ["600 ml"])
        var e = AgentSettings(); e.applyBalling(.maximal)
        let water = DosingProducts.ballingMix(e).steps(liters: nil).filter { $0.picture == "water" }
        #expect(water.map(\.key) == ["400 ml", "600 ml", "400 ml"])   // A 696 g, B 87 g, C 769 g per liter
        #expect(water[0].text.contains(T("common.ballingA")) && water[2].text.contains(T("common.ballingC")))
        for (grams, start) in [(e.ballingAGramsPerLiter, 0.4), (e.ballingBGramsPerLiter, 0.6), (e.ballingCGramsPerLiter, 0.4)] {
            #expect(MixRecipe.startWater(1, grams: grams) == start)
            #expect(start + grams * MixRecipe.powderMlPerGram / 1000 <= 0.9)
        }
        #expect(MixRecipe.startWater(5) == 3 && MixRecipe.startWater(5, grams: 2000) == 3)   // 400 g/l in 5 l: room enough for 60 %
    }

    @Test func limitsFromSolubilityAndDensity() {
        // derived limits per liter of solution at 20 °C: NaHCO₃ ≈ 92 g, CaCl₂·2H₂O ≈ 733 g, MgSO₄·7H₂O ≈ 635 g
        #expect(abs(Chemical.sodiumBicarbonate.maxGramsPerLiter() - 92) < 1)
        #expect(abs(Chemical.calciumChlorideDihydrate.maxGramsPerLiter() - 733) < 1)
        #expect(abs(Chemical.magnesiumSulfateHeptahydrate.maxGramsPerLiter() - 635) < 1)
    }

    @Test func warningsInTheBatch() {
        var e = AgentSettings()   // Balling's defaults dissolve: no warning, only the general note on storage
        let mix = DosingProducts.ballingMix(e)
        #expect(mix.warnings.isEmpty && mix.notes.map(\.text).contains(T("mix.roomTemperature")))
        e.ballingBGramsPerLiter = 120; e.ballingAGramsPerLiter = 800
        let w = DosingProducts.solubilityWarnings(e)
        #expect(w.count == 2 && w[1] == T("mix.overSolubility", ["part": T("common.ballingB"), "percent": "130"]))
        // Part C: both magnesium salts count together (600 g MgCl₂·6H₂O + 300 g MgSO₄·7H₂O ≈ 64 % + 47 %)
        e = AgentSettings(); e.ballingCGramsPerLiter = 900
        #expect(DosingProducts.solubilityWarnings(e).count == 1 && DosingProducts.ballingMix(e).warnings.count == 1)
    }

    /// Part D has no known solubility (since 2026-12-03): up to Balling's 25 g/l nothing, above a note (not a warning) naming both amounts.
    @Test func partDAboveBallingIsANote() {
        var e = AgentSettings()
        #expect(DosingProducts.ballingDNote(e) == nil)
        e.ballingDGramsPerLiter = 40
        let mix = DosingProducts.ballingMix(e)
        #expect(mix.warnings.isEmpty)
        #expect(mix.notes.last?.text == T("mix.ballingDAboveBalling", ["amount": "40", "balling": "25"]))
        e.ballingDGramsPerLiter = 27.5   // decimals only where the amount has them
        #expect(DosingProducts.ballingDNote(e)?.contains(NumberFormat.de(27.5, 1) + " g/l") == true)
    }
}
