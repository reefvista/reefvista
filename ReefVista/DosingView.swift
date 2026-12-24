import SwiftUI
import AppKit
import ReefCore

/// Dosing calculator Ca / Mg / KH. Calculation runs on the Mac with ReefCore and the same settings and
/// AquaCalculator profiles as on the server (`LocalCalculator.swift`), so also without a connection.
struct DosingView: View {
    @Environment(DataStore.self) private var dataStore

    /// Selection before products (2026-11-27): only the agent; read once to find product and form.
    @AppStorage("dosing.agent") private var legacyAgentId = "afrSolution"
    @AppStorage("dosing.product") private var productId = ""
    @AppStorage("dosing.form") private var formId = ""
    /// Form last chosen per product (since 2026-12-11), as JSON: back to a product, its form comes back.
    @AppStorage("dosing.formByProduct") private var formByProductJSON = ""
    @AppStorage("dosing.parameter") private var parameter = Parameter.kh
    @AppStorage("dosing.kind") private var mode = "consumption"

    @State private var actual: Double?
    /// A 0 typed in the Mg ratio while the other part is still 0 (1 : 0 → 0 : 1): applied once the other part is above 0.
    @State private var mgZeroWaiting: WritableKeyPath<AgentSettings, Double>?
    /// Question before deleting a catalog product and the server's answer if it refuses (since 2026-12-02).
    @State private var deleteAsked = false
    @State private var scoopInfoShown = false
    @State private var productFailure: String?
    @State private var target: Double?
    @State private var currentDaily: Double?
    @State private var withWaterChange = false
    @State private var wcLiters: Double?
    @State private var wcFresh: Double?
    @State private var previous: Double?
    @State private var w1: Double?
    @State private var w2: Double?
    @State private var days: Double?
    @State private var withTarget = true
    @State private var prefilled = false
    /// Last inputs per value (since 2026-12-02): switching product, form or value brings them back; measured values come only the first
    /// time, after a newer measurement and with „Aus Messungen übernehmen“.
    private struct Entered: Codable, Equatable { var actual, target, w1, w2, days, wcFresh: Double? }
    @State private var entered: [String: Entered] = [:]
    /// Water-change salt, target salinity and data set the fresh-water values were taken from (since 2026-12-11).
    @State private var freshKey: String?
    /// Value whose inputs the additive fields show.
    @State private var additiveShownKey: String?
    /// Time of the newest measurement when the measured values were last filled in.
    @State private var prefilledAt: Double = 0
    /// The value was switched together with filling the fields (`fillFromMeasurements`): the fields already belong to the new value,
    /// so `onChange(of: parameter)` must not keep them as the inputs of the old one.
    @State private var skipEnteredOnce = false
    /// Inputs saved per tank in UserDefaults (since 2026-12-02, like the web app's `reefvista.dosing.<tank>`): they stay when leaving
    /// the calculator and after a restart.
    private struct SavedInputs: Codable, Equatable {
        var actual, target, w1, w2, days, wcLiters, wcFresh, additiveActual, additiveTarget: Double?
        var withWaterChange = false, withTarget = true
        var additiveKey: String?
        var entered: [String: Entered] = [:]
        var prefilledAt: Double = 0
        var freshKey: String?
        /// Value the fields belong to (the value chosen is the same for all tanks; nil in inputs saved before 2026-12-06).
        var parameter: String?
    }
    /// Tank and newest measurement: another tank → its saved inputs; a newer measurement → measured values again.
    private struct DataKey: Equatable { var tank: Int?; var newest: Double }

    @State private var correction: Calculation<CorrectionResult>?
    @State private var consumption: Calculation<DosingCalculator.ConsumptionResult>?
    @State private var failure: String?
    /// Recording the result (since 2026-11-28): daily amount waiting for confirmation, message after saving.
    @State private var adoptAmount: Double?
    /// Guideline amount of an additive waiting for confirmation, and its rhythm (since 2026-11-28).
    @State private var adoptGuideline: Double?
    @State private var adoptRhythm = "day"
    @State private var recordMessage: String?
    /// Days of a correction in the calendar (since 2026-12-16).
    @State private var calendarRequest: CalendarRequest?
    /// Additives (since 2026-11-28): correction or guideline, value and the inputs of the correction.
    @AppStorage("dosing.additiveMode") private var additiveMode = "correction"
    @State private var additiveParameter: String?
    @State private var additiveActual: Double?
    @State private var additiveTarget: Double?
    /// Guideline conditions (since 2026-11-29): own measured values, calcium per day, chosen stage per additive, amount to adopt and the
    /// warning shown when it is above the manufacturer's limits.
    @State private var additiveOwnValues: [String: Double] = [:]
    @State private var additiveCalcium: Double?
    @State private var additiveChoice: [String: Int] = [:]
    @State private var additiveAdopt: Double?
    @State private var adoptWarning = ""
    /// Raised when an own recipe changes, so that the result is calculated again.
    @State private var recipeVersion = 0

    // Product → form → agent of the calculator for the chosen value (like `sync` in dosingView of app.js)
    private var products: [DosingProductInfo] { dataStore.products }
    private var product: DosingProductInfo? { products.first { $0.id == productId } ?? products.first { $0.id == DosingProducts.allForReef } ?? products.first }
    private var form: DosingFormInfo? { product.flatMap { p in p.forms.first { $0.id == formId } ?? p.forms.first } }
    private var params: [Parameter] { [Parameter.calcium, .kh, .magnesium].filter { form?.agents[$0.rawValue] != nil } }
    private var agentId: String { form.flatMap { f in f.agents[parameter.rawValue] ?? params.first.flatMap { f.agents[$0.rawValue] } } ?? legacyAgentId }
    private var agent: AgentInfo? { dataStore.agent.first { $0.id == agentId } ?? dataStore.agent.first }
    /// Unit of the calculation: grams for a powder dosed by scoop calculated in grams (`weighed`, since 2026-12-06).
    private var unit: String { component?.weighed == true ? DosingUnit.g.symbol : agent?.unit(for: parameter) ?? "ml" }
    /// Manufacturer's limit per 100 l in the unit of the calculation.
    private var limit: Double? {
        guard let l = agent?.limit(for: parameter) else { return nil }
        if component?.weighed == true, let g = component?.scoopGrams { return l * g }
        return l
    }
    private var groups: [String] { products.map(\.group).reduce(into: []) { if !$0.contains($1) { $0.append($1) } } }

