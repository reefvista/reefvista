import SwiftUI
import ReefCore

/// Salt calculator: mix fresh water for the water change and correct salinity in the tank.
/// Calculation runs on the Mac with ReefCore like on the server (`LocalCalculator.swift`), so also without a connection.
struct SaltView: View {
    @Environment(DataStore.self) private var dataStore

    @AppStorage("salt.salt") private var saltId = ""
    @AppStorage("salt.measurementKind") private var measurementKind = "density"
    @AppStorage("salt.withBatch") private var withBatch = true
    /// Water change that also adjusts the tank's salinity (since 2026-11-29), with the reading of the correction section.
    @AppStorage("salt.adjustTank") private var adjustTank = false
    /// Values of the container and the fresh water folded (default; since 2026-11-29).
    @AppStorage("salt.containerOpen") private var containerOpen = false
    /// Ca, Mg, KH of the tank before the change: entered or taken from the latest measurements; only while the view is open.
    @State private var tankCalcium: Double?
    @State private var tankMagnesium: Double?
    @State private var tankKH: Double?
    private var tankValues: [Parameter: Double] {
        var v: [Parameter: Double] = [:]
        v[.calcium] = tankCalcium; v[.magnesium] = tankMagnesium; v[.kh] = tankKH
        return v
    }

    @State private var target: Double?
    @State private var liters: Double?
    @State private var batch: Double?
    @State private var reading: Double?
    @State private var temperature: Double?
    /// Temperature field in the units of this Mac; `temperature` stays in °C for the calculation.
    private var shownTemperature: Binding<Double?> {
        Binding(get: { Units.shownTemperature(temperature) }, set: { temperature = Units.celsius($0) })
    }
    @State private var prefilled = false

    @State private var fresh: SaltCalculation<SaltCalculator.FreshWater>?
    @State private var correctionResult: SaltCalculation<SaltCalculator.CorrectionResult>?
    @State private var failure: String?
    /// Answer after recording a result as a note (since 2026-11-29), one per button, cleared when the result changes.
    @State private var recordMessages: [String: String] = [:]
    /// Note being sent (kind), so a second click does not record it twice.
    @State private var recording: String?
    /// Inputs the shown results were calculated from: the note uses these, not inputs changed since.
    @State private var calculated = PendingRequest()
    @State private var calculatedKey: RecalcKey?
    /// Salt in the editor sheet (edit, copy or new) and the question before deleting (since 2026-12-02).
    @State private var editing: SaltEditorRequest?
    @State private var confirmDelete = false

    private var salt: SaltProfile? { dataStore.salts.first { $0.id == saltId } ?? dataStore.salts.first }
    /// Last measurement with density or salinity (for pre-filling).
    private var lastDensity: MeasurementRecord? { dataStore.measurements.first { $0.density != nil || $0.salinity != nil || $0.relativeDensity != nil } }

