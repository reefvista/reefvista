import Testing
import Foundation
@testable import ReefCore

private func near(_ a: Double, _ b: Double, _ tol: Double) -> Bool { abs(a - b) <= tol }

@Suite("Density and salinity (EOS-80)")
struct DensityTests {
    @Test func referenceValues() {
        // Check values from UNESCO Technical Papers in Marine Science 44 (Fofonoff & Millard 1983), p = 0
        #expect(near(Density.seawater(salinity: 35, temperature: 25), 1023.343, 0.005))
        #expect(near(Density.seawater(salinity: 35, temperature: 5), 1027.675, 0.005))
        #expect(near(Density.pureWater(temperature: 4), 999.975, 0.002))
    }

    @Test func inverse() throws {
        let s = try #require(Density.salinity(densityKgPerLiter: 1.0234, temperature: 24.8))
        #expect(near(s, 34.8, 0.2))
        #expect(near(Density.densityKgPerLiter(salinity: s, temperature: 24.8), 1.0234, 1e-7))

        let sg = Density.relativeDensity(salinity: 35, temperature: 25)
        #expect(near(sg, 1.02637, 0.0001))
        let s2 = try #require(Density.salinity(relativeDensity: sg, temperature: 25))
        #expect(near(s2, 35, 1e-6))
    }

    @Test func outsideReturnsNil() {
        #expect(Density.salinity(densityKgPerLiter: 1.2, temperature: 25) == nil)
    }
}

@Suite("Stoichiometry")
struct ChemistryTests {
    @Test func molarMassesAndFractions() {
        #expect(near(Chemistry.calciumChlorideDihydrate, 147.01, 0.01))
        #expect(near(Chemistry.sodiumBicarbonate, 84.01, 0.01))
        #expect(near(Chemistry.magnesiumChlorideHexahydrate, 203.30, 0.01))
        #expect(near(Chemistry.magnesiumSulfateHeptahydrate, 246.47, 0.01))
        #expect(near(Chemistry.calciumFractionCaCl2Dihydrate, 0.2726, 0.0001))
        #expect(near(Chemistry.meqPerDKH, 0.3566, 0.0001))
        #expect(near(Chemistry.dkhPerMeq, 2.804, 0.001))
    }

    @Test func effectPerGram() {
        #expect(near(Chemical.calciumChlorideDihydrate.effectPerGram.calcium, 272.6, 0.1))
        #expect(near(Chemical.sodiumBicarbonate.effectPerGram.kh, 33.38, 0.02))
        #expect(near(Chemical.sodiumCarbonate.effectPerGram.kh, 52.91, 0.02))
        #expect(near(Chemical.magnesiumChlorideHexahydrate.effectPerGram.magnesium, 119.55, 0.05))
        #expect(near(Chemical.magnesiumSulfateHeptahydrate.effectPerGram.magnesium, 98.61, 0.05))
    }

    @Test func ionBalance() {
        #expect(near(Chemistry.residualSaltPerGramNaCl, 0.283, 0.001))
        // 1 l Balling B (1 eq/l) → 58,44 g NaCl → approx. 16,5 g NaCl-free salt
        #expect(near(Chemistry.sodiumChlorideFreeSaltGrams(fromMeq: 1000), 16.54, 0.05))
    }
}

@Suite("Products")
struct ProductsTests {
    @Test func allForReefAsInPrototype() {
        // Prototype: 1 ml per 100 l ≈ +0,056 °dKH and +0,40 mg/l Ca (solution), +0,060 / +0,43 (powder)
        #expect(near(Products.allForReefSolution.rise(.kh, volume: 100), 0.056, 1e-9))
        #expect(near(Products.allForReefSolution.rise(.calcium, volume: 100), 0.40, 1e-9))
        #expect(near(Products.allForReefPowder.rise(.kh, volume: 100), 0.060, 1e-9))
        #expect(near(Products.allForReefPowder.rise(.calcium, volume: 100), 0.43, 1e-9))
    }

    @Test func bioMagnesium() {
        #expect(near(Products.bioMagnesiumPowder().rise(.magnesium, volume: 100), 10, 1e-9))
        #expect(near(Products.bioMagnesiumSolution.rise(.magnesium, volume: 100), 0.5, 1e-9))
    }

    @Test func ballingDefaultsAreEquivalent() {
        let a = Products.ballingA(), b = Products.ballingB()
        // 1 ml A = 0,5 mmol Ca = 1 meq; 1 ml B = 1 meq alkalinity = 2,804 °dKH·l
        #expect(near(a.effect.calcium, 20.04, 0.01))
        #expect(near(b.effect.kh, 2.804, 0.001))
        #expect(near(b.sodiumMeqPerUnit, 1.0, 1e-9))
        // Ratio as with lime consumption: 20,04 mg Ca per 2,804 °dKH → 7,15 mg/l Ca per °dKH
        #expect(near(a.effect.calcium / b.effect.kh, 7.15, 0.01))
    }

    @Test func purityAndMix() {
        let p = Products.chemical(.calciumChlorideDihydrate, purity: 0.9)
        #expect(near(p.effect.calcium, 272.62 * 0.9, 0.05))
        let m = Products.magnesiumMix()
        #expect(near(m.effect.magnesium, (2 * 119.55 + 98.61) / 3, 0.05))
    }
}

@Suite("Correction")
struct CorrectionTests {
    @Test func bioMagnesiumPowderAsInPrototype() throws {
        let r = try DosingCalculator.correction(parameter: .magnesium, actual: 1250, target: 1320, volume: 480,
                                             dosingProduct: Products.bioMagnesiumPowder())
        // exactly 33,6 spoons (70 mg/l × 480 l ÷ 1.000 mg), at most 9,6 per day (2 spoons per 100 l); whole spoons: at most 9 per
        // day; since 2026-11-30 the total is rounded once (34, rise 34 × 1.000 mg / 480 l = 70,8 mg/l) and spread: 3 days × 9,
        // the last day 7
        #expect(r.totalAmount == 34 && r.perDay == 9)
        #expect(r.maxAmountPerDay == 9)
        #expect(r.days == 4)
        #expect(near(r.increase, 34_000 / 480, 0.001))
        #expect(near(r.powderGrams ?? 0, 306, 0.01))   // 34 × 9 g
        #expect(r.messages.contains { $0.text.contains("7") && $0.level == .info })
    }

    @Test func bioMagnesiumSolution() throws {
        let r = try DosingCalculator.correction(parameter: .magnesium, actual: 1250, target: 1320, volume: 480,
                                             dosingProduct: Products.bioMagnesiumSolution)
        #expect(near(r.totalAmount, 672, 0.001))   // 70 mg/l × 480 l ÷ 50 mg/ml
        #expect(r.days == 3)                       // at most 240 ml per day
    }