    var body: some View {
        Form {
            Section {
                // Like the selection of the ongoing dosing in the settings: first the group (pure chemicals, Balling solutions,
                // manufacturer, AquaCalculator profiles), then the product in its submenu
                LabeledContent(tr("common.product")) {
                    HStack(spacing: 6) {
                        ProductMenu(products: products, current: product?.id, searchShortcut: true) { id in
                            rememberForm(); productId = id; formId = preferredForm(id)
                        }
                            .fixedSize()
                        // favourite (since 2026-12-11): the chosen product directly at the top of the menu, on all devices
                        if let p = product {
                            let on = dataStore.basicSettings?.favoriteProducts?.contains(p.id) ?? false
                            Button {
                                Task { do { try await dataStore.toggleFavoriteProduct(p.id) } catch { productFailure = error.localizedDescription } }
                            } label: {
                                Image(systemName: on ? "star.fill" : "star").foregroundStyle(on ? Color.orange : Color.secondary)
                            }
                            .help(tr(on ? "tests.removeFavorite" : "tests.markFavorite"))
                            .disabled(dataStore.offline)
                        }
                        // catalog products can be deleted (since 2026-12-02); Settings → Product restores them
                        if let p = product, p.catalog == true {
                            Button { deleteAsked = true } label: { Image(systemName: "trash") }
                                .help(tr("dosing.deleteProduct"))
                                .disabled(dataStore.offline)
                                .confirmationDialog(tr("dosing.deleteProductConfirm", ["name": p.name]), isPresented: $deleteAsked) {
                                    Button(tr("common.delete"), role: .destructive) { Task { await deleteProduct(p) } }
                                }
                        }
                    }
                }
                if let productFailure { Text(productFailure).foregroundStyle(.red).onChange(of: productId) { self.productFailure = nil } }
                if let p = product, p.forms.count > 1 {
                    Picker(tr("dosing.form"), selection: Binding(get: { form?.id ?? "" }, set: { formId = $0; rememberForm() })) {
                        ForEach(p.forms) { Text($0.label).tag($0.id) }
                    }
                    .pickerStyle(.segmented)
                } else if let f = form {
                    LabeledContent(tr("dosing.form"), value: f.label)
                }
                if let r = form?.recipe {
                    Text(r).scaledFont(.caption).foregroundStyle(.secondary)
                }
                if let f = form, f.ownRecipe { recipeFields(f) }
                if let f = form { formAdvice(f) }
                if let f = form, f.components.count > 1 {
                    LabeledContent(tr("dosing.components")) {
                        Text(f.components.map(\.name).joined(separator: " · ")).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
                    }
                }
                if let a = form?.additive {
                    additiveHeader(a)
                } else {
                    if params.count > 1 {
                        Picker(tr("dosing.leadParameter"), selection: $parameter) {
                            ForEach(params) { Text($0.name).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    } else {
                        LabeledContent(tr("dosing.actsOn"), value: parameter.name)
                    }
                    Picker(tr("dosing.calculation"), selection: $mode) {
                        Text(tr("dosing.correction")).tag("correction")
                        Text(tr("dosing.dailyDoseFromConsumption")).tag("consumption")
                    }
                    .pickerStyle(.segmented)
                }
                if let e = dataStore.basicSettings {
                    LabeledContent(tr("common.tank"), value: "\(e.tankName) · \(tr("common.litresEffective", ["v": Units.volumeText(e.volume)]))")
                }
            }

            if let a = form?.additive {
                additiveSections(a)
            } else {
                if mode == "correction" { correctionInput } else { consumptionInput }

                Section(tr("common.result")) { result }
            }

            if let f = form, let mix = f.mix { mixSection(f, mix) }
        }
        .formStyle(.grouped)
        .pageWidth(.form)
        .navigationTitle(tr("common.dosingCalculator"))
        .toolbar {
            ToolbarElement { HelpButton(page: "dosing") }
            // The guideline of an additive takes the latest values by itself: no button there
            if form?.additive.map({ effectiveMode($0) == "correction" }) ?? true {
                ToolbarElement {
                    Button(tr("dosing.takeFromMeasurements")) { takeFromMeasurements() }.toolbarText()
                }
            }
        }
        .onAppear {
            // Selection saved before products: product and form of the agent
            if productId.isEmpty, let p = products.first(where: { $0.forms.contains { $0.id == legacyAgentId || $0.agents.values.contains(legacyAgentId) } }) {
                productId = p.id
                formId = p.forms.first { $0.id == legacyAgentId || $0.agents.values.contains(legacyAgentId) }?.id ?? ""
            }
            if !prefilled { loadInputs(); prefilled = true }
            fromDosing()
        }
        .onChange(of: savedInputs) { saveInputs() }
        .onChange(of: currentFreshKey) { if prefilled { followSalt() } }
        .onChange(of: DataKey(tank: dataStore.tankId, newest: newestMeasurement)) { old, new in
            if old.tank != new.tank { loadInputs(); fromDosing() } else if new.newest > prefilledAt { fillFromMeasurements() }
        }
        .onChange(of: agentId) {
            adjustParameter()   // a new value comes with its last inputs (onChange of parameter); the same value keeps them
            fromDosing()
        }
        .onChange(of: parameter) { old, _ in
            if skipEnteredOnce { skipEnteredOnce = false; fromDosing(); return }
            entered[old.rawValue] = Entered(actual: actual, target: target, w1: w1, w2: w2, days: days, wcFresh: wcFresh)
            showValues()
            fromDosing()
        }
        // additives have no agents, so `agentId` does not change between them: new product or form → its values and daily amount
        .onChange(of: form?.id) {
            fromDosing()
            additiveAdopt = nil
            if let a = form?.additive, let k = effectiveKey(a) { additiveShow(k) }
        }
        .task(id: RecalcKey(request: pendingRequest, recipe: recipeVersion, tank: dataStore.tankId, volume: dataStore.fullSettings?.volume, limits: dataStore.fullSettings?.limits)) { await calculate() }
    }

    // MARK: Inputs

    private var correctionInput: some View {
        Section {
            ValueField(heading: tr("dosing.valueMeasured", ["value": parameter.name]), value: $actual, unit: parameter.unit, decimals: parameter.decimals + 2)
            ValueField(heading: tr("dosing.valueTarget", ["value": parameter.name]), value: $target, unit: parameter.unit, decimals: parameter.decimals + 2)
            if let max = limit {
                ValueField(heading: tr("dosing.currentDailyAmount"), value: $currentDaily, unit: unit, decimals: 1,
                         hint: tr("dosing.countsTowardsLimit", ["amount": "\(fmt(max * volume / 100, 1)) \(unit)"]))
            }
            readingLine(parameter.rawValue, name: parameter.name, unit: parameter.unit, decimals: parameter.decimals)
            Toggle(tr("dosing.waterChangeFirst"), isOn: $withWaterChange)
            if withWaterChange { waterChangeFields }
        } header: {
            Text(tr("dosing.currentToTarget"))
        }
    }

    private var consumptionInput: some View {
        Section {
            ValueField(heading: tr("dosing.previousDailyAmount"), value: $previous, unit: unit, decimals: 1)
            ValueField(heading: tr("dosing.valueFirstMeasurement", ["value": parameter.name]), value: $w1, unit: parameter.unit, decimals: parameter.decimals + 2)
            ValueField(heading: tr("dosing.valueLastMeasurement", ["value": parameter.name]), value: $w2, unit: parameter.unit, decimals: parameter.decimals + 2)
            ValueField(heading: tr("dosing.daysInBetween"), value: $days, unit: tr("common.days"), decimals: 1)
            readingLine(parameter.rawValue, name: parameter.name, unit: parameter.unit, decimals: parameter.decimals, two: true)
            Toggle(tr("dosing.waterChangeInBetween"), isOn: $withWaterChange)
            if withWaterChange { waterChangeFields }
            Toggle(tr("dosing.bringToTarget"), isOn: $withTarget)
            if withTarget {
                ValueField(heading: tr("dosing.valueTarget", ["value": parameter.name]), value: $target, unit: parameter.unit, decimals: parameter.decimals + 2)
            }
        } header: {
            Text(tr("dosing.consumptionFromTwo"))
        } footer: {
            Text(tr("dosing.prefilledLastTwo"))
        }
    }

    @ViewBuilder private var waterChangeFields: some View {
        ValueField(heading: tr("common.changeVolume"), value: inShownUnits($wcLiters, .volume), unit: Units.Kind.volume.unit, decimals: Units.Kind.volume.decimals(0))
        ValueField(heading: tr("dosing.valueInFreshWater", ["value": parameter.name]), value: $wcFresh, unit: parameter.unit, decimals: parameter.decimals + 2,
                 hint: tr("dosing.defaultStandardSalt"))
    }

    // MARK: Result

    @ViewBuilder private var result: some View {
        if let solution = agent?.solutions?[parameter.rawValue] {
            Text(tr("dosing.solution", ["solution": solution])).scaledFont(.caption).foregroundStyle(.secondary)
        }
        if let failure {
            MessagesView(messages: [Message(.danger, failure)])
        } else if mode == "correction" {
            if actual == nil || target == nil {
                Text(tr("dosing.enterMeasuredAndTarget")).foregroundStyle(.secondary)
            } else if let r = correction {
                if let f = r.failure { MessagesView(messages: [Message(.danger, f)]) }
                else if let x = r.result { correctionResult(x) }
            } else {
                ProgressView().controlSize(.small)
            }
        } else {
            if [previous, w1, w2, days].contains(where: { $0 == nil }) {
                Text(tr("dosing.fillAllFields")).foregroundStyle(.secondary)
            } else if let r = consumption {
                if let f = r.failure { MessagesView(messages: [Message(.danger, f)]) }
                else if let x = r.result { consumptionResult(x) }
            } else {
                ProgressView().controlSize(.small)
            }
        }
        if let h = agent?.hint {
            MessagesView(messages: [Message(.info, h)])
        }
        if let s = agent?.source {
            // „… Quelle 1, 2“ with the numbers as visible links (like the web app)
            let urls = s.split(whereSeparator: \.isWhitespace).compactMap { webURL(String($0)) }
            let links = urls.enumerated().reduce(into: AttributedString()) { a, e in
                if e.offset > 0 { a += AttributedString(", ") }
                a += linkRun("\(e.offset + 1)", e.element)
            }
            Text(AttributedString(tr("dosing.sourceText", ["date": agent?.sourceDate.flatMap(isoDateText) ?? "–"]) + " ") + links)
                .scaledFont(.caption).foregroundStyle(.secondary)
        }
    }

    /// Values raised along with combined products: calcium or KH first, then magnesium.
    private func sideEffects(_ n: [Parameter: Double]) -> [(Parameter, Double)] {
        [Parameter.calcium, .kh, .magnesium].compactMap { p in n[p].map { (p, $0) } }
    }

    /// Grams of powder „ca. 54 g“, one decimal below 10 g where there is one (7,5 g, but 9 g).
    private func approxGrams(_ g: Double) -> String {
        tr("dosing.approxAmount", ["amount": "\(fmt(g, g < 10 && (g * 10).rounded().truncatingRemainder(dividingBy: 10) != 0 ? 1 : 0)) g"])
    }

    /// Scoops of a powder calculated in grams, not rounded: „ca. 12,5 Messlöffel“ (since 2026-12-06).
    private func approxScoops(_ n: Double) -> String {
        tr("dosing.approxAmount", ["amount": "\(fmt(n, (n * 10).rounded().truncatingRemainder(dividingBy: 10) != 0 ? 1 : 0)) \(tr("models.scoops"))"])
    }

    @ViewBuilder private func correctionResult(_ x: CorrectionResult) -> some View {
        if x.totalAmount > 0 {
            MainValue(value: fmt(x.totalAmount, amountDecimals(x.totalAmount, unit)), unit: tr("dosing.unitInTotal", ["unit": unit]))
            if x.days > 1 {
                ResultRow(tr("common.spread"), tr("common.daysEach", ["n": "\(x.days)", "amount": "\(fmt(x.perDay, amountDecimals(x.perDay, unit))) \(unit)"])
                          + (x.powderGramsPerDay.map { " (\(approxGrams($0)))" } ?? "") + (x.scoopsPerDay.map { " (\(approxScoops($0)))" } ?? ""))
            }
            ResultRow(tr("dosing.maxPerDay"), "\(fmt(x.maxAmountPerDay, amountDecimals(x.maxAmountPerDay, unit))) \(unit)")
            if withWaterChange { ResultRow(tr("dosing.afterWaterChange"), parameter.text(x.baseValue)) }
            ResultRow(tr("dosing.increase"), parameter.riseText(x.increase))
            ForEach(sideEffects(x.sideEffect), id: \.0) { q, v in
                ResultRow(tr("dosing.valueAlsoRises", ["value": q.name]), q.riseText(v))
            }
            if let g = x.powderGrams, unit != "g" { ResultRow(tr("dosing.powderNeeded"), approxGrams(g)) }
            if let n = x.scoops { ResultRow(tr("dosing.scoopsNeeded"), approxScoops(n)) }
            if let n = x.sodiumChlorideFreeSaltGrams { ResultRow(tr("dosing.naclFreeSalt"), tr("dosing.approxAmount", ["amount": "\(fmt(n, 1)) g"])) }
            // one-off dose as a note in the measurements (like #d-record-once in the web app)
            HStack {
                Button(tr("dosing.recordOnce")) { Task { await recordOnce(x) } }.disabled(dataStore.offline)
                Button(tr("calendar.addDosing")) { calendarRequest = dosingDaysRequest(x) }
            }
            .sheet(item: $calendarRequest) { r in CalendarSheet(request: r) { recordMessage = $0 }.environment(dataStore) }
            if let recordMessage { Text(recordMessage).scaledFont(.callout).foregroundStyle(.green) }
            if let f = form { CalDAVEntryLine(uid: CalDAVEntryLine.doseUid(tank: dataStore.tankId, form: f.id, parameter: parameter.rawValue)) }
        }
        MessagesView(messages: x.messages)
    }

    @ViewBuilder private func consumptionResult(_ x: DosingCalculator.ConsumptionResult) -> some View {
        let d2 = parameter.decimals + 1
        MainValue(value: fmt(x.recommendedDailyAmount, amountDecimals(x.recommendedDailyAmount, unit)), unit: tr("dosing.unitPerDay", ["unit": unit]))
        if let g = x.powderGramsPerDay { ResultRow(tr("dosing.powderPerDay"), approxGrams(g)) }
        if let n = x.scoopsPerDay { ResultRow(tr("dosing.scoopsPerDay"), approxScoops(n)) }
        ResultRow(tr("common.history"), tr("dosing.valuePerDayShort", ["value": "\(x.changePerDay >= 0 ? "+" : "")\(fmt(x.changePerDay, d2)) \(parameter.unit)"]))
        ResultRow(tr("dosing.consumption"), tr("dosing.valuePerDayShort", ["value": "\(fmt(x.consumptionPerDay, d2)) \(parameter.unit)"]))
        ResultRow(tr("dosing.maintenanceAmount"), tr("dosing.valuePerDayShort", ["value": "\(fmt(max(x.maintenanceAmount, 0), amountDecimals(x.maintenanceAmount, unit))) \(unit)"]))
        ForEach(sideEffects(x.sideEffectPerDay), id: \.0) { q, v in
            ResultRow(tr("dosing.valuePerDay", ["value": q.name]), q.riseText(v, 2))
        }
        if let h = x.maxAmountPerDay { ResultRow(tr("dosing.manufacturerLimit"), tr("dosing.valuePerDayShort", ["value": "\(fmt(h, amountDecimals(h, unit))) \(unit)"])) }
        // daily dose into the ongoing dosing, after asking (like #d-adopt-daily in the web app)
        Button(tr("dosing.adoptAsDaily")) {
            let d = Double(amountDecimals(x.recommendedDailyAmount, unit))
            adoptAmount = (x.recommendedDailyAmount * pow(10, d)).rounded() / pow(10, d)
        }
        .disabled(dataStore.offline)
        .confirmationDialog(adoptAmount.map { a in tr("dosing.adoptConfirm", ["name": productText, "component": componentText,
                                                                               "amount": "\(fmt(a, amountDecimals(a, unit))) \(unit)"]) } ?? "",
                            isPresented: Binding(get: { adoptAmount != nil }, set: { if !$0 { adoptAmount = nil } })) {
            Button(tr("dosing.adoptAsDaily")) { if let a = adoptAmount { Task { await adoptDaily(a) } } }
        }
        if let recordMessage { Text(recordMessage).scaledFont(.callout).foregroundStyle(.green) }
        MessagesView(messages: x.messages)
    }

    /// „Tropic Marin – Bio-Magnesium (Pulver direkt)“ for notes; the component used for the value.
    private var productText: String {
        guard let p = product else { return agent?.name ?? "" }
        return p.forms.count > 1 ? "\(p.name) (\(form?.label ?? ""))" : p.name
    }
    private var component: DosingComponentInfo? { form.flatMap { f in f.components.first { $0.parameter.contains(parameter) } ?? f.components.first } }
    // MARK: Additives (since 2026-11-28, like additiveForm/calculateAdditive in app.js; calculated here with ReefCore)

    private func additiveModes(_ a: Additive) -> [String] {
        (a.parameters.contains { dataStore.valueInfo($0) != nil } ? ["correction"] : []) + (a.dose != nil || !(a.table ?? []).isEmpty ? ["guideline"] : [])
    }
    private func additiveKeys(_ a: Additive) -> [String] { a.parameters.filter { dataStore.valueInfo($0) != nil } }
    private func effectiveMode(_ a: Additive) -> String { let m = additiveModes(a); return m.contains(additiveMode) ? additiveMode : (m.first ?? "guideline") }
    private func effectiveKey(_ a: Additive) -> String? { let k = additiveKeys(a); return additiveParameter.flatMap { k.contains($0) ? $0 : nil } ?? k.first }
    private var volume: Double { dataStore.basicSettings?.volume ?? 0 }
    private var unitFactors: [String: Double] {
        Dictionary(dataStore.additionalCatalog.filter { $0.unit == "µg/l" }.map { ($0.key, 1000.0) }, uniquingKeysWith: { a, _ in a })
    }
    /// Another value of an additive: its last inputs, measured values only the first time.
    private func additiveShow(_ key: String) {
        guard key != additiveShownKey else { return }
        if let old = additiveShownKey {
            var e = entered[old] ?? Entered()
            e.actual = additiveActual; e.target = additiveTarget
            entered[old] = e
        }
        additiveShownKey = key
        if let e = entered[key], e.actual != nil || e.target != nil { additiveActual = e.actual; additiveTarget = e.target } else { additivePrefill(key) }
    }
    private func additivePrefill(_ key: String) {
        additiveShownKey = key
        additiveActual = dataStore.latestReading(key)?.value
        if let w = dataStore.valueInfo(key), let a = w.min, let b = w.max { additiveTarget = ((a + b) / 2 * 10000).rounded() / 10000 } else { additiveTarget = nil }
    }
    private func additiveUnit(_ a: Additive) -> String { a.unit == "drops" ? CurrentDosing.unitDisplay("drops") : a.unit }

    @ViewBuilder private func additiveHeader(_ a: Additive) -> some View {
        if let c = a.composition { Text(tr("additive.composition", ["text": c])).scaledFont(.caption).foregroundStyle(.secondary) }
        if let s = a.source, !s.isEmpty {
            let urls = s.split(whereSeparator: \.isWhitespace).compactMap { webURL(String($0)) }
            let links = urls.enumerated().reduce(into: AttributedString()) { r, e in
                if e.offset > 0 { r += AttributedString(", ") }
                r += linkRun("\(e.offset + 1)", e.element)
            }
            Text(AttributedString(tr("dosing.sourceText", ["date": a.sourceDate.flatMap(isoDateText) ?? "–"]) + " ") + links)
                .scaledFont(.caption).foregroundStyle(.secondary)
        }
        let modes = additiveModes(a)
        if modes.count > 1 {
            Picker(tr("dosing.calculation"), selection: Binding(get: { effectiveMode(a) }, set: { additiveMode = $0 })) {
                ForEach(modes, id: \.self) { Text(tr($0 == "correction" ? "dosing.correction" : "additive.guideline")).tag($0) }
            }
            .pickerStyle(.segmented)
        }
        let keys = additiveKeys(a)
        if effectiveMode(a) == "correction", keys.count > 1 {
            Picker(tr("dosing.leadParameter"), selection: Binding(get: { effectiveKey(a) ?? "" }, set: { additiveParameter = $0; additiveShow($0) })) {
                ForEach(keys, id: \.self) { Text(dataStore.valueInfo($0)?.name ?? $0).tag($0) }
            }
            .pickerStyle(.segmented)
        }
    }

    @ViewBuilder private func additiveSections(_ a: Additive) -> some View {
        let u = additiveUnit(a)
        if effectiveMode(a) == "correction", let key = effectiveKey(a), let w = dataStore.valueInfo(key) {
            Section(tr("dosing.currentToTarget")) {
                ValueField(heading: tr("dosing.valueMeasured", ["value": w.name]), value: $additiveActual, unit: w.unit, decimals: w.decimals + 2)
                ValueField(heading: tr("dosing.valueTarget", ["value": w.name]), value: $additiveTarget, unit: w.unit, decimals: w.decimals + 2)
                readingLine(key, name: w.name, unit: w.unit, decimals: w.decimals)
                if let m = a.maxPer100lPerDay {
                    ValueField(heading: tr("dosing.currentDailyAmount"), value: $currentDaily, unit: u, decimals: 1,
                               hint: tr("dosing.countsTowardsLimit", ["amount": "\(fmt(m * volume / 100, 1)) \(u)"]))
                }
            }
            .onAppear { if additiveShownKey != key { additiveShow(key) } }
            Section(tr("common.result")) {
                if let actual = additiveActual, let target = additiveTarget {
                    let x = AdditiveCalculator.correction(a, key: key, actual: actual, target: target, volume: volume, unitFactor: unitFactors[key] ?? 1,
                                                          unitFactors: unitFactors, currentDailyAmount: currentDaily ?? 0, doseStep: DoseStep.ml)
                    if x.totalAmount > 0 {
                        MainValue(value: fmt(x.totalAmount, a.wholeUnits || (a.portion ?? 0) >= 1 ? 0 : amountDecimals(x.totalAmount, u)), unit: tr("dosing.unitInTotal", ["unit": u]))
                        if x.days > 1 { ResultRow(tr("common.spread"), tr("common.daysEach", ["n": "\(x.days)", "amount": "\(fmt(x.perDay, amountDecimals(x.perDay, u))) \(u)"])) }
                        if let h = x.maxAmountPerDay { ResultRow(tr("dosing.maxPerDay"), "\(fmt(h, amountDecimals(h, u))) \(u)") }
                        ResultRow(w.name, "\(fmt(x.baseValue, w.decimals + 1)) → \(fmt(x.baseValue + x.change, w.decimals + 1)) \(w.unit)")
                        ForEach(x.sideEffects.keys.sorted(), id: \.self) { k in
                            if let v = dataStore.valueInfo(k), let d = x.sideEffects[k] {
                                ResultRow(tr("dosing.valueAlsoRises", ["value": v.name]), "\(d > 0 ? "+" : "")\(fmt(d, v.decimals + 1)) \(v.unit)")
                            }
                        }
                        HStack {
                            Button(tr("dosing.recordOnce")) { Task { await recordAdditiveOnce(a, x, w) } }.disabled(dataStore.offline)
                            Button(tr("calendar.addDosing")) { calendarRequest = dosingDaysRequest(x, w, key: key, unit: u) }
                        }
                        .sheet(item: $calendarRequest) { r in CalendarSheet(request: r) { recordMessage = $0 }.environment(dataStore) }
                        if let recordMessage { Text(recordMessage).scaledFont(.callout).foregroundStyle(.green) }
                        if let f = form, let k = effectiveKey(a) { CalDAVEntryLine(uid: CalDAVEntryLine.doseUid(tank: dataStore.tankId, form: f.id, parameter: k)) }
                    }
                    MessagesView(messages: x.messages)
                } else {
                    Text(tr("dosing.enterMeasuredAndTarget")).foregroundStyle(.secondary)
                }
            }
        } else {
            guidelineSections(a, u)
        }
    }

    /// Guideline (since 2026-11-29 with the conditions of the table, like guidelineFields in the web app): tank type, set-up date, stage,
    /// measured values and calcium; the current amount; the amount to adopt with quick choices and the check against the limits.
    @ViewBuilder private func guidelineSections(_ a: Additive, _ u: String) -> some View {
        let inp = a.inputs
        let week = a.dose?.interval == "week"
        let calciumDosed = dataStore.calciumFromDosing
        let values = guidelineValues(a, calciumDosed: calciumDosed)
        let g = AdditiveCalculator.guideline(a, volume: volume, values: values, currentDailyAmount: currentDaily,
                                             tankType: dataStore.fullSettings?.tankType, choice: additiveChoice[a.id], doseStep: DoseStep.ml)
        let per = tr(week ? "additive.perWeek" : a.dose?.interval == "once" ? "additive.once" : "additive.perDay")
        let amountText: (Double) -> String = { x in
            "\(fmt(x, a.wholeUnits || (a.portion ?? 0) >= 1 ? 0 : amountDecimals(x, u))) \(u)" + (a.portionsText(x).map { " (\($0))" } ?? "")
        }
        if inp.tankType || inp.tankAge || !inp.choices.isEmpty || !inp.values.isEmpty || inp.calcium {
            Section(tr("additive.conditions")) {
                if inp.tankType {
                    Picker(tr("settings.tankType"), selection: Binding(get: { dataStore.fullSettings?.tankType ?? Additive.TankType.standard.rawValue },
                                                                       set: { dataStore.setTankCondition(tankType: $0) })) {
                        ForEach(Additive.TankType.allCases, id: \.self) { Text(tr("tankType." + $0.rawValue)).tag($0.rawValue) }
                    }
                    Text(tr("additive.tankTypeHint")).scaledFont(.caption).foregroundStyle(.secondary)
                }
                if inp.tankAge {
                    let saved = dataStore.fullSettings?.setupDate.flatMap { FullSettings.isoDate.date(from: String($0.prefix(10))) }
                    LabeledContent(tr("settings.setupDate")) {
                        HStack {
                            if let d = saved {
                                DatePicker(tr("settings.setupDate"), selection: Binding(get: { d }, set: { dataStore.setTankCondition(setupDate: .some(FullSettings.isoDate.string(from: $0))) }),
                                           in: ...Date(), displayedComponents: .date).labelsHidden()
                                Button { dataStore.setTankCondition(setupDate: .some(nil)) } label: { Image(systemName: "xmark.circle") }
                                    .buttonStyle(.borderless).help(tr("additive.clearSetupDate"))
                            } else {
                                Button(tr("additive.noSetupDateButton")) { dataStore.setTankCondition(setupDate: .some(FullSettings.isoDate.string(from: Date()))) }
                            }
                        }
                    }
                    Text(dataStore.fullSettings?.tankAgeYears.map { tr("additive.tankAge", ["years": fmt($0, 1)]) } ?? tr("additive.noSetupDate"))
                        .scaledFont(.caption).foregroundStyle(.secondary)
                }
                if !inp.choices.isEmpty, let table = a.table {
                    Picker(tr("additive.stage"), selection: Binding(get: { additiveChoice[a.id] ?? -1 }, set: { additiveChoice[a.id] = $0 < 0 ? nil : $0 })) {
                        Text(tr("additive.chooseStage")).tag(-1)
                        ForEach(inp.choices, id: \.self) { n in Text(table[n].when.text).tag(n) }
                    }
                }
                ForEach(inp.values, id: \.self) { k in
                    if let w = dataStore.valueInfo(k) {
                        let latest = dataStore.latestReading(k)
                        ValueField(heading: w.name, value: Binding(get: { additiveOwnValues[k] ?? latest?.value }, set: { v in
                            if let v, v != latest?.value { additiveOwnValues[k] = v } else { additiveOwnValues[k] = nil }
                        }), unit: w.unit, decimals: w.decimals + 1,
                                   hint: additiveOwnValues[k] != nil ? tr("additive.ownValue") : latest.map { tr("additive.measuredOn", ["date": dateText($0.time)]) })
                    }
                }
                if inp.calcium {
                    ValueField(heading: tr("additive.calciumPerDay"), value: $additiveCalcium, unit: "mg/l", decimals: 2,
                               hint: calciumDosed.map { tr("additive.calciumFromDosing", ["value": fmt($0, 2)]) } ?? tr("additive.calciumNone"))
                }
            }
        }
        Section {
            ValueField(heading: tr(week ? "additive.currentDoseWeek" : "additive.currentDose"), value: $currentDaily, unit: u, decimals: a.wholeUnits ? 0 : 2, hint: tr("additive.currentDoseHint"))
        }
        Section(tr("additive.guideline")) {
            if let r = g.recommended { MainValue(value: fmt(r, a.wholeUnits || (a.portion ?? 0) >= 1 ? 0 : amountDecimals(r, u)), unit: "\(u) \(per)") }
            if let s = g.start { ResultRow(tr("additive.start"), "\(amountText(s)) \(per)") }
            if let m = g.max { ResultRow(tr("additive.max"), "\(amountText(m)) \(per)") }
            if let m = g.dailyLimit, g.max == nil { ResultRow(tr("additive.dailyLimitRow"), amountText(m)) }
            if let n = g.nextStep {
                ResultRow(tr("additive.nextStep"), g.stepEveryDays.map { tr("additive.nextStepEvery", ["amount": "\(amountText(n)) \(per)", "days": fmt($0, 0)]) } ?? "\(amountText(n)) \(per)")
            }
            if let e = g.everyDays { ResultRow(tr("additive.rhythm"), tr("additive.everyDays", ["days": fmt(e, 0)])) }
            let anySelected = g.rows.contains(where: \.selected)
            ForEach(g.rows, id: \.index) { r in
                let on = r.selected || (r.matches && !anySelected)
                LabeledContent {
                    Text(r.amount.map(amountText) ?? r.factor.map { tr("additive.factor", ["factor": fmt($0, 2)]) } ?? "–").monospacedDigit()
                } label: { Text(r.when) }
                .fontWeight(on ? .semibold : .regular)
                .listRowBackground(on ? Color.accentColor.opacity(0.12) : nil)
            }
            MessagesView(messages: g.messages)
        }
        if a.dose?.interval != "once" {
            let amount = additiveAdopt ?? g.recommended
            let check = amount.map { AdditiveCalculator.check($0, a, volume: volume, doseStep: DoseStep.ml) } ?? []
            Section(tr("additive.adoptTitle")) {
                ValueField(heading: tr("additive.adoptAmount"), value: $additiveAdopt, unit: "\(u) \(per)", decimals: a.wholeUnits ? 0 : 2,
                           hint: tr("additive.adoptAmountHint") + (g.recommended.map { " (\(amountText($0)))" } ?? ""))
                let quick: [(String, Double?)] = [(tr("additive.quickStart"), g.start), (tr("additive.quickRecommended"), g.recommended),
                                                  (tr("additive.quickNext"), g.nextStep), (tr("additive.quickMax"), g.max)]
                let shown = quick.enumerated().filter { i, q in q.1 != nil && !quick.prefix(i).contains { $0.1 == q.1 } }.map(\.element)
                if !shown.isEmpty {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), alignment: .leading)], alignment: .leading, spacing: 6) {
                        ForEach(shown, id: \.0) { q in
                            Button("\(q.0) · \(amountText(q.1!))") { additiveAdopt = q.1 }
                                .buttonStyle(.bordered).tint(amount == q.1 ? .accentColor : nil)
                        }
                    }
                }
                MessagesView(messages: check)
                if let v = amount {
                    Button("\(tr("dosing.adoptAsDaily")) · \(amountText(v)) \(per)") {
                        adoptRhythm = week ? "week" : "day"; adoptWarning = check.map(\.text).joined(separator: " ")
                        // in dosable steps (portion, drop, dosing step)
                        adoptGuideline = a.quantum(doseStep: DoseStep.ml).map { DosingCalculator.quantize(v, $0) } ?? (v * 100).rounded() / 100
                    }
                    .disabled(dataStore.offline)
                    .confirmationDialog(adoptGuideline.map { v in
                        (adoptWarning.isEmpty ? "" : tr("additive.adoptAboveConfirmMac", ["warning": adoptWarning]) + "\n\n")
                        + tr(adoptRhythm == "week" ? "dosing.adoptConfirmWeek" : "dosing.adoptConfirm", ["name": productText, "component": "", "amount": amountText(v)]) } ?? "",
                                        isPresented: Binding(get: { adoptGuideline != nil }, set: { if !$0 { adoptGuideline = nil } }), titleVisibility: .visible) {
                        Button(tr("dosing.adoptAsDaily"), role: adoptWarning.isEmpty ? nil : .destructive) {
                            if let v = adoptGuideline { Task { await adoptDaily(v, rhythm: adoptRhythm); adoptGuideline = nil } }
                        }
                    }
                    if let recordMessage { Text(recordMessage).scaledFont(.callout).foregroundStyle(.green) }
                }
            }
        }
    }

    /// Values for the table: latest measurements, the user's own values, tank age and calcium per day (own or from the ongoing dosing).
    private func guidelineValues(_ a: Additive, calciumDosed: Double?) -> [String: Double] {
        var v = additiveValues
        for (k, x) in additiveOwnValues { v[k] = x }
        if let y = dataStore.fullSettings?.tankAgeYears { v[Additive.tankAgeKey] = y }
        if let c = additiveCalcium ?? calciumDosed { v[Additive.calciumPerDayKey] = c }
        return v
    }

    /// Latest measured values for the dosing tables (nitrate, phosphate and the additive's own values).
    private var additiveValues: [String: Double] {
        var v: [String: Double] = [:]
        for k in ["nitrate", "phosphate"] + (form?.additive?.parameters ?? []) { if let r = dataStore.latestReading(k) { v[k] = r.value } }
        return v
    }

    private func recordAdditiveOnce(_ a: Additive, _ x: AdditiveCorrection, _ w: ValueInfo) async {
        let u = additiveUnit(a)
        let spread = x.days > 1 ? tr("dosing.onceSpread", ["days": "\(x.days)", "amount": "\(fmt(x.perDay, amountDecimals(x.perDay, u))) \(u)"]) : ""
        let note = tr("dosing.onceNote", ["product": productText, "amount": "\(fmt(x.totalAmount, amountDecimals(x.totalAmount, u))) \(u)", "spread": spread,
                                          "parameter": w.name, "from": fmt(x.baseValue, w.decimals + 1), "to": "\(fmt(x.baseValue + x.change, w.decimals + 1)) \(w.unit)"])
        do { try await dataStore.recordDosingCalculatorNote(note); recordMessage = tr("dosing.onceRecorded") }
        catch { recordMessage = error.localizedDescription }
    }

    /// „Lösung ansetzen“ (since 2026-11-28, like #mix in the web app): amounts for the batch volume per container and the steps,
    /// computed here with ReefCore; the batch volume is saved per form in the agent settings (all devices).
    private func mixSection(_ f: DosingFormInfo, _ mix: MixRecipe) -> some View {
        let saved = dataStore.fullSettings?.agent.batchLiters[f.id]
        let sheet = mix.sheet(liters: saved)
        // in ml since 2026-12-05 (batches are mostly 1–10 l; ml is finer and fills the field), stored in litres
        let manufacturer = mix.defaultLiters.map { tr("mix.manufacturerVolume", ["volume": NumberFormat.de(($0 * 1000).rounded(), 0) + " ml"]) } ?? tr("mix.manufacturerVaries")
        return Section(tr("mix.title")) {
            ValueField(heading: tr("mix.batch"), value: Binding(get: { (saved ?? mix.defaultLiters).map { ($0 * 1000).rounded() } }, set: { v in
                dataStore.changeAgentSettings { e in e.batchLiters[f.id] = v.flatMap { $0 > 0 ? $0 / 1000 : nil } }
            }), unit: "ml", decimals: 0, hint: manufacturer)
            if saved != nil {
                Button("↺ " + tr("mix.resetToManufacturer")) { dataStore.changeAgentSettings { $0.batchLiters[f.id] = nil } }
                    .buttonStyle(.link)
            }
            // content of the ingredients of an own recipe (since 2026-11-29): the recipe is converted to it
            if f.additive?.category == .own, let idx = dataStore.fullSettings?.agent.ownAdditives.firstIndex(where: { $0.id == f.additive?.id }) {
                ForEach(Array(mix.parts.enumerated()), id: \.offset) { pi, p in
                    ForEach(Array(p.items.enumerated()), id: \.offset) { ii, it in
                        if let ref = it.percent {
                            ValueField(heading: tr("mix.content", ["name": it.name.text]), value: Binding(get: { it.actualPercent ?? ref }, set: { v in
                                dataStore.changeAgentSettings { e in
                                    guard idx < e.ownAdditives.count, var m = e.ownAdditives[idx].mix, pi < m.parts.count, ii < m.parts[pi].items.count else { return }
                                    m.parts[pi].items[ii].actualPercent = v.flatMap { $0 > 0 && $0 != ref ? $0 : nil }
                                    e.ownAdditives[idx].mix = m
                                }
                            }), unit: "%", decimals: 1, hint: tr("mix.contentRecipe", ["percent": fmt(ref, ref.rounded() == ref ? 0 : 1)]))
                        }
                    }
                }
            }
            // warnings first (solubility, corrosive …), so they are seen before mixing
            MessagesView(messages: sheet.warnings.map { Message(.warning, $0) })
            ForEach(sheet.parts, id: \.component) { p in
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(p.name) · \(tr("mix.container", ["volume": MixRecipe.volumeText(p.liters)]))").scaledFont(.headline)
                    ForEach(p.lines, id: \.self) { Text("• " + $0).monospacedDigit() }
                }
            }
            Text(tr("mix.howTo")).scaledFont(.headline)
            // one row per step with pictogram and key above it (like .mix-steps in the web app)
            ForEach(Array(sheet.steps.enumerated()), id: \.offset) { i, st in
                HStack(spacing: 12) {
                    VStack(spacing: 2) {
                        Text(st.key ?? " ").scaledFont(.caption).bold()
                        MixPictogram(picture: st.picture, count: st.count).scaledFrame(64, 64)
                    }
                    .scaledFrame(80, nil)
                    MixStepText(number: i + 1, step: st)
                    Spacer(minLength: 0)
                }
            }
            ForEach(sheet.notes, id: \.self) { n in
                Label(n, systemImage: "info.circle").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Amount per day of the chosen product, form and value in the ongoing dosing (weekly amounts / 7), 0 if not dosed (since 2026-11-28).
    private var dailyFromDosing: Double {
        guard let p = product, let f = form, let d = dataStore.fullSettings?.dosings.first(where: { $0.product == p.id && $0.form == f.id }) else { return 0 }
        let own = d.parts.filter { $0.component != nil && $0.component == component?.id }
        let parts = own.isEmpty ? (d.parts.count == 1 ? d.parts : []) : own
        let sum = parts.reduce(0.0) { s, q in s + (q.amount.map { inCalcUnit(q.rhythm == "week" ? $0 / 7 : $0, stored: q.unit) } ?? 0) }
        return (sum * 100).rounded() / 100
    }
    /// An amount of the ongoing dosing in the unit of the calculation: scoops ↔ grams for a powder dosed by scoop (since 2026-12-06).
    private func inCalcUnit(_ a: Double, stored u: String?) -> Double {
        guard let c = component, c.unit == .measuringScoop else { return a }
        let id = u.map(DosingUnitWord.normalized), g = c.scoopGrams ?? 0
        if c.weighed == true, id == "scoops", g > 0 { return a * g }
        if c.weighed != true, id == "g" { return g > 0 ? a / g : 0 }   // grams without a scoop weight are not scoops
        return a
    }
    private func fromDosing() {
        // additives dosed per week: the current amount per week (guideline amounts are per week), since 2026-11-29
        currentDaily = form?.additive?.dose?.interval == "week" ? (dailyFromDosing * 7 * 100).rounded() / 100 : dailyFromDosing
        previous = currentDaily
    }
    private var componentText: String { (form?.components.count ?? 0) > 1 ? " – \(component?.name ?? "")" : "" }

    /// One appointment per day of the correction, the last day with the rest (`DosingCalculator.spread`).
    private func dosingDaysRequest(_ x: CorrectionResult) -> CalendarRequest {
        daysRequest(total: x.totalAmount, perDay: x.perDay, days: x.days, unit: unit, value: parameter.rawValue,
                        change: "\(parameter.name) \(fmt(x.baseValue, parameter.decimals)) → \(parameter.text(x.baseValue + x.increase, 0))")
    }
    /// The same for an additive (since 2026-12-24, like the web app).
    private func dosingDaysRequest(_ x: AdditiveCorrection, _ w: ValueInfo, key: String, unit u: String) -> CalendarRequest {
        daysRequest(total: x.totalAmount, perDay: x.perDay, days: x.days, unit: u, value: key,
                        change: "\(w.name) \(fmt(x.baseValue, w.decimals + 1)) → \(fmt(x.baseValue + x.change, w.decimals + 1)) \(w.unit)")
    }
    private func daysRequest(total: Double, perDay: Double, days count: Int, unit: String, value: String, change: String) -> CalendarRequest {
        let n = max(1, count)
        let last = total - perDay * Double(n - 1)
        let days = (1...n).map { i -> (title: String, notes: String) in
            let amount = n == 1 ? total : i == n ? last : perDay
            let title = "💧" + tr(n == 1 ? "calendar.doseTitle" : "calendar.doseTitleDay",
                           ["amount": "\(fmt(amount, amountDecimals(amount, unit))) \(unit)", "product": productText, "day": "\(i)", "days": "\(n)"])
            return (title, change)
        }
        // for CalDAV the title keeps „{day}“ (the server numbers the days) and the last day its own amount
        func davTitle(_ amount: Double) -> String {
            "💧" + tr(n == 1 ? "calendar.doseTitle" : "calendar.doseTitleDay",
                     ["amount": "\(fmt(amount, amountDecimals(amount, unit))) \(unit)", "product": productText, "day": "{day}", "days": "\(n)"])
        }
        let key = CalDAVEntryLine.doseUid(tank: dataStore.tankId, form: form?.id ?? "", parameter: value)
        let entry = form.map { f in
            CalDAVDraft(uid: CalDAVEntryLine.doseUid(tank: dataStore.tankId, form: f.id, parameter: value),
                        title: davTitle(n == 1 ? total : perDay), lastTitle: n > 1 ? davTitle(last) : nil, notes: change, days: n)
        }
        return CalendarRequest(heading: tr("calendar.dosingHeading"),
                               summary: tr(n == 1 ? "calendar.dosingSummaryOne" : "calendar.dosingSummary", ["days": "\(n)", "product": productText]),
                               entry: entry) { start, calendar, alarm in
            try ReefCalendar.shared.saveDays(days, key: key, start: start, list: calendar, alarm: alarm)
        }
    }

    private func recordOnce(_ x: CorrectionResult) async {
        let spread = x.days > 1 ? tr("dosing.onceSpread", ["days": "\(x.days)", "amount": "\(fmt(x.perDay, amountDecimals(x.perDay, unit))) \(unit)"]) : ""
        let note = tr("dosing.onceNote", ["product": productText, "amount": "\(fmt(x.totalAmount, amountDecimals(x.totalAmount, unit))) \(unit)",
                                          "spread": spread, "parameter": parameter.name, "from": fmt(x.baseValue, parameter.decimals),
                                          "to": parameter.text(x.baseValue + x.increase, 0)])
        do { try await dataStore.recordDosingCalculatorNote(note); recordMessage = tr("dosing.onceRecorded") }
        catch { recordMessage = error.localizedDescription }
    }

    private func adoptDaily(_ amount: Double, rhythm: String = "day") async {
        guard let p = product, let f = form else { return }
        let before = dataStore.fullSettings?.dosings ?? []
        var dosings = before
        let c = component
        let unitId = c?.weighed == true ? "g" : c.map { CurrentDosing.unitStored($0.unit) } ?? "ml"   // in grams: noted in g
        var i = dosings.firstIndex { $0.product == p.id && $0.form == f.id }
        if i == nil {
            dosings.append(CurrentDosing(agent: p.name, product: p.id, form: f.id, parts: f.components.map {
                DosingPart(component: $0.id, name: $0.name, amount: nil, unit: CurrentDosing.unitStored($0.unit), rhythm: rhythm)
            }))
            i = dosings.count - 1
        }
        guard let i else { return }
        var k = dosings[i].parts.firstIndex { $0.component == c?.id } ?? (dosings[i].parts.count == 1 ? 0 : nil)
        if k == nil { dosings[i].parts.append(DosingPart(component: c?.id, name: c?.name ?? p.name, amount: nil, unit: unitId, rhythm: rhythm)); k = dosings[i].parts.count - 1 }
        guard let k else { return }
        dosings[i].parts[k].amount = amount; dosings[i].parts[k].unit = unitId; dosings[i].parts[k].rhythm = rhythm
        do {
            try await dataStore.adoptDosings(dosings, previous: before)
            recordMessage = tr(rhythm == "week" ? "dosing.adoptedAsWeekly" : "dosing.adoptedAsDaily", ["amount": "\(fmt(amount, amountDecimals(amount, unit))) \(unit)"])
        } catch { recordMessage = error.localizedDescription }
        adoptAmount = nil
    }

    // MARK: Calculating

    private struct WaterChangeBody: Encodable, Equatable {
    enum CodingKeys: String, CodingKey { case liters, freshWater }; var liters: Double; var freshWater: Double }
    private struct CorrectionRequest: Encodable, Equatable {
    enum CodingKeys: String, CodingKey { case agent, parameter, actual, target, currentDailyAmount, waterChange }
        var agent: String; var parameter: Parameter; var actual: Double; var target: Double; var currentDailyAmount: Double; var waterChange: WaterChangeBody?
    }
    private struct ConsumptionRequest: Encodable, Equatable {
    enum CodingKeys: String, CodingKey { case agent, parameter, firstMeasurement, lastMeasurement, days, previousDailyAmount, waterChange, target }
        var agent: String; var parameter: Parameter; var firstMeasurement: Double; var lastMeasurement: Double; var days: Double
        var previousDailyAmount: Double; var waterChange: WaterChangeBody?; var target: Double?
    }
    private enum PendingRequest: Equatable { case correction(CorrectionRequest), consumption(ConsumptionRequest), noChange }
    /// Everything the result depends on, not only the inputs: also the tank with its volume and the daily limits (code review 2026-12-24).
    private struct RecalcKey: Equatable { var request: PendingRequest; var recipe: Int; var tank: Int?; var volume: Double?; var limits: DailyLimits? }

    /// Own Balling (since 2026-12-03): the water change of this tank against the advice for Balling without Part D.
    @ViewBuilder private func formAdvice(_ f: DosingFormInfo) -> some View {
        if let s = dataStore.fullSettings,
           let advice = DosingProducts.advice(form: f, volume: s.volume, waterChangeLiters: s.waterChangeLiters, intervalDays: s.waterChangeIntervalDays) {
            MessagesView(messages: [advice])
        }
    }

    /// Own values of a form, saved in the agent settings (all tanks): Balling grams per liter, chemical solution, scoop weight.
    @ViewBuilder private func recipeFields(_ f: DosingFormInfo) -> some View {
        let m = dataStore.fullSettings?.agent ?? AgentSettings()
        /// Binding of one positive number of the agent settings.
        let number: (WritableKeyPath<AgentSettings, Double>) -> Binding<Double?> = { key in
            Binding(get: { m[keyPath: key] }, set: { v in
                guard let v, v > 0 else { return }
                dataStore.changeAgentSettings { $0[keyPath: key] = v }
                recipeVersion += 1
            })
        }
        // the formula in the picker, the name of the chosen salt in its label (since 2026-12-03, like the web app)
        let saltB = Picker(tr("settings.ballingBSalt") + ": " + m.ballingBSalt.plainName, selection: Binding(get: { m.ballingBSalt }, set: { salt in
            dataStore.changeAgentSettings { $0.setBallingBSalt(salt) }   // grams converted, Part B keeps its strength
            recipeVersion += 1
        })) {
            Text(verbatim: Chemical.sodiumBicarbonate.formula).tag(Chemical.sodiumBicarbonate)
            Text(verbatim: Chemical.sodiumCarbonate.formula).tag(Chemical.sodiumCarbonate)
        }
        .help(m.ballingBSalt.name)
        // a part of the ratio may be 0 (e.g. 1 : 0 = magnesium chloride only), not both
        let ratioPart: (WritableKeyPath<AgentSettings, Double>, WritableKeyPath<AgentSettings, Double>) -> Binding<Double?> = { key, other in
            Binding(get: { m[keyPath: key] }, set: { v in
                // whole numbers 0–99 (a mixing ratio needs no more)
                guard let v, v >= 0, v <= 99, v == v.rounded() else { return }
                guard v > 0 || m[keyPath: other] > 0 else { mgZeroWaiting = key; return }
                let zero = v > 0 && mgZeroWaiting == other
                mgZeroWaiting = nil
                dataStore.changeAgentSettings { $0[keyPath: key] = v; if zero { $0[keyPath: other] = 0 } }
                recipeVersion += 1
            })
        }
        // ratio of the magnesium mix in one row „2 : 1“ (since 2026-12-06, until then in the settings)
        let mgRatio = { (label: String) in
            LabeledContent {
                // as wide as a number field with the room of a unit after it, so the ratio ends where the numbers above and below end;
                // the second number in a narrow field, so „2 : 1“ stays close together (2026-12-06)
                HStack(spacing: 6) {
                    HStack(spacing: 2) {
                        NumberInput(heading: tr("dosing.mgRatioHint"), value: ratioPart(\.mgChloride, \.mgSulfate), decimals: m.mgChloride == m.mgChloride.rounded() ? 0 : 2)
                        Text(verbatim: ":").fontWeight(.semibold)
                        NumberInput(heading: tr("dosing.mgRatioHint"), value: ratioPart(\.mgSulfate, \.mgChloride), decimals: m.mgSulfate == m.mgSulfate.rounded() ? 0 : 2).fixedSize()
                    }
                    .scaledFrame(110, nil, alignment: .trailing)
                    Text(verbatim: "g/l").hidden()   // the unit column of the fields above
                }
            } label: { Text(label) }
            .help(tr("dosing.mgRatioHint"))
        }
        // own Balling: solutions A–D, or A–C as powder without NaCl-free salt (since 2026-12-03; the salt of Part B and the Mg mix)
        if f.id == DosingProducts.ballingPowder {
            saltB
            mgRatio(tr("dosing.mgRatioPowder"))
        } else if f.id == "balling" {
            // presets Original | Maximal (since 2026-12-03): fill the fields; none selected with own values
            Picker(tr("dosing.recipePreset"), selection: Binding(get: { m.ballingPreset }, set: { p in
                guard let p else { return }
                dataStore.changeAgentSettings { $0.applyBalling(p) }
                recipeVersion += 1
            })) {
                ForEach(BallingPreset.allCases) { p in Text(p.label).tag(Optional(p)).help(p.hint) }
            }
            .pickerStyle(.segmented)
            ValueField(heading: tr("settings.ballingA"), value: number(\.ballingAGramsPerLiter), unit: "g/l", decimals: 2)
            saltB
            ValueField(heading: tr("settings.ballingBPerLitre"), value: number(\.ballingBGramsPerLiter), unit: "g/l", decimals: 2)
            ValueField(heading: tr("settings.ballingCPerLitre"), value: number(\.ballingCGramsPerLiter), unit: "g/l", decimals: 1)
            mgRatio(tr("dosing.mgRatioC"))
            // Part D may be 0 = without NaCl-free salt („Balling-Light“, since 2026-12-03)
            ValueField(heading: tr("settings.ballingDPerLitre"), value: Binding(get: { m.ballingDGramsPerLiter }, set: { v in
                guard let v, v >= 0 else { return }
                dataStore.changeAgentSettings { $0.ballingDGramsPerLiter = v }
                recipeVersion += 1
            }), unit: "g/l", decimals: 1, hint: tr("settings.ballingDZeroHint"))
        } else if let a = f.additive, f.id.hasSuffix("@solution") {
            // pure nitrate/phosphate chemical as an own solution (since 2026-12-02): grams per liter, default from ReefCore
            let base = String(f.id.dropLast("@solution".count))
            ValueField(heading: tr("dosing.chemicalPerLitre", ["name": a.composition ?? a.name]),
                       value: Binding(get: { f.mix?.parts.first?.items.first?.amount }, set: { v in
                           guard let v, v > 0 else { return }
                           dataStore.changeAgentSettings { $0.chemicalSolutions[base] = v }
                           recipeVersion += 1
                       }), unit: "g/l", decimals: 2)
        } else {
            // dosed by measuring scoop (since 2026-12-06): weight of a level scoop per component, empty = the catalog's (if any); the
            // explanation opens from an ⓘ button after „Genau rechnen“ (or after the last field while there is no switch), orange while a
            // weight in use was measured by users (like the web app)
            let scoops = f.components.filter { $0.unit == .measuringScoop }
            let canWeigh = scoops.contains { ($0.scoopGrams ?? 0) > 0 }
            let usersWeight = scoops.contains { $0.scoopGramsByUsers == true && $0.scoopGrams == $0.scoopGramsDefault }
            let info = AnyView(scoopInfoButton(scoops, named: f.components.count > 1, canWeigh: canWeigh, usersWeight: usersWeight))
            ForEach(scoops) { c in
                let key = AgentSettings.scoopKey(form: f.id, component: c.id)
                ValueField(heading: f.components.count > 1 ? tr("dosing.scoopWeightOf", ["name": c.name]) : tr("dosing.scoopWeight"),
                           value: Binding(get: { m.scoopWeights[key] ?? c.scoopGramsDefault }, set: { v in
                               if let v, v <= 0 { return }
                               dataStore.changeAgentSettings { $0.scoopWeights[key] = v }   // emptied: back to the catalog's
                               recipeVersion += 1
                           }), unit: "g", decimals: 2, headingAccessory: !canWeigh && c.id == scoops.last?.id ? info : nil)
            }
            // „Genau rechnen“ (since 2026-12-06): exact grams to weigh instead of whole scoops, once a scoop weight is known
            if canWeigh {
                Toggle(isOn: Binding(get: { scoops.contains { $0.weighed == true } }, set: { on in
                    dataStore.changeAgentSettings { e in
                        e.weighedForms.removeAll { $0 == f.id }
                        if on { e.weighedForms.append(f.id) }
                    }
                    recipeVersion += 1
                    fromDosing()   // the amount of the ongoing dosing in the other unit
                })) {
                    HStack(spacing: 6) { Text(tr("dosing.weighScoops")); info }
                }
            }
        }
        // scoop weights carry this note in their ⓘ popover
        if f.id == DosingProducts.ballingPowder || f.id == "balling" || (f.additive != nil && f.id.hasSuffix("@solution")) {
            Text(tr("dosing.ownRecipeHint")).scaledFont(.caption).foregroundStyle(.secondary)
        }
    }

    /// ⓘ button with the explanation of the scoop weights in a popover: catalog weight (a weight measured by users highlighted) or none,
    /// „Genau rechnen“ and that the figure applies everywhere.
    private func scoopInfoButton(_ scoops: [DosingComponentInfo], named: Bool, canWeigh: Bool, usersWeight: Bool) -> some View {
        var notes: [String] = []
        for c in scoops {
            let n = c.scoopGramsDefault.map { (named ? c.name + ": " : "") + tr(c.scoopGramsByUsers == true ? "dosing.scoopWeightDefaultUsers" : "dosing.scoopWeightDefault",
                                                                                         ["grams": fmt($0, $0 == $0.rounded() ? 0 : ($0 * 10).rounded() == $0 * 10 ? 1 : 2), "byUsers": tr("dosing.byUsers")]) } ?? tr("dosing.scoopWeightNone")
            if !notes.contains(n) { notes.append(n) }
        }
        if canWeigh { notes.append(tr("dosing.weighScoopsHint")) }
        notes.append(tr("dosing.ownRecipeHint"))
        return Button { scoopInfoShown = true } label: { Image(systemName: usersWeight ? "info.circle.fill" : "info.circle") }
            .buttonStyle(.borderless)
            .foregroundStyle(usersWeight ? Color.orange : Color.accentColor)
            .help(tr("dosing.scoopInfo"))
            .accessibilityLabel(tr("dosing.scoopInfo"))
            .popover(isPresented: $scoopInfoShown) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(tr("dosing.scoopWeight")).scaledFont(.headline)
                    ForEach(notes, id: \.self) { Text(highlighted($0, tr("dosing.byUsers"))).fixedSize(horizontal: false, vertical: true) }
                }
                .padding(16)
                .scaledFrame(360, nil)
            }
    }

    private var pendingRequest: PendingRequest {
        let wc = withWaterChange ? wcLiters.flatMap { l in wcFresh.map { WaterChangeBody(liters: l, freshWater: $0) } } : nil
        if mode == "correction" {
            guard let actual, let target else { return .noChange }
            return .correction(.init(agent: agentId, parameter: parameter, actual: actual, target: target, currentDailyAmount: currentDaily ?? 0, waterChange: wc))
        }
        guard let w1, let w2, let days, let previous else { return .noChange }
        return .consumption(.init(agent: agentId, parameter: parameter, firstMeasurement: w1, lastMeasurement: w2, days: days,
                                previousDailyAmount: previous, waterChange: wc, target: withTarget ? target : nil))
    }

    /// Calculates on the Mac (ReefCore, like the server), hence also without a connection.
    private func calculate() async {
        recordMessage = nil   // the message belongs to the previous result
        let wc: (WaterChangeBody?) -> WaterChange? = { $0.map { WaterChange(liters: $0.liters, freshWater: $0.freshWater) } }
        switch pendingRequest {
        case .correction(let k):
            correction = dataStore.correction(agent: k.agent, parameter: k.parameter, actual: k.actual, target: k.target,
                                        currentDailyAmount: k.currentDailyAmount, waterChange: wc(k.waterChange))
        case .consumption(let v):
            consumption = dataStore.consumption(agent: v.agent, parameter: v.parameter, firstMeasurement: v.firstMeasurement, lastMeasurement: v.lastMeasurement,
                                        days: v.days, previousDailyAmount: v.previousDailyAmount, waterChange: wc(v.waterChange), target: v.target)
        case .noChange: break
        }
        failure = nil
    }

    // MARK: Presets (like `defaults` in dosingView() of app.js)

    /// Picks the agent's first value if it does not dose the current one; true when the value changed.
    @discardableResult private func adjustParameter() -> Bool {
        if let mi = agent, !mi.parameter.contains(parameter), let p = mi.parameter.first { parameter = p; return true }
        return false
    }

    /// Deletes a catalog product with all its forms on the server, then shows the first product.
    private func deleteProduct(_ p: DosingProductInfo) async {
        do {
            try await dataStore.api.performDelete("dosing-products/\(SaltEditor.path(p.id))")
            try await dataStore.reloadDosingProfiles()
            productId = products.first?.id ?? ""; formId = ""
            productFailure = nil
        } catch { productFailure = error.localizedDescription }
    }

    /// Toolbar „Aus Messungen übernehmen“: the fields shown – an additive's correction or the calculator of Ca/Mg/KH.
    private func takeFromMeasurements() {
        if let a = form?.additive { if let k = effectiveKey(a) { additivePrefill(k) } } else { prefill() }
    }

    /// The measurements „Aus Messungen übernehmen“ takes, with their dates (since 2026-12-02, like the salt calculator).
    private func readingLine(_ key: String, name: String, unit: String, decimals: Int, two: Bool = false) -> some View {
        let all = dataStore.measurements.lazy.compactMap { m in m.value(key).map { (value: $0, time: m.time) } }
        let used = Array(all.prefix(two ? 2 : 1)).reversed()
        let text = used.isEmpty ? tr("dosing.noReadings", ["value": name])
            : tr(used.count == 2 ? "dosing.lastTwoReadings" : "salt.latestValues",
                 ["values": used.map { "\(name) \(fmt($0.value, decimals)) \(unit) (\(dateText($0.time)))" }.joined(separator: " → ")])
        return Text(text).scaledFont(.caption).foregroundStyle(.secondary)
    }

    // MARK: Form per product

    private var formByProduct: [String: String] {
        get { (try? JSONDecoder().decode([String: String].self, from: Data(formByProductJSON.utf8))) ?? [:] }
        nonmutating set { formByProductJSON = (try? JSONEncoder().encode(newValue)).map { String(decoding: $0, as: UTF8.self) } ?? "" }
    }
    private func rememberForm() {
        guard let p = product, let f = form else { return }
        var all = formByProduct; all[p.id] = f.id; formByProduct = all
    }
    /// Form when a product is chosen again: the one last chosen for it, otherwise the one of the ongoing dosing, otherwise the first.
    private func preferredForm(_ id: String) -> String {
        let forms = products.first { $0.id == id }?.forms ?? []
        if let last = formByProduct[id], forms.contains(where: { $0.id == last }) { return last }
        if let dosed = dataStore.basicSettings?.dosings?.first(where: { $0.product == id })?.form, forms.contains(where: { $0.id == dosed }) { return dosed }
        return ""
    }

    // MARK: Saved inputs

    /// Newest measurement with values; notes (once-dose, dosing and salt notes) would otherwise overwrite the inputs right after recording.
    private var newestMeasurement: Double { dataStore.measurements.first { $0.hasValues }?.time ?? 0 }
    private var inputsKey: String { "dosing.inputs.\(dataStore.tankId ?? 0)" }
    private var savedInputs: SavedInputs {
        SavedInputs(actual: actual, target: target, w1: w1, w2: w2, days: days, wcLiters: wcLiters, wcFresh: wcFresh,
                    additiveActual: additiveActual, additiveTarget: additiveTarget, withWaterChange: withWaterChange, withTarget: withTarget,
                    additiveKey: additiveShownKey, entered: entered, prefilledAt: prefilledAt, freshKey: freshKey, parameter: parameter.rawValue)
    }
    private func saveInputs() {
        guard prefilled, let data = try? JSONEncoder().encode(savedInputs) else { return }
        UserDefaults.standard.set(data, forKey: inputsKey)
    }
    /// The inputs saved for the tank shown; without them, or when there is a newer measurement, the measured values.
    private func loadInputs() {
        guard let data = UserDefaults.standard.data(forKey: inputsKey), let s = try? JSONDecoder().decode(SavedInputs.self, from: data),
              s.prefilledAt >= newestMeasurement else { return fillFromMeasurements() }
        actual = s.actual; target = s.target; w1 = s.w1; w2 = s.w2; days = s.days; wcLiters = s.wcLiters; wcFresh = s.wcFresh
        additiveActual = s.additiveActual; additiveTarget = s.additiveTarget; additiveShownKey = s.additiveKey
        withWaterChange = s.withWaterChange; withTarget = s.withTarget
        entered = s.entered; prefilledAt = s.prefilledAt; freshKey = s.freshKey
        // the fields were saved for another value than the one chosen now (on another tank): keep them as that value's inputs and
        // show the inputs of the current value
        if let p = s.parameter, p != parameter.rawValue {
            entered[p] = Entered(actual: s.actual, target: s.target, w1: s.w1, w2: s.w2, days: s.days, wcFresh: s.wcFresh)
            showValues()
        }
        adjustParameter()
        followSalt()
    }
    /// Measured values for all fields, the remembered inputs forgotten (first use, newer measurement, another tank without saved inputs).
    private func fillFromMeasurements() {
        entered = [:]
        additiveShownKey = nil; additiveActual = nil; additiveTarget = nil   // the additive section fills itself when it appears
        if let a = form?.additive, let k = effectiveKey(a) { additivePrefill(k) }
        if adjustParameter() { skipEnteredOnce = true }
        prefill()
        prefilledAt = newestMeasurement
        freshKey = currentFreshKey
    }

    /// The fresh-water values come from the water-change salt: after another salt, target salinity or salt data set they are taken from
    /// the new salt again, for the value shown and in the remembered inputs of every value (a remembered value kept the old salt).
    private var currentFreshKey: String? {
        dataStore.basicSettings.map { "\($0.defaultSalt)|\($0.targetSalinity)|\(dataStore.saltDataSet)" }
    }
    private func freshDefault(_ p: Parameter) -> Double? {
        guard let e = dataStore.basicSettings,
              let d = dataStore.salts.first(where: { $0.id == e.defaultSalt })?.resolved(dataStore.saltDataSet)?.data else { return nil }
        // one decimal, as a test would show it (since 2026-12-11; like the web app)
        return d[p].map { ($0 * SaltCalculator.factor(salinity: e.targetSalinity) * 10).rounded() / 10 }
    }
    private func followSalt() {
        guard let key = currentFreshKey, key != freshKey else { return }
        wcFresh = freshDefault(parameter)
        for (k, e) in entered where e.wcFresh != nil {
            if let p = Parameter(rawValue: k) { entered[k]?.wcFresh = freshDefault(p) }
        }
        freshKey = key
    }

    /// The last inputs for the current value, otherwise the measured values (the water change amount stays as entered).
    private func showValues() {
        guard let e = entered[parameter.rawValue] else {
            let liters = wcLiters
            prefill()
            if liters != nil { wcLiters = liters }
            return
        }
        if e.w1 == nil && e.w2 == nil && e.days == nil { let liters = wcLiters; prefill(); if liters != nil { wcLiters = liters } }
        actual = e.actual; target = e.target
        if e.w1 != nil || e.w2 != nil || e.days != nil { w1 = e.w1; w2 = e.w2; days = e.days; wcFresh = e.wcFresh }
    }

    private func prefill() {
        let p = parameter.rawValue
        actual = dataStore.latestReading(p)?.value
        target = dataStore.targetMid(p)
        let withValue = dataStore.measurements.filter { $0[field: p] != nil }
        if withValue.count >= 2 {
            w1 = withValue[1][field: p]; w2 = withValue[0][field: p]
            days = max(1, ((withValue[0].time - withValue[1].time) / 86400 * 10).rounded() / 10)
        } else {   // no readings of another value or tank stay (code review 2026-12-24)
            w1 = nil; w2 = nil; days = nil
        }
        if let e = dataStore.basicSettings {
            wcLiters = e.waterChangeLiters
            wcFresh = freshDefault(parameter)
        }
    }
}