    var body: some View {
        if dataStore.salts.isEmpty {
            ContentUnavailableView(tr("salt.noSaltProfiles"), systemImage: "shippingbox",
                                   description: Text(tr("salt.importSaltsFirst")))
        } else {
            Form {
                Section {
                    saltChoice
                    // Data set for all calculations (setting, applies on all devices)
                    Picker(tr("salt.dataSet"), selection: Binding(get: { dataStore.saltDataSet }, set: { new in
                        Task {
                            do { try await dataStore.setSaltDataSet(new) } catch { failure = error.localizedDescription }
                            await calculate()
                        }
                    })) {
                        Text(tr("salt.manufacturerData")).tag(SaltDataSet.manufacturer)
                        Text(tr("salt.measuredData")).tag(SaltDataSet.measured)
                    }
                    .pickerStyle(.segmented)
                    if let s = salt {
                        SaltDataInfo(salt: s, preferred: dataStore.saltDataSet)
                        if let c = s.comment { Text(c).scaledFont(.caption).foregroundStyle(.secondary) }
                    }
                    ValueField(heading: tr("common.targetSalinity"), value: $target, unit: "‰", decimals: 2)
                    tankValueFields
                } footer: {
                    if let e = dataStore.basicSettings { Text("\(e.tankName) · \(tr("common.litresEffective", ["v": Units.volumeText(e.volume)]))") }
                }

                Section {
                    ValueField(heading: tr("common.changeVolume"), value: inShownUnits($liters, .volume), unit: Units.Kind.volume.unit, decimals: Units.Kind.volume.decimals(1))
                    Toggle(tr("salt.mixSmallerContainer"), isOn: $withBatch)
                    if withBatch { ValueField(heading: tr("common.mixingVolume"), value: inShownUnits($batch, .volume), unit: Units.Kind.volume.unit, decimals: Units.Kind.volume.decimals(1)) }
                    Toggle(tr("salt.adjustTank"), isOn: $adjustTank)
                    if adjustTank {
                        Text(tr("salt.adjustTankHint", ["v": Units.volumeText(dataStore.basicSettings?.volume)])).scaledFont(.caption).foregroundStyle(.secondary)
                    }
                    freshResult
                } header: {
                    sectionHeading(tr("salt.mixFreshWater"))
                }

                Section {
                    // When the measurement type changes, enter a suitable default (only for manual selection)
                    Picker(tr("salt.measurement"), selection: Binding(get: { measurementKind }, set: { new in
                        if new != measurementKind { reading = new == "salinity" ? 35 : new == "density" ? 1.0233 : 1.0264 }
                        measurementKind = new
                    })) {
                        Text(tr("salt.density")).tag("density")
                        Text(tr("salt.relDensityShort")).tag("relativeDensity")
                        Text(tr("common.salinity")).tag("salinity")
                    }
                    .pickerStyle(.segmented)
                    switch measurementKind {
                    case "density": ValueField(heading: tr("salt.density"), value: $reading, unit: "kg/l", decimals: 4, decimalPointInput: true)
                    case "relativeDensity": ValueField(heading: tr("salt.relativeDensity"), value: $reading, unit: "", decimals: 4, decimalPointInput: true)
                    default: ValueField(heading: tr("common.salinity"), value: $reading, unit: "‰", decimals: 2)
                    }
                    if measurementKind != "salinity" { ValueField(heading: tr("salt.temperature"), value: shownTemperature, unit: Units.temperatureUnit, decimals: 1) }
                    corrResult
                } header: {
                    sectionHeading(tr("salt.correctSalinity"))
                } footer: {
                    if let m = lastDensity { Text(tr("salt.prefilledFromMeasurement", ["date": dateText(m.time)])) }
                }

                if let failure { MessagesView(messages: [Message(.danger, failure)]) }

                Section(tr("salt.calculationBasis")) {
                    Text(tr("salt.saltBasisHelp"))
                    Text(tr("salt.densityBasisHelp"))
                    Text(tr("salt.maxChangePerDay", ["value": fmt(dataStore.basicSettings?.maxSalinityPerDay, 1)]))
                }
                .scaledFont(.callout).foregroundStyle(.secondary)
            }
            .formStyle(.grouped)
            .pageWidth(.form)
            .navigationTitle(tr("common.saltCalculator"))
            .toolbar {
                ToolbarElement { HelpButton(page: "salt") }
                // Like the dosing calculator (since 2026-12-02): taking values from measurements is a command of the page
                ToolbarElement {
                    Button(tr("dosing.takeFromMeasurements")) { takeLatest() }.toolbarText()
                        .disabled(dataStore.latestTankReadings.isEmpty)
                }
            }
            .onAppear { if !prefilled { prefill(); prefilled = true } }
            .onChange(of: dataStore.tankId) { tankCalcium = nil; tankMagnesium = nil; tankKH = nil; prefill() }   // another tank: its volume, change and reading
            .task(id: recalcKey) { await calculate() }
        }
    }

