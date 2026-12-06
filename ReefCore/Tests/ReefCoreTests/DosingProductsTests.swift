import Testing
import Foundation
@testable import ReefCore

/// Products with forms and components (since 2026-11-27). Invented catalog values, no AquaCalculator data.
@Suite("Dosing products")
struct DosingProductsTests {
    /// Invented powder system with three components; the second has no effect (like a NaCl-free salt).
    static let powder = DosingProfile(id: "test-pulver-direkt", name: "Test – System (Pulver direkt)", manufacturer: "Test", solutions: [
        .init(name: "Teil A", unit: .g, kh: 30, maxPer100lPerDay: 6),
        .init(name: "Teil C", unit: .g),
        .init(name: "Teil B", unit: .g, calcium: 250),
    ], source: "https://example.com")
    static var liquid: DosingProfile {
        var d = DosingProfile(id: "test-fluessig", name: "Test – System (flüssig)", manufacturer: "Test", solutions: [
            .init(name: "Teil A", unit: .ml, kh: 2), .init(name: "Teil C", unit: .ml), .init(name: "Teil B", unit: .ml, calcium: 20),
        ], source: "https://example.com")
        d.product = "test-system"; d.productName = "Test – System"
        return d
    }

    func products(_ profiles: [DosingProfile], settings e: AgentSettings = AgentSettings()) -> [DosingProductInfo] {
        DosingProducts.all(settings: e, profiles: profiles, group: { $0.manufacturer ?? "?" })
    }

    @Test func builtInProducts() throws {
        let all = products(TestCatalog.profiles)
        let afr = try #require(all.first { $0.id == DosingProducts.allForReef })
        #expect(afr.combi && afr.forms.map(\.kind) == [.solution, .powderMixed])
        #expect(afr.forms[1].recipe?.contains("160") == true && afr.forms.allSatisfy { $0.components.count == 1 })
        let balling = try #require(all.first { $0.id == DosingProducts.balling })
        #expect(!balling.combi && balling.forms[0].agents == ["calcium": "ballingA", "kh": "ballingB", "magnesium": "ballingC"] && balling.forms[0].ownRecipe)
        #expect(all.first?.id == "chem-caCl2")   // pure chemicals first
    }

    @Test func profilesWithTheSameProductAreForms() throws {
        var direct = Self.powder
        direct.product = "test-system"
        let all = products([Self.liquid, direct])
        let p = try #require(all.first { $0.id == "test-system" })
        #expect(p.name == "Test – System" && all.filter { $0.group == "Test" }.count == 1)
        // finished solution, powder directly; no own solution from the powder (only the manufacturer's forms, decision 2026-11-27)
        #expect(p.forms.map(\.kind) == [.solution, .powderDirect])
        // all components are listed, also the one without effect; the calculator gets one agent per value
        #expect(p.forms[1].components.map(\.name) == ["Teil A", "Teil C", "Teil B"] && p.forms[1].components[1].parameter.isEmpty)
        #expect(p.forms[1].agents == ["calcium": "test-pulver-direkt", "kh": "test-pulver-direkt"])
    }

    /// A recipe of solutions with a powder among them (like Original Balling): only the manufacturer's form, no own solution
    /// from the powder (decision 2026-12-02).
    @Test func noOwnSolutionInMixedRecipe() throws {
        var d = DosingProfile(id: "test-rezept", name: "Test – Rezept", manufacturer: "Test", solutions: [
            .init(name: "Lösung 1", unit: .ml, calcium: 20), .init(name: "Lösung 3", unit: .ml), .init(name: "Mg-Mischung", unit: .g, magnesium: 100),
        ], source: "https://example.com")
        d.form = .powderMixed
        let p = try #require(products([d]).first { $0.id == "test-rezept" })
        #expect(p.forms.map(\.id) == ["test-rezept"])
        // the powder keeps its unit: 100 mg Mg per g
        let mg = try #require(AgentSelection.dosingProduct(id: "test-rezept", parameter: .magnesium, settings: AgentSettings(), profile: d)).dosingProduct
        #expect(mg.unit == .g && abs(mg.effect.magnesium - 100) < 1e-9)
        #expect(AgentSelection.profileId("test-rezept") == "test-rezept" && AgentSelection.profileId("nahco3") == nil)
    }