    @Test func allForReefRaiseKhWithCurrentDose() throws {
        let without = try DosingCalculator.correction(parameter: .kh, actual: 7.5, target: 8.5, volume: 480,
                                                dosingProduct: Products.allForReefSolution)
        #expect(near(without.totalAmount, 85.71, 0.01))   // 1 °dKH × 480 l ÷ 5,6 °dKH·l/ml
        #expect(without.days == 1)
        #expect(near(without.sideEffect[.calcium] ?? 0, 7.14, 0.01))

        let withCurrentDose = try DosingCalculator.correction(parameter: .kh, actual: 7.5, target: 8.5, volume: 480,
                                               dosingProduct: Products.allForReefSolution, currentDailyAmount: 60)
        #expect(near(withCurrentDose.maxAmountPerDay, 60, 0.001))   // 120 − 60
        #expect(withCurrentDose.days == 2)
    }

    @Test func limitExhaustedByCurrentDose() {
        #expect(throws: DosingError.limitExhausted) {
            try DosingCalculator.correction(parameter: .kh, actual: 7.5, target: 8.5, volume: 480,
                                        dosingProduct: Products.allForReefSolution, currentDailyAmount: 150)
        }
    }

    @Test func chemicalsWithGuidelineLimit() throws {
        let ca = try DosingCalculator.correction(parameter: .calcium, actual: 400, target: 430, volume: 480,
                                              dosingProduct: Products.chemical(.calciumChlorideDihydrate))
        #expect(near(ca.totalAmount, 52.82, 0.01))   // 30 mg/l × 480 l ÷ 27,26 % Ca
        #expect(ca.days == 2)   // at most 20 mg/l calcium per day (default since 2026-11-30)

        let kh = try DosingCalculator.correction(parameter: .kh, actual: 7, target: 9.5, volume: 480,
                                              dosingProduct: Products.chemical(.sodiumBicarbonate))
        #expect(near(kh.totalAmount, 35.95, 0.02))
        #expect(kh.days == 2)   // at most 1,5 °dKH per day (default since 2026-11-30)
        #expect((kh.sodiumChlorideFreeSaltGrams ?? 0) > 0)
    }

    @Test func waterChangeBeforeCorrection() throws {
        let wc = WaterChange(liters: 80, freshWater: 445)
        #expect(near(wc.valueAfter(beforeValue: 400, volume: 480), 407.5, 0.01))   // 400 + 80/480 × 45
        let r = try DosingCalculator.correction(parameter: .calcium, actual: 400, target: 430, volume: 480,
                                             dosingProduct: Products.ballingA(), waterChange: wc)
        #expect(near(r.increase, 22.5, 0.01))
    }

    @Test func noAdditionAndWarnings() throws {
        let r = try DosingCalculator.correction(parameter: .magnesium, actual: 1400, target: 1650, volume: 480,
                                             dosingProduct: Products.bioMagnesiumSolution)
        #expect(r.messages.contains { $0.level == .danger })
        let n = try DosingCalculator.correction(parameter: .calcium, actual: 470, target: 440, volume: 480,
                                             dosingProduct: Products.allForReefSolution)
        #expect(n.totalAmount == 0 && n.days == 0)
    }

    @Test func productWithoutEffect() {
        #expect(throws: DosingError.productHasNoEffect(.kh)) {
            try DosingCalculator.correction(parameter: .kh, actual: 7, target: 8, volume: 480, dosingProduct: Products.bioMagnesiumSolution)
        }
    }
}

@Suite("Daily dose from consumption")
struct ConsumptionTests {
    @Test func allForReefAsInPrototype() throws {
        let r = try DosingCalculator.consumption(parameter: .kh, firstMeasurement: 8.9, lastMeasurement: 9.3, days: 7,
                                            previousDailyAmount: 50, volume: 480,
                                            dosingProduct: Products.allForReefSolution, target: 8.5)
        #expect(near(r.changePerDay, 0.05714, 0.0001))
        #expect(near(r.consumptionPerDay, 0.5262, 0.0005))     // 50 ml × 5,6 ÷ 480 l − 0,0571
        #expect(near(r.maintenanceAmount, 45.10, 0.05))
        #expect(near(r.recommendedDailyAmount, 35.31, 0.05))   // − 0,8 °dKH × 480 l ÷ 5,6 ÷ 7 days
        #expect(r.messages.first?.level == .warning)  // more than one weekly step (12 ml)
        #expect(near(r.sideEffectPerDay[.calcium] ?? 0, 35.31 * 40 / 480, 0.01))
    }

    @Test func waterChangeBetweenMeasurements() throws {
        // Without a dose, value constant, but a water change with higher fresh-water value has supplied it
        // → the tank has consumed exactly this input.
        let wc = WaterChange(liters: 48, freshWater: 460)   // 10 % of 480 l
        let r = try DosingCalculator.consumption(parameter: .calcium, firstMeasurement: 440, lastMeasurement: 440, days: 10,
                                            previousDailyAmount: 0, volume: 480,
                                            dosingProduct: Products.ballingA(), waterChange: wc)
        #expect(near(r.consumptionPerDay, 0.2, 1e-9))   // 10 % × 20 mg/l = 2 mg/l in 10 days
    }

    @Test func cappedAtManufacturerMaximum() throws {
        let r = try DosingCalculator.consumption(parameter: .kh, firstMeasurement: 9, lastMeasurement: 6, days: 3,
                                            previousDailyAmount: 100, volume: 480,
                                            dosingProduct: Products.allForReefSolution, target: 8.5)
        #expect(near(r.recommendedDailyAmount, 120, 1e-9))   // 25 ml per 100 l
        #expect(r.messages.contains { $0.level == .danger })
    }
}

@Suite("Salt")
struct SaltTests {
    /// Invented test salt (no values from AquaCalculator).
    let testSalt = SaltData(calcium: 440, magnesium: 1300, kh: 11, gramsPerLiter: 38.5, saltFactor: 0.9)

    @Test func freshWaterAsInDailyUse() throws {
        // 80 l change water at 35 ‰, prepared in a 68 l barrel
        let r = SaltCalculator.freshWater(liters: 80, targetSalinity: 35, salt: testSalt, batchLiters: 68)
        #expect(near(r.grams, 3080, 0.1))
        #expect(near(r.roTopUp, 12, 1e-9))
        let sa = try #require(r.salinityInBatch)
        #expect(sa > 40.5 && sa < 41.5)
        #expect(near(r.values[.calcium] ?? 0, 440, 1e-9))
    }

    /// Warnings for the batch (since 2026-11-29): larger than the change water, above 38 ‰, above 45 ‰ or beyond the formula.
    @Test func batchWarnings() throws {
        func levels(_ batch: Double) -> [Message.Level] {
            SaltCalculator.freshWater(liters: 80, targetSalinity: 35, salt: testSalt, batchLiters: batch).messages.map(\.level)
        }
        #expect(levels(90) == [.warning])                 // larger than the change water
        #expect(SaltCalculator.freshWater(liters: 80, targetSalinity: 35, salt: testSalt, batchLiters: 90).salinityInBatch == nil)
        #expect(levels(78) == [.info])                    // ≈ 35.9 ‰: no warning
        #expect(levels(68) == [.warning, .info])          // ≈ 41 ‰
        #expect(levels(60) == [.danger, .info])           // ≈ 46.5 ‰
        #expect(levels(40) == [.danger, .info])           // beyond 50 ‰
        #expect(levels(80) == [])                         // same as the change water: nothing to say
    }

