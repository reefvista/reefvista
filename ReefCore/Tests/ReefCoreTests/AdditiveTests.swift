import Testing
import Foundation
@testable import ReefCore

/// Additives beyond Ca/KH/Mg (since 2026-11-28). Invented products and values.
@Suite("Additives")
struct AdditiveTests {
    static func raiser() -> Additive {
        var a = Additive(id: "test-nitrat", name: "Test – Nitrat", category: .raise, unit: "ml")
        a.manufacturer = "Test"
        a.effects = ["nitrate": 100, "potassium": 20]
        a.maxPer100lPerDay = 2
        return a
    }

    @Test func correctionRaisesWithinTheDailyLimit() {
        Language.$overridden.withValue(.de) {
            // 200 l, nitrate 2 → 7 mg/l: 5 × 200 / 100 = 10 ml; limit 2 ml/100 l = 4 ml per day → 3 days
            let r = AdditiveCalculator.correction(Self.raiser(), key: "nitrate", actual: 2, target: 7, volume: 200)
            #expect(abs(r.totalAmount - 10) < 1e-9 && r.days == 3 && abs(r.perDay - 10.0 / 3) < 1e-9 && r.maxAmountPerDay == 4)
            #expect(abs(r.change - 5) < 1e-9 && abs((r.sideEffects["potassium"] ?? 0) - 1) < 1e-9)
            // already above: nothing
            #expect(AdditiveCalculator.correction(Self.raiser(), key: "nitrate", actual: 9, target: 7, volume: 200).totalAmount == 0)
        }
    }

    @Test func bindersLowerAndMicrogramsScale() {
        var b = Additive(id: "test-binder", name: "Test – Binder", category: .lower, unit: "ml")
        b.effects = ["phosphate": -10]
        let r = AdditiveCalculator.correction(b, key: "phosphate", actual: 0.5, target: 0.3, volume: 100)
        #expect(abs(r.totalAmount - 2) < 1e-9 && abs(r.change + 0.2) < 1e-9)
        var fe = Additive(id: "test-fe", name: "Test – Eisen", category: .trace, unit: "drops")
        fe.effects = ["fe": 0.01]   // 10 µg per drop
        let f = AdditiveCalculator.correction(fe, key: "fe", actual: 0, target: 0.5, volume: 100, unitFactor: 1000)
        #expect(f.totalAmount == 5)   // 0.5 µg/l × 100 l / 10 µg
    }

    @Test func guidelineMatchesTheTableAndOwnAdditivesScale() {
        var c = Additive(id: "test-c", name: "Test – Kohlenstoff", category: .carbon, unit: "ml")
        c.dose = .init(start: 2, max: 3, interval: "day")
        c.table = [.init(when: "über 10", per100l: 3, min: ["nitrate": 10]), .init(when: "2–10", per100l: 2, min: ["nitrate": 2], max: ["nitrate": 10]),
                   .init(when: "unter 1", factor: 0.5, max: ["nitrate": 1])]
        let g = AdditiveCalculator.guideline(c, volume: 500, values: ["nitrate": 30], currentDailyAmount: 40)
        #expect(g.recommended == 15 && g.start == 10 && g.max == 15 && g.rows[2].amount == 20 && g.rows[0].matches)
        var own = Additive(id: "own-1", name: "Eigen", category: .own, unit: "ml")
        own.basedOn = "test-c"; own.strength = 80
        let r = own.resolved(in: [c])
        #expect(r.category == .own && r.dose?.start == 2.5 && r.table?[0].per100l == 3.75)
        #expect(AdditiveCalculator.guideline(r, volume: 100, values: ["nitrate": 5]).recommended == 2.5)
    }