    /// Salt picker with Ca · Mg · KH of each salt (data set of the settings) and the buttons to edit, copy, add and delete
    /// salts (since 2026-12-02; before in Settings → Salts). Changing salts needs the server.
    private var saltChoice: some View {
        LabeledContent(tr("common.salt")) {
            HStack(spacing: 6) {
                // the menu shows Ca · Mg · KH of each salt; the chosen one only its name, its values follow just below (since 2026-12-04)
                Picker(selection: Binding(get: { salt?.id ?? saltId }, set: { saltId = $0 })) {
                    ForEach(dataStore.salts) { s in
                        VStack(alignment: .leading) {
                            Text(saltName(s))
                            Text(saltValues(s)).foregroundStyle(.secondary).monospacedDigit()
                        }
                        .tag(s.id)
                    }
                } label: {
                    Text(tr("common.salt"))
                } currentValueLabel: {
                    Text(salt.map(saltName) ?? "")
                }
                .labelsHidden()
                Group {
                    Button { editing = salt.map { SaltEditorRequest(salt: $0, title: tr("salt.editSalt")) } } label: { toolIcon("pencil") }
                        .help(tr("salt.editSalt"))
                    Button { editing = salt.map { SaltEditorRequest(salt: SaltEditor.copy(of: $0), title: tr("salt.copySalt")) } } label: { toolIcon("doc.on.doc") }
                        .help(tr("salt.copySalt"))
                    Button { editing = SaltEditorRequest(salt: SaltEditor.blank, title: tr("salt.newSalt")) } label: { toolIcon("plus") }
                        .help(tr("salt.newSalt"))
                    Button { askDelete() } label: { toolIcon("trash") }
                        .help(tr("salt.deleteSalt"))
                        .disabled(dataStore.salts.count <= 1)   // the last salt stays (the calculator needs one)
                }
                .disabled(dataStore.offline)
            }
        }
        .sheet(item: $editing) { r in
            SaltEditor(s: r.salt, title: r.title) { id in saltId = id }.environment(dataStore)
        }
        .confirmationDialog(tr("settings.deleteSaltConfirm", ["name": salt?.name ?? ""]), isPresented: $confirmDelete) {
            Button(tr("common.delete"), role: .destructive) { Task { await deleteSalt() } }
        }
    }

    private func saltName(_ s: SaltProfile) -> String { s.name + (s.isCustom ? " (\(tr("salt.custom")))" : "") }

    /// Symbol of the buttons next to the salt choice in a box of the same size, so all four buttons are equally high.
    private func toolIcon(_ name: String) -> some View {
        Image(systemName: name).scaledFrame(16, 16)
    }

    /// Ca · Mg · KH of a salt at 35 ‰ (with values borrowed from the other data set), „–“ where unknown.
    private func saltValues(_ s: SaltProfile) -> String {
        let r = s.resolved(dataStore.saltDataSet)?.data
        return "Ca \(r?.calcium.map { fmt($0, 0) } ?? "–") · Mg \(r?.magnesium.map { fmt($0, 0) } ?? "–") · KH \(r?.kh.map { fmt($0, 1) } ?? "–")"
    }

    private func askDelete() {
        guard let s = salt else { return }
        if s.id == dataStore.basicSettings?.defaultSalt { failure = tr("settings.saltInUse"); return }
        if dataStore.salts.count > 1 { confirmDelete = true }
    }

    private func deleteSalt() async {
        guard let s = salt else { return }
        do {
            try await dataStore.api.performDelete("salts/\(SaltEditor.path(s.id))")
            dataStore.salts = try await dataStore.api.get("salts")
            let fallback = dataStore.basicSettings?.defaultSalt
            saltId = dataStore.salts.contains { $0.id == fallback } ? (fallback ?? "") : (dataStore.salts.first?.id ?? "")
            failure = nil
        } catch {
            failure = error.localizedDescription
        }
    }

    /// Heading of the two calculations (since 2026-11-29): larger and in the text colour, so it stands out from the rows.
    private func sectionHeading(_ text: String) -> some View {
        Text(text).scaledFont(.title3, .bold).foregroundStyle(.primary).textCase(nil).padding(.top, 6)
    }

    // MARK: Tank values before the change

    @ViewBuilder private var tankValueFields: some View {
        Text(tr("salt.tankValues")).scaledFont(.headline)
        ValueField(heading: tr("common.calcium"), value: $tankCalcium, unit: "mg/l", decimals: 1)
        ValueField(heading: tr("common.magnesium"), value: $tankMagnesium, unit: "mg/l", decimals: 1)
        ValueField(heading: "KH", value: $tankKH, unit: "°dKH", decimals: 2)
        let latest = dataStore.latestTankReadings
        if latest.isEmpty {
            Text(tr("salt.noLatestValues")).scaledFont(.caption).foregroundStyle(.secondary)
        } else {
            // the values „Aus Messungen übernehmen“ (toolbar) takes, with the date of their measurement
            Text(tr("salt.latestValues", ["values": [(Parameter.calcium, tr("common.calcium"), 0, "mg/l"), (.magnesium, tr("common.magnesium"), 0, "mg/l"), (.kh, "KH", 1, "°dKH")]
                .compactMap { k, n, d, u in latest[k].map { "\(n) \(fmt($0.value, d)) \(u) (\(dateText($0.time)))" } }.joined(separator: " · ")]))
                .scaledFont(.caption).foregroundStyle(.secondary)
        }
        Text(tr("salt.tankValuesHint")).scaledFont(.caption).foregroundStyle(.secondary)
    }

