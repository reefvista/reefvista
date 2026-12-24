import Foundation

/// Text in several languages (`de`, `it`, `en`); a plain string in JSON counts for all of them.
public struct LocalizedText: Codable, Hashable, Sendable, ExpressibleByStringLiteral {
    public var texts: [String: String]
    public init(_ texts: [String: String]) { self.texts = texts }
    public init(stringLiteral value: String) { texts = ["de": value] }
    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let s = try? c.decode(String.self) { texts = ["de": s] } else { texts = try c.decode([String: String].self) }
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        if texts.count == 1, let s = texts["de"] { try c.encode(s) } else { try c.encode(texts) }
    }
    /// In the current language; missing: English, then German.
    public var text: String { texts[Language.current.rawValue] ?? texts["en"] ?? texts["de"] ?? texts.values.first ?? "" }
    /// After editing the text shown in the current language (since 2026-11-29): unchanged stays as it is with all languages, otherwise
    /// the current language gets the new text and the others stay (since 2026-12-06: editing in English adds the English text to a German
    /// one instead of replacing it; until then a text in one language only was replaced).
    public func edited(_ new: String) -> LocalizedText {
        if new == text { return self }
        var t = texts; t[Language.current.rawValue] = new
        return LocalizedText(t)
    }
}

/// How a solution is prepared from powder (since 2026-11-28, „Lösung ansetzen“ in the dosing calculator): per container (part) the
/// ingredients for the manufacturer's batch volume. Amounts scale linearly with the batch volume.
public struct MixRecipe: Codable, Hashable, Sendable {
    /// `solution`: dissolve, then fill up to the volume („auf 1 l Lösung“); `water`: add to the measured water („in 1 l Osmosewasser“,
    /// the finished solution is a little more).
    public enum Basis: String, Codable, Sendable { case solution, water }

    public struct Item: Codable, Hashable, Sendable {
        public var name: LocalizedText
        public var amount: Double
        /// "g" or "ml".
        public var unit: String
        /// Measuring scoops the manufacturer names for `amount` (e.g. 380 g = 16 scoops), if any.
        public var scoops: Double?
        /// Content of the ingredient `amount` refers to, in percent (e.g. vodka 37,5 % alcohol), and the content of the one the user has
        /// (since 2026-11-29): the amount is converted so that the solution keeps the same content of the active substance.
        public var percent: Double?
        public var actualPercent: Double?
        public init(name: LocalizedText, amount: Double, unit: String = "g", scoops: Double? = nil, percent: Double? = nil, actualPercent: Double? = nil) {
            self.name = name; self.amount = amount; self.unit = unit; self.scoops = scoops; self.percent = percent; self.actualPercent = actualPercent
        }
        /// Amount for the user's content (more of a weaker ingredient).
        public var converted: Double {
            guard let p = percent, p > 0, let q = actualPercent, q > 0 else { return amount }
            return amount * p / q
        }
        /// Content in use (the user's, else the recipe's).
        public var usedPercent: Double? { actualPercent ?? percent }
    }

    /// One container: a component of the form (`DosingComponentInfo.id`).
    public struct Part: Codable, Hashable, Sendable {
        public var component: String
        public var name: LocalizedText
        /// Batch volume of the manufacturer in liters.
        public var liters: Double
        public var basis: Basis
        public var items: [Item]
        public init(component: String, name: LocalizedText, liters: Double, basis: Basis, items: [Item]) {
            self.component = component; self.name = name; self.liters = liters; self.basis = basis; self.items = items
        }
    }