    @Test func productsGetAdditiveGroups() {
        var own = Additive(id: "own-1", name: "Eigen", category: .own, unit: "ml")
        own.basedOn = "test-nitrat"; own.strength = 50
        var e = AgentSettings(); e.ownAdditives = [own]
        let all = DosingProducts.all(settings: e, profiles: TestCatalog.profiles, additives: [Self.raiser()], group: { _ in "" })
        let a = all.first { $0.id == "additive-test-nitrat" }
        #expect(a?.forms.first?.additive?.effects?["nitrate"] == 100)
        #expect(all.last?.id == "additive-own-1" && all.last?.forms.first?.additive?.effects?["nitrate"] == 50)
        // by manufacturer: the additive in its manufacturer's group; by category: its own category after Ca/KH/Mg
        #expect(a?.group == "Test" && a?.category == Additive.Category.raise.groupName && a?.categoryRank == ProductCategory.rank(.raise))
        #expect(all.first { $0.id == DosingProducts.allForReef }?.categoryRank == ProductCategory.caKhMg)
        #expect(all.last?.categoryRank == ProductCategory.own)
        // pure chemicals (since 2026-12-02): by manufacturer one group, by category Ca/KH/Mg salts to Ca/KH/Mg, nitrate salts to „raise“
        var nitrate = Self.raiser(); nitrate.id = "chem-nitrate"; nitrate.manufacturer = "Chemikalie"
        let withChem = DosingProducts.all(settings: AgentSettings(), profiles: [], additives: [nitrate], group: { _ in "" })
        let caCl2 = withChem.first { $0.id == "chem-caCl2" }, n = withChem.first { $0.id == "additive-chem-nitrate" }
        #expect(caCl2?.group == n?.group && caCl2?.group == DosingAgent.caCl2.groupName)
        #expect(caCl2?.categoryRank == ProductCategory.caKhMg && caCl2?.category == ProductCategory.caKhMgName)
        #expect(n?.categoryRank == ProductCategory.rank(.raise) && n?.category == Additive.Category.raise.groupName)
        // own additive with a manufacturer: in that manufacturer's group and, by category, in the category of its base (since 2026-11-29)
        var named = own; named.id = "own-2"; named.manufacturer = "ReefVista"
        e.ownAdditives = [named]
        let p2 = DosingProducts.all(settings: e, profiles: [], additives: [Self.raiser()], group: { _ in "" }).first { $0.id == "additive-own-2" }
        #expect(p2?.group == "ReefVista" && p2?.categoryRank == ProductCategory.rank(.raise) && p2?.forms.first?.additive?.manufacturer == "ReefVista")
        // named like a catalog additive, „Maker – Name“ (since 2026-11-30), also in the component; no double maker
        #expect(p2?.name == "ReefVista – Eigen" && p2?.forms.first?.components.first?.name == "ReefVista – Eigen")
        var prefixed = named; prefixed.name = "reefvista – Eigen"
        #expect(prefixed.displayName == "reefvista – Eigen" && own.displayName == "Eigen")
    }

    /// An own additive with a manufacturer but without a recipe can be a product on sale: no „recipe suggestion“ hint.
    @Test func recipeSuggestionOnlyWithRecipe() {
        Language.$overridden.withValue(.de) {
            var sold = Additive(id: "own-3", name: "Neu im Handel", category: .own, unit: "ml")
            sold.basedOn = "test-nitrat"; sold.manufacturer = "Testfirma"
            #expect(!(sold.resolved(in: [Self.raiser()]).hint ?? "").contains(T("additive.recipeSuggestion")))
            var diy = sold
            diy.mix = MixRecipe(parts: [.init(component: "1", name: LocalizedText(["de": "x"]), liters: 1, basis: .solution,
                                              items: [.init(name: LocalizedText(["de": "Essig"]), amount: 100, unit: "ml")])])
            #expect((diy.resolved(in: [Self.raiser()]).hint ?? "").contains(T("additive.recipeSuggestion")))
        }
    }
}