    /// Ca, Mg and KH of the tank from the latest measurement of each (toolbar „Aus Messungen übernehmen“).
    private func takeLatest() {
        let latest = dataStore.latestTankReadings
        if let v = latest[.calcium] { tankCalcium = v.value }
        if let v = latest[.magnesium] { tankMagnesium = v.value }
        if let v = latest[.kh] { tankKH = v.value }
    }

    /// „465 → 466,6 mg/l (+1,6)“ with a value before, otherwise only the change „+1,9 mg/l“.
    private func beforeAfter(_ before: Double?, _ change: Double, _ d: Int, _ unit: String) -> String {
        let signed = (change > 0 ? "+" : change < 0 ? "−" : "±") + fmt(abs(change), d)
        guard let before else { return "\(signed) \(unit)" }
        return "\(fmt(before, d - 1)) → \(fmt(before + change, d)) \(unit) (\(signed))"
    }

    private func valueName(_ k: Parameter) -> String { k == .kh ? "KH" : tr(k == .calcium ? "common.calcium" : "common.magnesium") }

    // MARK: Results

    @ViewBuilder private var freshResult: some View {
        if liters == nil || target == nil {
            Text(tr("salt.enterAmountAndTarget")).foregroundStyle(.secondary)
        } else if let r = fresh {
            if let f = r.failure { MessagesView(messages: [Message(.danger, f)]) }
            else if let x = r.result {
                MainValue(value: fmt(x.grams, 0), unit: tr("salt.gramsSalt", ["unit": Units.saltUnit(x.grams), "salt": r.salt.name]))
                // effect on the tank: salinity and Ca, Mg, KH before → after (values given only)
                if x.freshSalinity != nil {
                    ResultRow(tr("salt.tankBeforeAfter"), "\(fmt(x.tankSalinityBefore, 2)) → \(fmt(x.tankSalinityAfter, 2)) ‰")
                }
                if let change = x.tankChange {
                    ForEach([(Parameter.calcium, 1, "mg/l"), (.magnesium, 1, "mg/l"), (.kh, 2, "°dKH")].filter { change[$0.0] != nil }, id: \.0) { k, d, u in
                        ResultRow(tr("salt.inTank", ["name": valueName(k)]), beforeAfter(x.tankValues?[k], change[k] ?? 0, d, u))
                    }
                }
                // values of the container and the fresh water, folded by default
                DisclosureGroup(tr("salt.containerValues"), isExpanded: $containerOpen) {
                    if let f = x.freshSalinity { ResultRow(tr("salt.freshWaterSalinity"), "\(fmt(f, 1)) ‰") }
                    if let s = x.salinityInBatch {
                        ResultRow(tr("salt.inContainer"), "\(fmt(s, 1)) ‰")
                        ResultRow(tr("salt.addRoWater"), Units.volumeText(x.roTopUp, 1))
                    }
                    ResultRow(tr("salt.inFreshWater", ["name": tr("common.calcium")]), "\(fmt(x.values[.calcium], 0)) mg/l")
                    ResultRow(tr("salt.inFreshWater", ["name": tr("common.magnesium")]), "\(fmt(x.values[.magnesium], 0)) mg/l")
                    ResultRow(tr("salt.inFreshWater", ["name": "KH"]), "\(fmt(x.values[.kh], 1)) °dKH")
                }
                MessagesView(messages: x.messages.filter { $0.level != .info })
                recordButton("waterChange", tr("salt.recordWaterChange")) { await recordWaterChange(x, salt: r.salt.name) }
            }
        }
    }