    /// Messages name volumes in the units of the device (since 2026-12-04); the result stays in litres.
    @Test func volumesInGallons() throws {
        let metric = Language.$overridden.withValue(.en) {
            SaltCalculator.freshWater(liters: 80, targetSalinity: 35, salt: testSalt, batchLiters: 68)
        }
        let imperial = Language.$overridden.withValue(.en) {
            UnitSystem.$overridden.withValue(.imperial) {
                SaltCalculator.freshWater(liters: 80, targetSalinity: 35, salt: testSalt, batchLiters: 68)
            }
        }
        #expect(metric.messages.last?.text == "12 l of RO water are added via the top-up.")
        #expect(imperial.messages.last?.text == "3.2 gal of RO water are added via the top-up.")   // 12 l ÷ 3.785411784
        #expect(imperial.roTopUp == metric.roTopUp)
    }

    /// Water change that adjusts the salinity at the same time (since 2026-11-29). Invented tank: 500 l, 80 l change.
    @Test func freshWaterAdjustingTheTank() throws {
        func run(_ actual: Double, _ target: Double, max: Double = 1, batch: Double? = nil) -> SaltCalculator.FreshWater {
            SaltCalculator.freshWaterAdjusting(liters: 80, targetSalinity: target, tankVolume: 500, tankSalinity: actual, salt: testSalt,
                                               batchLiters: batch, maxPerDay: max)
        }
        // raise 34 → 35: fresh water saltier, tank lands on the target, salt = 80 l at that salinity
        let up = run(34, 35)
        let f = try #require(up.freshSalinity)
        #expect(f > 39 && f < 42)
        #expect(near(up.tankSalinityAfter ?? 0, 35, 0.01))
        #expect(near(up.grams, SaltCalculator.grams(liters: 80, salinity: f, salt: testSalt), 1e-6))
        #expect(up.messages.map(\.level) == [.warning])           // fresh water above 38 ‰
        // lower 36 → 35: weaker fresh water, no warning
        let down = run(36, 35)
        #expect((down.freshSalinity ?? 0) < 30 && near(down.tankSalinityAfter ?? 0, 35, 0.01) && down.messages.isEmpty)
        // more than 1 ‰ apart: only 1 ‰ with this change
        let far = run(32, 35)
        #expect(near(far.tankSalinityAfter ?? 0, 33, 0.01) && far.messages.first?.level == .warning)
        // even RO water alone is not enough
        let ro = run(44, 35, max: 20)
        #expect(ro.freshSalinity == 0 && ro.grams == 0 && (ro.tankSalinityAfter ?? 0) > 35)
        // too far up: fresh water capped at 45 ‰ (danger), the tank stays below the target
        let cap = run(30, 35, max: 10)
        #expect(cap.freshSalinity == SaltCalculator.batchDangerSalinity && (cap.tankSalinityAfter ?? 99) < 35)
        #expect(cap.messages.contains { $0.level == .danger })
        // the batch still works on top (barrel smaller than the change)
        #expect(run(36, 35, batch: 68).salinityInBatch != nil)
        // without a sensible tank volume: plain water change with a warning
        let plain = SaltCalculator.freshWaterAdjusting(liters: 80, targetSalinity: 35, tankVolume: 50, tankSalinity: 34, salt: testSalt)
        #expect(plain.freshSalinity == nil && plain.messages.first?.level == .warning)
    }

    /// Change of Ca, Mg, KH in the tank by the water change (since 2026-11-29). Invented values.
    @Test func waterChangeChangesTankValues() throws {
        let e = SaltCalculator.waterChangeEffect(liters: 50, tankVolume: 500, fresh: [.calcium: 450, .magnesium: 1350, .kh: 8],
                                                 tank: [.calcium: 420, .magnesium: 1400])
        #expect(near(e[.calcium] ?? 0, 3, 1e-9) && near(e[.magnesium] ?? 0, -5, 1e-9) && e[.kh] == nil)
        let r = SaltCalculator.withTankChange(SaltCalculator.freshWater(liters: 50, targetSalinity: 35, salt: testSalt), liters: 50, tankVolume: 500,
                                              tankValues: [.calcium: 400])
        #expect(near(r.tankChange?[.calcium] ?? 0, 4, 1e-9) && r.tankValues == [.calcium: 400])
    }

    @Test func factorAndInverse() throws {
        #expect(near(SaltCalculator.factor(salinity: 35), 1, 1e-12))
        let g = SaltCalculator.grams(liters: 100, salinity: 33, salt: testSalt)
        let s = try #require(SaltCalculator.salinity(grams: g, liters: 100, salt: testSalt))
        #expect(near(s, 33, 1e-6))
    }

    @Test func raiseSalinity() {
        let r = SaltCalculator.correction(volume: 480, actualSalinity: 33, targetSalinity: 35, salt: testSalt)
        guard case let .addSalt(grams, days, perDay, entry) = r.correction else {
            Issue.record("erwartet: Salz zugeben"); return
        }
        let f33 = SaltCalculator.factor(salinity: 33)
        #expect(near(grams, 480 * 38.5 * (1 - f33), 1e-6))
        #expect(days == 2)
        #expect(near(perDay, grams / 2, 1e-9))
        #expect(near(entry[.calcium] ?? 0, 440 * (1 - f33), 1e-9))
    }

    @Test func lowerSalinity() {
        let r = SaltCalculator.correction(volume: 480, actualSalinity: 36, targetSalinity: 35, salt: testSalt)
        guard case let .roExchange(liters, days, _) = r.correction else {
            Issue.record("erwartet: Osmose tauschen"); return
        }
        #expect(days == 1)
        #expect(near(liters, 480 * (1 - 1 / SaltCalculator.factor(salinity: 36)), 1e-9))
    }

    @Test func atTargetNoCorrection() {
        #expect(SaltCalculator.correction(volume: 480, actualSalinity: 35, targetSalinity: 35.02, salt: testSalt).correction == .noChange)
    }

    /// Reef Crystals label: Ca 440–460, Mg 1.230–1.280, KH 9,3–10,3 at density 1,024 (≈ 31,87 ‰ at 25 °C), 38 g/l.
    /// At 35 ‰ that is about Ca 495, Mg 1.382, KH 10,8 and 41,8 g/l (factor 0,9084, derived).
    @Test func otherReferenceSalinity() throws {
        let s = try #require(Density.salinity(relativeDensity: 1.024, temperature: 25))
        let label = SaltData(calcium: 450, magnesium: 1255, kh: 9.8, gramsPerLiter: 38, referenceSalinity: s)
        let n = label.normalized
        #expect(near(n.referenceSalinity, 35, 1e-12))
        #expect(near(n.calcium ?? 0, 495, 1) && near(n.magnesium ?? 0, 1382, 1) && near(n.kh ?? 0, 10.8, 0.05) && near(n.gramsPerLiter ?? 0, 41.83, 0.02))
        // Preparing water at the label's salinity needs exactly the label's 38 g/l and gives its values
        let r = SaltCalculator.freshWater(liters: 10, targetSalinity: s, salt: label)
        #expect(near(r.grams, 380, 1e-6))
        #expect(near(r.values[.calcium] ?? 0, 450, 1e-9))
    }