/// „2026-11-20“ → date in the app's format.
nonisolated func isoDateText(_ iso: String) -> String? {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; f.timeZone = TimeZone(identifier: "UTC")
    return f.date(from: iso).map { dateText($0.timeIntervalSince1970) }
}

/// Picker of the products (like the web app's picker): first the group (pure chemicals, Balling solutions, manufacturer,
/// AquaCalculator profiles), then the product (name only; the form is chosen below the product). Since 2026-12-11 with favourites
/// and „Search …“ at the top, which opens a small popover with a search field and the matches (a macOS menu cannot hold a field).
struct ProductMenu: View {
    let products: [DosingProductInfo]
    let current: String?
    /// ⌘F opens the search (only in the dosing calculator; the settings show several pickers at once).
    var searchShortcut = false
    let pick: (String) -> Void
    var placeholder: String = "–"
    @Environment(DataStore.self) private var dataStore
    @State private var searching = false

    /// Products marked as favourites (since 2026-12-11), alphabetically: a submenu at the top, like the other groups.
    private var favorites: [DosingProductInfo] {
        let ids = Set(dataStore.basicSettings?.favoriteProducts ?? [])
        return products.filter { ids.contains($0.id) }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    private func item(_ p: DosingProductInfo) -> some View {
        Button { pick(p.id) } label: {
            // only the name (since 2026-11-27): the forms are chosen right below the product
            if p.id == current { Label(ProductMenu.name(p), systemImage: "checkmark") } else { Text(ProductMenu.name(p)) }
        }
    }
    /// Only the name (since 2026-12-11 also without „Kombi“): the forms and components are shown below the product.
    static func name(_ p: DosingProductInfo) -> String { p.name }

    /// Grouping by manufacturer or by category (since 2026-11-28), remembered per Mac.
    @AppStorage("dosing.productGrouping") private var grouping = "manufacturer"
    private var byCategory: Bool { grouping == "category" && products.contains { !$0.category.isEmpty } }
    private func groupOf(_ p: DosingProductInfo) -> String { byCategory ? p.category : p.group }
    /// Products in the order of the grouping: by manufacturer as delivered, by category by rank (stable).
    private var ordered: [DosingProductInfo] {
        byCategory ? products.enumerated().sorted { ($0.element.categoryRank, $0.offset) < ($1.element.categoryRank, $1.offset) }.map(\.element) : products
    }
    private var groups: [String] { ordered.map(groupOf).reduce(into: []) { if !$0.contains($1) { $0.append($1) } } }

    var body: some View {
        Menu {
            searchButton
            Divider()
            Picker(tr("dosing.grouping"), selection: $grouping) {
                Text(tr("dosing.byManufacturer")).tag("manufacturer")
                Text(tr("dosing.byCategory")).tag("category")
            }
            .pickerStyle(.inline)
            Divider()
            if !favorites.isEmpty {
                Menu(tr("tests.favorites")) { ForEach(favorites) { item($0) } }
            }
            ForEach(groups, id: \.self) { g in
                Menu(g) { ForEach(ordered.filter { groupOf($0) == g }) { item($0) } }
            }
        } label: {
            // one line, at most 420 pt – wider, the form puts the picker under its label (since 2026-12-11): long names (e.g. Seachem's three components) pushed the picker out of
            // its row; the full name is the tooltip
            Text(products.first { $0.id == current }?.name ?? placeholder).lineLimit(1).truncationMode(.middle).scaledFrame(max: 420)
        }
        .help(products.first { $0.id == current }?.name ?? "")
        .popover(isPresented: $searching, arrowEdge: .bottom) {
            ProductSearch(products: ordered, current: current) { id in searching = false; pick(id) }
        }
        // ⌘F also while the menu is closed
        .background {
            if searchShortcut { Button("") { searching = true }.keyboardShortcut("f", modifiers: .command).opacity(0).frame(width: 0, height: 0).accessibilityHidden(true) }
        }
    }

    @ViewBuilder private var searchButton: some View {
        let b = Button { searching = true } label: { Label(tr("dosing.searchMenu"), systemImage: "magnifyingglass") }
        if searchShortcut { b.keyboardShortcut("f", modifiers: .command) } else { b }
    }
}

/// Search of the product picker (since 2026-12-11, like the web app): every word in the name or manufacturer group, without case
/// and accents; Enter takes the first match.
private struct ProductSearch: View {
    let products: [DosingProductInfo]
    let current: String?
    let pick: (String) -> Void
    @State private var query = ""
    @FocusState private var focused: Bool

