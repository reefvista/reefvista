import SwiftUI
import AppKit
import ReefCore

/// Waiting times from 20 s get a timer (30 s until 2026-12-29; like `TIMER_MIN` in app.js).
nonisolated let timerThreshold = 20

func durationText(_ s: Int) -> String { s >= 60 ? "\(s / 60):\(String(format: "%02d", s % 60)) min" : "\(s) s" }

/// Tab “Water tests”: list with favorites, procedure of an instruction.
struct TestsArea: View {
    @Environment(DataStore.self) private var dataStore
    var body: some View {
        @Bindable var dataStore = dataStore
        NavigationStack(path: $dataStore.testPages) {
            TestList()
                .navigationDestination(for: Page.self) { page in
                    if case .test(let id) = page { TestRun(testId: id).id(id).back { if !dataStore.testPath.isEmpty { dataStore.testPath.removeLast() } } }
                }
        }
    }
}

struct TestList: View {
    @Environment(DataStore.self) private var dataStore
    @State private var newTest = false
    @AppStorage("reefvista.testFilter") private var filter = "all"
    @AppStorage("reefvista.testManufacturer") private var manufacturerFilter = "all"
    /// also show instructions of switched-off values (for viewing and correcting)
    @AppStorage("reefvista.testsAll") private var allItems = false
    @State private var failure: String?

    var body: some View {
        // Otherwise only instructions for switched-on values (Settings → Test parameters); with “Show switched-off values” all
        let visibleText = { (t: TestInstruction) in allItems || dataStore.isEnabled(t.parameter) }
        let choice = allItems ? dataStore.allTestValues : dataStore.testValues
        let wFilter = choice.contains(filter) ? filter : "all"
        // Manufacturer list from all visible instructions (independent of the value filter, alphabetical)
        let allManufacturers = Array(Set(dataStore.testInstructions.filter(visibleText).map(\.manufacturer))).sorted()
        let hFilter = allManufacturers.contains(manufacturerFilter) ? manufacturerFilter : "all"
        let list = dataStore.testInstructions.filter { visibleText($0) && (wFilter == "all" || $0.parameter == wFilter) && (hFilter == "all" || $0.manufacturer == hFilter) }
        let favorites = (dataStore.basicSettings?.favoriteTests ?? []).compactMap { id in list.first { $0.id == id } }
        let rest = list.filter { !dataStore.isFavorite($0.id) }
        let manufacturer = rest.map(\.manufacturer).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 6) {
                if let failure { Text(failure).foregroundStyle(.red).padding(.top, 12) }
                if !favorites.isEmpty {
                    ListCard(tr("tests.favorites")) { rows(favorites, withManufacturer: true) }
                }
                ForEach(manufacturer, id: \.self) { h in
                    ListCard(h) { rows(rest.filter { $0.manufacturer == h }, withManufacturer: false) }
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 20)
        }
        .pageWidth(.form)
        .cardPage()
        .overlay { if list.isEmpty { ContentUnavailableView(hFilter == "all" ? tr("tests.noInstructionsForValue") : tr("tests.noInstructionsForSelection"), systemImage: "checklist") } }
        .sheet(isPresented: $newTest) { TestEditor(original: nil, parameter: filter == "all" ? "nitrate" : filter).environment(dataStore) }
        .navigationTitle(tr("common.waterTests"))
        .navigationSubtitle(tr("tests.listSubtitle"))
        .toolbar {
            ToolbarElement { HelpButton(page: "tests") }
            ToolbarElement {
                Button { newTest = true } label: { Label(tr("tests.customTest"), systemImage: "plus") }
                    .disabled(dataStore.offline)
                    .help(tr("tests.customTest"))
            }
            ToolbarElement {
                Toggle(tr("tests.showSwitchedOff"), isOn: $allItems).toggleStyle(.checkbox).toolbarToggle()
                    .help(tr("tests.showSwitchedOffHelp"))
            }
            ToolbarElement {
                Picker(tr("common.value"), selection: Binding(get: { choice.contains(filter) ? filter : "all" }, set: { filter = $0 })) {
                    Text(tr("tests.allValues")).tag("all")
                    ForEach(choice, id: \.self) { w in Text(dataStore.valueName(w)).tag(w) }
                }
                .toolbarText()
            }
            ToolbarElement {
                Picker(tr("common.manufacturer"), selection: Binding(get: { hFilter }, set: { manufacturerFilter = $0 })) {
                    Text(tr("tests.allManufacturers")).tag("all")
                    ForEach(allManufacturers, id: \.self) { Text($0).tag($0) }
                }
                .toolbarText()
            }
        }
    }

    @ViewBuilder private func rows(_ tests: [TestInstruction], withManufacturer: Bool) -> some View {
        ForEach(Array(tests.enumerated()), id: \.element.id) { i, t in
            if i > 0 { Divider() }
            row(t, withManufacturer: withManufacturer)
        }
    }

    private func row(_ t: TestInstruction, withManufacturer: Bool) -> some View {
        HStack {
            NavigationLink(value: Page.test(t.id)) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(t.displayName).scaledFont(.headline)
                        Text(dataStore.valueName(t.parameter)).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 6) {
                        if withManufacturer { Chip(t.manufacturer) }
                        Chip(tr("tests.stepCount", ["n": "\(t.steps.count)"]))
                        if t.steps.contains(where: { ($0.durationSeconds ?? 0) >= timerThreshold }) { Chip(tr("tests.withTimer")) }
                        if t.verified == true { Chip(tr("tests.checked"), color: .green) } else { Chip(tr("tests.unchecked"), color: .orange) }
                        if t.own == true { Chip(tr("tests.edited")) }
                        if !dataStore.isEnabled(t.parameter) { Chip(tr("common.valueOff")).italic().help(tr("tests.valueSwitchedOff")) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            StarButton(id: t.id, failure: $failure)
        }
        .cardRow()
    }
}