/// Conditions of the dosing tables (since 2026-11-29): tank type, tank age, chosen rows, calcium added, steps and the check of an amount.
/// Own additives in several languages (2026-12-06): editing in another app language adds that language, the others stay.
@Suite("Own additives in several languages")
struct OwnAdditiveLanguageTests {
    @Test func editingAddsTheLanguage() {
        let german = LocalizedText(["de": "Wodka (klar)"])
        let both = Language.$overridden.withValue(.en) { german.edited("Vodka (clear)") }
        #expect(both.texts == ["de": "Wodka (klar)", "en": "Vodka (clear)"])
        #expect(Language.$overridden.withValue(.de) { both.text } == "Wodka (klar)")
        #expect(Language.$overridden.withValue(.it) { both.text } == "Vodka (clear)")   // missing Italian: English
        #expect(Language.$overridden.withValue(.de) { german.edited("Wodka") }.texts == ["de": "Wodka"])
        #expect(Language.$overridden.withValue(.en) { both.edited("Vodka (clear)") } == both)   // unchanged stays

        var a = Additive(id: "own-test", name: "Testmittel", category: .own, unit: "ml")
        a.hint = "Langsam steigern."
        Language.$overridden.withValue(.en) {
            #expect(a.nameInLanguage == "Testmittel")              // nothing in English yet: the German name
            a.nameInLanguage = "Test additive"
            a.hintInLanguage = "Increase slowly."
            #expect(a.localized().name == "Test additive" && a.localized().hint == "Increase slowly.")
        }
        #expect(a.name == "Testmittel" && a.hint == "Langsam steigern.")   // German kept
        Language.$overridden.withValue(.de) { #expect(a.localized().name == "Testmittel") }

        // emptied in any language, the hint is gone in all of them
        Language.$overridden.withValue(.it) { a.hintInLanguage = nil }
        #expect(a.hint == nil && a.translations?["en"]?.hint == nil && a.translations?["en"]?.name == "Test additive")
    }

    @Test func clearedTextIsGoneInEveryLanguage() {
        // a German note with an English version
        var (text, language, versions): (String?, String?, [String: String]?) = ("Pumpe defekt", "de", ["en": "Pump broken"])
        // emptied in Italian, where the German note is shown: gone with all versions
        Language.$overridden.withValue(.it) { TextVersions.edit("", text: &text, textLanguage: &language, versions: &versions) }
        #expect(text == nil && language == nil && versions == nil)

        (text, language, versions) = ("Pumpe defekt", "de", ["en": "Pump broken"])
        Language.$overridden.withValue(.de) { TextVersions.edit("  ", text: &text, textLanguage: &language, versions: &versions) }
        #expect(text == nil && versions == nil)   // deleted in its own language: no English version left behind

        (text, language, versions) = ("Pumpe defekt", "de", nil)
        Language.$overridden.withValue(.en) { TextVersions.edit("Pump broken", text: &text, textLanguage: &language, versions: &versions) }
        #expect(text == "Pumpe defekt" && versions == ["en": "Pump broken"])   // editing still adds a version
    }
}

@Suite("Additive conditions")
struct AdditiveConditionTests {
    @Test func tankTypeSelectsItsRows() {
        var a = Additive(id: "t", name: "T", category: .carbon, unit: "ml")
        a.table = [.init(when: "Misch ab 10", per100l: 3, min: ["nitrate": 10], tank: ["mixed"]),
                   .init(when: "Misch 1–10", per100l: 2, min: ["nitrate": 1], max: ["nitrate": 10], tank: ["mixed"]),
                   .init(when: "SPS 0,25–1 und PO4 ab 0,04", per100l: 2, min: ["nitrate": 0.25, "phosphate": 0.04], max: ["nitrate": 1], tank: ["sps", "ulns"]),
                   .init(when: "SPS unter 0,25", factor: 0.5, max: ["nitrate": 0.25], tank: ["sps", "ulns"])]
        #expect(a.inputs.tankType && a.inputs.values == ["nitrate", "phosphate"] && a.inputs.choices.isEmpty)
        let v = ["nitrate": 0.5, "phosphate": 0.05]
        // without a tank type: mixed reef, no row for 0.5 mg/l
        let m = AdditiveCalculator.guideline(a, volume: 100, values: v)
        #expect(m.rows.count == 2 && m.recommended == nil)
        let s = AdditiveCalculator.guideline(a, volume: 100, values: v, tankType: "sps")
        #expect(s.rows.map(\.index) == [2, 3] && s.recommended == 2)
    }