    @Test func profileDataSets() throws {
        // Old JSON (values at the top level) → measured data set from AquaCalculator
        let old = #"{"id":"acalc-1","name":"Testsalz","calcium":440,"magnesium":1300,"kh":11,"gramsPerLiter":38.5,"saltFactor":0.9,"isCustom":false}"#
        let p = try JSONDecoder().decode(SaltProfile.self, from: Data(old.utf8))
        #expect(p.manufacturer == nil)
        #expect(p.measured == SaltData(calcium: 440, magnesium: 1300, kh: 11, gramsPerLiter: 38.5, source: "AquaCalculator", saltFactor: 0.9))
        // Preferred set missing → the other one
        #expect(p.resolved(.manufacturer)?.set == .measured)
        var q = p
        q.manufacturer = SaltData(calcium: 450, magnesium: 1340, kh: 11.5, gramsPerLiter: 38.2)
        #expect(q.resolved(.manufacturer)?.set == .manufacturer && q.resolved(.measured)?.set == .measured)
        // New JSON round trip
        let back = try JSONDecoder().decode(SaltProfile.self, from: JSONEncoder().encode(q))
        #expect(back == q)
    }

    /// A manufacturer set without KH (and one without values): missing values come from the measured set, converted
    /// to 35 ‰ each with its own reference salinity.
    @Test func missingValuesAreBorrowed() throws {
        var p = SaltProfile(id: "x", name: "Grotech Coral Marine",
                            measured: SaltData(calcium: 400, magnesium: 1300, kh: 8, gramsPerLiter: 36))
        p.manufacturer = SaltData(calcium: 450, magnesium: 1420, kh: nil, gramsPerLiter: 35, referenceSalinity: 35)
        let r = try #require(p.resolved(.manufacturer))
        #expect(r.set == .manufacturer && r.borrowed == [.kh])
        #expect(r.data.calcium == 450 && r.data.kh == 8 && r.data.gramsPerLiter == 35)
        // Only the dosage known: Ca, Mg, KH from the measured set
        p.manufacturer = SaltData(calcium: nil, magnesium: nil, kh: nil, gramsPerLiter: 33.3)
        let d = try #require(p.resolved(.manufacturer))
        #expect(d.borrowed == [.calcium, .magnesium, .kh] && d.data.gramsPerLiter == 33.3 && d.data.magnesium == 1300)
        // Values but no dosage, and no other set: not usable
        let alone = SaltProfile(id: "y", name: "ATI Absolute Ocean", manufacturer: SaltData(calcium: 421, magnesium: 1313, kh: 7.5, gramsPerLiter: nil))
        #expect(alone.resolved(.manufacturer) == nil)
        // Missing values are left out of the prepared water
        let only = SaltData(calcium: 420, magnesium: nil, kh: nil, gramsPerLiter: 33.3)
        #expect(SaltCalculator.freshWater(liters: 10, targetSalinity: 35, salt: only).values.keys.sorted { $0.rawValue < $1.rawValue } == [.calcium])
        // Old JSON without a value still decodes
        let json = #"{"gramsPerLiter":33.3,"source":"x"}"#
        #expect(try JSONDecoder().decode(SaltData.self, from: Data(json.utf8)).missing == [.calcium, .magnesium, .kh])
    }
}

@Suite("Localized numbers")
struct NumberFormatTests {
    @Test func format() {
        #expect(NumberFormat.de(1234.5, 1) == "1.234,5")
        #expect(NumberFormat.de(9.3, 1, "°dKH") == "9,3 °dKH")
        #expect(NumberFormat.de(.nan, 1) == "–")
    }

    @Test func read() {
        #expect(NumberFormat.read("9,3") == 9.3)
        #expect(NumberFormat.read("1.234,5") == 1234.5)
        #expect(NumberFormat.read("1.0234") == 1.0234)
        #expect(NumberFormat.read("") == nil)
    }

    /// The region format of the device goes before the language (since 2026-12-05): Swiss German with a decimal point,
    /// English in Italy with a comma; without a region the language decides.
    @Test func regionBeforeLanguage() {
        NumberFormat.$overriddenLocale.withValue(Locale(identifier: "en_US")) {
            #expect(NumberFormat.de(1234.5, 1) == "1,234.5")
            #expect(!NumberFormat.decimalComma)
        }
        Language.$overridden.withValue(.en) {
            NumberFormat.$overriddenLocale.withValue(Locale(identifier: "en_IT")) {
                #expect(NumberFormat.de(2.5, 1) == "2,5")
                #expect(NumberFormat.decimalComma)
            }
            #expect(NumberFormat.de(2.5, 1) == "2.5")
        }
        NumberFormat.$overriddenLocale.withValue(Locale(identifier: "de_CH")) {
            #expect(NumberFormat.de(2.5, 1) == "2.5")
        }
    }

    /// Regions with other digits (Arabic, Persian, Bengali) still write Latin digits that read back (code review 2026-12-06).
    @Test func latinDigitsInEveryRegion() {
        for id in ["ar_EG", "fa_IR", "bn_BD", "mr_IN"] {
            NumberFormat.$overriddenLocale.withValue(Locale(identifier: id)) {
                let text = NumberFormat.de(12.5, 1)
                #expect(text.unicodeScalars.allSatisfy { $0.isASCII || !CharacterSet.decimalDigits.contains($0) }, "\(id): \(text)")
                #expect(NumberFormat.read(text) == 12.5, "\(id): \(text)")
            }
        }
    }

    @Test func localeFromHeader() {
        #expect(NumberFormat.locale(header: "de-CH")?.identifier == "de-CH")
        #expect(NumberFormat.locale(header: " en_US ")?.identifier == "en_US")
        #expect(NumberFormat.locale(header: "zh-Hans-CN") != nil)
        #expect(NumberFormat.locale(header: nil) == nil)
        #expect(NumberFormat.locale(header: "") == nil)
        #expect(NumberFormat.locale(header: "de;DROP") == nil)
        #expect(NumberFormat.locale(header: String(repeating: "a", count: 90)) == nil)
        // what macOS and browsers send for a region that differs from the language
        #expect(NumberFormat.locale(header: "de_DE@rg=chzzzz") != nil)
        #expect(NumberFormat.locale(header: "ar_EG@numbers=latn") != nil)
        #expect(NumberFormat.locale(header: "de-DE-u-nu-latn") != nil)
        #expect(NumberFormat.locale(header: "de_DE@rg=chzzzz;calendar=gregorian") != nil)
        #expect(NumberFormat.locale(header: "de_DE@rg=<b>") == nil)
        #expect(NumberFormat.locale(header: "de_DE@") == nil)
        // the region of the keyword decides the number format
        let swiss = NumberFormat.$overriddenLocale.withValue(NumberFormat.locale(header: "de_DE@rg=chzzzz")) { NumberFormat.de(1234.5, 1) }
        #expect(swiss == NumberFormat.$overriddenLocale.withValue(Locale(identifier: "de_CH")) { NumberFormat.de(1234.5, 1) })
    }
}

