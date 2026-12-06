import Foundation
import ReefCore

/// Example of an own additive that a new installation brings along (since 2026-11-29): a carbon source to prepare yourself from vodka and
/// vinegar essence, acting like Red Sea NO3:PO4-X. It shows how own additives work (catalog additive as model with strength, recipe with
/// ingredient contents, notes and warnings) and can be changed or deleted like any own additive. Added once at the first setup
/// (`POST /api/setup`), all texts in German, Italian and English (the hint since 2026-12-06; until then in the language of the setup request).
///
/// Figures (derived, so marked): 840 ml vodka 37.5 % vol = 315 ml ethanol × 0.789 g/ml ≈ 248.5 g ethanol, carbon share 24.02/46.07 →
/// ≈ 129.6 g C; 160 ml vinegar essence 25 % (mass, density ≈ 1.03 g/ml) ≈ 41.2 g acetic acid, carbon share 24.02/60.05 → ≈ 16.5 g C;
/// together ≈ 146 g carbon per litre. The original contains ethanol 24–26 %, acetic acid 3–5 % and methanol 2 to under 3 % (Red Sea safety
/// data sheet), mid values ≈ 155.7 g carbon per litre at a density of 1.0 and ≈ 151 g at ≈ 0.97 g/ml (the data sheet does not say whether
/// the shares are by mass or volume); mean ≈ 153 g (derived). 146 / 153 ≈ 95 % → strength 95 %. Contents of ingredients from the labels
/// (vodka 37.5 % vol, vinegar essence 25 %); 6 bottles of 0.7 l and 2 bottles of 400 ml make exactly 5 l at 840 + 160 ml per litre.
enum OwnAdditiveExample {
    static let id = "own-no3po4x-diy"

    static func additive(language: Language) -> Additive {
        let name = "NP-Ex"  // short name of the example, the same in every language
        var a = Additive(id: id, name: name, category: .own, unit: "ml")
        a.manufacturer = "ReefVista"
        a.basedOn = "red-sea-no3-po4-x"
        a.strength = 95
        // in all three languages (since 2026-12-06): German in the field, Italian and English as translations
        let hints = (
            "Beispiel für ein eigenes Mittel, das du ändern oder löschen kannst: Wodka mit Essigessenz statt Red Sea NO3:PO4-X, rund 95 % der Kohlenstoffmenge des Originals (146 statt rund 153 g Kohlenstoff je Liter). Umstellung schrittweise über 1–2 Wochen, Nitrat und Phosphat zweimal pro Woche messen.",
            "Esempio di un prodotto proprio che puoi modificare o eliminare: vodka con essenza di aceto al posto di Red Sea NO3:PO4-X, circa il 95 % del carbonio dell'originale (146 invece di circa 153 g di carbonio per litro). Passa gradualmente in 1–2 settimane e misura nitrati e fosfati due volte a settimana.",
            "Example of an own additive that you can change or delete: vodka with vinegar essence instead of Red Sea NO3:PO4-X, about 95 % of the carbon of the original (146 instead of about 153 g carbon per litre). Switch over gradually within 1–2 weeks and measure nitrate and phosphate twice a week.")
        a.hint = hints.0
        a.translations = ["it": .init(hint: hints.1), "en": .init(hint: hints.2)]
        a.mix = MixRecipe(
            parts: [MixRecipe.Part(component: "1", name: LocalizedText(["de": "NP-Ex", "it": "NP-Ex", "en": "NP-Ex"]),
                                   liters: 1, basis: .solution, items: [
                MixRecipe.Item(name: LocalizedText(["de": "Wodka (klar, ohne Aroma und Zucker)", "it": "Vodka (liscia, senza aromi né zucchero)", "en": "Vodka (clear, no flavour or sugar)"]),
                               amount: 840, unit: "ml", percent: 37.5),
                MixRecipe.Item(name: LocalizedText(["de": "Essigessenz (klar, Lebensmittelqualität)", "it": "Essenza di aceto (chiara, per uso alimentare)", "en": "Vinegar essence (clear, food grade)"]),
                               amount: 160, unit: "ml", percent: 25),
            ])],
            notes: [
                LocalizedText(["de": "Das Rezept ist optimiert für 5 l: 6 Flaschen Wodka à 0,7 l (37,5 %) und 2 Flaschen Essigessenz à 400 ml (25 %).",
                               "it": "La ricetta è pensata per 5 l: 6 bottiglie di vodka da 0,7 l (37,5 %) e 2 bottiglie di essenza di aceto da 400 ml (25 %).",
                               "en": "The recipe is made for 5 l: 6 bottles of vodka of 0.7 l (37.5 %) and 2 bottles of vinegar essence of 400 ml (25 %)."]),
                LocalizedText(["de": "Kein Apfel- oder Weinessig, keine technische Essigsäure, kein Brennspiritus.",
                               "it": "Niente aceto di mele o di vino, niente acido acetico tecnico, niente alcol denaturato.",
                               "en": "No cider or wine vinegar, no technical acetic acid, no methylated spirit."]),
            ],
            warnings: [
                LocalizedText(["de": "Essigessenz 25 % ist ätzend: beim Ansetzen Handschuhe und Brille tragen.",
                               "it": "L'essenza di aceto al 25 % è corrosiva: durante la preparazione indossa guanti e occhiali.",
                               "en": "Vinegar essence 25 % is corrosive: wear gloves and goggles while mixing."]),
                LocalizedText(["de": "Die Mischung enthält ca. 32 % Alkohol und ist brennbar; in Glas oder HDPE verschlossen, kühl und dunkel lagern, nicht in Acryl.",
                               "it": "La miscela contiene circa il 32 % di alcol ed è infiammabile; conservala chiusa in vetro o HDPE, al fresco e al buio, non in acrilico.",
                               "en": "The mixture contains about 32 % alcohol and is flammable; store it closed in glass or HDPE, cool and dark, not in acrylic."]),
            ])
        return a
    }
}