    @Test func tankAgeChoiceAndCalcium() {
        var a = Additive(id: "b", name: "B", category: .carbon, unit: "ml")
        a.table = [.init(when: "bis 1 Jahr", per100l: 0.25, max: [Additive.tankAgeKey: 1]), .init(when: "ab 1 Jahr", per100l: 0.5, min: [Additive.tankAgeKey: 1])]
        #expect(a.inputs.tankAge && a.inputs.values.isEmpty)
        #expect(AdditiveCalculator.guideline(a, volume: 200, values: [Additive.tankAgeKey: 3]).recommended == 1)
        var c = Additive(id: "c", name: "C", category: .carbon, unit: "ml")
        c.dose = .init(start: 0.1, interval: "day", step: .init(total: 0.5, everyDays: 7))
        c.table = [.init(when: "Tag 1–3", per100l: 0.1), .init(when: "Tag 4–7", per100l: 0.2), .init(when: "danach", step: .init(total: 0.5, everyDays: 7))]
        #expect(c.inputs.choices == [0, 1, 2])
        #expect(AdditiveCalculator.guideline(c, volume: 500, values: [:], choice: 1).recommended == 1)
        #expect(AdditiveCalculator.guideline(c, volume: 500, values: [:], currentDailyAmount: 1, choice: 2).recommended == 1.5)
        var t = Additive(id: "tc", name: "TC", category: .trace, unit: "ml")
        t.table = [.init(when: "je 20 mg/l", per100l: 1, perCalcium: 20)]
        #expect(t.inputs.calcium)
        #expect(AdditiveCalculator.guideline(t, volume: 300, values: [Additive.calciumPerDayKey: 5]).recommended == 0.75)
        #expect(AdditiveCalculator.guideline(t, volume: 300, values: [:]).recommended == nil)
    }

    @Test func nextStepStopsAtTheMaximumAndCheckWarns() {
        Language.$overridden.withValue(.de) {
            var a = Additive(id: "e", name: "E", category: .carbon, unit: "ml")
            a.dose = .init(start: 0.1, max: 0.5, interval: "day", step: .init(per100l: 0.1, everyDays: 14))
            #expect(AdditiveCalculator.guideline(a, volume: 400, values: [:], currentDailyAmount: 0.8).nextStep == 1.2)
            #expect(AdditiveCalculator.guideline(a, volume: 400, values: [:], currentDailyAmount: 1.9).nextStep == 2)
            #expect(AdditiveCalculator.guideline(a, volume: 400, values: [:]).nextStep == nil)
            #expect(AdditiveCalculator.check(2, a, volume: 400).isEmpty)
            #expect(AdditiveCalculator.check(2.5, a, volume: 400).first?.level == .danger)
            var w = a; w.dose = .init(start: 1, interval: "week"); w.maxPer100lPerDay = 0.2
            #expect(AdditiveCalculator.check(7, w, volume: 100).first?.level == .danger && AdditiveCalculator.check(1.4, w, volume: 100).isEmpty)
        }
    }