    /// Part C of the own Balling recipe: 450 g/l of the mixture 2 : 1 (mass) → about 51 mg Mg per ml (derived from the Mg fractions).
    @Test func ballingPartC() {
        let c = DosingAgent.ballingC.dosingProduct()
        let mix = Products.magnesiumMix().effect.magnesium
        #expect(c.unit == .ml && abs(c.effect.magnesium - mix * 0.45) < 1e-9 && c.effect.magnesium > 50 && c.effect.magnesium < 52)
        var e = AgentSettings(); e.ballingCGramsPerLiter = 300; e.mgChloride = 1; e.mgSulfate = 0
        let chloride = DosingAgent.ballingC.dosingProduct(e).effect.magnesium
        #expect(abs(chloride - Chemical.magnesiumChlorideHexahydrate.effectPerGram.magnesium * 0.3) < 1e-9)
    }

    /// Part D of the own Balling recipe (since 2026-12-02): NaCl-free salt without effect, 25 g/l by default (H.-W. Balling), in the
    /// batch as its own container and in the recipe text.
    @Test func ballingPartD() throws {
        var e = AgentSettings()
        #expect(e.ballingDGramsPerLiter == 25)
        e.ballingDGramsPerLiter = 30
        let f = DosingProducts.ballingProduct(e).forms[0]
        #expect(f.components.map(\.id) == ["a", "b", "c", "d"] && f.components[3].parameter.isEmpty)
        #expect(f.agents.count == 3 && f.recipe?.contains("Part D 30") == true)
        let d = try #require(f.mix?.parts.first { $0.component == "d" })
        #expect(d.items.map(\.amount) == [30] && f.mix?.notes.count == 3)   // 30 g/l is more than Balling's 25 g/l: note on Part D
        let first = try #require(f.mix?.steps(liters: nil).first)
        #expect(first.picture == "containers" && first.count == 4 && first.key == "4 ×")   // four canisters, not three
        // older saved settings without the field get the default
        let old = try JSONDecoder().decode(AgentSettings.self, from: Data(#"{"ballingCGramsPerLiter": 400}"#.utf8))
        #expect(old.ballingDGramsPerLiter == 25 && old.ballingCGramsPerLiter == 400)
    }

    /// Presets of the own Balling batch (since 2026-12-03): Original = Balling's defaults; Maximal = 95 % of the solubility at 20 °C per salt,
    /// whole grams, salt of B and Mg ratio kept, without Part D. Everything else in the agent settings stays.
    @Test func ballingPresets() throws {
        var e = AgentSettings()
        #expect(e.ballingPreset == .original)
        e.scoopWeights["x/1"] = 8; e.batchLiters["balling"] = 2
        e.applyBalling(.maximal)
        #expect(e.ballingPreset == .maximal && e.ballingDGramsPerLiter == 0 && e.scoopWeights["x/1"] == 8 && e.batchLiters["balling"] == 2)
        // derived: CaCl₂·2H₂O ≈ 733, NaHCO₃ ≈ 92 g/l; Part C 2 : 1 ≈ 1 / (2/3 ÷ 940 + 1/3 ÷ 635) ≈ 810 g/l; × 0.95, rounded down
        #expect(e.ballingAGramsPerLiter == (0.95 * Chemical.calciumChlorideDihydrate.maxGramsPerLiter()).rounded(.down))
        #expect(abs(e.ballingAGramsPerLiter - 696) <= 1 && abs(e.ballingBGramsPerLiter - 87) <= 1 && abs(e.ballingCGramsPerLiter - 770) <= 2)
        #expect(Chemical.saturation([(.magnesiumChlorideHexahydrate, e.ballingCGramsPerLiter * 2 / 3),
                                     (.magnesiumSulfateHeptahydrate, e.ballingCGramsPerLiter / 3)]) <= 0.95)
        #expect(DosingProducts.solubilityWarnings(e).isEmpty)
        // without Part D: three containers, own label and note; the form carries both presets with their values
        let f = DosingProducts.ballingProduct(e).forms[0]
        #expect(f.components.map(\.id) == ["a", "b", "c"] && f.label == T("form.ballingABC") && f.preset == .maximal)
        #expect(f.mix?.parts.map(\.component) == ["a", "b", "c"] && f.mix?.notes.first?.text == T("mix.withoutPartD"))
        #expect(f.presets?.map(\.id) == [.original, .maximal] && f.presets?[0].ballingDGramsPerLiter == 25)
        // soda for Part B is more soluble; own values match no preset; Original restores Balling's batch
        e.ballingBSalt = .sodiumCarbonate
        #expect(e.ballingPreset == nil)
        e.applyBalling(.maximal)
        #expect(abs(e.ballingBGramsPerLiter - 188) <= 1)
        e.applyBalling(.original)
        #expect(e == { var x = AgentSettings(); x.scoopWeights["x/1"] = 8; x.batchLiters["balling"] = 2; return x }())
    }

    /// Another salt for Part B keeps its strength (since 2026-12-03): the grams are converted by the KH per gram of both salts.
    @Test func ballingBSaltChangeConverts() throws {
        var e = AgentSettings()
        let kh = DosingAgent.ballingB.dosingProduct(e).effect.kh
        e.setBallingBSalt(.sodiumCarbonate)
        #expect(abs(e.ballingBGramsPerLiter - 53) < 0.1)   // 84 g NaHCO₃ ≙ 53 g Na₂CO₃ (derived: 84 × 53/84 … 106/2 ÷ 84)
        #expect(abs(DosingAgent.ballingB.dosingProduct(e).effect.kh - kh) < 1e-9)
        e.setBallingBSalt(.sodiumBicarbonate)
        #expect(abs(e.ballingBGramsPerLiter - AgentSettings().ballingBGramsPerLiter) < 1e-9 && e.ballingPreset == .original)
        let eq = try #require(DosingProducts.ballingProduct(e).forms[0].ballingBEquivalents)
        #expect(abs(eq["sodiumCarbonate"]! - 53) < 0.1 && eq["sodiumBicarbonate"] == e.ballingBGramsPerLiter)
    }

    /// Balling without NaCl-free salt (since 2026-12-03, like Fauna Marin's Balling Light): A, B, C as powder dosed directly with the pure
    /// chemicals (salt and ratio shared with the A–D solutions); the A–D solutions note that Part D can be left out.
    @Test func ballingPowderForm() throws {
        var e = AgentSettings()
        let forms = DosingProducts.ballingProduct(e).forms
        #expect(forms.map(\.id) == ["balling", DosingProducts.ballingPowder])
        let powder = forms[1]
        #expect(powder.kind == .powderDirect && powder.mix == nil && powder.components.allSatisfy { $0.unit == .g })
        #expect(powder.components.map(\.id) == ["a", "b", "c"])
        #expect(powder.agents == ["calcium": "caCl2", "kh": "nahco3", "magnesium": "mgMix"])
        e.ballingBSalt = .sodiumCarbonate
        #expect(DosingProducts.ballingProduct(e).forms[1].agents["kh"] == "na2co3")
    }

    /// Water change for Balling without NaCl-free salt (since 2026-12-03): Fauna Marin's 10 % per week; the share is liters ÷ volume × 7 ÷ interval.
    @Test func waterChangeAdviceForBallingWithoutPartD() {
        #expect(DosingProducts.naclFreeWaterChangePercentPerWeek == 10)
        // 100 l, 10 l every 7 days = 10 % per week: enough
        #expect(DosingProducts.waterChangeAdvice(volume: 100, waterChangeLiters: 10, intervalDays: 7).level == .info)
        // 300 l, 40 l every 14 days ≈ 6.7 % per week: too little
        let low = DosingProducts.waterChangeAdvice(volume: 300, waterChangeLiters: 40, intervalDays: 14)
        #expect(low == Message(.warning, T("balling.waterChangeLow", ["percent": NumberFormat.de(40.0 / 300 * 100 / 2, 1), "advised": "10"])))
        // no water change entered
        #expect(DosingProducts.waterChangeAdvice(volume: 300, waterChangeLiters: 0, intervalDays: 14).text == T("balling.waterChangeNone", ["advised": "10"]))
        // the A–D solutions only note (info) that Part D can be left out, with the tank's share; the powder warns
        let products = DosingProducts.withWaterChangeAdvice([DosingProducts.ballingProduct(AgentSettings())], volume: 300, waterChangeLiters: 40, intervalDays: 14)
        #expect(products[0].forms[0].advice == Message(.info, T("balling.partDOptional", ["percent": NumberFormat.de(40.0 / 300 * 100 / 2, 1), "advised": "10"])))
        #expect(products[0].forms[1].advice == low)
        // solutions without Part D (preset Maximal) warn like the powder
        var e = AgentSettings(); e.applyBalling(.maximal)
        let withoutD = DosingProducts.withWaterChangeAdvice([DosingProducts.ballingProduct(e)], volume: 300, waterChangeLiters: 40, intervalDays: 14)
        #expect(withoutD[0].forms[0].advice == low)
    }

    @Test func legacyAgentIds() {
        #expect(DosingProducts.legacy(agentId: "afrSolution")! == (DosingProducts.allForReef, "afrSolution", "1"))
        #expect(DosingProducts.legacy(agentId: "ballingB")! == (DosingProducts.balling, "balling", "b"))
        #expect(DosingProducts.legacy(agentId: "ballingC")! == (DosingProducts.balling, "balling", "c"))
        #expect(DosingProducts.legacy(agentId: "nahco3")! == ("chem-nahco3", "nahco3", "1"))
        #expect(DosingProducts.legacy(agentId: "some-profile") == nil)
    }
}

