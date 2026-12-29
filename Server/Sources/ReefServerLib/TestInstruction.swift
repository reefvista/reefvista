#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import Foundation
import Hummingbird
import ReefCore

/// Instructions for a water test (e.g. „Salifert Nitrat Profi-Test“) with steps and waiting times.
///
/// The texts are summarised in our own words; the manufacturer's package insert remains authoritative
/// (source per test in `source`). Editable in the app; the user sets `verified` after comparing.
public struct TestInstruction: Codable, Sendable, Equatable {
    enum CodingKeys: String, CodingKey { case id, manufacturer, name, parameter, measuringRange, source, steps, uncertain, safety, care, verified, own = "custom", colorFrom = "startColor", colorTo = "endColor", inputUnit, inputFactor, readingTable, translations, followUpTest, templateBase, templateChanged, templateUpdated }
    public struct Step: Codable, Sendable, Equatable {
    enum CodingKeys: String, CodingKey { case text, durationSeconds, pictogram, short, reagent, sample }
        public var text: String
        /// Waiting time in seconds; from 30 s the app offers a timer.
        public var durationSeconds: Int?
        /// Pictogram: `nil` = automatic from the text, "none" = no picture, otherwise the type (e.g. "swirl").
        public var pictogram: String?
        /// Key figure for the test card („2 ml“, „5 ×“); `nil` = derived from the text (in the apps).
        public var short: String?
        /// Reagent for the test card label („Mg-1“, „A“); `nil` = detected from the text, „-“ = no label.
        public var reagent: String?
        /// Sample colour after this step, if the derivation from the text does not fit: `start` (starting colour), `end`
        /// (end colour), `colorless`, `same` (no change) or „#rrggbb“; `nil` = derived from the text (in the apps).
        public var sample: String?
        public init(text: String, durationSeconds: Int? = nil, pictogram: String? = nil) {
            self.text = text
            self.durationSeconds = durationSeconds
            self.pictogram = pictogram
        }
    }

    public var id: String
    public var manufacturer: String
    public var name: String
    /// Measured value (`WaterParameter.rawValue`, e.g. "nitrat").
    public var parameter: String
    public var measuringRange: String?
    public var source: String?
    public var steps: [Step]
    /// Note on contradictions or uncertainties found during research.
    public var uncertain: String?
    /// Manufacturer safety notes (hazardous substances, protection); the apps show them as a warning box at the end of the page.
    public var safety: String?
    /// Cleaning and shelf life (rinsing after the measurement, storage); separate section at the end of the page, not a step.
    public var care: String?
    /// Compared with the package insert by the user.
    public var verified: Bool?
    /// Created or changed by the user (not overwritten when the templates are supplemented).
    public var own: Bool?
    /// Colour of the sample before and after the reaction (#RRGGBB) for the pictograms; `nil` = default per value.
    public var colorFrom: String?
    public var colorTo: String?
    /// Unit in which the instructions give the result, if it differs from the app unit (e.g. „ppm“ for Salifert),
    /// and the factor to the app unit (Salifert: 1 ppm = 1.023 mg/l according to the package insert). Both `nil` = no conversion.
    public var inputUnit: String?
    public var inputFactor: Double?
    /// Conversion table of the instructions (since 2026-11-27): value read off → result in the instruction unit (`inputUnit` or the
    /// app unit); the apps offer a field for the reading and interpolate linearly (`ReadingTable` in ReefCore).
    public var readingTable: ReadingTable?
    /// Translations per language („it“, „en“); if one is missing, the apps show the German text.
    /// Image type and colour gradient of the pictograms are always determined from the German text.
    public var translations: [String: Translation]?
    /// Combination test: ID of the test that continues with the same sample (e.g. calcium part → magnesium part). The apps
    /// link in both directions; they find the previous test through this field of the other test.
    public var followUpTest: String?
    /// Template an edited or verified instruction is based on, as `Store.templateHash` (since 2026-12-04); stored, not served.
    public var templateBase: String?
    /// Served only (since 2026-12-04): an edited or verified instruction of the catalog that differs from its template (the apps offer
    /// „↺ Template“), and whether the template changed after the user's version (the apps say so).
    public var templateChanged: Bool?
    public var templateUpdated: Bool?

    /// Translated texts of an instruction (same number of steps as the original).
    public struct Translation: Codable, Sendable, Equatable {
    enum CodingKeys: String, CodingKey { case name, measuringRange, source, uncertain, safety, care, steps }
        public var name: String?
        public var measuringRange: String?
        /// Only for a source in words („Beipackzettel …“); a web address needs none (since 2026-12-29).
        public var source: String?
        public var uncertain: String?
        public var safety: String?
        public var care: String?
        public var steps: [String]
        public init(name: String? = nil, measuringRange: String? = nil, uncertain: String? = nil, safety: String? = nil, care: String? = nil, steps: [String]) {
            self.name = name; self.measuringRange = measuringRange; self.uncertain = uncertain; self.safety = safety; self.care = care; self.steps = steps
        }
    }