    @ViewBuilder private var corrResult: some View {
        if reading == nil || target == nil {
            Text(tr("salt.enterReading")).foregroundStyle(.secondary)
        } else if let r = correctionResult {
            if let f = r.failure { MessagesView(messages: [Message(.danger, f)]) }
            else if let x = r.result {
                switch x.correction {
                case let .addSalt(grams, days, gramsPerDay, entry):
                    MainValue(value: fmt(grams, 0), unit: tr("salt.saltToAdd", ["unit": Units.saltUnit(grams)]))
                    if days > 1 { ResultRow(tr("common.spread"), tr("common.daysEach", ["n": "\(days)", "amount": Units.saltGrams(gramsPerDay)])) }
                    // one row per value, like the water change: how much the added salt raises Ca, Mg, KH in the tank
                    ForEach([(Parameter.calcium, 1, "mg/l"), (.magnesium, 1, "mg/l"), (.kh, 2, "°dKH")].filter { entry[$0.0] != nil }, id: \.0) { k, d, u in
                        ResultRow(tr("salt.inTank", ["name": valueName(k)]), beforeAfter(tankValues[k], entry[k] ?? 0, d, u))
                    }
                case let .roExchange(l, days, litersPerDay):
                    MainValue(value: fmt(Units.shown(l, .volume), Units.Kind.volume.decimals(1)), unit: tr("salt.waterToReplace", ["unit": Units.Kind.volume.unit]))
                    if days > 1 { ResultRow(tr("common.spread"), tr("common.daysEach", ["n": "\(days)", "amount": Units.volumeText(litersPerDay, 1)])) }
                case .noChange:
                    EmptyView()
                }
                if let s = r.salinityActual { ResultRow(tr("salt.salinityInTank"), "\(fmt(s, 2)) ‰") }
                MessagesView(messages: x.messages)
                if case .noChange = x.correction {} else {
                    recordButton("salinity", tr("salt.recordSalinity")) { await recordSalinity(x.correction, salinity: r.salinityActual, salt: r.salt.name) }
                }
            }
        }
    }

    // MARK: Recording as a note

    @ViewBuilder private func recordButton(_ kind: String, _ title: String, _ action: @escaping () async -> Void) -> some View {
        HStack {
            Button(title) { Task { await action() } }.disabled(dataStore.offline || recording != nil)
            if let message = recordMessages[kind] { Text(message).scaledFont(.caption).foregroundStyle(.secondary) }
        }
    }

    /// Litres without „,0“ when whole: „80 l“, „11,5 l“.
    private func litres(_ v: Double) -> String { Units.imperial ? Units.volumeText(v, 1) : "\(fmt(v, abs(v - v.rounded()) < 0.05 ? 0 : 1)) l" }

    /// Lines „Calcium im Becken 465 → 466,9 mg/l (+1,9)“ for the values that change.
    private func tankLines(_ before: [Parameter: Double]?, _ change: [Parameter: Double]?) -> [String] {
        [(Parameter.calcium, 1, "mg/l"), (.magnesium, 1, "mg/l"), (.kh, 2, "°dKH")].compactMap { k, d, u in
            change?[k].map { "\(tr("salt.inTank", ["name": valueName(k)])) \(beforeAfter(before?[k], $0, d, u))" }
        }
    }

    private func record(_ kind: String, _ lines: [String]) async {
        guard recording == nil else { return }
        recording = kind
        defer { recording = nil }
        do { try await dataStore.recordSaltNote(kind: kind, lines: lines); recordMessages[kind] = tr("salt.noteRecorded") }
        catch { recordMessages[kind] = error.localizedDescription }
    }

    private func recordWaterChange(_ x: SaltCalculator.FreshWater, salt: String) async {
        guard let request = calculated.fresh else { return }
        let liters = request.liters
        var lines = [tr("salt.noteFresh", ["liters": litres(liters), "grams": Units.saltGrams(x.grams), "salt": salt, "salinity": fmt(x.freshSalinity ?? request.targetSalinity, 1)])]
        if let s = x.salinityInBatch {
            lines.append(tr("salt.noteBatch", ["batch": litres(liters - x.roTopUp), "batchSalinity": fmt(s, 1), "ro": litres(x.roTopUp)]))
        }
        if x.freshSalinity != nil {
            lines.append(tr("salt.noteTankSalinity", ["from": fmt(x.tankSalinityBefore, 2), "to": fmt(x.tankSalinityAfter, 2)]))
        }
        await record("waterChange", lines + tankLines(x.tankValues, x.tankChange))
    }