struct Chip: View {
    let text: String
    var color: Color = .secondary
    init(_ text: String, color: Color = .secondary) { self.text = text; self.color = color }
    var body: some View {
        Text(text).scaledFont(.caption).padding(.horizontal, 7).padding(.vertical, 2)
            .background(color.opacity(0.12), in: Capsule()).foregroundStyle(color == .secondary ? Color.secondary : color)
    }
}

/// Toggle favorite (saved in the server's settings, applies on all devices).
struct StarButton: View {
    @Environment(DataStore.self) private var dataStore
    let id: String
    @Binding var failure: String?
    var body: some View {
        let isEnabled = dataStore.isFavorite(id)
        Button {
            Task {
                do { try await dataStore.toggleFavorite(id); failure = nil } catch { failure = error.localizedDescription }
            }
        } label: {
            Image(systemName: isEnabled ? "star.fill" : "star").foregroundStyle(isEnabled ? Color.yellow : Color.secondary)
        }
        .buttonStyle(.borderless)
        .disabled(dataStore.offline)
        .help(dataStore.offline ? tr("tests.favoritesNeedConnection") : isEnabled ? tr("tests.removeFavorite") : tr("tests.markFavorite"))
    }
}

// MARK: - Procedure

/// Procedure of a test: tick off steps, timer for waiting times, transfer the result into the measurement.
struct TestRun: View {
    @Environment(DataStore.self) private var dataStore
    let testId: String
    @State private var done: Set<Int> = []
    @State private var result: Double?
    /// Value read off for the conversion table of the instructions (since 2026-11-27).
    @State private var reading: Double?
    @State private var converted: Double?   // result filled in from the table
    @State private var statusMessage: String?
    @State private var failure: String?
    @State private var edit = false
    /// Raised after the last step is completed: scrolls to the result and puts the cursor there (like `complete` in app.js).
    @State private var resultRequest = 0
    /// „Start over“ (toolbar and result): back to the tiles of the test strip (since 2026-12-04, also at the top like in the web app).
    @State private var restartRequest = 0
    /// Name of a switched-off further value (missing in `dataStore.parameters`), loaded from the server.
    @State private var fromName: String?
    /// „Use the template“ asks first (since 2026-12-04).
    @State private var confirmTemplate = false

    private var test: TestInstruction? { dataStore.testInstructions.first { $0.id == testId } }

    /// The template changed since the own version (since 2026-12-04, like app.js): use it (after asking) or keep the own version.
    private func templateNote(_ t: TestInstruction) -> some View {
        Card(content: {
            MessagesView(messages: [Message(.info, tr("tests.templateUpdated"))])
            HStack {
                Button(tr("tests.takeTemplate")) { confirmTemplate = true }
                Button(tr("tests.keepMine")) { Task { await templateChoice(t, take: false) } }
            }
            .disabled(dataStore.offline)
        }, header: { EmptyView() })
        .confirmationDialog(tr("testEditor.resetConfirm", ["name": t.displayName]), isPresented: $confirmTemplate) {
            Button(tr("tests.takeTemplate"), role: .destructive) { Task { await templateChoice(t, take: true) } }
        }
    }

    private func templateChoice(_ t: TestInstruction, take: Bool) async {
        do {
            let path = t.id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? t.id
            let _: TestInstruction = try await dataStore.api.send("test-instructions/\(path)/\(take ? "reset" : "keep")", [String: String]())
            await dataStore.loadTests()
        } catch {
            failure = error.localizedDescription
        }
    }

    /// Combi test: previous test (whose `followUpTest` points to this one) and follow-up test (like `comboTest` in app.js).
    private func comboTest(_ t: TestInstruction) -> (previous: TestInstruction?, next: TestInstruction?) {
        (dataStore.testInstructions.first { $0.followUpTest == t.id }, t.followUpTest.flatMap { id in dataStore.testInstructions.first { $0.id == id } })
    }
    private func valueName(_ t: TestInstruction) -> String { dataStore.parameters[t.parameter]?.name ?? t.parameter }
    /// Switch to the other part: replaces the path entry, “Back” continues to the test list.
    private func switchTo(testId id: String) {
        if dataStore.testPath.isEmpty { dataStore.testPath = [id] } else { dataStore.testPath[dataStore.testPath.count - 1] = id }
    }
    private var storageKey: String { Self.storageKey(testId) }
    /// Completed steps of a test in UserDefaults; a timer that runs out adds its step there (`TestTimers`).
    static func storageKey(_ testId: String) -> String { "reefvista.test.\(testId)" }

