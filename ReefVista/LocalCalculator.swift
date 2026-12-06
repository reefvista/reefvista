import Foundation
import ReefCore

/// Dosing and salt calculator on the Mac: the same ReefCore functions and the same product selection as the endpoints
/// `/api/calculate/…` of the server, with settings, dosing profiles and salts from the last load. This way the
/// calculators also work without a connection (flow as in Server/Sources/ReefServerLib/API.swift).
extension DataStore {
    private func dosingProduct(_ id: String, _ p: Parameter, _ e: FullSettings) -> (dosingProduct: Product, messages: [Message])? {
        let pid = AgentSelection.profileId(id)
        return AgentSelection.dosingProduct(id: id, parameter: p, settings: e.agent, profile: dosingProfiles.first { $0.id == pid })
    }

    func correction(agent: String, parameter p: Parameter, actual: Double, target: Double, currentDailyAmount: Double,
                   waterChange: WaterChange?) -> Calculation<CorrectionResult> {
        guard let e = fullSettings else { return Calculation(volume: 0, failure: tr("calculator.settingsMissing")) }
        guard let (pr, additional) = dosingProduct(agent, p, e) else { return Calculation(volume: e.volume, failure: tr("calculator.unknownProduct", ["agent": agent])) }
        do {
            var r = try DosingCalculator.correction(parameter: p, actual: actual, target: target, volume: e.volume, dosingProduct: pr,
                                                currentDailyAmount: pr.maxPer100lPerDay == nil ? 0 : currentDailyAmount,
                                                waterChange: waterChange, limits: e.limits, doseStep: e.agent.doseStepMl,
                                                targetMax: parameters[p.rawValue]?.max)
            r.messages += additional
            return Calculation(volume: e.volume, result: r)
        } catch {
            return Calculation(volume: e.volume, failure: error.text)
        }
    }

    func consumption(agent: String, parameter p: Parameter, firstMeasurement: Double, lastMeasurement: Double, days: Double,
                   previousDailyAmount: Double, waterChange: WaterChange?, target: Double?) -> Calculation<DosingCalculator.ConsumptionResult> {
        guard let e = fullSettings else { return Calculation(volume: 0, failure: tr("calculator.settingsMissing")) }
        guard let (pr, additional) = dosingProduct(agent, p, e) else { return Calculation(volume: e.volume, failure: tr("calculator.unknownProduct", ["agent": agent])) }
        do {
            var r = try DosingCalculator.consumption(parameter: p, firstMeasurement: firstMeasurement, lastMeasurement: lastMeasurement, days: days,
                                                previousDailyAmount: previousDailyAmount, volume: e.volume, dosingProduct: pr,
                                                waterChange: waterChange, target: target, adjustmentDays: 7, doseStep: e.agent.doseStepMl, limits: e.limits)
            r.messages += additional
            return Calculation(volume: e.volume, result: r)
        } catch {
            return Calculation(volume: e.volume, failure: error.text)
        }
    }

    private func saltProfile(_ id: String?) -> SaltProfile? {
        salts.first { $0.id == (id ?? fullSettings?.defaultSalt) } ?? salts.first
    }

    func freshWater(salt: String?, liters: Double, targetSalinity: Double, batchLiters: Double?, tankValues: [Parameter: Double] = [:]) -> SaltCalculation<SaltCalculator.FreshWater>? {
        guard let e = fullSettings, let s = saltProfile(salt) else { return nil }
        guard liters > 0, let v = s.resolved(saltDataSet) else {
            return SaltCalculation(salt: s, volume: e.volume, failure: tr("calculator.amountAndSaltPositive"))
        }
        let r = SaltCalculator.freshWater(liters: liters, targetSalinity: targetSalinity, salt: v.data, batchLiters: batchLiters)
        return SaltCalculation(salt: s, dataSet: v.set, data: v.data, borrowed: v.borrowed.isEmpty ? nil : v.borrowed, volume: e.volume,
                            result: SaltCalculator.withTankChange(r, liters: liters, tankVolume: e.volume, tankValues: tankValues))
    }