    private var found: [DosingProductInfo] {
        let fold = { (t: String) in t.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        let words = fold(query).split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return [] }
        return products.filter { p in let t = fold(p.name + " " + p.group); return words.allSatisfy { t.contains($0) } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField(tr("dosing.searchProduct"), text: $query)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onSubmit { if let first = found.first { pick(first.id) } }
            if !query.trimmingCharacters(in: .whitespaces).isEmpty {
                Divider()
                if found.isEmpty {
                    Text(tr("dosing.searchNone")).foregroundStyle(.secondary).padding(4)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(found) { p in
                                let chosen = p.id == current
                                Button { pick(p.id) } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "checkmark").imageScale(.small).opacity(chosen ? 1 : 0)
                                        Text(ProductMenu.name(p)).multilineTextAlignment(.leading)
                                        Spacer(minLength: 0)
                                    }
                                    .foregroundStyle(chosen ? Color.accentColor : Color.primary)
                                    .padding(.vertical, 5).padding(.horizontal, 4)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .scaledFrame(nil, min(CGFloat(found.count) * 28, 320))
                }
            }
        }
        .scaledFont(.body)
        .padding(10)
        .scaledFrame(360, nil)
        .onAppear { focused = true }
    }
}


/// Pictograms of „Lösung ansetzen“ (since 2026-11-28, like mixPicto in app.js): canister, water, powder bag, stirring arrows, dropper
/// bottle, fill mark, label; drawn in a 60 × 60 frame.
struct MixPictogram: View {
    let picture: String
    /// Number of canisters of `containers` (nil = 3).
    var count: Int? = nil