    @Test func calciumFromOngoingDosing() {
        let products = DosingProducts.all(settings: AgentSettings(), profiles: TestCatalog.profiles, group: { _ in "" })
        guard let afr = products.first(where: { $0.id == DosingProducts.allForReef })?.forms.first else { Issue.record("no AFR"); return }
        let c = DosingProducts.calciumPerDay([.init(form: afr.id, component: afr.components.first?.id, perDay: 10)], products: products, profiles: TestCatalog.profiles,
                                             settings: AgentSettings(), volume: 400)
        #expect(c != nil && c! > 0)
        #expect(DosingProducts.calciumPerDay([], products: products, profiles: [], settings: AgentSettings(), volume: 400) == nil)
    }
}

/// Dosing step (since 2026-11-29): ml amounts in the user's step, g in 0,1 g, portions whole; never above the maximum.
@Suite("Dosing step")
struct DosingStepTests {
    @Test func additiveAmountsFollowTheStep() {
        var a = Additive(id: "s", name: "S", category: .carbon, unit: "ml")
        a.dose = .init(start: 2, max: 3, interval: "day")
        a.table = [.init(when: "ab 10", per100l: 3, min: ["nitrate": 10])]
        // 595 l: 17,85 ml exact; step 0,5 → 17,5 (never above the maximum), start 11,9 → 12
        let g = AdditiveCalculator.guideline(a, volume: 595, values: ["nitrate": 20], doseStep: 0.5)
        #expect(g.recommended == 17.5 && g.max == 17.5 && g.start == 12)
        #expect(AdditiveCalculator.guideline(a, volume: 595, values: ["nitrate": 20], doseStep: 1).recommended == 17)
        #expect(AdditiveCalculator.check(17.5, a, volume: 595, doseStep: 0.5).isEmpty && !AdditiveCalculator.check(18, a, volume: 595, doseStep: 0.5).isEmpty)
        var p = Additive(id: "p", name: "P", category: .raise, unit: "ml")
        p.dose = .init(start: 0.5, max: 2, interval: "day"); p.portion = 1; p.portionName = "Löffel"
        let gp = AdditiveCalculator.guideline(p, volume: 595, values: [:], doseStep: 0.1)
        #expect(gp.start == 3 && gp.max == 11 && p.portionsText(3) == "3 × Löffel")
    }

    @Test func caKhMgFollowTheStep() throws {
        let pr = Product(id: "x", name: "X", unit: .ml, effect: Effect(calcium: 40, kh: 5.6), maxPer100lPerDay: 25)
        let r = try DosingCalculator.correction(parameter: .kh, actual: 7, target: 8.33, volume: 500, dosingProduct: pr, doseStep: 1)
        #expect(r.totalAmount == r.totalAmount.rounded() && r.perDay == r.perDay.rounded())
        let c = try DosingCalculator.consumption(parameter: .kh, firstMeasurement: 8, lastMeasurement: 7.9, days: 2, previousDailyAmount: 33.3,
                                                 volume: 500, dosingProduct: pr, doseStep: 0.5)
        #expect((c.recommendedDailyAmount * 2).rounded() == c.recommendedDailyAmount * 2)
        // grams in 0,1 g
        let g = Product(id: "g", name: "G", unit: .g, effect: Effect(calcium: 273))
        let rg = try DosingCalculator.correction(parameter: .calcium, actual: 400, target: 413.7, volume: 333, dosingProduct: g, doseStep: 1)
        #expect((rg.totalAmount * 10).rounded() == rg.totalAmount * 10)
    }
}

/// Pure nitrate and phosphate chemicals as a solution from powder (since 2026-12-02).
@Suite struct ChemicalSolutionTests {
    static func nitrate() -> Additive {
        var a = Additive(id: "chem-nano3", name: "Natriumnitrat", category: .raise, unit: "g")
        a.manufacturer = "Chemikalie"; a.composition = "NaNO₃"; a.effects = ["nitrate": 729.5]
        return a
    }

    @Test func potassiumNitrateAimsAtNitrateOnly() {
        var a = Self.nitrate()
        a.effects = ["nitrate": 613.3, "potassium": 386.7]; a.leadParameters = ["nitrate"]
        #expect(a.parameters == ["nitrate"])
        #expect(a.solution(gramsPerLiter: 160).parameters == ["nitrate"])
        // potassium still rises along as a side effect
        let c = AdditiveCalculator.correction(a, key: "nitrate", actual: 2, target: 5, volume: 100)
        #expect((c.sideEffects["potassium"] ?? 0) > 0)
        var all = a; all.leadParameters = nil
        #expect(all.parameters == ["nitrate", "potassium"])
    }