    var body: some View {
        if let t = test {
            let w = dataStore.parameters[t.parameter]
            let current = t.steps.indices.first { !done.contains($0) }
            // Cards instead of Form: Form (.grouped) limits the width on the Mac; this way the view uses the whole window.
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        Card(content: {
                            Row(tr("common.manufacturer")) { Text(t.manufacturer).foregroundStyle(.secondary) }
                            Row(tr("common.value")) { Text(w?.name ?? fromName ?? t.parameter).foregroundStyle(.secondary) }
                            if let mb = t.displayMeasuringRange, !mb.isEmpty {
                                Row(tr("common.measuringRange")) { Text(mb).foregroundStyle(.secondary).multilineTextAlignment(.trailing) }
                            }
                            let combo = comboTest(t)
                            if combo.previous != nil || combo.next != nil {
                                // Combi test: previous or following part with the same sample (like app.js)
                                Row(tr("tests.comboTest")) {
                                    HStack(spacing: 12) {
                                        if let v = combo.previous { Button("← " + tr("tests.backTo", ["value": valueName(v)])) { switchTo(testId: v.id) }.buttonStyle(.link) }
                                        if let n = combo.next { Button(tr("tests.continueWithLower", ["value": valueName(n)]) + " →") { switchTo(testId: n.id) }.buttonStyle(.link) }
                                    }
                                }
                            }
                            if !dataStore.isEnabled(t.parameter) {
                                HStack(alignment: .firstTextBaseline, spacing: 12) {
                                    Text(tr("tests.valueOffNotice", ["value": w?.name ?? fromName ?? t.parameter]))
                                        .foregroundStyle(.secondary)
                                    Button(tr("tests.goToTestParameters")) {
                                        dataStore.settingsJump = "testParameters"
                                        dataStore.area = .settings
                                    }
                                }
                                .task(id: t.parameter) {
                                    // Switched-off further values are missing in `dataStore.parameters`: fetch names from the server's catalog
                                    guard w == nil, !dataStore.offline else { return }
                                    let allItems: [AdditionalParameter]? = try? await dataStore.api.get("additional-parameters")
                                    fromName = allItems?.first { $0.key == t.parameter }?.name
                                }
                            }
                        }, header: { EmptyView() })

                        if t.templateUpdated == true { templateNote(t) }

                        Card(content: {
                            TestStrip(test: t, done: done, current: current) { i in activate(t, i) }
                        }, header: { EmptyView() }, footer: {
                            if TestPictogram.withColor(t) { Text(tr("tests.colorsApproximate")) }
                        })
                        .id("strip")

                        let colorProgression = TestPictogram.history(t)
                        Card(tr("common.steps")) {
                            ForEach(Array(t.steps.enumerated()), id: \.offset) { i, s in
                                if i > 0 { Divider() }
                                stepRow(t, i, s, current: i == current, colors: colorProgression[i])
                                    .id("step-\(i)")
                            }
                        }

                        // Notes on the instructions briefly at the end of the steps (like testHinweise in app.js)
                        if t.verified != true || !t.translated || !(t.displayUncertain ?? "").isEmpty {
                            Card(tr("tests.instructionNotes")) {
                                if t.verified != true {
                                    MessagesView(messages: [Message(.warning, tr("tests.uncheckedNote"))])
                                }
                                if !t.translated {
                                    Label(tr("tests.germanOnly"), systemImage: "character.bubble")
                                        .scaledFont(.callout).foregroundStyle(.secondary)
                                }
                                if let u = t.displayUncertain, !u.isEmpty { HintWithMore(text: u) }
                            }
                        }

                        Card(tr("common.result")) {
                            if let tab = t.readingTable, tab.rows.count >= 2 {
                                // conversion table: the reading first, the result follows from the table (still editable)
                                SettingField(heading: tr("tests.readOff"), value: Binding(get: { reading }, set: { x in
                                    reading = x
                                    if let x, let v = tab.value(for: x) {
                                        let d = Double(Self.tableDecimals(tab, 1))
                                        result = (v * pow(10, d)).rounded() / pow(10, d)
                                        converted = result
                                    } else {   // cleared or outside the table: no result of the reading before (code review 2026-12-24)
                                        if converted != nil, result == converted { result = nil }
                                        converted = nil
                                    }
                                }), unit: CurrentDosing.unitDisplay(tab.unit), decimals: Self.tableDecimals(tab, 0) + 1, focusRequest: resultRequest)
                            }
                            SettingField(heading: w?.name ?? tr("common.result"), value: $result, unit: t.inputFactor != nil ? (t.inputUnit ?? "") : (w?.unit ?? ""), decimals: (w?.decimals ?? 2) + 2,
                                         focusRequest: t.readingTable == nil ? resultRequest : 0)
                            if let tab = t.readingTable, tab.rows.count >= 2 { readingInfo(tab, unit: t.inputFactor != nil ? (t.inputUnit ?? "") : (w?.unit ?? ""), name: w?.short ?? w?.name ?? "") }
                            if let f = t.inputFactor, let e = t.inputUnit, let w {
                                Text(result.map { tr("tests.convertedValue", ["value": withUnit(Self.converted($0, t, w), w.decimals, w.unit), "factor": fmt(f, 3)]) }
                                     ?? tr("tests.enterInUnit", ["unit": e, "target": w.unit, "factor": fmt(f, 3)]))
                                    .scaledFont(.callout).foregroundStyle(.secondary)
                            }
                            Text(dataStore.testSession.map { tr("tests.addToExisting", ["date": dateTimeText($0.time)]) }
                                 ?? tr("tests.createsNewMeasurement"))
                                .scaledFont(.caption).foregroundStyle(.secondary)
                            // test used in the note of the measurement (since 2026-11-28, remembered for all devices, default on)
                            Toggle(tr("tests.logTestInNote"), isOn: Binding(get: { dataStore.basicSettings?.logTestResults ?? true }, set: { on in
                                Task { try? await dataStore.setLogTestResults(on) }
                            }))
                            .disabled(dataStore.offline)
                            if let failure { Text(failure).foregroundStyle(.red) }
                            if let statusMessage { Text(statusMessage).foregroundStyle(.green) }
                            HStack {
                                Button(tr("tests.startOver")) { startOver() }
                                Spacer()
                                Button(tr("tests.addToMeasurement")) { Task { await adopt(t) } }
                                    .buttonStyle(.borderedProminent)
                                    .disabled(result == nil || w == nil)
                            }
                            if let n = comboTest(t).next {
                                HStack { Spacer(); Button(tr("tests.continueWith", ["value": valueName(n)]) + " →") { switchTo(testId: n.id) } }
                            }
                        }
                        .id("result")

                        if let p = t.displayCare, !p.isEmpty {
                            // Cleaning and shelf life: separate section at the end of the page (not a step in the procedure)
                            Card(tr("common.careAndShelfLife")) {
                                Text(p).fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }

                        if let s = t.displaySafety, !s.isEmpty {
                            // Manufacturer's safety notes: warning box at the end of the page
                            VStack(alignment: .leading, spacing: 6) {
                                Label(tr("tests.safety"), systemImage: "exclamationmark.triangle.fill").scaledFont(.headline).foregroundStyle(.orange)
                                Text(s).fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.orange.opacity(0.6), lineWidth: 1))
                        }

                        if let q = t.displaySource, !q.isEmpty {
                            // A web address or the printed leaflet in words
                            VStack(alignment: .leading, spacing: 4) {
                                Text(linkedText(tr("tests.source", ["source": q])))
                                Text(tr("tests.leafletAuthoritative"))
                            }
                            .scaledFont(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .pageWidth(.form)
                .safeAreaInset(edge: .top, spacing: 0) {
                    TestBar(test: t, done: done, current: current) { i in withAnimation { proxy.scrollTo("step-\(i)", anchor: .top) } }
                }
                .onChange(of: resultRequest) { withAnimation { proxy.scrollTo("result", anchor: .top) } }
                .onChange(of: restartRequest) { withAnimation { proxy.scrollTo("strip", anchor: .top) } }
            }
            .navigationTitle(t.displayName)
            .toolbar {
                ToolbarElement { HelpButton(page: "tests") }
                ToolbarElement { StarButton(id: t.id, failure: $failure) }
                ToolbarElement {
                    Button { startOver() } label: { Label(tr("tests.startOver"), systemImage: "arrow.counterclockwise") }
                        .help(tr("tests.startOver"))
                }
                ToolbarElement {
                    Button { edit = true } label: { Label(tr("tests.edit"), systemImage: "pencil") }
                        .disabled(dataStore.offline)
                        .help(dataStore.offline ? tr("tests.editNeedsConnection") : tr("tests.edit"))
                }
            }
            .sheet(isPresented: $edit) { TestEditor(original: t).environment(dataStore) }
            .onAppear { done = Set(UserDefaults.standard.array(forKey: storageKey) as? [Int] ?? []) }
            // A timer of this test ran out, also one started before the view was opened again
            .onChange(of: dataStore.timers.completed) { _, c in
                if let c, c.test == testId { complete(t, c.step) }
            }
        } else {
            ContentUnavailableView(tr("tests.testNotFound"), systemImage: "questionmark")
        }
    }

    private func stepRow(_ t: TestInstruction, _ i: Int, _ s: TestInstruction.Step, current: Bool, colors: (before: String, after: String)) -> some View {
        let finished = done.contains(i)
        let d = s.durationSeconds ?? 0
        return HStack(alignment: .top, spacing: 12) {
            Button {
                if finished { done.remove(i); remember() } else { complete(t, i) }
            } label: {
                ZStack {
                    Circle().fill(finished ? Color.green : current ? Color.accentColor : Color.secondary.opacity(0.2))
                    if finished { Image(systemName: "checkmark").scaledFont(.caption, .bold).foregroundStyle(.white) }
                    else { Text("\(i + 1)").scaledFont(.callout, .bold).foregroundStyle(current ? Color.white : Color.primary) }
                }
                .scaledFrame(28, 28)
            }
            .buttonStyle(.plain)
            .help(finished ? tr("tests.markStepOpen", ["n": "\(i + 1)"]) : tr("tests.markStepDone", ["n": "\(i + 1)"]))

            // Pictogram with key figure above and reagent label below, like in the card strip
            Group {
                if let pictogramType = TestPictogram.pictogramType(s, in: t) {
                    let (startColor, endColor) = TestPictogram.colorPair(t)
                    let short = TestPictogram.keyDetail(t, i), r = TestPictogram.reagent(t, i)
                    VStack(spacing: 2) {
                        Text(short.isEmpty ? " " : short).scaledFont(.caption, .bold).lineLimit(1)
                            .foregroundStyle(finished ? .secondary : .primary)
                        Pictogram(pictogramType: pictogramType, startColor: startColor, endColor: endColor, before: colors.before, after: colors.after,
                                   current: current, finished: finished, bottle: TestPictogram.fromBottle(t, i))
                            .scaledFrame(56, 56)
                        if !r.isEmpty {
                            Text(r).scaledFont(.caption, .bold).lineLimit(1)
                                .padding(.horizontal, 7).padding(.vertical, 1)
                                .background(finished ? Color.clear : Color.accentColor.opacity(0.14), in: Capsule())
                                .foregroundStyle(finished ? Color.secondary : Color.accentColor)
                                .help(tr("common.reagent"))
                        }
                    }
                } else {
                    Color.clear.scaledFrame(56, 56)
                }
            }
            .scaledFrame(76, nil)

            VStack(alignment: .leading, spacing: 6) {
                // Preparatory part set off above the actual step (like .vorbereitung in the web app)
                let parts = TestPictogram.variants(t.displayText(i))
                let text = parts.mainText
                if let (heading, before, rest) = TestPictogram.preparation(text) {
                    Text("\(Text("\(heading): ").bold().foregroundStyle(Color.accentColor))\(Text(TestPictogram.stepText(before, s, highlight: !finished)))")
                        .scaledFont(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 6).padding(.horizontal, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.primary.opacity(0.05))
                        .overlay(alignment: .leading) { Rectangle().fill(Color.accentColor).frame(width: 3) }
                    Text(TestPictogram.stepText(rest, s, highlight: !finished)).fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(finished ? .secondary : .primary)
                } else {
                    Text(TestPictogram.stepText(text, s, highlight: !finished)).fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(finished ? .secondary : .primary)
                }
                // Variants at the end of a step as separate boxes (like .variante in the web app)
                ForEach(Array(parts.variants.enumerated()), id: \.offset) { _, v in
                    Text("\(Text("↳ \(v.condition.prefix(1).uppercased() + v.condition.dropFirst()): ").bold().foregroundStyle(Color.variant))\(Text(TestPictogram.stepText(v.text, s, highlight: !finished)))")
                        .scaledFont(.callout).fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 6).padding(.horizontal, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.variant.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.variant.opacity(0.35), lineWidth: 1))
                        .help(tr("tests.variant"))
                }
                if d >= timerThreshold {
                    Button(tr("tests.startTimer", ["duration": durationText(d)])) { startTimer(t, i) }
                } else if d > 0 {
                    Text(durationText(d)).scaledFont(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .opacity(finished ? 0.7 : 1)
    }

    private func remember() { UserDefaults.standard.set(Array(done), forKey: storageKey) }
    /// All steps open again, view back at the tiles.
    private func startOver() { done = []; remember(); restartRequest += 1 }

    /// Tile of the card strip (like .ts-tile in the web app, decision 2026-11-25): completes the step, or starts its timer (the step
    /// counts as done when it runs out); a completed step is opened again.
    private func activate(_ t: TestInstruction, _ i: Int) {
        let d = t.steps[i].durationSeconds ?? 0
        if done.contains(i) { done.remove(i); remember() }
        else if d >= timerThreshold { startTimer(t, i) }
        else { complete(t, i) }
    }

    /// Completes a step; after the last one the view jumps to the result field (decision 2026-11-27, like app.js).
    private func complete(_ t: TestInstruction, _ i: Int) {
        done.insert(i); remember()
        if i == t.steps.count - 1 { resultRequest += 1 }
    }

    private func startTimer(_ t: TestInstruction, _ i: Int) {
        dataStore.timers.begin(t, step: i)
    }

    /// Decimal places of one column of a conversion table (display, like `tableDecimals` in app.js).
    static func tableDecimals(_ tab: ReadingTable, _ col: Int) -> Int {
        tab.rows.map { r -> Int in
            let s = String(r[col]); guard let dot = s.firstIndex(of: ".") else { return 0 }
            let f = s[s.index(after: dot)...]; return f == "0" ? 0 : f.count
        }.max() ?? 0
    }

    /// Line under the reading: converted value or out of range, and the table to unfold with the nearest row marked.
    @ViewBuilder private func readingInfo(_ tab: ReadingTable, unit: String, name: String) -> some View {
        let d0 = Self.tableDecimals(tab, 0), d1 = Self.tableDecimals(tab, 1)
        Group {
            if let x = reading, let v = tab.value(for: x) {
                Text(tr("tests.readingConverted", ["reading": fmt(x, d0), "unit": CurrentDosing.unitDisplay(tab.unit), "value": withUnit(v, d1, unit)]))
            } else if reading != nil, let first = tab.rows.first, let last = tab.rows.last {
                Text(tr("tests.readingOutOfRange", ["min": fmt(first[0], d0), "max": fmt(last[0], d0), "unit": CurrentDosing.unitDisplay(tab.unit)])).foregroundStyle(Color.orange)
            } else {
                Text(tr("tests.readingHint", ["unit": CurrentDosing.unitDisplay(tab.unit)]))
            }
        }
        .scaledFont(.callout).foregroundStyle(.secondary)
        DisclosureGroup(tr("tests.conversionTable")) {
            let near = reading.flatMap { tab.nearestRow(to: $0) }
            let half = (tab.rows.count + 1) / 2
            HStack(alignment: .top, spacing: 24) {
                ForEach([0..<half, half..<tab.rows.count], id: \.lowerBound) { range in
                    Grid(alignment: .trailing, horizontalSpacing: 16, verticalSpacing: 2) {
                        GridRow {
                            Text("\(tr("tests.readOff")) (\(CurrentDosing.unitDisplay(tab.unit)))").gridColumnAlignment(.leading)
                            Text(unit.isEmpty ? name : "\(name) (\(unit))")
                        }
                        .scaledFont(.caption).foregroundStyle(.secondary)
                        ForEach(Array(range), id: \.self) { i in
                            GridRow {
                                Text(fmt(tab.rows[i][0], d0)).gridColumnAlignment(.leading)
                                Text(fmt(tab.rows[i][1], d1))
                            }
                            .scaledFont(.callout).monospacedDigit()
                            .fontWeight(i == near ? .semibold : .regular)
                            .background(i == near ? Color.accentColor.opacity(0.16) : .clear)
                        }
                    }
                }
            }
            .padding(.top, 6)
        }
        .scaledFont(.callout)
    }

    /// Write the result into the measurement of the last 3 hours or create a new one (like in app.js).
    /// Result in the app unit: if the instructions give a different unit (e.g. ppm), convert with the factor
    /// and round to the decimal places of the value (like `convertUnit` in app.js).
    static func converted(_ x: Double, _ t: TestInstruction, _ w: ValueInfo) -> Double {
        guard let f = t.inputFactor, t.inputUnit != nil else { return x }
        let st = pow(10, Double(w.decimals))
        return (x * f * st).rounded() / st
    }

    private func adopt(_ t: TestInstruction) async {
        // Switched-off value: viewing/editing the instructions is fine, adopting the result only after switching it on
        guard dataStore.isEnabled(t.parameter) else {
            failure = tr("tests.valueOffNotice", ["value": dataStore.valueName(t.parameter)])
            return
        }
        guard let raw = result, let w = dataStore.parameters[t.parameter] else { return }
        let v = Self.converted(raw, t, w)
        // Note with the test used (since 2026-11-27, like app.js): „KH: Salifert KH/Alkalinität Profi-Test“, with a conversion table
        // also the value read off; an earlier line of the same value and manufacturer is replaced (test repeated within the session).
        let label = w.short, testText = "\(t.manufacturer) \(t.displayName)"
        var noteLine = tr("tests.testNote", ["value": label, "test": testText])
        if let tab = t.readingTable, let x = reading, let tv = tab.value(for: x) {
            let d = pow(10, Double(Self.tableDecimals(tab, 1)))
            if abs(raw - (tv * d).rounded() / d) < 1e-9 {
                noteLine = tr("tests.readingNote", ["value": label, "test": testText, "reading": fmt(x, Self.tableDecimals(tab, 0)), "unit": CurrentDosing.unitDisplay(tab.unit)])
            }
        }
        func withNote(_ n: String?) -> String? {
            guard dataStore.basicSettings?.logTestResults ?? true else { return n }   // switch in the result card (default on)
            let kept = (n ?? "").split(separator: "\n").map(String.init).filter { !$0.isEmpty && !$0.hasPrefix("\(label): \(t.manufacturer) ") }
            return (kept + [noteLine]).joined(separator: "\n")
        }
        // Without connection: write into the session's queued measurement or queue a new one
        func enqueue() {
            if let s = dataStore.testSession, s.id == nil {
                var m = s; m[field: t.parameter] = v; m.note = withNote(m.note)
                dataStore.enqueue(m, replaced: s)
            } else {
                var m = MeasurementRecord(time: Date().timeIntervalSince1970)
                m.source = "app"; m[field: t.parameter] = v; m.note = withNote(nil)
                dataStore.enqueue(m)
            }
            done = []; remember(); result = nil; failure = nil
            statusMessage = tr("tests.resultQueued", ["value": "\(w.name) \(withUnit(v, w.decimals, w.unit))"])
        }
        if dataStore.offline { enqueue(); return }
        do {
            let session = dataStore.testSession
            if let id = session?.id {
                // the measurement as it is on the server now: another device may have added values meanwhile (code review 2026-12-24)
                var m = DataStore.shown(try await dataStore.api.get("measurements/\(id)") as MeasurementRecord)
                m[field: t.parameter] = v
                m.note = withNote(m.note)
                m.salinityCalculated = nil
                let _: MeasurementRecord = try await dataStore.api.send("measurements/\(id)", method: "PUT", DataStore.stored(m))
            } else if var m = session {
                // queued while offline, now online: sent with all its values and only then taken off the queue (code review 20)
                m[field: t.parameter] = v
                m.note = withNote(m.note)
                m.salinityCalculated = nil
                let _: MeasurementRecord = try await dataStore.api.send("measurements", DataStore.stored(m))
                dataStore.discard(session!)
            } else {
                var m = MeasurementRecord(time: Date().timeIntervalSince1970)
                m.source = "app"
                m[field: t.parameter] = v
                m.note = withNote(nil)
                let _: MeasurementRecord = try await dataStore.api.send("measurements", DataStore.stored(m))
            }
            await dataStore.loadReadings()
            done = []; remember()
            result = nil
            failure = nil
            statusMessage = tr("tests.resultSaved", ["value": "\(w.name) \(withUnit(v, w.decimals, w.unit))"])
        } catch APIError.noConnection {
            dataStore.goOffline()
            enqueue()
        } catch {
            failure = error.localizedDescription
        }
    }
}

// MARK: - Timer

/// Alarm sound of the timer, chosen per Mac in the settings window (⌘,; UserDefaults `timer.sound`, `timer.volume`).
/// Choices: the macOS alert sounds (/System/Library/Sounds, stored by name, e.g. `Glass`) and the ringtones that the
/// Clock app offers for alarms (ToneLibrary of macOS, stored as `ringtone:<file name>`, e.g. `ringtone:Radar`).
/// An empty value means no sound (Dock icon only). A choice that macOS no longer has falls back to the default.
enum TimerSound {
    struct Choice: Identifiable, Hashable { let id: String; let name: String }

    static let defaultsKey = "timer.sound"
    static let volumeKey = "timer.volume"
    /// Sound used before the choice existed.
    static let standard = "Glass"
    static let silent = ""
    static let ringtonePrefix = "ringtone:"

    private static let alertFolder = URL(fileURLWithPath: "/System/Library/Sounds")
    /// Not a public API: the folder of the Clock app's tones. If Apple moves it, the ringtone groups stay empty.
    private static let toneLibrary = URL(fileURLWithPath: "/System/Library/PrivateFrameworks/ToneLibrary.framework/Versions/A/Resources")
    private static var ringtoneFolder: URL { toneLibrary.appending(path: "Ringtones") }
    /// Suffix of the “Encore Infinitum” versions (own group, names in `TL-EncoreInfinitum.loctable`).
    private static let encoreSuffix = "-EncoreInfinitum"

    /// macOS alert sounds, alphabetical; at least the default.
    static let alertSounds: [Choice] = {
        let names = files(in: alertFolder, type: "aiff")
        return (names.isEmpty ? [standard] : names).map { Choice(id: $0, name: $0) }
    }()

    /// Ringtones of the Clock app without the Encore versions, names in the app language.
    static var ringtones: [Choice] { ringtoneChoices(encore: false) }
    /// The “Encore Infinitum” ringtones, names in the app language.
    static var encoreRingtones: [Choice] { ringtoneChoices(encore: true) }

    private static let ringtoneFiles = files(in: toneLibrary.appending(path: "Ringtones"), type: "m4r")
    /// Names of the tones per language from macOS (`system:<file name>` → name), e.g. de “By The Seaside” → „An der Strandpromenade“.
    private static let toneNames = loctable("TL")
    private static let encoreNames = loctable("TL-EncoreInfinitum")

    private static func ringtoneChoices(encore: Bool) -> [Choice] {
        let language = Language.current.rawValue
        return ringtoneFiles.filter { $0.hasSuffix(encoreSuffix) == encore }.map { file in
            let base = encore ? String(file.dropLast(encoreSuffix.count)) : file
            let names = encore ? encoreNames : toneNames
            let name = names[language]?["system:" + base] ?? names["en"]?["system:" + base] ?? base
            return Choice(id: ringtonePrefix + file, name: name)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private static func files(in folder: URL, type: String) -> [String] {
        let all = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return all.filter { $0.hasSuffix("." + type) }.map { ($0 as NSString).deletingPathExtension }.sorted()
    }

    private static func loctable(_ name: String) -> [String: [String: String]] {
        guard let data = try? Data(contentsOf: toneLibrary.appending(path: name + ".loctable")),
              let table = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return [:] }
        return table.compactMapValues { $0 as? [String: String] }
    }

    static var current: String { UserDefaults.standard.string(forKey: defaultsKey) ?? standard }
    static var volume: Double { UserDefaults.standard.object(forKey: volumeKey) as? Double ?? 1 }

    /// Whether `id` can be played on this Mac (for the picker: an unknown choice shows the default).
    static func isAvailable(_ id: String) -> Bool { id.isEmpty || file(id) != nil }

    /// Sound file of `id`; nil for no sound or a file that does not exist.
    static func file(_ id: String) -> URL? {
        guard !id.isEmpty else { return nil }
        let url = id.hasPrefix(ringtonePrefix)
            ? ringtoneFolder.appending(path: String(id.dropFirst(ringtonePrefix.count)) + ".m4r")
            : alertFolder.appending(path: id + ".aiff")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// Last sound played, kept so that a new one (preview or repetition) or closing the timer stops it.
    @MainActor private static var playing: NSSound?

    /// Plays `id` at `volume` (default: the saved choice; unknown → default sound). Returns the length in seconds.
    @MainActor @discardableResult static func play(_ id: String = current, volume: Double = volume) -> TimeInterval {
        stop()
        guard !id.isEmpty, let url = file(id) ?? file(standard),
              let s = NSSound(contentsOf: url, byReference: true) else { return 0 }
        s.volume = Float(volume)
        s.play()
        playing = s
        return s.duration
    }

    @MainActor static func stop() {
        playing?.stop()
        playing = nil
    }
}

/// Timer of a step of a test (`TestTimers`).
@Observable
final class TestTimer: Identifiable {
    let testId: String
    let step: Int
    /// Manufacturer, test and step, so that several timers can be told apart.
    let heading: String
    /// Value of the test (name tag like in the measurement list).
    let parameter: String
    var duration: Int
    var rest: Double
    var pause = false
    var expired = false
    @ObservationIgnored private var end: Date
    var id: String { testId }

    init(_ t: TestInstruction, step: Int) {
        let secs = t.steps[step].durationSeconds ?? 0
        testId = t.id; self.step = step; parameter = t.parameter
        heading = "\(t.manufacturer) \(t.displayName) · \(tr("common.stepNumber", ["n": "\(step + 1)"]))"
        duration = secs; rest = Double(secs)
        end = Date().addingTimeInterval(Double(secs))
    }

    func update() { if !pause { rest = max(0, end.timeIntervalSinceNow) } }

    func togglePause() {
        if pause { end = Date().addingTimeInterval(rest) }
        pause.toggle()
    }

    func plus30() {
        end = end.addingTimeInterval(30)
        duration += 30
        if pause { rest += 30 }
    }
}

/// Timers for waiting times; run across view changes (bar at the bottom of the window). One per test (since 2026-12-29, like
/// app.js), so that e.g. phosphate can be measured while nitrate develops: another timer of the same test replaces its own. At the
/// end sound and bouncing Dock icon, sound repeated for at most 40 s; closing the last expired timer stops the sound.
@Observable
final class TestTimers {
    /// A step whose timer ran out; `id` makes two in a row different.
    struct Completed: Equatable { let test: String, step: Int; let id = UUID() }

    /// In the order of starting.
    private(set) var list: [TestTimer] = []
    private(set) var completed: Completed?
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var sound: Task<Void, Never>?
    /// Keeps the Mac from sleeping and the app from napping until the alarm (code review 2026-12-24).
    @ObservationIgnored private var activity: NSObjectProtocol?

    func begin(_ t: TestInstruction, step: Int) {
        stop(t.id)
        list.append(TestTimer(t, step: step))
        updateActivity()
        guard ticker == nil else { return }
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, !Task.isCancelled else { return }
                for x in self.list where !x.expired {
                    x.update()
                    if x.rest <= 0 { self.expire(x) }
                }
                if self.list.allSatisfy(\.expired) { self.ticker = nil; return }
            }
        }
    }

    /// Ends the timer of a test; the alarm goes on as long as another expired one is open.
    func stop(_ testId: String) {
        list.removeAll { $0.testId == testId }
        if !list.contains(where: \.expired) {
            sound?.cancel(); sound = nil
            TimerSound.stop()
        }
        updateActivity()
    }

    private func updateActivity() {
        let needed = list.contains { !$0.expired } || sound != nil
        if needed, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Test timer")
        } else if !needed, let a = activity {
            ProcessInfo.processInfo.endActivity(a)
            activity = nil
        }
    }

    private func expire(_ x: TestTimer) {
        x.expired = true
        // the step goes into the stored steps of its test, not into a view that may show something else by now (code review 54);
        // a view of the test on screen follows `completed`
        let key = TestRun.storageKey(x.testId)
        let saved = Set((UserDefaults.standard.array(forKey: key) as? [Int]) ?? []).union([x.step])
        UserDefaults.standard.set(Array(saved), forKey: key)
        completed = Completed(test: x.testId, step: x.step)
        NSApp.requestUserAttention(.criticalRequest)
        // One alarm for all timers, it starts anew with each. Short sounds every 4 s, longer ringtones again after they end; at most
        // 40 s in all.
        sound?.cancel(); sound = nil
        if !TimerSound.current.isEmpty {
            sound = Task {
                let end = Date().addingTimeInterval(40)
                while !Task.isCancelled, end.timeIntervalSinceNow > 0 {
                    let length = TimerSound.play()
                    try? await Task.sleep(for: .seconds(min(max(4, length + 1), end.timeIntervalSinceNow)))
                }
                if !Task.isCancelled { TimerSound.stop(); self.sound = nil; self.updateActivity() }
            }
        }
        updateActivity()
    }
}

/// Bar at the bottom of the window while timers are running or have expired: one row per test, several ones smaller.
struct TimerBar: View {
    @Environment(DataStore.self) private var dataStore
    var body: some View {
        let list = dataStore.timers.list
        if !list.isEmpty {
            VStack(spacing: 0) {
                ForEach(list) { t in
                    Divider()
                    row(t, several: list.count > 1, first: t.id == list.first(where: \.expired)?.id)
                }
            }
            .background(.bar)
        }
    }

    /// `first`: the first expired one, closed with the Return key.
    private func row(_ t: TestTimer, several: Bool, first: Bool) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: several ? 2 : 4) {
                Button { dataStore.testPath = [t.testId]; dataStore.area = .tests } label: {
                    HStack(spacing: 8) {
                        Text(dataStore.valueShort(t.parameter))
                            .scaledFont(.caption, .bold).foregroundStyle(.white).lineLimit(1).fixedSize()
                            .padding(.horizontal, 8).padding(.vertical, 1)
                            .scaledFrame(min: 34)
                            .background(valueColor(t.parameter), in: RoundedRectangle(cornerRadius: 6))
                        Text(t.heading).scaledFont(.callout).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(tr("tests.openTest"))
                HStack(spacing: 12) {
                    if t.expired {
                        Text(tr("tests.timeUp")).scaledFont(several ? .headline : .title2, .bold)
                    } else {
                        let r = Int(t.rest.rounded(.up))
                        Text("\(r / 60):\(String(format: "%02d", r % 60))").scaledFont(several ? .headline : .title2, .bold).monospacedDigit()
                        ProgressView(value: t.duration > 0 ? 1 - t.rest / Double(t.duration) : 0).scaledFrame(max: 260)
                    }
                }
            }
            Spacer()
            if t.expired {
                Button("OK") { dataStore.timers.stop(t.testId) }.keyboardShortcut(first ? .defaultAction : nil).buttonStyle(.borderedProminent)
            } else {
                Button(t.pause ? tr("tests.resume") : tr("tests.pause")) { t.togglePause() }
                Button("+30 s") { t.plus30() }
                Button(tr("common.cancel")) { dataStore.timers.stop(t.testId) }
            }
        }
        .padding(.horizontal, 18).padding(.vertical, several ? 7 : 10)
        .background(t.expired ? Color.orange.opacity(0.2) : .clear)
        .accessibilityElement(children: .contain).accessibilityLabel(t.heading)
    }
}

/// Note with first sentence and expandable rest (“more”), like `testHints` in app.js.
struct HintWithMore: View {
    let text: String
    @State private var expanded = false
    var body: some View {
        let short = Self.preview(text)
        Label {
            VStack(alignment: .leading, spacing: 4) {
                Text(expanded ? text : short ?? text).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                if short != nil {
                    Button(expanded ? tr("tests.less") : tr("tests.more")) { withAnimation { expanded.toggle() } }.buttonStyle(.link)
                }
            }
        } icon: {
            Image(systemName: "info.circle").foregroundStyle(.secondary)
        }
        .scaledFont(.callout)
    }

    /// Short version like `hintPreview` in app.js: first sentence (period after at least three letters/digits, then
    /// capital letter); if it is longer than 120 characters, shortened at a word boundary with „…“; nil = text is short enough.
    static func preview(_ text: String) -> String? {
        let limit = 120
        guard text.count > limit else { return nil }
        var sentence = text
        if let r = text.range(of: #"(?<=[\p{L}\d)\]]{3})\.\s+(?=\p{Lu})"#, options: .regularExpression) {
            sentence = String(text[..<text.index(after: r.lowerBound)])
        }
        if sentence.count <= limit { return sentence }
        let headerContent = String(sentence.prefix(limit - 9))
        let cut = headerContent.lastIndex(of: " ").map { String(headerContent[..<$0]) } ?? headerContent
        let truncated = (cut.count > 40 ? cut : headerContent).replacingOccurrences(of: #"[\s,;:–(]+$"#, with: "", options: .regularExpression)
        return truncated + " …"
    }
}