    public init(id: String, manufacturer: String, name: String, parameter: String, measuringRange: String? = nil,
                source: String? = nil, steps: [Step], uncertain: String? = nil, verified: Bool? = nil, own: Bool? = nil) {
        self.id = id
        self.manufacturer = manufacturer
        self.name = name
        self.parameter = parameter
        self.measuringRange = measuringRange
        self.source = source
        self.steps = steps
        self.uncertain = uncertain
        self.verified = verified
        self.own = own
    }

    static let pictograms: Set<String> = ["none", "fill", "drops", "powder", "swirl", "wait", "titrate", "read", "colorChart", "comparator", "table", "calculate", "drawUp", "rinse", "shake", "setUp", "photometer", "wipe"]

    /// Discard invalid colours and image types (input from the editor).
    public mutating func cleanUp() {
        name = TextLimit.cut(name, TextLimit.name)
        manufacturer = TextLimit.cut(manufacturer, TextLimit.manufacturer)
        translations = translations?.mapValues { var u = $0; u.name = u.name.map { TextLimit.cut($0, TextLimit.name) }; return u }
        let hex = #"^#[0-9a-fA-F]{6}$"#
        if let f = colorFrom, f.range(of: hex, options: .regularExpression) == nil { colorFrom = nil }
        if let f = colorTo, f.range(of: hex, options: .regularExpression) == nil { colorTo = nil }
        for i in steps.indices where steps[i].pictogram.map({ !Self.pictograms.contains($0) }) ?? false { steps[i].pictogram = nil }
        // Conversion only with a unit and a plausible factor: the catalog has 20 and 30 (drops, diluted samples) and 1000 (mg/l → µg/l).
        // 0.1–10 used to drop those when such an instruction was edited or marked as verified (code review 2026-12-24)
        inputUnit = inputUnit.map { String($0.trimmingCharacters(in: .whitespaces).prefix(20)) }.flatMap { $0.isEmpty ? nil : $0 }
        if let f = inputFactor, !(0.0001...10_000).contains(f) { inputFactor = nil }
        if inputUnit == nil || inputFactor == nil { inputUnit = nil; inputFactor = nil }
        readingTable = readingTable?.cleanedUp()
        followUpTest = followUpTest.map { $0.trimmingCharacters(in: .whitespaces) }.flatMap { $0.isEmpty || $0 == id ? nil : $0 }
        for i in steps.indices {
            let k = steps[i].short?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            steps[i].short = k.isEmpty ? nil : String(k.prefix(14))
            let r = steps[i].reagent?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            steps[i].reagent = r.isEmpty ? nil : String(r.prefix(12))
        }
        // Translations only for known languages and with a matching number of steps
        let u = (translations ?? [:]).filter { ["it", "en"].contains($0.key) && $0.value.steps.count == steps.count }
        translations = u.isEmpty ? nil : u
    }

    /// Valid for display: name, manufacturer, valid value and at least one step.
    public var valid: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && !manufacturer.trimmingCharacters(in: .whitespaces).isEmpty
            && (WaterParameter(rawValue: parameter) != nil || AdditionalParameters.keys.contains(parameter)) && !steps.isEmpty
            && steps.allSatisfy { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty && ($0.durationSeconds ?? 0) >= 0 }
    }
}

extension TestInstruction: ResponseEncodable {}

extension Store {
    /// All instructions as the API serves them (`served`).
    public func testInstructions() throws -> [TestInstruction] {
        try db.query("SELECT data FROM testInstruction ORDER BY manufacturer COLLATE NOCASE, name COLLATE NOCASE").compactMap {
            $0["data"]?.string.flatMap { try? JSONDecoder().decode(TestInstruction.self, from: Data($0.utf8)) }
        }.map(served)
    }

    /// The template of an instruction as read at start (`supplementTestInstructions`), nil for own tests.
    public func testTemplate(id: String) -> TestInstruction? { testTemplates[id] }