@Suite("Agents and JSON")
struct DosingAgentTests {
    @Test func catalog() {
        #expect(TestCatalog.profile("afrSolution")?.parameter == [.calcium, .kh])   // Mg only as a side effect
        #expect(Products.allForReefSolution.effect.magnesium > 0)
        #expect(TestCatalog.profile("bioMgPowder")?.parameter == [.magnesium])
        #expect(DosingAgent.nahco3.parameter == [.kh])
        var e = AgentSettings()
        e.purityPercent = 90
        #expect(near(DosingAgent.caCl2.dosingProduct(e).effect.calcium, 272.62 * 0.9, 0.05))
        #expect(DosingAgent.ballingB.dosingProduct().id == "ballingB")
    }

    @Test func settingsWithMissingKeys() throws {
        let e = try JSONDecoder().decode(AgentSettings.self, from: Data(#"{"purityPercent": 95}"#.utf8))
        #expect(e.purityPercent == 95 && e.doseStepMl == 0.1 && e.scoopWeights.isEmpty)
    }

    @Test func resultAsJSON() throws {
        let r = try DosingCalculator.correction(parameter: .kh, actual: 7.5, target: 8.5, volume: 480, dosingProduct: Products.allForReefSolution)
        let json = String(decoding: try JSONEncoder().encode(r), as: UTF8.self)
        #expect(json.contains(#""calcium":"#))   // parameters as object keys, not as an array
        #expect(try JSONDecoder().decode(CorrectionResult.self, from: Data(json.utf8)) == r)
    }
}

@Suite("Dosing profiles from AquaCalculator")
struct DosingProfileTests {
    // Test profiles (no values from AquaCalculator). All-For-Reef derived from the label: 40 mg Ca per ml
    // = 40 × 147,01 / 40,078 = 146,72 g CaCl₂·2H₂O per l; 5,6 °dKH per ml = 2,0 meq = 168,0 g NaHCO₃ per l (derived).
    let afr = DosingProfile(id: "afr-test", name: "Tropic Marin - AllForReef", calcium: 146.72, alkalinity: 168.0,
                           nahco3Fraction: 100, magnesium: 0, mgcl2Fraction: 100, containerCalcium: "C/A", containerKH: "",
                           nameCalcium: "AllForReef")
    // Invented two-container set with a mixed buffer salt (80 % NaHCO₃, 20 % Na₂CO₃)
    let tmBalling = DosingProfile(id: "balling-test", name: "Test-Balling Flüssigset", calcium: 76,
                                 alkalinity: 80, nahco3Fraction: 80, magnesium: 0, containerCalcium: "A",
                                 containerKH: "B", containerMagnesium: "-")
    // Classic Balling (73,5 g CaCl₂·2H₂O, 84 g NaHCO₃ per l) with too little MgCl₂ as an example for the check
    let hw = DosingProfile(id: "hw-test", name: "H.W. Balling (Original)", calcium: 73.5, alkalinity: 84,
                          magnesium: 17, containerCalcium: "C", containerKH: "A", containerMagnesium: "M")

    @Test func allForReefMatchesLabel() throws {
        #expect(near(afr.calciumPerMl, 40.0, 0.05))          // label: 20.000 mg per 500 ml
        #expect(near(afr.khPerMl, 5.6, 0.06))               // label: 2.800 °dKH per 500 ml
        let k = try #require(afr.profileComponents.first)
        #expect(afr.profileComponents.count == 1)                // Ca and KH in the same container
        #expect(k.parameter == [.calcium, .kh])
        #expect(k.name == "AllForReef")
    }

    @Test func agentSelection() throws {
        let e = AgentSettings()
        let builtIn = try #require(AgentSelection.dosingProduct(id: "nahco3", parameter: .kh, settings: e, profile: nil))
        #expect(builtIn.dosingProduct == DosingAgent.nahco3.dosingProduct(e) && builtIn.messages.isEmpty)
        let b = try #require(AgentSelection.dosingProduct(id: "balling-test", parameter: .kh, settings: e, profile: tmBalling))
        #expect(b.dosingProduct.effect.kh > 0 && b.dosingProduct.effect.calcium == 0)
        #expect(b.messages.first?.text.contains("Lösung „Lösung B“") == true)
        let mg = try #require(AgentSelection.dosingProduct(id: "balling-test", parameter: .magnesium, settings: e, profile: tmBalling))
        #expect(mg.dosingProduct.effect == Effect())
        #expect(AgentSelection.dosingProduct(id: "gibtsnicht", parameter: .kh, settings: e, profile: nil) == nil)
        #expect(AgentSelection.dosingProduct(id: "other-profile", parameter: .kh, settings: e, profile: tmBalling) == nil)
    }

    @Test func twoContainersAndMixedSalt() throws {
        #expect(tmBalling.profileComponents.map(\.containerLetter) == ["A", "B"])
        // 80 % NaHCO₃ + 20 % Na₂CO₃: 80 g/l → 0,8 × 80 × 11,90 + 0,2 × 80 × 18,87 ≈ 1,064 meq per ml (derived)
        #expect(near(tmBalling.meqPerMl, 1.064, 0.005))
        #expect(tmBalling.checkNotes.isEmpty)
        let kh = try #require(tmBalling.component(for: .kh))
        #expect(kh.dosingProduct.effect.calcium == 0 && kh.dosingProduct.effect.kh > 0)
        #expect(kh.name == "Lösung B")
    }

    @Test func classicBallingAndCheck() {
        #expect(hw.profileComponents.count == 3)
        #expect(near(hw.calciumPerMl, Products.ballingA().effect.calcium, 0.01))   // 73,5 g/l = default Part A
        #expect(hw.checkNotes.count == 1)                                        // Mg only 17 g/l
        #expect(hw.uncertain)
    }

    @Test func sodiumCarbonateInName() {
        // Name says Na₂CO₃, but 53 g buffer salt stored as NaHCO₃ → 0,63 meq against 0,97 meq Ca (invented example)
        let z = DosingProfile(id: "z", name: "Beispiel-Balling \"Na2CO3\"", calcium: 71.6, alkalinity: 53,
                             magnesium: 0, containerCalcium: "1", containerKH: "2")
        #expect(z.checkNotes.contains { $0.contains("Na₂CO₃") })
        #expect(near(z.equivalenceRatio ?? 0, 1.54, 0.01))
        // Concentrates with different amounts per component are no reason for a check
        let concentration = DosingProfile(id: "k", name: "Fauna Marin - Balling Light", calcium: 400, alkalinity: 100,
                                magnesium: 400, containerCalcium: "1", containerKH: "2", containerMagnesium: "3")
        #expect(concentration.checkNotes.isEmpty)
    }

    @Test func correctionWithProfileComponent() throws {
        let kh = try #require(tmBalling.component(for: .kh))
        let r = try DosingCalculator.correction(parameter: .kh, actual: 8, target: 9, volume: 480, dosingProduct: kh.dosingProduct)
        #expect(near(r.totalAmount, 480 / tmBalling.khPerMl, 0.01))
        #expect(r.sideEffect.isEmpty)
    }
}

@Suite("Tank volume")
struct TankVolumeTests {
    // Invented example tank
    @Test func mainTankOuterDimensions() throws {
        let r = try #require(TankVolume.calculate(partLength: 150, breadth: 60, waterLevel: 50, outerDimensions: true,
                                                   wallThicknessMm: 10, dividers: nil, deductionPercent: 15))
        #expect(near(r.lengthInner, 148, 1e-9) && near(r.breadthInner, 58, 1e-9))
        #expect(near(r.gross, 429.2, 0.1))          // 148 × 58 × 50 / 1000
        #expect(near(r.net, 364.8, 0.1))           // rock 15 %
    }