/// Catalog fields that let built-in products move into the catalog (since 2026-12-02). Invented values.
/// Mg ratio 1 : 0 (2026-12-06): Part C of magnesium chloride only – a valid effect and no sulfate in the batch.
@Suite("Magnesium ratio with one part 0")
struct MagnesiumRatioTests {
    @Test func chlorideOnly() {
        let both = Products.ballingC(gramsPerLiter: 450, chloride: 2, sulfate: 1)
        let chlorideOnly = Products.ballingC(gramsPerLiter: 450, chloride: 1, sulfate: 0)
        #expect(chlorideOnly.effect.magnesium.isFinite && chlorideOnly.effect.magnesium > 0)
        #expect(chlorideOnly.effect.magnesium > both.effect.magnesium)   // MgCl₂·6H₂O has more Mg per gram than MgSO₄·7H₂O
        var e = AgentSettings()
        e.mgChloride = 1; e.mgSulfate = 0
        let partC = DosingProducts.ballingMix(e).parts.first { $0.component == "c" }
        #expect(partC?.items.count == 1 && partC?.items.first?.amount == e.ballingCGramsPerLiter)
    }
}

@Suite("Catalog product fields")
struct CatalogFieldTests {
    static var combi: DosingProfile {
        var d = DosingProfile(id: "test-combi", name: "Test – Kombi", manufacturer: "Test", solutions: [
            .init(name: "Kombi", unit: .ml, calcium: 30, kh: 4, magnesium: 2, maxPer100lPerDay: 20, weeklyStepPer100l: 3,
                  powderGramsPerUnit: 0.2),
        ], source: "https://example.com")
        d.leadParameters = [.calcium, .kh]
        return d
    }
    static var scoop: DosingProfile {
        var d = DosingProfile(id: "test-scoop", name: "Test – Löffel", manufacturer: "Test", solutions: [
            .init(name: "Pulver", unit: .measuringScoop, magnesium: 800, maxPer100lPerDay: 2),
            .init(name: "Pulver B", unit: .measuringScoop, calcium: 1000, powderGramsPerUnit: 6),
        ], source: "https://example.com")
        return d
    }

