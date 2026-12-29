import SwiftUI
import AppKit
import ReefCore

/// Edit or create test instructions (like `testEditor` in app.js).
/// German: everything editable, add/move/delete steps. Italian/English: the translation is edited
/// (name, measuring range, note, step texts); manufacturer, value, source, waiting times, images, colors,
/// key figure and reagent apply to all languages. Saved via `PUT`/`POST /api/test-instructions`.
struct TestEditor: View {
    @Environment(DataStore.self) private var dataStore
    @Environment(\.dismiss) private var close
    /// `nil` = new test.
    let original: TestInstruction?

    @State private var t: TestInstruction
    @State private var u: TestInstruction.Translation
    @State private var failure: String?
    @State private var saving = false
    @State private var confirmDelete = false
    @State private var confirmReset = false
    /// Conversion table as edited (unit, one row per line), written to `t.readingTable` on every change.
    @State private var tableUnit = ""
    @State private var tableText = ""

    /// Conversion table from the editor text: two numbers per line (tab, space or semicolon), at least two rows and a unit.
    private func applyTable() {
        let rows = tableText.split(whereSeparator: \.isNewline).compactMap { line -> [Double]? in
            var p = line.split(whereSeparator: { $0 == "\t" || $0 == " " || $0 == ";" }).map(String.init)
            if p.count == 1 { p = line.split(separator: ",").map(String.init) }
            let n = p.compactMap { readDE($0, decimalPoint: true) }
            return p.count == 2 && n.count == 2 ? n : nil
        }
        t.readingTable = ReadingTable(unit: tableUnit, rows: rows).cleanedUp()
    }

    /// Decimal places of a table number for the editor text (at most 6).
    private func decimalPlaces(_ x: Double) -> Int {
        (0...6).first { abs(x * pow(10, Double($0)) - (x * pow(10, Double($0))).rounded()) < 1e-9 } ?? 6
    }

    /// Image types of the pictograms (keys as on the server).
    static let pictogramTypes = ["fill", "drops", "powder", "swirl", "wait", "titrate", "read", "colorChart", "comparator", "table", "calculate", "drawUp", "rinse", "shake", "setUp", "photometer", "wipe"]
    static func pictogramName(_ k: String) -> String {
        ["fill": tr("common.pictureFill"), "drops": tr("common.pictureDrops"), "powder": tr("common.picturePowder"), "swirl": tr("common.pictureSwirl"),
         "wait": tr("common.pictureWait"), "titrate": tr("common.pictureTitrate"), "read": tr("common.pictureRead"),
         "colorChart": tr("common.pictureColorChart"), "comparator": tr("common.pictureComparator"), "table": tr("common.pictureTable"), "calculate": tr("common.pictureCalculate"), "drawUp": tr("common.pictureDrawUp"), "rinse": tr("common.pictureRinse"), "shake": tr("common.pictureShake"), "setUp": tr("common.pictureSetOut"), "photometer": tr("common.picturePhotometer"), "wipe": tr("common.pictureWipe")][k] ?? k
    }

    init(original: TestInstruction?, parameter: String = "nitrate") {
        self.original = original
        let t = original ?? TestInstruction(id: "", manufacturer: "", name: "", parameter: parameter, measuringRange: nil, source: nil,
                                     steps: [.init(text: "")], uncertain: nil, verified: false, own: true)
        _t = State(initialValue: t)
        let language = Language.current.rawValue
        let existing = t.translations?[language]
        _u = State(initialValue: existing.flatMap { $0.steps.count == t.steps.count ? $0 : nil }
                   ?? TestInstruction.Translation(name: t.name, measuringRange: t.measuringRange, uncertain: t.uncertain, safety: t.safety, care: t.care, steps: t.steps.map(\.text)))
    }