    private func recordSalinity(_ c: SaltCalculator.Correction, salinity: Double?, salt: String) async {
        var lines: [String] = []
        var change: [Parameter: Double]?
        switch c {
        case let .addSalt(grams, days, gramsPerDay, entry):
            let spread = days > 1 ? tr("dosing.onceSpread", ["days": "\(days)", "amount": Units.saltGrams(gramsPerDay)]) : ""
            lines.append(tr("salt.noteAddSalt", ["grams": Units.saltGrams(grams), "salt": salt, "spread": spread]))
            change = entry
        case let .roExchange(l, days, litersPerDay):
            let spread = days > 1 ? tr("dosing.onceSpread", ["days": "\(days)", "amount": Units.volumeText(litersPerDay, 1)]) : ""
            lines.append(tr("salt.noteRoExchange", ["liters": litres(l), "spread": spread]))
        case .noChange:
            return
        }
        lines.append(tr("salt.noteTankSalinity", ["from": fmt(salinity, 2), "to": fmt(calculated.correction?.targetSalinity, 2)]))
        // the tank rows of this result are drawn from the current tank values, so the note uses them too
        await record("salinity", lines + tankLines(tankValues, change))
    }

    // MARK: Calculating

    private struct FreshRequest: Encodable, Equatable {
    enum CodingKeys: String, CodingKey { case salt, liters, targetSalinity, batchLiters }; var salt: String; var liters: Double; var targetSalinity: Double; var batchLiters: Double?; var adjust = false; var tank: [Parameter: Double] = [:] }
    private struct CorrRequest: Encodable, Equatable {
    enum CodingKeys: String, CodingKey { case salt, targetSalinity, temperature, salinity, density, relativeDensity }
        var salt: String; var targetSalinity: Double; var temperature: Double
        var salinity: Double?; var density: Double?; var relativeDensity: Double?
    }
    private struct PendingRequest: Equatable { var fresh: FreshRequest?; var correction: CorrRequest? }

    /// Everything the result depends on, not only the inputs: also the tank with its volume and the values of the salt (code review
    /// 2026-12-24: after a change of tank or salt values the amounts of before stayed on screen).
    private struct RecalcKey: Equatable { var request: PendingRequest; var tank: Int?; var volume: Double?; var maxPerDay: Double?; var salt: SaltProfile?; var dataSet: SaltDataSet }
    private var recalcKey: RecalcKey {
        RecalcKey(request: pendingRequest, tank: dataStore.tankId, volume: dataStore.fullSettings?.volume, maxPerDay: dataStore.fullSettings?.maxSalinityPerDay,
                  salt: salt, dataSet: dataStore.saltDataSet)
    }

    private var pendingRequest: PendingRequest {
        guard let s = salt?.id else { return PendingRequest() }
        var a = PendingRequest()
        if let liters, let target { a.fresh = FreshRequest(salt: s, liters: liters, targetSalinity: target, batchLiters: withBatch ? batch : nil, adjust: adjustTank, tank: tankValues) }
        if let reading, let target {
            var k = CorrRequest(salt: s, targetSalinity: target, temperature: temperature ?? 25)
            switch measurementKind {
            case "density": k.density = reading
            case "relativeDensity": k.relativeDensity = reading
            default: k.salinity = reading
            }
            a.correction = k
        }
        return a
    }

    /// Calculates on the Mac (ReefCore, like the server), hence also without a connection.
    private func calculate() async {
        let a = pendingRequest, key = recalcKey
        if let f = a.fresh {
            if f.adjust, let k = a.correction {
                fresh = dataStore.freshWaterAdjusting(salt: f.salt, liters: f.liters, targetSalinity: f.targetSalinity, batchLiters: f.batchLiters,
                                                      salinity: k.salinity, density: k.density, relativeDensity: k.relativeDensity, temperature: k.temperature,
                                                      tankValues: f.tank)
            } else {
                fresh = dataStore.freshWater(salt: f.salt, liters: f.liters, targetSalinity: f.targetSalinity, batchLiters: f.batchLiters, tankValues: f.tank)
            }
        }
        if let k = a.correction {
            correctionResult = dataStore.saltCorrection(salt: k.salt, salinity: k.salinity, density: k.density, relativeDensity: k.relativeDensity,
                                       temperature: k.temperature, targetSalinity: k.targetSalinity)
        }
        if key != calculatedKey { recordMessages = [:] }
        calculated = a; calculatedKey = key
        failure = nil
    }

    private func prefill() {
        guard let e = dataStore.basicSettings else { return }
        if !dataStore.salts.contains(where: { $0.id == saltId }) { saltId = dataStore.salts.contains { $0.id == e.defaultSalt } ? e.defaultSalt : (dataStore.salts.first?.id ?? "") }
        target = e.targetSalinity
        liters = e.waterChangeLiters
        batch = e.batchLiters
        if let m = lastDensity {
            if let d = m.density { measurementKind = "density"; reading = d; temperature = Units.celsius(m.temperature) ?? 25 }
            else if let s = m.salinity { measurementKind = "salinity"; reading = s; temperature = 25 }
            else if let r = m.relativeDensity { measurementKind = "relativeDensity"; reading = r; temperature = Units.celsius(m.temperature) ?? 25 }
        } else {
            reading = measurementKind == "salinity" ? 35 : measurementKind == "density" ? 1.0233 : 1.0264
            temperature = 25
        }
    }
}