    @Test func sumpChambers() throws {
        // Technical tank 100 × 42 cm outer, glass 6 mm → inner 98,8 × 40,8 cm; chambers with inner length
        let breadth = try #require(TankVolume.calculate(partLength: 100, breadth: 42, waterLevel: 1, outerDimensions: true,
                                                        wallThicknessMm: 6, dividers: nil, deductionPercent: nil)).breadthInner
        #expect(near(breadth, 40.8, 1e-9))
        let topUp = try #require(TankVolume.calculate(partLength: 20, breadth: breadth, waterLevel: 35, outerDimensions: false,
                                                           wallThicknessMm: nil, dividers: nil, deductionPercent: nil))
        let pump = try #require(TankVolume.calculate(partLength: 30, breadth: breadth, waterLevel: 25, outerDimensions: false,
                                                       wallThicknessMm: nil, dividers: nil, deductionPercent: nil))
        let filter = try #require(TankVolume.calculate(partLength: 45, breadth: breadth, waterLevel: 30, outerDimensions: false,
                                                        wallThicknessMm: nil, dividers: nil, deductionPercent: 30))
        #expect(near(topUp.gross, 28.56, 0.01))     // 20 × 40,8 × 35
        #expect(near(pump.gross, 30.6, 0.01))       // 30 × 40,8 × 25
        #expect(near(filter.gross, 55.08, 0.01))    // 45 × 40,8 × 30
        #expect(near(filter.net, 38.56, 0.01))      // live rock 30 %
    }

    @Test func dividersAndLimits() throws {
        // 2 baffles of 8 mm shorten the length by 1,6 cm
        let r = try #require(TankVolume.calculate(partLength: 100, breadth: 40, waterLevel: 30, outerDimensions: false,
                                                   wallThicknessMm: 8, dividers: 2, deductionPercent: nil))
        #expect(near(r.lengthInner, 98.4, 1e-9) && near(r.gross, 118.08, 1e-9) && r.net == r.gross)
        #expect(TankVolume.calculate(partLength: 100, breadth: nil, waterLevel: 30, outerDimensions: false,
                                      wallThicknessMm: nil, dividers: nil, deductionPercent: nil) == nil)
        #expect(TankVolume.calculate(partLength: 2, breadth: 2, waterLevel: 30, outerDimensions: true,
                                      wallThicknessMm: 15, dividers: nil, deductionPercent: nil) == nil)   // walls thicker than the dimension
        let full = try #require(TankVolume.calculate(partLength: 10, breadth: 10, waterLevel: 10, outerDimensions: false,
                                                      wallThicknessMm: nil, dividers: nil, deductionPercent: 150))
        #expect(near(full.net, 0.05, 1e-9))         // deduction capped at 95 %
    }
}

@Suite("Languages")
struct LanguageTests {
    @Test func languageFromCode() {
        #expect(Language.detect(acceptLanguage: "it-IT,it;q=0.9,de;q=0.8") == .it)
        #expect(Language.detect(acceptLanguage: "en-GB,en;q=0.9") == .en)
        #expect(Language.detect(acceptLanguage: "fr-FR") == .de)
        #expect(Language.detect(acceptLanguage: nil) == .de)
        #expect(Language.detect(["fr", "it"]) == .it)
    }

    @Test func numbersAndMessagesPerLanguage() {
        Language.$overridden.withValue(.en) {
            #expect(NumberFormat.de(1234.5, 1) == "1,234.5")
            #expect(Parameter.calcium.name == "Calcium")
            #expect(DosingError.daysInvalid.text.hasPrefix("Enter"))
        }
        Language.$overridden.withValue(.it) {
            #expect(NumberFormat.de(1234.5, 1) == "1234,5")    // Italian: thousands separator only from five digits (CLDR)
            #expect(NumberFormat.de(12345.5, 1) == "12.345,5")
            #expect(Parameter.calcium.name == "Calcio")
            #expect(DosingAgent.ballingA.groupName == "Metodo Balling")
        }
        #expect(NumberFormat.de(1234.5, 1) == "1.234,5")
        #expect(Parameter.magnesium.name == "Magnesium")
    }

    @Test func textIDsAndPlaceholders() {
        let table: [String: (de: String, it: String, en: String)] = [
            "x.full": ("{a} und {b}", "{a} e {b}", "{a} and {b}"),
            "x.noItalian": ("Deutsch", "", "English"),
            "x.empty": ("", "", ""),
        ]
        Language.$overridden.withValue(.it) {
            #expect(localizedText("x.full", ["a": "{b}", "b": "2"], in: table) == "{b} e 2")    // one pass only
            #expect(localizedText("x.noItalian", [:], in: table) == "English")                  // fallback English
            #expect(localizedText("x.empty", [:], in: table) == "x.empty")                      // then the ID
            #expect(localizedText("x.unknown", [:], in: table) == "x.unknown")
            #expect(localizedText("x.full", ["a": "1"], in: table) == "1 e {b}")                // missing value stays
        }
        #expect(T("salt.spreadOverDays", ["days": "3", "max": "0,5"]) == "Auf 3 Tage verteilen (höchstens 0,5 ‰ pro Tag).")
    }

    @Test func dictionaryIsComplete() {
        let pattern = /\{([A-Za-z0-9]+)\}/
        for (id, entry) in kernelTexts {
            #expect(id.wholeMatch(of: /[a-z]+\.[A-Za-z0-9]+/) != nil, "ID \(id)")
            #expect(!entry.de.isEmpty && !entry.it.isEmpty && !entry.en.isEmpty, "Translation missing: \(id)")
            let names = { (s: String) in Set(s.matches(of: pattern).map { String($0.1) }) }
            #expect(names(entry.de) == names(entry.it) && names(entry.de) == names(entry.en), "Placeholders differ: \(id)")
        }
    }
}