    /// Places of n small canisters within 1–59 (since 2026-12-03, like containerPlaces in app.js): up to three in a row, four as 2 × 2,
    /// more in rows of three. (x, y, scale) of the 60 × 60 canister.
    static func containerPlaces(_ n: Int) -> [(x: CGFloat, y: CGFloat, scale: CGFloat)] {
        let cols = n <= 3 ? n : n == 4 ? 2 : 3, rows = (n + cols - 1) / cols
        let s = min(0.55, (58 / CGFloat(cols) - 2.4) / 32, (58 / CGFloat(rows) - 2) / 49)
        return (0..<n).map { i in
            let r = i / cols, inRow = min(cols, n - r * cols), c = i % cols
            let cx = 30 + (CGFloat(c) - CGFloat(inRow - 1) / 2) * (58 / CGFloat(cols))
            let cy = 31 + (CGFloat(r) - CGFloat(rows - 1) / 2) * (58 / CGFloat(rows))
            return (cx - 30 * s, cy - 32.5 * s, s)
        }
    }

    var body: some View {
        let bordeaux = Color.bordeaux
        return Canvas { ctx, size in
            let k = min(size.width, size.height) / 64   // 60 × 60 drawing with a margin of 2 on every side
            ctx.translateBy(x: (size.width - 64 * k) / 2 + 2 * k, y: (size.height - 64 * k) / 2 + 2 * k)
            ctx.scaleBy(x: k, y: k)
            let line = Color.secondary, water = Color(red: 0.56, green: 0.85, blue: 0.77).opacity(0.85), blue = Color(red: 0.22, green: 0.54, blue: 0.87)
            func canister(_ c: inout GraphicsContext) {
                var p = Path()
                p.move(to: CGPoint(x: 18, y: 14)); p.addLine(to: CGPoint(x: 42, y: 14)); p.addLine(to: CGPoint(x: 46, y: 20))
                p.addLine(to: CGPoint(x: 46, y: 54)); p.addQuadCurve(to: CGPoint(x: 43, y: 57), control: CGPoint(x: 46, y: 57))
                p.addLine(to: CGPoint(x: 17, y: 57)); p.addQuadCurve(to: CGPoint(x: 14, y: 54), control: CGPoint(x: 14, y: 57))
                p.addLine(to: CGPoint(x: 14, y: 20)); p.closeSubpath()
                c.stroke(p, with: .color(line), style: StrokeStyle(lineWidth: 2, lineJoin: .round))
                c.stroke(Path(roundedRect: CGRect(x: 24, y: 8, width: 12, height: 6), cornerRadius: 1), with: .color(line), lineWidth: 2)
            }
            func fill(_ h: CGFloat) { ctx.fill(Path(CGRect(x: 15, y: 57 - h, width: 30, height: h - 1)), with: .color(water)) }
            func pour() {
                var p = Path(); p.move(to: CGPoint(x: 30, y: 0)); p.addLine(to: CGPoint(x: 30, y: 10))
                ctx.stroke(p, with: .color(blue), style: StrokeStyle(lineWidth: 3, dash: [3, 3]))
            }
            func mark() {
                var p = Path(); p.move(to: CGPoint(x: 10, y: 22)); p.addLine(to: CGPoint(x: 50, y: 22))
                ctx.stroke(p, with: .color(bordeaux), style: StrokeStyle(lineWidth: 1.5, dash: [3, 2]))
            }
            switch picture {
            case "containers":
                for p in Self.containerPlaces(max(1, count ?? 3)) {
                    var c = ctx; c.translateBy(x: p.x, y: p.y); c.scaleBy(x: p.scale, y: p.scale); canister(&c)
                }
            case "water": fill(19); canister(&ctx); pour()
            case "measureWater": fill(35); canister(&ctx); mark(); pour()
            case "powder":
                fill(19); canister(&ctx)
                var bag = Path(); bag.move(to: CGPoint(x: 40, y: 0)); bag.addLine(to: CGPoint(x: 52, y: 4)); bag.addLine(to: CGPoint(x: 48, y: 14))
                bag.addLine(to: CGPoint(x: 36, y: 10)); bag.closeSubpath()
                let amber = Color(red: 0.73, green: 0.46, blue: 0.09)
                ctx.fill(bag, with: .color(Color(red: 0.98, green: 0.78, blue: 0.46))); ctx.stroke(bag, with: .color(amber), lineWidth: 1)
                for (x, y) in [(34.0, 16.0), (32, 22), (30, 28)] { ctx.fill(Path(ellipseIn: CGRect(x: x - 1.4, y: y - 1.4, width: 2.8, height: 2.8)), with: .color(amber)) }
            case "dissolve":
                fill(19); canister(&ctx)
                var p = Path()
                p.move(to: CGPoint(x: 8, y: 30)); p.addQuadCurve(to: CGPoint(x: 16, y: 16), control: CGPoint(x: 8, y: 20))
                p.move(to: CGPoint(x: 52, y: 30)); p.addQuadCurve(to: CGPoint(x: 44, y: 16), control: CGPoint(x: 52, y: 20))
                p.move(to: CGPoint(x: 14, y: 14)); p.addLine(to: CGPoint(x: 16, y: 17)); p.addLine(to: CGPoint(x: 19, y: 15))
                p.move(to: CGPoint(x: 46, y: 14)); p.addLine(to: CGPoint(x: 44, y: 17)); p.addLine(to: CGPoint(x: 41, y: 15))
                ctx.stroke(p, with: .color(.accentColor), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            case "liquid":
                fill(19); canister(&ctx)
                var b = Path(); b.move(to: CGPoint(x: 44, y: 2)); b.addLine(to: CGPoint(x: 52, y: 2)); b.addLine(to: CGPoint(x: 52, y: 6))
                b.addLine(to: CGPoint(x: 50, y: 8)); b.addLine(to: CGPoint(x: 50, y: 14)); b.addLine(to: CGPoint(x: 46, y: 14))
                b.addLine(to: CGPoint(x: 46, y: 8)); b.addLine(to: CGPoint(x: 44, y: 6)); b.closeSubpath()
                ctx.stroke(b, with: .color(line), lineWidth: 1.5)
                ctx.fill(Path(ellipseIn: CGRect(x: 46.2, y: 18.2, width: 3.6, height: 3.6)), with: .color(blue))
            case "fillUp": fill(35); canister(&ctx); mark()
            case "label":
                canister(&ctx)
                ctx.stroke(Path(roundedRect: CGRect(x: 18, y: 30, width: 24, height: 14), cornerRadius: 1), with: .color(line), lineWidth: 1)
                var l = Path(); l.move(to: CGPoint(x: 21, y: 35)); l.addLine(to: CGPoint(x: 39, y: 35)); l.move(to: CGPoint(x: 21, y: 39)); l.addLine(to: CGPoint(x: 33, y: 39))
                ctx.stroke(l, with: .color(line.opacity(0.6)), lineWidth: 1.5)
            default: canister(&ctx)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Text of a step in „Lösung ansetzen“ (since 2026-12-03): with ingredients the lead and one line per container, amounts in bold.
struct MixStepText: View {
    let number: Int
    let step: MixRecipe.Step
    var body: some View {
        if let groups = step.groups, !groups.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                Text("\(number). \(step.lead ?? "")")
                ForEach(Array(groups.enumerated()), id: \.offset) { _, g in
                    Text(line(g)).padding(.leading, 12)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        } else {
            Text("\(number). \(step.text)").fixedSize(horizontal: false, vertical: true)
        }
    }
    private func line(_ g: MixRecipe.Step.Group) -> AttributedString {
        var s = AttributedString("• " + (g.part.map { $0 + ": " } ?? ""))
        for (i, item) in g.items.enumerated() {
            if i > 0 { s += AttributedString(", ") }
            if !item.amount.isEmpty {
                var a = AttributedString(item.amount)
                a.inlinePresentationIntent = .stronglyEmphasized
                s += a + AttributedString(" ")
            }
            s += AttributedString(item.name)
        }
        return s
    }
}