    @Test func defaultConcentration() {
        // 1 ml per 100 l ≈ +1 mg/l nitrate: 100 000 / 729,5 = 137 → 140 g/l
        #expect(Self.nitrate().defaultSolutionGramsPerLiter == 140)
        var p = Self.nitrate(); p.effects = ["phosphate": 791.6]   // 0,01 × 100 000 / 791,6 = 1,26 → 1,3 g/l
        #expect(abs((p.defaultSolutionGramsPerLiter ?? 0) - 1.3) < 1e-9)
        // exactly 1,4 (not 1,4000000000000001), so the hint shows „1,4 g“ (code review 2026-12-06): 0,01 × 100 000 / 714,3 = 1,40
        var q = Self.nitrate(); q.effects = ["phosphate": 714.3]
        #expect(q.defaultSolutionGramsPerLiter == 1.4)
        Language.$overridden.withValue(.de) {
            NumberFormat.$overriddenLocale.withValue(Locale(identifier: "de_DE")) {
                #expect(q.solution(gramsPerLiter: 1.4000000000000001).hint?.contains("1,4 g") == true)
            }
        }
        var other = Self.nitrate(); other.manufacturer = "Test"
        #expect(other.defaultSolutionGramsPerLiter == nil)
    }

    @Test func solutionFormFirstWithOwnConcentration() {
        var e = AgentSettings(); e.chemicalSolutions = ["chem-nano3": 100]
        let p = DosingProducts.all(settings: e, profiles: [], additives: [Self.nitrate()], group: { _ in "" }).first { $0.id == "additive-chem-nano3" }
        let s = p?.forms.first
        #expect(p?.forms.map(\.id) == ["chem-nano3@solution", "chem-nano3"] && s?.kind == .powderMixed && s?.ownRecipe == true)
        #expect(s?.components.first?.unit == .ml && s?.additive?.unit == "ml")
        // 100 g/l: 0,1 g per ml → 72,95 mg nitrate per ml
        #expect(abs((s?.additive?.effects?["nitrate"] ?? 0) - 72.95) < 1e-9)
        #expect(s?.mix?.parts.first?.items.first?.amount == 100 && s?.mix?.parts.first?.liters == 1)
        // correction: +2 mg/l in 100 l = 200 mg → 200 / 72,95 ≈ 2,7 ml
        let r = AdditiveCalculator.correction(s!.additive!, key: "nitrate", actual: 1, target: 3, volume: 100, doseStep: 0.1)
        #expect(abs(r.totalAmount - 2.7) < 1e-9)
    }