@Suite("Dosing units")
struct DosingUnitTests {
    @Test func wordsBecomeIds() {
        #expect(DosingUnitWord.normalized("Messlöffel") == "scoops" && DosingUnitWord.normalized("misurini") == "scoops")
        #expect(DosingUnitWord.normalized(" Tropfen ") == "drops" && DosingUnitWord.normalized("Capsule") == "capsules")
        #expect(DosingUnitWord.normalized("ml") == "ml" && DosingUnitWord.normalized("Pumpstöße") == "Pumpstöße")
    }
}

@Suite("Dosing profiles of the own catalog")
struct CatalogProfileTests {
    // Invented three-part system: A 50 mg Ca per ml (max 20 ml/100 l/day), B 2 °dKH·l per ml, C 25 mg Mg per g powder
    let system = DosingProfile(id: "test-system", name: "Test-System", manufacturer: "Testfirma", solutions: [
        .init(name: "Teil A", calcium: 50, maxPer100lPerDay: 20),
        .init(name: "Teil B", kh: 2),
        .init(name: "Teil C", unit: .g, magnesium: 25),
    ], source: "https://example.org", sourceDate: "2026-11-20", remark: "Unvollständig: Grenze für B fehlt")

    @Test func componentsFromSolutions() throws {
        #expect(system.isCatalog && system.parameter == [.calcium, .magnesium, .kh])
        let a = try #require(system.component(for: .calcium))
        #expect(a.name == "Teil A" && a.dosingProduct.effect.calcium == 50 && a.dosingProduct.maxPer100lPerDay == 20)
        let c = try #require(system.component(for: .magnesium))
        #expect(c.dosingProduct.unit == .g && c.dosingProduct.effect.magnesium == 25)
        #expect(system.checkNotes.isEmpty && system.equivalenceRatio == nil)
    }

    @Test func manufacturerLimitSpreadsOverDays() throws {
        // 200 l from 400 to 440 mg/l: 40 × 200 / 50 = 160 ml; limit 20 ml/100 l → 40 ml per day → 4 days
        let a = try #require(system.component(for: .calcium)).dosingProduct
        let r = try DosingCalculator.correction(parameter: .calcium, actual: 400, target: 440, volume: 200, dosingProduct: a)
        #expect(near(r.totalAmount, 160, 0.01) && r.days == 4)
    }

    @Test func messagesNameTheSource() throws {
        let e = AgentSettings()
        let kh = try #require(AgentSelection.dosingProduct(id: "test-system", parameter: .kh, settings: e, profile: system))
        #expect(kh.messages.contains { $0.text.contains("Teil B") })
        #expect(kh.messages.contains { $0.text.hasPrefix("Unvollständig") })
    }

    @Test func strongestSolutionPerValue() throws {
        // Invented: A carries a little Mg besides Ca, C is the magnesium solution
        let p = DosingProfile(id: "x", name: "X", manufacturer: "Y", solutions: [
            .init(name: "A", calcium: 60, magnesium: 1.5), .init(name: "B", kh: 8), .init(name: "C", magnesium: 98)])
        #expect(try #require(p.component(for: .magnesium)).name == "C")
        #expect(try #require(p.component(for: .calcium)).name == "A")
    }

    @Test func decodesWithoutGramFields() throws {
        let json = #"{"id":"x","name":"X","manufacturer":"Y","solutions":[{"name":"A","unit":"ml","calcium":40}]}"#
        let p = try JSONDecoder().decode(DosingProfile.self, from: Data(json.utf8))
        #expect(p.isCatalog && p.calcium == 0 && !p.deprecated && p.component(for: .calcium) != nil)
    }
}

@Suite("Version")
struct VersionTests {
    @Test func newerVersions() {
        #expect(AppVersion.isNewer("2026.12.1", than: "2026.12.0"))
        #expect(AppVersion.isNewer("2027.1.0", than: "2026.12.3"))
        #expect(AppVersion.isNewer("2026.12.10", than: "2026.12.9"))   // numbers, not text
        #expect(!AppVersion.isNewer("2026.12.0", than: "2026.12.0"))
        #expect(!AppVersion.isNewer("2026.11.5", than: "2026.12.0"))
        #expect(!AppVersion.isNewer("0.3.2", than: "2026.12.0"))
        // with the pre-release stage: betas of one version share its number
        #expect(AppVersion.isNewer("2026.12.0", stage: "beta.5", than: "2026.12.0", stage: "beta.4"))
        #expect(AppVersion.isNewer("2026.12.0", stage: "beta.10", than: "2026.12.0", stage: "beta.9"))
        #expect(AppVersion.isNewer("2026.12.0", stage: nil, than: "2026.12.0", stage: "beta.5"))
        #expect(AppVersion.isNewer("2026.12.0", stage: "rc.1", than: "2026.12.0", stage: "beta.7"))
        #expect(!AppVersion.isNewer("2026.12.0", stage: "beta.4", than: "2026.12.0", stage: "beta.4"))
        #expect(!AppVersion.isNewer("2026.12.0", stage: "beta.5", than: "2026.12.0", stage: nil))
        #expect(!AppVersion.isNewer("2026.12.0", stage: nil, than: "2026.12.0", stage: nil))
        #expect(AppVersion.isNewer("2026.12.1", stage: "beta.1", than: "2026.12.0", stage: nil))
    }

    /// The Mac app takes its version from the xcconfig; server and web app from `AppVersion`. Both must be equal.
    @Test func versionMatchesXcconfig() throws {
        let url = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../Config/ReefVista.xcconfig")
        let text = try String(contentsOf: url, encoding: .utf8)
        let line = try #require(text.split(separator: "\n").first { $0.hasPrefix("MARKETING_VERSION") })
        #expect(line.split(separator: "=").last?.trimmingCharacters(in: .whitespaces) == AppVersion.version)
        #expect(AppVersion.version.split(separator: ".").count == 3 && AppVersion.apiVersion >= 1)
        // the shown version carries the pre-release stage, the version itself stays digits only (macOS needs that)
        #expect(AppVersion.version.allSatisfy { $0.isNumber || $0 == "." })
        #expect(AppVersion.label == AppVersion.label(AppVersion.version, stage: AppVersion.stage))
        #expect(AppVersion.label("2026.12.0", stage: "beta.2") == "2026.12.0 Beta 2")
        #expect(AppVersion.label("2026.12.0", stage: "beta") == "2026.12.0 Beta")
        #expect(AppVersion.label("2026.12.0", stage: nil) == "2026.12.0")
        // Home Assistant add-on (since 2026-12-01): its version is the tag of the image the Supervisor pulls, so a pre-release carries
        // its stage („2026.12.0-beta.4“): the release pipeline tags pre-release images only with the full version and „beta“
        let addon = try String(contentsOf: URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../../homeassistant/reefvista/config.yaml"), encoding: .utf8)
        let addonLine = try #require(addon.split(separator: "\n").first { $0.hasPrefix("version:") })
        #expect(addonLine.dropFirst("version:".count).trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\"")) == AppVersion.version + (AppVersion.stage.map { "-" + $0 } ?? ""))
    }
}

/// Measuring scoops are dosed whole (since 2026-11-27): the amounts are rounded and the rise follows the rounded amount.
/// Invented product: 1.000 mg Ca per scoop, in 100 l = 10 mg/l per scoop.
@Suite("Whole measuring scoops")
struct WholeScoopTests {
    static func scoop(max: Double? = nil) -> Product {
        Product(id: "test-scoop", name: "Test", unit: .measuringScoop, effect: Effect(calcium: 1000), maxPer100lPerDay: max)
    }