extension Store {
    /// Adds the example own additive (first setup of a new installation); nothing happens if an own additive with its ID exists already.
    func addOwnAdditiveExample(language: Language) throws {
        var e = try settings()
        guard !e.agent.ownAdditives.contains(where: { $0.id == OwnAdditiveExample.id }) else { return }
        e.agent.ownAdditives.append(OwnAdditiveExample.additive(language: language))
        try setSettings(e)
    }

    /// Own additives made from the example before it had all languages (e.g. one copied by hand before 2026-11-29): a text in German only
    /// that equals a German text of the example gets its Italian and English, the hint too; amounts and values stay (since 2026-12-06,
    /// at every server start, does nothing once done). Returns how many own additives got translations.
    @discardableResult
    public func translateOwnAdditivesLikeTheExample() throws -> Int {
        var e = try settings()
        let example = OwnAdditiveExample.additive(language: .de)
        var known: [String: LocalizedText] = [:]
        let mix = example.mix
        for t in (mix?.notes ?? []) + (mix?.warnings ?? []) + (mix?.recipeNotes ?? []) + (mix?.parts.flatMap { $0.items.map(\.name) } ?? []) {
            if let de = t.texts["de"] { known[de] = t }
        }
        func upgraded(_ t: LocalizedText) -> LocalizedText {
            guard t.texts.count == 1, let de = t.texts["de"], let full = known[de] else { return t }
            return full
        }
        var changed = 0
        for i in e.agent.ownAdditives.indices {
            var a = e.agent.ownAdditives[i]
            let before = a
            if var m = a.mix {
                m.notes = m.notes.map(upgraded)
                m.warnings = m.warnings.map(upgraded)
                m.recipeNotes = m.recipeNotes.map(upgraded)
                for p in m.parts.indices { for k in m.parts[p].items.indices { m.parts[p].items[k].name = upgraded(m.parts[p].items[k].name) } }
                a.mix = m
            }
            if a.hint == example.hint, a.translations == nil { a.translations = example.translations }
            if a != before { e.agent.ownAdditives[i] = a; changed += 1 }
        }
        if changed > 0 { try setSettings(e) }
        return changed
    }
}