    @Test func solubilityWarning() {
        var k = Self.nitrate(); k.composition = "KNO₃"; k.effects = ["nitrate": 613.3]
        // KNO₃: 1000 / (100/31,6 + 1/2,109) ≈ 275 g/l at 20 °C
        #expect(abs((k.solutionLimit ?? 0) - 275) < 1)
        #expect(k.solution(gramsPerLiter: k.defaultSolutionGramsPerLiter ?? 0).mix?.warnings.isEmpty == true)
        let w = k.solution(gramsPerLiter: 330).mix?.warnings.map(\.text)
        #expect(w == [T("mix.overSolubility", ["part": "KNO₃", "percent": "120"])])
        var unknown = Self.nitrate(); unknown.composition = "X"
        #expect(unknown.solutionLimit == nil && unknown.solution(gramsPerLiter: 5000).mix?.warnings.isEmpty == true)
    }
}

/// Hint and remark of catalog additives in the app language (since 2026-12-02).
@Suite struct AdditiveTranslationTests {
    @Test func localizedHintAndRemark() async {
        var a = Additive(id: "x", name: "X", category: .raise, unit: "ml")
        a.hint = "Langsam dosieren."; a.remark = "Unsicher: nur Händler."
        a.translations = ["it": .init(hint: "Dosare lentamente.", remark: "Incerto: solo rivenditori."), "en": .init(hint: "Dose slowly.")]
        await Language.$overridden.withValue(.it) {
            let l = a.localized()
            #expect(l.hint == "Dosare lentamente." && l.remark == "Incerto: solo rivenditori." && l.translations == nil)
            #expect(Additive.isUncertainRemark(l.remark ?? ""))
        }
        await Language.$overridden.withValue(.en) {
            #expect(a.localized().hint == "Dose slowly." && a.localized().remark == "Unsicher: nur Händler.")   // missing: German
        }
        await Language.$overridden.withValue(.de) { #expect(a.localized().hint == "Langsam dosieren.") }
    }

    @Test func localizedCompositionAndName() async {
        var a = Additive(id: "x", name: "Firma – Essig-Methode", category: .carbon, unit: "ml")
        a.composition = "Essigsäure, Wasser"
        a.translations = ["en": .init(composition: "acetic acid, water", name: "Firma – vinegar method")]
        await Language.$overridden.withValue(.it) {   // no Italian: English
            #expect(a.localized().name == "Firma – vinegar method" && a.localized().composition == "acetic acid, water")
        }
    }

    @Test func localizedDosingProfileNames() async {
        var p = DosingProfile(id: "p", name: "Firma – Lösung", manufacturer: "Firma", solutions: [
            .init(name: "Lösung 1", calcium: 10), .init(name: "Lösung 2", kh: 1)])
        p.productName = "Firma – Salze"
        p.remark = "Unsicher: erfundene Bemerkung."
        p.translations = ["it": .init(name: "Firma – soluzione", productName: "Firma – sali", solutionNames: ["Soluzione 1", "Soluzione 2"],
                                      remark: "Incerto: nota inventata."),
                          "en": .init(solutionNames: ["Solution 1"])]   // wrong count: names stay
        await Language.$overridden.withValue(.it) {
            let l = p.localized()
            #expect(l.name == "Firma – soluzione" && l.productName == "Firma – sali" && l.translations == nil)
            #expect(l.solutions?.map(\.name) == ["Soluzione 1", "Soluzione 2"] && l.remark == "Incerto: nota inventata.")
        }
        await Language.$overridden.withValue(.en) { #expect(p.localized().solutions?.map(\.name) == ["Lösung 1", "Lösung 2"]) }
        await Language.$overridden.withValue(.de) { #expect(p.localized().name == "Firma – Lösung" && p.localized().remark == "Unsicher: erfundene Bemerkung.") }
    }

    @Test func localizedSaltOnlyWhereUnchanged() async {
        var catalog = SaltProfile(id: "s", name: "Salz", manufacturer: SaltData(calcium: 420, magnesium: 1300, kh: 8, gramsPerLiter: 37,
                                  source: "Etikett", remark: "Mittelwerte eingetragen."), comment: "Im Handel geprüft.")
        catalog.translations = ["en": .init(comment: "Checked as on sale.", remark: "Mean values entered.", source: "Label")]
        var stored = catalog
        stored.translations = nil
        stored.manufacturer?.remark = "Eigene Bemerkung"
        await Language.$overridden.withValue(.en) {
            let l = stored.localized(catalog: catalog)
            #expect(l.comment == "Checked as on sale." && l.manufacturer?.source == "Label")
            #expect(l.manufacturer?.remark == "Eigene Bemerkung")   // changed by the user: stays
            #expect(stored.localized(catalog: nil).comment == "Im Handel geprüft.")   // own salt
        }
        await Language.$overridden.withValue(.de) { #expect(stored.localized(catalog: catalog).comment == "Im Handel geprüft.") }
    }
}