    @Test func correctionRoundsAndCorrectsTheRise() throws {
        // 33 mg/l needed = 3,3 scoops → 3 scoops, rise 30 instead of 33
        let r = try DosingCalculator.correction(parameter: .calcium, actual: 400, target: 433, volume: 100, dosingProduct: Self.scoop(),
                                                limits: DailyLimits(calcium: 50, magnesium: 100, kh: 1))
        #expect(r.totalAmount == 3 && r.perDay == 3 && r.days == 1 && abs(r.increase - 30) < 1e-9)
        #expect(r.messages.contains { $0.level == .info && $0.text.contains("3,30") })
    }

    @Test func correctionKeepsWholeAmountsPerDayWithinTheLimit() throws {
        // Limit 2,5 scoops per day → at most 2 whole; 6,8 scoops → 7 in total (not 4 days × 2 = 8, +80 instead of +68; code review 30):
        // 4 days, 2 per day, the last day 1
        let r = try DosingCalculator.correction(parameter: .calcium, actual: 400, target: 468, volume: 100, dosingProduct: Self.scoop(max: 2.5))
        #expect(r.maxAmountPerDay == 2 && r.days == 4 && r.perDay == 2 && r.totalAmount == 7 && abs(r.increase - 70) < 1e-9)
        #expect(r.perDay <= 2.5)
    }

    /// Example of the code review: Bio-Magnesium powder, 50 l, +23 mg/l = 1,15 spoons → 1 spoon (+20), not 2 (+40).
    @Test func roundingNeverAddsUpAboveTheTarget() throws {
        let r = try DosingCalculator.correction(parameter: .magnesium, actual: 1300, target: 1323, volume: 50,
                                             dosingProduct: Products.bioMagnesiumPowder())
        #expect(r.totalAmount == 1 && r.days == 1 && abs(r.increase - 20) < 1e-9)
    }

    /// A daily limit of 0 is refused instead of crashing (code review 29); the consumption calculation keeps the limit (32).
    @Test func dailyLimitsAreChecked() throws {
        #expect(throws: DosingError.limitInvalid(.kh)) {
            try DosingCalculator.correction(parameter: .kh, actual: 7, target: 8, volume: 100, dosingProduct: Products.allForReefSolution,
                                           limits: DailyLimits(calcium: 50, magnesium: 100, kh: 0))
        }
        // KH 7 → 7 in 7 days with 0 ml so far, target 12 in 7 days would be +5/7 per day above consumption; with 0,5 per day it is limited
        let free = try DosingCalculator.consumption(parameter: .kh, firstMeasurement: 7, lastMeasurement: 7, days: 7, previousDailyAmount: 0,
                                                   volume: 100, dosingProduct: Products.allForReefSolution, target: 12, adjustmentDays: 1)
        let limited = try DosingCalculator.consumption(parameter: .kh, firstMeasurement: 7, lastMeasurement: 7, days: 7, previousDailyAmount: 0,
                                                      volume: 100, dosingProduct: Products.allForReefSolution, target: 12, adjustmentDays: 1,
                                                      limits: DailyLimits(calcium: 50, magnesium: 100, kh: 0.5))
        let e = Products.allForReefSolution.rise(.kh, volume: 100)
        #expect(free.recommendedDailyAmount * e > 0.5)
        #expect(abs(limited.recommendedDailyAmount * e - 0.5) < 1e-9 || limited.recommendedDailyAmount * e < 0.5)
        #expect(limited.messages.contains { $0.level == .warning })
    }

    @Test func lessThanHalfAScoopMeansNoAddition() throws {
        let r = try DosingCalculator.correction(parameter: .calcium, actual: 400, target: 404, volume: 100, dosingProduct: Self.scoop())
        #expect(r.totalAmount == 0 && r.days == 0 && r.increase == 0)
    }

    @Test func consumptionRoundsTheDailyAmount() throws {
        // Previous 2 scoops/day (20 mg/l), value falls 3 mg/l per day → consumption 23 mg/l/day = 2,3 scoops → 2 scoops, −3 mg/l per day
        let r = try DosingCalculator.consumption(parameter: .calcium, firstMeasurement: 430, lastMeasurement: 421, days: 3,
                                                 previousDailyAmount: 2, volume: 100, dosingProduct: Self.scoop())
        #expect(r.recommendedDailyAmount == 2 && r.maintenanceAmount == 2)
        #expect(r.messages.contains { $0.text.contains("−3,0") || $0.text.contains("-3,0") })
    }

    @Test func millilitresStayExact() throws {
        var p = Self.scoop(); p.unit = .ml
        let r = try DosingCalculator.correction(parameter: .calcium, actual: 400, target: 433, volume: 100, dosingProduct: p)
        #expect(abs(r.totalAmount - 3.3) < 1e-9 && abs(r.increase - 33) < 1e-9)
    }
}

/// Conversion tables of water tests (since 2026-11-27). Invented table values.
@Suite("Reading tables")
struct ReadingTableTests {
    static let table = ReadingTable(unit: "ml", rows: [[0.2, 10], [0, 14], [0.1, 12.5]])

    @Test func interpolatesBetweenRows() throws {
        #expect(Self.table.value(for: 0.1) == 12.5)                               // exact row (rows unsorted on input)
        #expect(abs(try #require(Self.table.value(for: 0.15)) - 11.25) < 1e-9)    // halfway between 12,5 and 10
        #expect(Self.table.value(for: 0) == 14 && Self.table.value(for: 0.2) == 10)
        #expect(Self.table.value(for: 0.25) == nil && Self.table.value(for: -0.01) == nil)
        #expect(Self.table.nearestRow(to: 0.12) == 2)
    }

    @Test func cleanUpSortsAndRejectsTooLittle() {
        let t = ReadingTable(unit: "  ml ", rows: [[0.2, 10], [0, 14], [0.2, 9], [1], [.nan, 3]]).cleanedUp()
        #expect(t == ReadingTable(unit: "ml", rows: [[0, 14], [0.2, 10]]))
        #expect(ReadingTable(unit: "ml", rows: [[0, 1]]).cleanedUp() == nil)
        #expect(ReadingTable(unit: " ", rows: [[0, 1], [1, 2]]).cleanedUp() == nil)
    }
}
