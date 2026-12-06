import Foundation

/// Which product the dosing calculator uses for an agent ID: a built-in agent (`DosingAgent`) or the matching
/// solution of a dosing profile (AquaCalculator or own catalog), plus notes for display. Used by reefserver
/// (`/api/calculate/…`) and by the Mac app (offline calculation) so that both calculate identically.
public enum AgentSelection {
    /// ID of the dosing profile behind an agent ID, `nil` for built-in agents.
    public static func profileId(_ id: String) -> String? {
        DosingAgent(rawValue: id) == nil ? id : nil
    }

    /// `nil` if the ID is neither a built-in agent nor matches `profile`.
    public static func dosingProduct(id: String, parameter p: Parameter, settings: AgentSettings,
                               profile: DosingProfile?) -> (dosingProduct: Product, messages: [Message])? {
        if let m = DosingAgent(rawValue: id) { return (m.dosingProduct(settings), []) }
        guard let d = profile, d.id == id else { return nil }
        guard var k = d.component(for: p) else {
            // Empty effect: the calculator reports `dosing.noEffectOn`. The product name needs no translation, the profile name
            // (with the form, in German) does (since 2026-12-02).
            return (Product(id: id, name: d.productName ?? d.name, unit: .ml, effect: Effect()), [])
        }
        if k.dosingProduct.unit == .measuringScoop,   // own scoop weight (dosing calculator), else the catalog's
           let g = settings.scoopWeights[AgentSettings.scoopKey(form: d.id, component: k.containerLetter)] {
            k.dosingProduct.powderGramsPerUnit = g
        }
        let w = k.dosingProduct.effect
        let contentText = [w.calcium > 0 ? "\(NumberFormat.de(w.calcium, 1)) mg Ca" : nil, w.kh > 0 ? "\(NumberFormat.de(w.kh, 2)) °dKH·l" : nil,
                      w.magnesium > 0 ? "\(NumberFormat.de(w.magnesium, 1)) mg Mg" : nil].compactMap { $0 }.joined(separator: ", ")
        let unit = k.dosingProduct.unit.symbol
        var additional = d.isCatalog
            ? [Message(.info, T(k.dosingProduct.maxPer100lPerDay == nil ? "profile.fromManufacturerNoLimit" : "profile.fromManufacturer",
                                ["solution": k.name, "content": contentText, "unit": unit]))]
            : [Message(.info, T("profile.fromAquaCalculator", ["solution": k.name, "content": contentText]))]
        if let r = d.remark, !r.isEmpty { additional.append(Message(.warning, r)) }
        additional += d.checkNotes.map { Message(.warning, T("profile.checkLabel", ["note": $0])) }
        if let v = d.equivalenceRatio, v < 0.9 || v > 1.1 {
            additional.append(Message(.info, T("profile.notBalanced", ["ratio": NumberFormat.de(v, 2)])))
        }
        if d.deprecated { additional.append(Message(.warning, T("profile.markedOutdated"))) }
        // „Genau rechnen“ (since 2026-12-06): exact grams instead of whole scoops, with the weight of a scoop
        if k.dosingProduct.unit == .measuringScoop, settings.weighedForms.contains(d.id), let g = k.dosingProduct.powderGramsPerUnit, g > 0 {
            k.dosingProduct = k.dosingProduct.inGrams(scoopGrams: g)
            additional.append(Message(.info, T("dosing.inGrams", ["grams": NumberFormat.de(g, g == g.rounded() ? 0 : g * 10 == (g * 10).rounded() ? 1 : 2)])))
        }
        return (k.dosingProduct, additional)
    }
}