    /// Fingerprint of a template: SHA-256 of its JSON with sorted keys.
    nonisolated static func templateHash(_ t: TestInstruction) -> String {
        let e = JSONEncoder()
        e.outputFormatting = .sortedKeys
        let data = (try? e.encode(t)) ?? Data()
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// An instruction as the API serves it: for an edited or verified one of the catalog whether it differs from the template and
    /// whether the template changed since; `templateBase` stays inside.
    func served(_ t: TestInstruction) -> TestInstruction {
        var t = t
        t.templateChanged = nil; t.templateUpdated = nil   // only what is set below (a client may send them back)
        if let v = testTemplates[t.id], t.own == true || t.verified == true {
            var a = t, b = v
            for x in [\TestInstruction.own, \.verified] { a[keyPath: x] = nil; b[keyPath: x] = nil }
            a.templateBase = nil
            let changed = a != b
            t.templateChanged = changed ? true : nil
            t.templateUpdated = changed && t.templateBase != nil && t.templateBase != Self.templateHash(v) ? true : nil
        }
        t.templateBase = nil
        return t
    }

    /// „↺ Template“ (since 2026-12-04): the instruction becomes its template again, edits and the verified mark are gone.
    public func resetTestInstruction(id: String) throws -> TestInstruction? {
        guard let v = testTemplates[id] else { return nil }
        try saveTestInstruction(v)
        return served(v)
    }

    /// „Keep my version“: the user's version now counts as based on the current template, the note goes away.
    public func keepTestInstruction(id: String) throws -> TestInstruction? {
        guard let v = testTemplates[id], var t = try testInstruction(id: id), t.own == true || t.verified == true else { return nil }
        t.templateBase = Self.templateHash(v)
        try saveTestInstruction(t)
        return served(t)
    }

    public func testInstruction(id: String) throws -> TestInstruction? {
        try db.query("SELECT data FROM testInstruction WHERE id = ?", [.text(id)]).first?["data"]?.string
            .flatMap { try? JSONDecoder().decode(TestInstruction.self, from: Data($0.utf8)) }
    }

    public func saveTestInstruction(_ t: TestInstruction) throws {
        // Colours go into style attributes and SVG of the apps: only #rgb … #rrggbbaa, step samples also the fixed words
        func hex(_ c: String?) -> String? { c.flatMap { $0.range(of: "^#[0-9A-Fa-f]{3,8}$", options: .regularExpression) != nil ? $0 : nil } }
        var t = t
        t.templateChanged = nil
        t.templateUpdated = nil
        t.colorFrom = hex(t.colorFrom)
        t.colorTo = hex(t.colorTo)
        for i in t.steps.indices where !["start", "end", "colorless", "same"].contains(t.steps[i].sample ?? "start") {
            t.steps[i].sample = hex(t.steps[i].sample)
        }
        let json = String(decoding: try JSONEncoder().encode(t), as: UTF8.self)
        try db.query("INSERT OR REPLACE INTO testInstruction (id, manufacturer, name, data) VALUES (?, ?, ?, ?)",
                       [.text(t.id), .text(t.manufacturer), .text(t.name), .text(json)])
    }

    public func deleteTestInstruction(id: String) throws -> Bool {
        try db.query("DELETE FROM testInstruction WHERE id = ?", [.text(id)])
        return db.changed > 0
    }

    /// Supplements templates: new IDs are created; existing ones are replaced only as long as they have not been edited.
    /// For edited or verified instructions only missing translations are added, and only if their
    /// German text still matches the template's (otherwise the translation no longer fits).
    @discardableResult
    public func supplementTestInstructions(_ templates: [TestInstruction]) throws -> (new: Int, updated: Int) {
        try db.transaction { try addTestInstructions(templates) }
    }
    private func addTestInstructions(_ templates: [TestInstruction]) throws -> (new: Int, updated: Int) {
        var new = 0, updated = 0
        // Until 2026-12-24 saving an edited or verified instruction dropped a factor above 10 with its unit, so results were stored 20 to
        // 1000 times too low: once, such an instruction gets both back from its template
        let repairFactors = try !templates.isEmpty && readSetting("testFactorsRepaired", as: Bool.self) != true
        testTemplates = Dictionary(templates.filter(\.valid).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for v in templates where v.valid {
            if let old = try testInstruction(id: v.id) {
                if old == v { continue }
                if old.own == true || old.verified == true {
                    var t = old
                    // edited before 2026-12-04: counts as based on the current template
                    if t.templateBase == nil { t.templateBase = Self.templateHash(v) }
                    if repairFactors, t.inputFactor == nil, t.parameter == v.parameter, let factor = v.inputFactor, !(0.1...10).contains(factor) {
                        t.inputFactor = factor; t.inputUnit = v.inputUnit; updated += 1
                    }
                    // the source has translations since 2026-12-29: added to existing ones as long as the source is the template's; an
                    // instruction based on the template without them stays up to date with it
                    if let vu = v.translations, old.source == v.source, var u = t.translations {
                        for (language, x) in vu where u[language] != nil && u[language]?.source == nil { u[language]?.source = x.source }
                        if u != t.translations { t.translations = u; updated += 1 }
                        var before = v
                        before.translations = vu.mapValues { var x = $0; x.source = nil; return x }
                        if t.templateBase == Self.templateHash(before) { t.templateBase = Self.templateHash(v) }
                    }
                    if let vu = v.translations, old.steps.map(\.text) == v.steps.map(\.text), old.name == v.name {
                        var u = t.translations ?? [:]
                        for (language, x) in vu where u[language] == nil && x.steps.count == old.steps.count { u[language] = x }
                        if u != (t.translations ?? [:]) { t.translations = u; updated += 1 }
                    }
                    if t != old { try saveTestInstruction(t) }
                    continue
                }
                try saveTestInstruction(v)
                updated += 1
            } else {
                try saveTestInstruction(v)
                new += 1
            }
        }
        if repairFactors { try saveSetting("testFactorsRepaired", true) }
        return (new, updated)
    }
}