/// The data set a calculation uses: values at 35 ‰, source and date, note when the other set has to be used
/// (like `saltDataInfo` in app.js).
struct SaltDataInfo: View {
    let salt: SaltProfile
    let preferred: SaltDataSet

    var body: some View {
        if let r = salt.resolved(preferred), let d = salt.data(r.set) {
            let n = r.data
            VStack(alignment: .leading, spacing: 2) {
                Text((r.set == .manufacturer ? tr("salt.manufacturerData") : tr("salt.measuredData")) + " · " + tr("salt.at35"))
                // the main values larger in their own row (since 2026-12-04, like `saltDataInfo` in app.js)
                HStack(alignment: .firstTextBaseline, spacing: 20) {
                    Self.value("Ca", n.calcium, 0, "mg/l")
                    Self.value("Mg", n.magnesium, 0, "mg/l")
                    Self.value("KH", n.kh, 1, "°dKH")
                    // grams of salt per litre of RO water for 35 ‰, with its name since 2026-12-06
                    Self.value(tr("common.salt"), n.gramsPerLiter, 1, "g/l")
                        .help(tr("salt.perLitreHint", ["salinity": fmt(35, 0)]))
                }
                .scaledFont(.body).monospacedDigit()
                .padding(.vertical, 3)
                Text(linkedText(Self.origin(d)))   // web addresses of the source as links
                if r.set != preferred {
                    Text(r.set == .measured ? tr("salt.fallbackToMeasured") : tr("salt.fallbackToManufacturer")).foregroundStyle(Color.orange)
                }
                if !r.borrowed.isEmpty {
                    Text(tr(r.set == .manufacturer ? "salt.borrowedFromMeasured" : "salt.borrowedFromManufacturer",
                            ["values": r.borrowed.map(Self.fieldName).joined(separator: ", ")])).foregroundStyle(Color.orange)
                }
            }
            .scaledFont(.caption).foregroundStyle(.secondary)
        }
    }

    /// „Ca 420 mg/l“: name in grey, value bold in the text color, unit only with a value.
    static func value(_ name: String?, _ v: Double?, _ decimals: Int, _ unit: String) -> Text {
        let shown = Text(fmt(v, decimals)).fontWeight(.semibold).foregroundStyle(.primary)
        let tail = v == nil ? "" : " " + unit
        guard let name else { return Text("\(shown)\(Text(tail).foregroundStyle(.primary))") }
        return Text("\(name) \(shown)\(Text(tail).foregroundStyle(.primary))")
    }

    static func fieldName(_ f: SaltData.Field) -> String {
        switch f {
        case .calcium: "Ca"
        case .magnesium: "Mg"
        case .kh: "KH"
        case .gramsPerLiter: tr("salt.dosage")
        }
    }

    /// „angegeben bei 31,9 ‰ · Quelle: … · Stand: …“ plus remark.
    static func origin(_ d: SaltData) -> String {
        var parts: [String] = []
        if abs(d.referenceSalinity - SaltCalculator.referenceSalinity) > 0.005 { parts.append(tr("salt.statedAt", ["s": fmt(d.referenceSalinity, 1)])) }
        let date = d.date.flatMap { ISO8601DateFormatter.day.date(from: $0) }.map { dateText($0.timeIntervalSince1970) } ?? tr("salt.dateUnknown")
        parts.append(tr("salt.sourceDate", ["source": d.source ?? "–", "date": date]))
        if let r = d.remark, !r.isEmpty { parts.append(r) }
        return parts.joined(separator: " · ")
    }
}

extension ISO8601DateFormatter {
    /// Calendar date "2026-11-20" (stored dates of the salt data sets).
    nonisolated(unsafe) static let day: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withFullDate]
        return f
    }()
}

/// What the salt editor sheet shows: the salt (empty ID for a copy or a new one) and the title.
struct SaltEditorRequest: Identifiable {
    let id = UUID()
    let salt: SaltProfile
    let title: String
}