    public var parts: [Part]
    /// Further remarks of the manufacturer (in own words), e.g. that the solution gets hot.
    public var notes: [LocalizedText]
    /// Warnings (since 2026-11-29: corrosive, flammable …), shown as warnings.
    public var warnings: [LocalizedText]
    /// Notes that only hold for the contents in the recipe (e.g. „6 bottles of vodka 37,5 %“); left out once a content is changed.
    public var recipeNotes: [LocalizedText]
    public init(parts: [Part], notes: [LocalizedText] = [], warnings: [LocalizedText] = [], recipeNotes: [LocalizedText] = []) {
        self.parts = parts; self.notes = notes; self.warnings = warnings; self.recipeNotes = recipeNotes
    }
    enum CodingKeys: String, CodingKey { case parts, notes, warnings, recipeNotes }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        parts = try c.decode([Part].self, forKey: .parts)
        notes = try c.decodeIfPresent([LocalizedText].self, forKey: .notes) ?? []
        warnings = try c.decodeIfPresent([LocalizedText].self, forKey: .warnings) ?? []
        recipeNotes = try c.decodeIfPresent([LocalizedText].self, forKey: .recipeNotes) ?? []
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(parts, forKey: .parts)
        try c.encode(notes, forKey: .notes)
        if !warnings.isEmpty { try c.encode(warnings, forKey: .warnings) }
        if !recipeNotes.isEmpty { try c.encode(recipeNotes, forKey: .recipeNotes) }
    }
    /// A content differs from the recipe's.
    public var contentsChanged: Bool {
        parts.contains { $0.items.contains { i in i.actualPercent.map { $0 != i.percent } ?? false } }
    }

    /// Parts with a batch volume above 0 l: a recipe edited to 0 l would give infinite amounts (code review 38); such a part is left out.
    var usableParts: [Part] { parts.filter { $0.liters > 0 && $0.liters.isFinite } }

    /// Batch volume of the manufacturer if it is the same for all containers.
    public var defaultLiters: Double? {
        let v = Set(usableParts.map(\.liters))
        return v.count == 1 ? v.first : nil
    }

    /// Liquid ingredients of a part in ml for its own batch volume (contents converted).
    static func liquidMl(_ p: Part) -> Double { p.items.filter { $0.unit == "ml" }.reduce(0) { $0 + $1.converted } }
    static func liquidsOnly(_ p: Part) -> Bool { !p.items.isEmpty && p.items.allSatisfy { $0.unit == "ml" } }
    /// 1, or less when weaker ingredients no longer fit into the volume of a liquid-only `solution` part: the amounts are reduced to fit
    /// and the solution is weaker by this factor (since 2026-11-29).
    public var fitFactor: Double {
        usableParts.filter { $0.basis == .solution && Self.liquidsOnly($0) }.map { p in
            let ml = Self.liquidMl(p)
            return ml > p.liters * 1000 ? p.liters * 1000 / ml : 1
        }.min() ?? 1
    }
    /// Water to top up a liquid-only `solution` part in ml for `liters` (nil if nothing to top up).
    static func waterMl(_ p: Part, liters v: Double) -> Double? {
        guard p.basis == .solution, liquidsOnly(p) else { return nil }
        let w = (p.liters * 1000 - liquidMl(p)) * v / p.liters
        return w > 0.5 ? w : nil
    }

    /// One container for the batch volume `liters` (nil: the manufacturer's).
    public struct ScaledPart: Codable, Hashable, Sendable {
        public var component: String
        public var name: String
        public var liters: Double
        public var basis: Basis
        /// „1.900 g Calcium-Mix“, „≈ 80 Messlöffel“ added where the manufacturer names scoops.
        public var lines: [String]
    }

    public func scaled(liters: Double?) -> [ScaledPart] {
        usableParts.map { p in
            let v = liters.flatMap { $0 > 0 ? $0 : nil } ?? p.liters
            let f = v / p.liters * Self.partFit(p)
            var lines = p.items.map { i -> String in
                let a = i.converted * f
                var s = "\(Self.amountText(a, i.unit)) \(Self.nameWithPercent(i))"
                if let sc = i.scoops, sc > 0 { s += " " + T("mix.scoops", ["n": NumberFormat.de(max(1, (sc * f).rounded()), 0)]) }
                return s
            }
            if let w = Self.waterMl(p, liters: v) { lines.append(T("mix.waterLine", ["amount": Self.amountText(w, "ml")])) }
            return ScaledPart(component: p.component, name: p.name.text, liters: v, basis: p.basis, lines: lines)
        }
    }

    /// One step of the instructions with its pictogram (since 2026-11-28, like the steps of the test instructions).
    public struct Step: Codable, Hashable, Sendable {
        /// Pictogram: `containers`, `water` (start water), `measureWater`, `powder`, `dissolve`, `liquid`, `fillUp`, `label`.
        public var picture: String
        /// Short statement above the pictogram („3 l“, „2.000 g“, „25 ml“), if any.
        public var key: String?
        public var text: String
        /// Number of containers the `containers` pictogram shows (since 2026-12-03; nil = 3, as before).
        public var count: Int?
        /// Ingredients of the step as a list with the amounts set off (since 2026-12-03): the apps show `lead` and one line per container
        /// with the amounts in bold instead of `text`, which keeps everything in one sentence for other readers (MCP).
        public var lead: String? = nil
        public var groups: [Group]? = nil

        /// One container's ingredients in a step: „Balling Part C (Magnesium): 513 g …, 256 g …“.
        public struct Group: Codable, Hashable, Sendable {
            public var part: String?
            public var items: [Amount]
        }
        /// „513 g“ and „Magnesiumchlorid-Hexahydrat (MgCl₂·6H₂O)“.
        public struct Amount: Codable, Hashable, Sendable {
            public var amount: String
            public var name: String
        }
    }

    /// Everything the card „Lösung ansetzen“ shows, in the app language: `liters` = the user's batch volume (nil: the manufacturer's).
    public struct Sheet: Codable, Hashable, Sendable {
        public var liters: Double?
        public var defaultLiters: Double?
        public var parts: [ScaledPart]
        public var steps: [Step]
        public var notes: [String]
        public var warnings: [String] = []
        /// Below 1: the ingredients are too weak to fit, the solution is weaker by this factor.
        public var fitFactor: Double = 1
    }

    public func sheet(liters: Double?) -> Sheet {
        let l = liters.flatMap { $0 > 0 ? $0 : nil }
        func texts(_ x: [LocalizedText]) -> [String] { x.map(\.text).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty } }
        var n = texts(notes) + (contentsChanged ? [] : texts(recipeNotes))
        if fitFactor < 1 { n.insert(T("mix.weaker", ["percent": NumberFormat.de(fitFactor * 100, 0)]), at: 0) }
        // a kitchen scale shows 0,1 g at best
        if parts.contains(where: { p in p.items.contains { $0.unit == "g" && $0.converted > 0 && $0.converted * (l ?? p.liters) / p.liters < 1 } }) {
            n.append(T("mix.tinyAmount"))
        }
        return Sheet(liters: l, defaultLiters: defaultLiters, parts: scaled(liters: l), steps: steps(liters: l), notes: n, warnings: texts(warnings), fitFactor: fitFactor)
    }
    /// Factor that makes the liquids of a liquid-only solution part fit into its volume (1 if they fit).
    static func partFit(_ p: Part) -> Double {
        guard p.basis == .solution, liquidsOnly(p) else { return 1 }
        let ml = liquidMl(p)
        return ml > p.liters * 1000 ? p.liters * 1000 / ml : 1
    }
    /// „Wodka 37,5 % (klar, ohne Aroma)“: the content after the name, before a remark in brackets.
    static func nameWithPercent(_ i: Item) -> String {
        let n = i.name.text
        guard let c = i.usedPercent else { return n }
        if let r = n.range(of: " (") { return n[..<r.lowerBound] + " " + percentText(c) + n[r.lowerBound...] }
        return n + " " + percentText(c)
    }
    /// „37,5 %“.
    static func percentText(_ x: Double) -> String { "\(NumberFormat.de(x, x.rounded() == x ? 0 : 1)) %" }

    /// Steps in the app language for the scaled containers, one action per step. Containers with the same volume and basis share the
    /// water steps; otherwise one step per container. Amounts of several containers are listed per container in the text, the key
    /// above the pictogram shows the first. Recipes without powder (only liquids, e.g. a carbon source from vodka and vinegar) get no
    /// start water and no dissolving; when their liquids already make up the volume they are only mixed, without water.
    public func steps(liters: Double?) -> [Step] {
        let l = liters.flatMap { $0 > 0 ? $0 : nil }
        let volume = Self.volumeText
        typealias Scaled = (name: String, liters: Double, basis: Basis, powders: [String], liquids: [String], liquidLiters: Double, water: Double?,
                            start: Double)
        let scaledParts = usableParts.map { p -> Scaled in
            let v = l ?? p.liters, f = v / p.liters * Self.partFit(p)
            func text(_ i: Item) -> String { "\(Self.amountText(i.converted * f, i.unit)) \(Self.nameWithPercent(i))" }
            let ml = p.items.filter { $0.unit == "ml" }
            let grams = p.items.filter { $0.unit == "g" }.reduce(0) { $0 + $1.converted * f }
            return (p.name.text, v, p.basis, p.items.filter { $0.unit != "ml" }.map(text), ml.map(text),
                    ml.reduce(0) { $0 + $1.converted * f } / 1000, Self.waterMl(p, liters: v),
                    Self.startWater(v, grams: grams, liquids: ml.reduce(0) { $0 + $1.converted * f } / 1000))
        }
        guard let first = scaledParts.first else { return [] }
        let several = scaledParts.count > 1
        let anyPowder = scaledParts.contains { !$0.powders.isEmpty }
        /// Without powder the liquids alone make up the volume of a `solution` part: nothing to fill up (1 % tolerance).
        func liquidsOnly(_ p: Scaled) -> Bool { p.powders.isEmpty && p.liquidLiters >= p.liters * 0.99 }
        func list(_ k: KeyPath<Scaled, [String]>) -> String {
            scaledParts.filter { !$0[keyPath: k].isEmpty }
                .map { p in
                    let items = p[keyPath: k]
                    // the container's name only where the ingredients do not name it already („Balling Light Calcium-Mix“)
                    let named = !several || items.allSatisfy { $0.localizedCaseInsensitiveContains(p.name) }
                    return (named ? "" : "\(p.name): ") + items.joined(separator: ", ")
                }
                .joined(separator: "; ")
        }
        /// The same ingredients as `list`, per container with the amount apart from the name (amount = number and unit, as written).
        func groups(_ k: KeyPath<Scaled, [String]>) -> [Step.Group] {
            scaledParts.filter { !$0[keyPath: k].isEmpty }.map { p in
                let items = p[keyPath: k]
                let named = !several || items.allSatisfy { $0.localizedCaseInsensitiveContains(p.name) }
                return Step.Group(part: named ? nil : p.name, items: items.map { i in
                    let words = i.split(separator: " ", maxSplits: 2)
                    return words.count == 3 ? Step.Amount(amount: words[0] + " " + words[1], name: String(words[2])) : Step.Amount(amount: "", name: i)
                })
            }
        }
        func firstAmount(_ k: KeyPath<Scaled, [String]>) -> String? {
            scaledParts.lazy.compactMap { $0[keyPath: k].first }.first.map { String($0.split(separator: " ").prefix(2).joined(separator: " ")) }
        }
        var out: [Step] = []
        if several { out.append(Step(picture: "containers", key: "\(scaledParts.count) ×", text: T("mix.stepSeparate"), count: scaledParts.count)) }
        let same = scaledParts.allSatisfy { $0.basis == first.basis && $0.liters == first.liters }
        // start water: for a `solution` part only to dissolve powder in; for a `water` part always (it is the measured water). It
        // depends on the powder of each container (since 2026-12-03), so containers with different start water get a step each.
        // compared with the first container that has powder: a liquid-only first container needs no start water (code review 2026-12-06)
        let start = scaledParts.first { !$0.powders.isEmpty }?.start ?? first.start
        // no start water when the liquids of the recipe leave no room for it: the powder dissolves in them
        if same && (first.basis == .water || scaledParts.allSatisfy { $0.start == start || $0.powders.isEmpty }) {
            if first.basis == .water {
                out.append(Step(picture: "measureWater", key: volume(first.liters), text: T("mix.stepMeasureWater", ["volume": volume(first.liters)])))
            } else if anyPowder, start > 0 {
                out.append(Step(picture: "water", key: volume(start), text: T("mix.stepFillSolution", ["water": volume(start)])))
            }
        } else {
            for p in scaledParts {
                if p.basis == .water {
                    out.append(Step(picture: "measureWater", key: volume(p.liters), text: T("mix.stepPartMeasure", ["name": p.name, "volume": volume(p.liters)])))
                } else if !p.powders.isEmpty, p.start > 0 {
                    out.append(Step(picture: "water", key: volume(p.start), text: T("mix.stepPartWaterStart", ["name": p.name, "water": volume(p.start)])))
                }
            }
        }
        // without start water the powder dissolves in the liquids: these come first
        let liquidsFirst = scaledParts.contains { !$0.powders.isEmpty && !$0.liquids.isEmpty && $0.basis == .solution && $0.start == 0 }
        func addLiquids() {
            guard scaledParts.contains(where: { !$0.liquids.isEmpty }) else { return }
            out.append(Step(picture: "liquid", key: firstAmount(\.liquids),
                            text: T(anyPowder ? "mix.stepAddLiquids" : "mix.stepPourLiquids", ["list": list(\.liquids)]),
                            lead: T(anyPowder ? "mix.stepAddLiquidsLead" : "mix.stepPourLiquidsLead"), groups: groups(\.liquids)))
        }
        if liquidsFirst { addLiquids() }
        if anyPowder {
            out.append(Step(picture: "powder", key: firstAmount(\.powders), text: T("mix.stepAddPowder", ["list": list(\.powders)]),
                            lead: T("mix.stepAddPowderLead"), groups: groups(\.powders)))
            out.append(Step(picture: "dissolve", key: T("mix.keyDissolve"), text: T("mix.stepDissolve")))
        }
        if !liquidsFirst { addLiquids() }
        if same {
            if first.basis == .water {
                out.append(Step(picture: "dissolve", key: T("mix.keyMix"), text: T("mix.stepMixWater")))
            } else if scaledParts.allSatisfy(liquidsOnly) {
                out.append(Step(picture: "dissolve", key: T("mix.keyMix"), text: T("mix.stepMixOnly")))
            } else if !anyPowder, scaledParts.count == 1, let w = first.water {
                // liquids only: the water is an ingredient with its amount
                out.append(Step(picture: "fillUp", key: Self.amountText(w, "ml"), text: T("mix.stepFillUpWater", ["volume": volume(first.liters), "water": Self.amountText(w, "ml")])))
            } else {
                out.append(Step(picture: "fillUp", key: volume(first.liters), text: T("mix.stepFillUp", ["volume": volume(first.liters)])))
            }
        } else {
            for p in scaledParts where p.basis == .solution && !liquidsOnly(p) {
                out.append(Step(picture: "fillUp", key: volume(p.liters), text: T("mix.stepPartFillUp", ["name": p.name, "volume": volume(p.liters)])))
            }
        }
        out.append(Step(picture: "label", key: T("mix.keyLabel"), text: T("mix.stepLabel")))
        return out
    }

    /// Water to start with when filling up later: about three fifths of the volume (room for the powder), rounded to 0.1 l. With much
    /// powder (since 2026-12-03, e.g. Balling preset „Maximal“) less, so that the volume is not passed before filling up: a tenth of the
    /// volume stays free, the powder takes `powderMlPerGram` and the liquids of the recipe their volume; then rounded down. Batches below
    /// 1 l in steps of 10 ml, below 100 ml of 1 ml (code review 2026-12-24: 50 ml started with 100 ml of water). 0 = no room for water.
    static func startWater(_ liters: Double, grams: Double = 0, liquids: Double = 0) -> Double {
        let steps: Double = liters >= 1 ? 10 : liters >= 0.1 ? 100 : 1000   // per liter
        let room = liters * 0.9 - grams * powderMlPerGram / 1000 - liquids
        let usual = (liters * 0.6 * steps).rounded() / steps
        return max(liquids > 0 ? 0 : 1 / steps, room >= usual ? usual : (room * steps + 1e-9).rounded(.down) / steps)
    }
    /// Space a gram of powder takes in the solution, derived from the densities of the solid salts (Wikipedia infoboxes): MgCl₂·6H₂O
    /// 1.57 g/cm³ → 0.64 ml/g, MgSO₄·7H₂O 1.68 → 0.60, CaCl₂·2H₂O 1.85 → 0.54, NaHCO₃ 2.20 → 0.45 ml/g. Dissolved salts take less than
    /// their crystals, so 0.65 ml/g errs towards too little start water – filling up is always possible, pouring off is not.
    static let powderMlPerGram = 0.65

    /// „5 l“, „1,5 l“, „250 ml“.
    public static func volumeText(_ liters: Double) -> String {
        liters < 1 ? "\(NumberFormat.de((liters * 1000).rounded(), 0)) ml" : "\(NumberFormat.de(liters, liters.rounded() == liters ? 0 : (liters * 10).rounded() == liters * 10 ? 1 : 2)) l"
    }

    /// Whole grams from 100 g, one decimal from 10 g, two from 1 g and three below, without trailing zeros; ml likewise. Small amounts need
    /// them: 0,14 g KH₂PO₄ for 100 ml used to be shown as 0,1 g (code review 2026-12-24).
    static func amountText(_ a: Double, _ unit: String) -> String {
        let most = a >= 100 ? 0 : a >= 10 ? 1 : a >= 1 ? 2 : 3
        func rounded(_ d: Int) -> Double { let p = pow(10, Double(d)); return (a * p).rounded() / p }
        let d = (0...most).first { abs(rounded($0) - rounded(most)) < 1e-9 } ?? most
        return "\(NumberFormat.de(rounded(d), d)) \(unit)"
    }
}

/// A text written in one language with versions for other languages (notes of salts, tank parts and ongoing dosings, since 2026-12-06):
/// shown in the version of the app language, otherwise as written; editing in another language adds that version, editing in the
/// text's own language (`textLanguage`, older texts German) changes the text itself.
public enum TextVersions {
    public static func shown(_ text: String?, _ versions: [String: String]?, in language: Language = .current) -> String? {
        versions?[language.rawValue] ?? text
    }

    /// `new` as edited in `language`. Emptied in any language, the text is gone with all its versions (code review 2026-12-06: before,
    /// emptying it in another language than its own changed nothing, and deleting it in its own language left the versions shown).
    public static func edit(_ new: String?, text: inout String?, textLanguage: inout String?, versions: inout [String: String]?,
                            in language: Language = .current) {
        let v = (new ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : new
        guard v != shown(text, versions, in: language) else { return }
        guard v != nil else { text = nil; textLanguage = nil; versions = nil; return }
        if (text ?? "").isEmpty || language.rawValue == (textLanguage ?? Language.de.rawValue) {
            text = v
            textLanguage = v == nil ? nil : language.rawValue
        } else {
            var t = versions ?? [:]
            t[language.rawValue] = v
            versions = t.isEmpty ? nil : t
        }
    }
}