    @Test func leadParametersLimitTheSelectableValues() throws {
        #expect(Self.combi.parameter == [.calcium, .kh])
        let p = try #require(DosingProducts.all(settings: AgentSettings(), profiles: [Self.combi], group: { _ in "Test" })
            .first { $0.id == "test-combi" })
        #expect(Set(p.forms[0].agents.keys) == ["calcium", "kh"])
        // magnesium stays a side effect
        let ca = try #require(AgentSelection.dosingProduct(id: "test-combi", parameter: .calcium, settings: AgentSettings(), profile: Self.combi))
        let r = try DosingCalculator.correction(parameter: .calcium, actual: 400, target: 410, volume: 100, dosingProduct: ca.dosingProduct)
        #expect(r.sideEffect[.magnesium] != nil)
        #expect(abs((r.powderGrams ?? 0) - r.totalAmount * 0.2) < 1e-9)
    }

    @Test func weeklyStepWarnsAboutLargeChanges() throws {
        let ca = try #require(AgentSelection.dosingProduct(id: "test-combi", parameter: .calcium, settings: AgentSettings(), profile: Self.combi))
        let small = try DosingCalculator.consumption(parameter: .calcium, firstMeasurement: 420, lastMeasurement: 418, days: 7,
                                                     previousDailyAmount: 10, volume: 100, dosingProduct: ca.dosingProduct)
        #expect(small.messages.first?.text == T("dosing.withinWeeklyStep"))
        let large = try DosingCalculator.consumption(parameter: .calcium, firstMeasurement: 420, lastMeasurement: 380, days: 7,
                                                     previousDailyAmount: 1, volume: 100, dosingProduct: ca.dosingProduct)
        #expect(large.messages.first?.level == .warning)
    }

    /// Every product dosed by scoop has its own scoop weight (since 2026-12-06): the user's per form and component, else the catalog's,
    /// else none (no grams shown); the effect per scoop stays the manufacturer's.
    @Test func scoopWeightPerProduct() throws {
        func grams(_ p: Parameter, _ e: AgentSettings) throws -> Double? {
            let x = try #require(AgentSelection.dosingProduct(id: "test-scoop", parameter: p, settings: e, profile: Self.scoop))
            return try DosingCalculator.correction(parameter: p, actual: p == .calcium ? 400 : 1250, target: p == .calcium ? 410 : 1270, volume: 100,
                                                   dosingProduct: x.dosingProduct).powderGrams
        }
        var e = AgentSettings()
        #expect(try grams(.magnesium, e) == nil)   // no weight known: no grams
        #expect(try grams(.calcium, e) == 6)       // 1 scoop of the catalog's 6 g
        e.scoopWeights[AgentSettings.scoopKey(form: "test-scoop", component: "1")] = 7.5
        e.scoopWeights[AgentSettings.scoopKey(form: "test-scoop", component: "2")] = 5
        #expect(try grams(.magnesium, e) == 22.5)  // 3 scoops (+30 mg/l in 100 l at 1,000 mg per scoop … 800 mg: 2,5 → 3)
        #expect(try grams(.calcium, e) == 5)
        let f = try #require(DosingProducts.all(settings: e, profiles: [Self.scoop], group: { _ in "Test" }).first { $0.id == "test-scoop" }?.forms.first)
        #expect(f.ownRecipe && f.components.map(\.scoopGrams) == [7.5, 5] && f.components.map(\.scoopGramsDefault) == [nil, 6])
        // a form without scoops has no weight
        let ml = try #require(DosingProducts.all(settings: e, profiles: [Self.combi], group: { _ in "Test" }).first?.forms.first)
        #expect(!ml.ownRecipe && ml.components.allSatisfy { $0.scoopGrams == nil })
    }

    /// A scoop weight measured by users instead of stated by the manufacturer is marked (since 2026-12-06), only where the catalog has one.
    @Test func scoopWeightMeasuredByUsersIsMarked() throws {
        var p = Self.scoop
        p.solutions?[1].userMeasured = ["powderGramsPerUnit"]   // component 2 has the catalog's 6 g
        p.solutions?[0].userMeasured = ["powderGramsPerUnit"]   // component 1 has no weight: nothing to mark
        let f = try #require(DosingProducts.all(settings: AgentSettings(), profiles: [p], group: { _ in "Test" }).first { $0.id == "test-scoop" }?.forms.first)
        #expect(f.components.map(\.scoopGramsByUsers) == [nil, true])
        let plain = try #require(DosingProducts.all(settings: AgentSettings(), profiles: [Self.scoop], group: { _ in "Test" }).first { $0.id == "test-scoop" }?.forms.first)
        #expect(plain.components.allSatisfy { $0.scoopGramsByUsers == nil })
    }

    /// Grams per day follow the rounded scoops (since 2026-12-06): correction spread over days and daily dose from consumption; none for
    /// a solution, whose powder is only mixed.
    @Test func gramsPerDayOfScoops() throws {
        var e = AgentSettings(); e.scoopWeights["test-scoop/1"] = 7.5
        let mg = try #require(AgentSelection.dosingProduct(id: "test-scoop", parameter: .magnesium, settings: e, profile: Self.scoop)).dosingProduct
        // +50 mg/l in 200 l = 10,000 mg ÷ 800 mg = 12,5 → 13 scoops; at most 2 per 100 l a day = 4 → 4 days of 4 (last day 1)
        let c = try DosingCalculator.correction(parameter: .magnesium, actual: 1250, target: 1300, volume: 200, dosingProduct: mg)
        #expect(c.totalAmount == 13 && c.days == 4 && c.perDay == 4)
        #expect(c.powderGrams == 97.5 && c.powderGramsPerDay == 30)
        // daily dose: 2 scoops a day → 15 g a day
        let d = try DosingCalculator.consumption(parameter: .magnesium, firstMeasurement: 1300, lastMeasurement: 1300, days: 7,
                                                 previousDailyAmount: 2, volume: 200, dosingProduct: mg)
        #expect(d.recommendedDailyAmount == 2 && d.powderGramsPerDay == 15)
        let solution = try #require(AgentSelection.dosingProduct(id: "test-combi", parameter: .calcium, settings: e, profile: Self.combi)).dosingProduct
        let s2 = try DosingCalculator.correction(parameter: .calcium, actual: 400, target: 420, volume: 100, dosingProduct: solution)
        #expect(s2.powderGrams != nil && s2.powderGramsPerDay == nil)
    }

    /// „In Gramm rechnen“ (since 2026-12-06): a powder dosed by scoop is calculated in grams to 0,1 g, effect and limit per gram from the
    /// scoop weight, the scoops shown unrounded; amounts of the ongoing dosing in scoops or grams count either way.
    @Test func weighedInsteadOfScooped() throws {
        var e = AgentSettings(); e.scoopWeights["test-scoop/1"] = 7.5; e.weighedForms = ["test-scoop"]
        let x = try #require(AgentSelection.dosingProduct(id: "test-scoop", parameter: .magnesium, settings: e, profile: Self.scoop))
        let g = x.dosingProduct
        #expect(g.unit == .g && g.gramsPerScoop == 7.5 && abs(g.effect.magnesium - 800 / 7.5) < 1e-9 && g.maxPer100lPerDay == 15)
        #expect(x.messages.contains { $0.text.contains(NumberFormat.de(7.5, 1) + " g") })
        // +50 mg/l in 200 l = 10,000 mg ÷ 106,67 mg/g = 93,75 g → 93,8 g; at most 15 g per 100 l a day = 30 g → 4 days of 23,5 g
        let c = try DosingCalculator.correction(parameter: .magnesium, actual: 1250, target: 1300, volume: 200, dosingProduct: g, doseStep: 0.1)
        #expect(c.totalAmount == 93.8 && c.days == 4 && c.perDay == 23.5)
        #expect(abs((c.scoops ?? 0) - 93.8 / 7.5) < 1e-9 && abs((c.scoopsPerDay ?? 0) - 23.5 / 7.5) < 1e-9 && c.powderGrams == nil)
        #expect(!c.messages.contains { $0.text.contains(T("unit.scoops")) && $0.level == .info && $0.text.contains("statt") })
        let d = try DosingCalculator.consumption(parameter: .magnesium, firstMeasurement: 1300, lastMeasurement: 1300, days: 7,
                                                 previousDailyAmount: 9, volume: 200, dosingProduct: g, doseStep: 0.1)
        #expect(d.recommendedDailyAmount == 9 && abs((d.scoopsPerDay ?? 0) - 1.2) < 1e-9)
        // the form says so; ongoing amounts in scoops become grams and the other way round
        let f = try #require(DosingProducts.all(settings: e, profiles: [Self.scoop], group: { _ in "Test" }).first { $0.id == "test-scoop" }?.forms.first)
        #expect(f.components.map(\.weighed) == [true, true])
        #expect(g.amount(2, storedUnit: "scoops") == 15 && g.amount(15, storedUnit: "g") == 15)
        let scoop = try #require(AgentSelection.dosingProduct(id: "test-scoop", parameter: .calcium, settings: AgentSettings(), profile: Self.scoop)).dosingProduct
        #expect(scoop.unit == .measuringScoop && scoop.amount(12, storedUnit: "g") == 2 && scoop.amount(2, storedUnit: "Messlöffel") == 2)
        // without a scoop weight the form stays in scoops
        var none = AgentSettings(); none.weighedForms = ["test-scoop"]
        let still = try #require(AgentSelection.dosingProduct(id: "test-scoop", parameter: .magnesium, settings: none, profile: Self.scoop))
        #expect(still.dosingProduct.unit == .measuringScoop)
        // grams noted for a scoop product without any scoop weight are not counted as scoops
        let mg = try #require(AgentSelection.dosingProduct(id: "test-scoop", parameter: .magnesium, settings: AgentSettings(), profile: Self.scoop)).dosingProduct
        #expect(mg.unit == .measuringScoop && mg.powderGramsPerUnit == nil && mg.amount(15, storedUnit: "g") == 0)
        // calcium of the ongoing dosing: 12 g of component 2 (6 g per scoop, 1,000 mg Ca) = 2 scoops = +20 mg/l in 100 l
        let products = DosingProducts.all(settings: AgentSettings(), profiles: [Self.scoop], group: { _ in "Test" })
        let ca = DosingProducts.calciumPerDay([.init(form: "test-scoop", component: "2", perDay: 12, unit: "g")], products: products,
                                              profiles: [Self.scoop], settings: AgentSettings(), volume: 100)
        #expect(ca == 20)
    }

    /// The scoop weight of Bio-Magnesium saved until 2026-12-06 (`scoopGrams`) becomes its weight per product; the old default 9 g is
    /// the catalog's now and is not copied.
    @Test func oldBioMagnesiumScoopWeight() throws {
        let own = try JSONDecoder().decode(AgentSettings.self, from: Data(#"{"scoopGrams": 8.5}"#.utf8))
        #expect(own.scoopWeights == ["bioMgPowder/1": 8.5])
        let standard = try JSONDecoder().decode(AgentSettings.self, from: Data(#"{"scoopGrams": 9}"#.utf8))
        #expect(standard.scoopWeights.isEmpty)
        let both = try JSONDecoder().decode(AgentSettings.self, from: Data(#"{"scoopGrams": 8.5, "scoopWeights": {"bioMgPowder/1": 9.2, "x/1": 0}}"#.utf8))
        #expect(both.scoopWeights == ["bioMgPowder/1": 9.2])
        #expect(Products.bioMagnesiumPowder().powderGramsPerUnit == 9)   // catalog default, derived
    }

    @Test func noEffectNamesTheProductWithoutForm() throws {
        var d = Self.scoop; d.productName = "Test – Löffelmittel"
        let kh = try #require(AgentSelection.dosingProduct(id: "test-scoop", parameter: .kh, settings: AgentSettings(), profile: d))
        #expect(kh.dosingProduct.name == "Test – Löffelmittel" && kh.dosingProduct.effect.kh == 0)
        let plain = try #require(AgentSelection.dosingProduct(id: "test-scoop", parameter: .kh, settings: AgentSettings(), profile: Self.scoop))
        #expect(plain.dosingProduct.name == "Test – Löffel")   // without a product name the profile name stays
    }

    @Test func hintAndRecipeInSeveralLanguagesOrPlain() throws {
        let plain = #"{"id":"x","name":"X","manufacturer":"T","solutions":[],"hint":"nur deutsch","recipe":{"de":"Ansatz","it":"Preparazione"}}"#
        let d = try JSONDecoder().decode(DosingProfile.self, from: Data(plain.utf8))
        #expect(d.hint?.texts == ["de": "nur deutsch"])
        Language.$overridden.withValue(.it) { #expect(d.recipe?.text == "Preparazione") }
        let back = try JSONDecoder().decode(DosingProfile.self, from: JSONEncoder().encode(d))
        #expect(back.hint == d.hint && back.recipe == d.recipe)
    }
}

/// Balling recipes in the shipped catalog (since 2026-12-02): only forms the source names, magnesium solution after H.-W. Balling from Preis.
struct BallingCatalogTests {
    static let products = DosingProducts.all(settings: AgentSettings(), profiles: TestCatalog.profiles, group: { _ in "Test" })

    @Test func originalBallingHasTheTwoFormsOfBalling() throws {
        let p = try #require(Self.products.first { $0.id == "hans-werner-balling-original-balling" })
        let variant = "hans-werner-balling-original-balling-loesung-1-mit-magnesiumchlorid"
        #expect(p.forms.map(\.id) == ["hans-werner-balling-original-balling", variant])
        // magnesium chloride in solution 1: 2.03 mg Mg per ml as a side effect of calcium; raising magnesium stays the powder
        let ca = TestCatalog.product(variant, .calcium)
        #expect(abs(ca.effect.calcium - 20.04) < 1e-9 && abs(ca.effect.magnesium - 2.03) < 1e-9)
        let mg = TestCatalog.product(variant, .magnesium)
        #expect(mg.unit == .g && abs(mg.effect.magnesium - 117.1) < 1e-9)
        #expect(p.forms[1].mix?.parts.first?.items.count == 2)
    }

    @Test func preisSaltsAreOneProductWithMineralSalt() throws {
        let p = try #require(Self.products.first { $0.id == "preis-aquaristik-salze-nach-h-w-balling" })
        #expect(p.forms.map(\.label) == ["Magnesium Classic 5 %", "Magnesium Light 2 %"])
        for f in p.forms {
            #expect(f.components.count == 4 && f.components[2].parameter.isEmpty && f.mix?.parts.count == 4)
        }
        #expect(abs(TestCatalog.product(p.forms[0].id, .magnesium).effect.magnesium - 50.2) < 1e-9)
        #expect(abs(TestCatalog.product(p.forms[1].id, .magnesium).effect.magnesium - 19.9) < 1e-9)
    }
}

@Suite struct ChemicalNameTests {
    /// Pure chemicals show their name with the formula (since 2026-12-02), in the app language.
    @Test func nameWithFormula() async {
        await Language.$overridden.withValue(.it) {
            #expect(DosingAgent.caCl2.name == "Cloruro di calcio diidrato (CaCl₂·2H₂O)")
            // the name without the formula for labels that show the formula apart (since 2026-12-03)
            #expect(Chemical.sodiumBicarbonate.plainName == "Bicarbonato di sodio" && Chemical.sodiumBicarbonate.formula == "NaHCO₃")
            let p = DosingProducts.all(settings: AgentSettings(), profiles: [], group: { _ in "Test" }).first { $0.id == "chem-nahco3" }
            #expect(p?.name == "Bicarbonato di sodio (NaHCO₃)")
            let a = DosingProducts.ballingMix(AgentSettings()).parts.first?.items.first?.name.text
            #expect(a == "Cloruro di calcio diidrato (CaCl₂·2H₂O)")
        }
        for agent in [DosingAgent.caCl2, .nahco3, .na2co3, .mgCl2, .mgSO4] {
            await Language.$overridden.withValue(.de) { #expect(agent.name.contains("(") && agent.name.count > 15, "\(agent)") }
        }
    }
}