    /// Latest measured Ca, Mg, KH of the current tank with the time of the measurement (each from the newest measurement that has it),
    /// for „Letzte Messwerte übernehmen“ in the salt calculator.
    var latestTankReadings: [Parameter: (value: Double, time: Double)] {
        var v: [Parameter: (value: Double, time: Double)] = [:]
        for m in measurements {
            if v[.calcium] == nil, let x = m.calcium { v[.calcium] = (x, m.time) }
            if v[.magnesium] == nil, let x = m.magnesium { v[.magnesium] = (x, m.time) }
            if v[.kh] == nil, let x = m.kh { v[.kh] = (x, m.time) }
            if v.count == 3 { break }
        }
        return v
    }

    /// Water change that also brings the tank to the target salinity (like `POST /api/calculate/fresh-water` with `adjustTank`).
    func freshWaterAdjusting(salt: String?, liters: Double, targetSalinity: Double, batchLiters: Double?, salinity: Double?, density: Double?,
                             relativeDensity: Double?, temperature: Double?, tankValues: [Parameter: Double] = [:]) -> SaltCalculation<SaltCalculator.FreshWater>? {
        guard let e = fullSettings, let s = saltProfile(salt) else { return nil }
        guard liters > 0, let v = s.resolved(saltDataSet) else {
            return SaltCalculation(salt: s, volume: e.volume, failure: tr("calculator.amountAndSaltPositive"))
        }
        let borrowed = v.borrowed.isEmpty ? nil : v.borrowed
        let t = temperature ?? 25
        let actual: Double? = if let x = salinity { x }
            else if let d = density { Density.salinity(densityKgPerLiter: d, temperature: t) }
            else if let r = relativeDensity { Density.salinity(relativeDensity: r, temperature: t) }
            else { nil }
        guard let actual else { return SaltCalculation(salt: s, dataSet: v.set, data: v.data, borrowed: borrowed, volume: e.volume, failure: tr("calculator.readingOutOfRange")) }
        let r = SaltCalculator.freshWaterAdjusting(liters: liters, targetSalinity: targetSalinity, tankVolume: e.volume, tankSalinity: actual,
                                                   salt: v.data, batchLiters: batchLiters, maxPerDay: e.maxSalinityPerDay)
        return SaltCalculation(salt: s, dataSet: v.set, data: v.data, borrowed: borrowed, volume: e.volume, salinityActual: actual,
                               result: SaltCalculator.withTankChange(r, liters: liters, tankVolume: e.volume, tankValues: tankValues))
    }

    func saltCorrection(salt: String?, salinity: Double?, density: Double?, relativeDensity: Double?, temperature: Double?,
                       targetSalinity: Double) -> SaltCalculation<SaltCalculator.CorrectionResult>? {
        guard let e = fullSettings, let s = saltProfile(salt) else { return nil }
        guard let v = s.resolved(saltDataSet) else {
            return SaltCalculation(salt: s, volume: e.volume, failure: tr("calculator.amountAndSaltPositive"))
        }
        let borrowed = v.borrowed.isEmpty ? nil : v.borrowed
        let t = temperature ?? 25
        let actual: Double? = if let x = salinity { x }
            else if let d = density { Density.salinity(densityKgPerLiter: d, temperature: t) }
            else if let r = relativeDensity { Density.salinity(relativeDensity: r, temperature: t) }
            else { nil }
        guard let actual else { return SaltCalculation(salt: s, dataSet: v.set, data: v.data, borrowed: borrowed, volume: e.volume, failure: tr("calculator.readingOutOfRange")) }
        let r = SaltCalculator.correction(volume: e.volume, actualSalinity: actual, targetSalinity: targetSalinity, salt: v.data, maxPerDay: e.maxSalinityPerDay)
        return SaltCalculation(salt: s, dataSet: v.set, data: v.data, borrowed: borrowed, volume: e.volume, salinityActual: actual, result: r)
    }
}

extension Error {
    /// Message for the UI (calculation errors with their own text).
    var text: String { (self as? DosingError)?.text ?? localizedDescription }
}