    private var new: Bool { original == nil }
    /// The source is given in words (package leaflet) and therefore translated; a web address applies to all languages.
    private var translatedSource: Bool { t.source.map { !$0.isEmpty && !$0.contains("://") } ?? false }
    /// The translation is being edited (not for new tests: there is no German original yet).
    private var translate: Bool { Language.current != .de && !new }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if translate {
                        MessagesView(messages: [Message(.info, tr("testEditor.translationEditingNote"))])
                    } else if new && Language.current != .de {
                        MessagesView(messages: [Message(.info, tr("testEditor.createInGerman"))])
                    }
                    Card(tr("testEditor.test")) { headerContent }
                    Card(content: {
                        ForEach(t.steps.indices, id: \.self) { i in
                            if i > 0 { Divider() }
                            step(i)
                        }
                        if translate {
                            Text(tr("testEditor.stepsGermanOnly")).scaledFont(.caption).foregroundStyle(.secondary)
                        } else {
                            Button(tr("testEditor.addStep")) { t.steps.append(.init(text: "")) }
                        }
                    }, header: { Text(tr("common.steps")) }, footer: {
                        Text(tr("testEditor.timerThreshold", ["s": "\(timerThreshold)"]) + " " + tr("testEditor.variantsHelp"))
                    })
                    Card(content: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(tr("testEditor.notesUncertainties")).scaledFont(.caption).foregroundStyle(.secondary)
                            TextField(tr("testEditor.notesUncertainties"), text: textBinding(\.uncertain, \.uncertain), axis: .vertical).lineLimit(2...6)
                            original(t.uncertain)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(tr("common.careAndShelfLife")).scaledFont(.caption).foregroundStyle(.secondary)
                            TextField(tr("common.careAndShelfLife"), text: textBinding(\.care, \.care), axis: .vertical).lineLimit(2...6)
                            original(t.care)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(tr("testEditor.safetyNotes")).scaledFont(.caption).foregroundStyle(.secondary)
                            TextField(tr("testEditor.safetyNotes"), text: textBinding(\.safety, \.safety), axis: .vertical).lineLimit(2...6)
                            original(t.safety)
                        }
                        Toggle(tr("testEditor.checkedAgainstLeaflet"), isOn: Binding(get: { t.verified == true }, set: { t.verified = $0 }))
                            .toggleStyle(.checkbox)
                    }, header: { EmptyView() })
                    if let failure { Text(failure).foregroundStyle(.red) }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            HStack {
                if !new { Button(tr("common.delete"), role: .destructive) { confirmDelete = true } }
                // „↺ Template“ (since 2026-12-04): an edited or checked catalog test becomes its template again
                if !new, t.templateChanged == true {
                    Button(tr("testEditor.resetTemplate")) { confirmReset = true }.help(tr("testEditor.resetTemplateHint"))
                }
                Spacer()
                Button(tr("common.cancel")) { close() }.keyboardShortcut(.cancelAction)
                Button(tr("common.save")) { Task { await save() } }
                    .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent).disabled(saving)
            }
            .padding(14)
        }
        .scaledFrame(820, 760)
        .confirmationDialog(tr("testEditor.deleteTestConfirm", ["name": t.displayName]), isPresented: $confirmDelete) {
            Button(tr("common.delete"), role: .destructive) { Task { await performDelete() } }
        }
        .confirmationDialog(tr("testEditor.resetConfirm", ["name": t.displayName]), isPresented: $confirmReset) {
            Button(tr("testEditor.resetTemplate"), role: .destructive) { Task { await resetToTemplate() } }
        }
    }

    // MARK: Header

    @ViewBuilder private var headerContent: some View {
        Row(tr("common.manufacturer")) { TextField(tr("common.manufacturer"), text: $t.manufacturer.limited(TextLimit.manufacturer)).labelsHidden().scaledFrame(300, nil).disabled(translate) }
        Row(tr("common.name")) {
            VStack(alignment: .trailing, spacing: 2) {
                TextField(tr("common.name"), text: Binding(get: { translate ? (u.name ?? "") : t.name },
                                                    set: { let n = String($0.prefix(TextLimit.name)); if translate { u.name = n } else { t.name = n } })).labelsHidden().scaledFrame(300, nil)
                original(t.name)
            }
        }
        Row(tr("common.value")) {
            Picker(tr("common.value"), selection: $t.parameter) {
                // The test's value stays selectable even if it is switched off
                ForEach(dataStore.testValues + (dataStore.testValues.contains(t.parameter) ? [] : [t.parameter]), id: \.self) { w in
                    Text(dataStore.isEnabled(w) ? dataStore.valueName(w) : "\(dataStore.valueName(w)) · \(tr("common.valueOff"))").tag(w)
                }
            }
            .labelsHidden().fixedSize().disabled(translate)
        }
        Row(tr("common.measuringRange")) {
            VStack(alignment: .trailing, spacing: 2) {
                TextField(tr("common.measuringRange"), text: textBinding(\.measuringRange, \.measuringRange), axis: .vertical).labelsHidden().scaledFrame(420, nil)
                original(t.measuringRange)
            }
        }
        Row(tr("testEditor.sourceLink")) {
            if translate, translatedSource {
                VStack(alignment: .trailing, spacing: 2) {
                    TextField(tr("testEditor.sourceLink"), text: textBinding(\.source, \.source)).labelsHidden().scaledFrame(420, nil)
                    original(t.source)
                }
            } else {
                TextField("https://…", text: Binding(get: { t.source ?? "" }, set: { t.source = $0.isEmpty ? nil : $0 })).labelsHidden().scaledFrame(420, nil).disabled(translate)
            }
        }
        // Combi test: follow-up test selectable (own manufacturer first); the previous test is in its own field (like app.js)
        Row(tr("testEditor.followUpTest"), hint: tr("testEditor.followUpTestHelp")) {
            Picker(tr("testEditor.followUpTest"), selection: Binding(get: { t.followUpTest ?? "" }, set: { t.followUpTest = $0.isEmpty ? nil : $0 })) {
                Text(tr("testEditor.noneDash")).tag("")
                ForEach(dataStore.testInstructions.filter { $0.id != t.id }.sorted {
                    ($0.manufacturer == t.manufacturer ? 0 : 1, $0.manufacturer, $0.displayName) < ($1.manufacturer == t.manufacturer ? 0 : 1, $1.manufacturer, $1.displayName)
                }, id: \.id) { x in Text("\(x.manufacturer) – \(x.displayName)").tag(x.id) }
            }
            .labelsHidden().fixedSize().disabled(translate)
        }
        if !new, let before = dataStore.testInstructions.first(where: { $0.followUpTest == t.id }) {
            Row(tr("testEditor.previousTest")) {
                Text("\(before.manufacturer) – \(before.displayName) (\(tr("testEditor.changeThere")))").foregroundStyle(.secondary)
            }
        }
        Row(tr("testEditor.resultUnit"), hint: tr("testEditor.resultUnitHelp")) {
            HStack(spacing: 8) {
                TextField("ppm", text: Binding(get: { t.inputUnit ?? "" }, set: { t.inputUnit = $0.isEmpty ? nil : String($0.prefix(10)) }))
                    .labelsHidden().scaledFrame(80, nil)
                Text(tr("testEditor.unitFactor")).foregroundStyle(.secondary)
                SmallField(heading: "", value: $t.inputFactor, unit: "", decimals: 3, breadth: 70)
            }
            .disabled(translate)
        }
        // Conversion table (since 2026-11-27): unit of the reading and one row per line, like the web editor
        Row(tr("testEditor.readingUnit")) {
            TextField("ml", text: Binding(get: { t.readingTable?.unit ?? tableUnit }, set: { tableUnit = $0; applyTable() }))
                .labelsHidden().scaledFrame(80, nil)
                .disabled(translate)
        }
        Row(tr("testEditor.readingTable"), hint: tr("testEditor.readingTableHint")) {
            TextEditor(text: Binding(get: { tableText }, set: { tableText = $0; applyTable() }))
                .scaledFont(.body).monospacedDigit()
                .scaledFrame(260, 120)
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.secondary.opacity(0.3)))
                .disabled(translate)
                .onAppear {
                    tableUnit = t.readingTable?.unit ?? ""
                    tableText = (t.readingTable?.rows ?? []).map { "\(inputText($0[0], decimalPlaces($0[0])))\t\(inputText($0[1], decimalPlaces($0[1])))" }.joined(separator: "\n")
                }
        }
        Row(tr("testEditor.colors"), hint: tr("testEditor.colorsHelp")) {
            HStack(spacing: 6) {
                Text(tr("testEditor.before")).foregroundStyle(.secondary)
                ColorPicker(tr("testEditor.colorBefore"), selection: colorBinding(\.colorFrom, 0)).labelsHidden()
                Image(systemName: "arrow.right").foregroundStyle(.secondary).padding(.horizontal, 4)
                Text(tr("testEditor.after")).foregroundStyle(.secondary)
                ColorPicker(tr("testEditor.colorAfter"), selection: colorBinding(\.colorTo, 1)).labelsHidden()
            }
        }
    }

    // MARK: Steps

    private func step(_ i: Int) -> some View {
        let s = t.steps[i]
        let without = TestInstruction(id: t.id, manufacturer: t.manufacturer, name: t.name, parameter: t.parameter, steps: t.steps.map { var x = $0; x.short = nil; x.reagent = nil; return x })
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Text(tr("common.stepNumber", ["n": "\(i + 1)"])).scaledFont(.headline).scaledFrame(90, nil, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    TextField(tr("common.stepNumber", ["n": "\(i + 1)"]), text: Binding(
                        get: { translate ? (i < u.steps.count ? u.steps[i] : "") : t.steps[i].text },
                        set: { if translate { if i < u.steps.count { u.steps[i] = $0 } } else { t.steps[i].text = $0 } }),
                              axis: .vertical)
                        .lineLimit(2...6)
                    original(s.text)
                }
                if !translate {
                    VStack(spacing: 4) {
                        Button { moveStep(i, -1) } label: { Image(systemName: "arrow.up") }.disabled(i == 0).help(tr("testEditor.moveUp"))
                        Button { moveStep(i, 1) } label: { Image(systemName: "arrow.down") }.disabled(i == t.steps.count - 1).help(tr("testEditor.moveDown"))
                        Button(role: .destructive) { t.steps.remove(at: i) } label: { Image(systemName: "xmark") }
                            .disabled(t.steps.count == 1).help(tr("testEditor.deleteStep"))
                    }
                    .buttonStyle(.borderless)
                }
            }
            HStack(alignment: .bottom, spacing: 14) {
                SmallField(heading: tr("testEditor.waitingTime"), value: Binding(get: { t.steps[i].durationSeconds.map(Double.init) },
                                                                set: { t.steps[i].durationSeconds = $0.map { max(0, Int($0.rounded())) }.flatMap { $0 > 0 ? $0 : nil } }),
                          unit: "s", decimals: 0, breadth: 60)
                VStack(alignment: .leading, spacing: 3) {
                    Text(tr("testEditor.picture")).scaledFont(.caption).foregroundStyle(.secondary)
                    Picker(tr("testEditor.picture"), selection: Binding(get: { t.steps[i].pictogram ?? "" }, set: { t.steps[i].pictogram = $0.isEmpty ? nil : $0 })) {
                        Text(tr("common.automatic") + (TestPictogram.pictogramType(TestInstruction.Step(text: s.text, durationSeconds: s.durationSeconds)).map { " (\(Self.pictogramName($0)))" } ?? " (\(tr("testEditor.none")))")).tag("")
                        Text(tr("testEditor.noPicture")).tag("none")
                        ForEach(Self.pictogramTypes, id: \.self) { Text(Self.pictogramName($0)).tag($0) }
                    }
                    .labelsHidden().scaledFrame(250, nil)
                }
                shortField(i, tr("testEditor.keyDetail"), \.short, placeholder: TestPictogram.keyDetail(without, i), partLength: 14)
                shortField(i, tr("common.reagent"), \.reagent, placeholder: TestPictogram.reagent(without, i).isEmpty ? "–" : TestPictogram.reagent(without, i), partLength: 12)
                Spacer()
                if let pictogramType = TestPictogram.pictogramType(s) {
                    let (startColor, endColor) = TestPictogram.colorPair(t)
                    Pictogram(pictogramType: pictogramType, startColor: startColor, endColor: endColor, before: startColor, after: startColor).scaledFrame(40, 40)
                }
            }
            .padding(.leading, 100)
        }
        .padding(.vertical, 4)

    }

    private func shortField(_ i: Int, _ heading: String, _ keyPath: WritableKeyPath<TestInstruction.Step, String?>, placeholder: String, partLength: Int) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(heading).scaledFont(.caption).foregroundStyle(.secondary)
            TextField(heading, text: Binding(get: { t.steps[i][keyPath: keyPath] ?? "" },
                                           set: { t.steps[i][keyPath: keyPath] = $0.isEmpty ? nil : String($0.prefix(partLength)) }),
                      prompt: Text(placeholder))
                .labelsHidden().scaledFrame(100, nil)
        }
    }

    private func moveStep(_ i: Int, _ r: Int) {
        let j = i + r
        guard t.steps.indices.contains(j) else { return }
        t.steps.swapAt(i, j)
    }

    // MARK: Helpers

    /// German text under a field when the translation is being edited.
    @ViewBuilder private func original(_ german: String?) -> some View {
        if translate, let d = german, !d.isEmpty {
            Text("\(tr("testEditor.germanLabel")) \(d)").scaledFont(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Text field for fields that exist in the original and in the translation (measuring range, note).
    private func textBinding(_ german: WritableKeyPath<TestInstruction, String?>, _ translatedPath: WritableKeyPath<TestInstruction.Translation, String?>) -> Binding<String> {
        Binding(get: { (translate ? u[keyPath: translatedPath] : t[keyPath: german]) ?? "" },
                set: { let w = $0.isEmpty ? nil : $0; if translate { u[keyPath: translatedPath] = w } else { t[keyPath: german] = w } })
    }

    /// Color picker on a hex field (#RRGGBB); empty = default per value.
    private func colorBinding(_ keyPath: WritableKeyPath<TestInstruction, String?>, _ index: Int) -> Binding<Color> {
        Binding(get: {
            let hex = t[keyPath: keyPath] ?? (index == 0 ? TestPictogram.colorPair(t).startColor : TestPictogram.colorPair(t).endColor)
            return TestPictogram.mix(hex, hex, 0)
        }, set: { new in
            guard let c = NSColor(new).usingColorSpace(.sRGB) else { return }
            t[keyPath: keyPath] = String(format: "#%02x%02x%02x", Int((c.redComponent * 255).rounded()), Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
        })
    }

    // MARK: Saving

    private func save() async {
        var x = t
        x.name = x.name.trimmingCharacters(in: .whitespaces)
        x.manufacturer = x.manufacturer.trimmingCharacters(in: .whitespaces)
        x.steps = x.steps.map { var s = $0; s.text = s.text.trimmingCharacters(in: .whitespacesAndNewlines); return s }
        guard !x.name.isEmpty, !x.manufacturer.isEmpty, !x.steps.isEmpty, x.steps.allSatisfy({ !$0.text.isEmpty }) else {
            failure = tr("testEditor.requiredFields")
            return
        }
        if translate {
            // Empty translated steps fall back to the German text so that the number of steps matches
            var v = u
            v.steps = x.steps.indices.map { i in
                let s = i < v.steps.count ? v.steps[i].trimmingCharacters(in: .whitespacesAndNewlines) : ""
                return s.isEmpty ? x.steps[i].text : s
            }
            var allItems = x.translations ?? [:]
            allItems[Language.current.rawValue] = v
            x.translations = allItems
        }
        saving = true
        defer { saving = false }
        do {
            let saved: TestInstruction
            if new {
                saved = try await dataStore.api.send("test-instructions", x)
            } else {
                saved = try await dataStore.api.send("test-instructions/\(x.id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? x.id)", method: "PUT", x)
            }
            await dataStore.loadTests()
            close()
            if new { dataStore.testPath = [saved.id] }
        } catch {
            failure = error.localizedDescription
        }
    }

    private func resetToTemplate() async {
        do {
            let path = t.id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? t.id
            let _: TestInstruction = try await dataStore.api.send("test-instructions/\(path)/reset", [String: String]())
            await dataStore.loadTests()
            close()
        } catch {
            failure = error.localizedDescription
        }
    }

    private func performDelete() async {
        do {
            try await dataStore.api.performDelete("test-instructions/\(t.id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? t.id)")
            await dataStore.loadTests()
            close()
            dataStore.testPath = []
        } catch {
            failure = error.localizedDescription
        }
    }
}
