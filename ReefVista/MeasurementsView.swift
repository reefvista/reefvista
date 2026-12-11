import SwiftUI

/// All measurements by month, newest first; per value range bar or small gauges (view per Mac, like the web app).
struct MeasurementsView: View {
    @Environment(DataStore.self) private var dataStore
    @AppStorage("measurementView") private var viewMode = "bars"
    /// Notes shown or hidden (per Mac, since 2026-11-28); hidden: note-only entries disappear, the others without their note.
    @AppStorage("measurementNotes") private var showNotes = true

    /// Own measurements and the imported ICP analyses (since 2026-12-08: every analysis is a row of its own at its sampling date).
    private var shown: [MeasurementListEntry] {
        let own = showNotes ? dataStore.measurements : dataStore.measurements.filter { m in m.hasValues || dataStore.icp.contains { $0.measurementId == m.id } }
        return (own.map(MeasurementListEntry.measurement) + dataStore.icp.map(MeasurementListEntry.analysis)).sorted { $0.time > $1.time }
    }

    private var groups: [(String, [MeasurementListEntry])] {
        var r: [(String, [MeasurementListEntry])] = []
        for e in shown {
            let k = Date(timeIntervalSince1970: e.time).formatted(.dateTime.month(.wide).year().locale(languageLocale))
            if r.last?.0 == k { r[r.count - 1].1.append(e) } else { r.append((k, [e])) }
        }
        return r
    }

    var body: some View {
        // One card per month with border and rounded corners, the measurements inside separated by lines (like .messliste of the
        // web app); deliberately no List: its style (.inset) shows only separator lines without a frame.
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 6) {
                ForEach(groups, id: \.0) { monthLabel, list in
                    ListCard(monthLabel) {
                        ForEach(Array(list.enumerated()), id: \.element.id) { i, e in
                            if i > 0 { Divider() }
                            switch e {
                            case .measurement(let m): MeasurementRowView(showNote: showNotes, measurement: m)
                            case .analysis(let a): ICPRowView(analysis: a)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 20)
        }
        .cardPage()
        .overlay { if dataStore.measurements.isEmpty { ContentUnavailableView(tr("measurements.noMeasurements"), systemImage: "drop") } }
        .navigationTitle(tr("common.measurements"))
        .navigationSubtitle(tr("measurements.countNewestFirst", ["n": "\(shown.count)"]))
        .toolbar {
            ToolbarElement { HelpButton(page: "measurements") }
            ToolbarElement {
                Toggle(isOn: $showNotes) { Label(tr("measurements.showNotes"), systemImage: "text.bubble") }
                    .toggleStyle(.button)
                    .help(tr("measurements.showNotes"))
            }
            ToolbarElement {
                Picker(tr("measurements.measurementView"), selection: $viewMode) {
                    Text(tr("measurements.bars")).tag("bars")
                    Text(tr("measurements.gauges")).tag("gauges")
                }
                .pickerStyle(.segmented).labelsHidden().toolbarToggle()
            }
            ToolbarElement {
                Button { dataStore.area = .icp; dataStore.icpPath = [] } label: { Label(tr("common.icpAnalysesCount", ["n": "\(dataStore.icp.count)"]), systemImage: "testtube.2") }
                    .help(tr("common.icpAnalysesCount", ["n": "\(dataStore.icp.count)"]))
            }
            ToolbarElement { FileImportButton(systemImage: "square.and.arrow.down") }
            ToolbarElement(placement: .primaryAction) {
                Button { dataStore.entryForm = MeasurementRecord(time: Date().timeIntervalSince1970) } label: { Label(tr("common.newMeasurement"), systemImage: "plus") }
                    .help(tr("common.newMeasurement"))
                    .disabled(dataStore.tankDissolved)
            }
        }
    }
}

/// Entry of the measurement list: an own measurement or an imported ICP analysis (since 2026-12-08, like the web app).
enum MeasurementListEntry: Identifiable {
    case measurement(MeasurementRecord), analysis(ICPAnalysis)
    var id: String {
        switch self { case .measurement(let m): m.listId; case .analysis(let a): "icp-" + a.id }
    }
    var time: Double {
        switch self { case .measurement(let m): m.time; case .analysis(let a): a.date }
    }
}

/// Values of a list row as range bars or small gauges (view per Mac).
struct ListValues: View {
    @Environment(\.fontFactor) private var fontFactor
    @AppStorage("measurementView") private var viewMode = "bars"
    let values: [(id: String, value: Double, short: String?)]
    let range: (String, Double) -> ValueRange

    var body: some View {
        if viewMode == "gauges" {
            // one row without wrapping, scrollable sideways (like .mgauges in the web app)
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(values, id: \.id) { MiniGauge(id: $0.id, value: $0.value, short: $0.short, range: range($0.id, $0.value)) }
                }
                .padding(.vertical, 2)
            }
            .scrollIndicators(.automatic)
        } else {
            // Grid of equal columns (like .bars in the web app from 600 px): values in the same order stand under each other
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150 * fontFactor), spacing: 20 * fontFactor, alignment: .leading)],
                      alignment: .leading, spacing: 8 * fontFactor) {
                ForEach(values, id: \.id) { ValueBar(id: $0.id, value: $0.value, short: $0.short, range: range($0.id, $0.value)) }
            }
        }
    }
}

/// Row of an imported ICP analysis: the switched-on values and the core ICP values, rated like in the analysis; leads to it.
struct ICPRowView: View {
    @Environment(DataStore.self) private var dataStore
    @State private var via = false
    let analysis: ICPAnalysis

    var body: some View {
        let a = analysis
        let ids = MeasurementRecord.fixedValues.filter { dataStore.parameters[$0] != nil && DataStore.icpFixed[$0] != nil } + dataStore.additionalCatalog.map(\.key)
        let values: [(id: String, value: Double, short: String?)] = ids.filter { dataStore.isEnabled($0) || DataStore.icpCore.contains($0) }
            .compactMap { id in dataStore.icpValue(a, id).map { (id, $0, nil) } }
        Button {
            dataStore.area = .icp
            dataStore.icpPath = [.analysis(a.id)]
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(dateText(a.date)).scaledFont(.headline)
                    ICPBadge(lab: a.lab)
                    Spacer()
                    Text(tr("measurements.valuesCountArrow", ["n": "\(a.values.filter(\.measured).count)"])).foregroundStyle(.secondary)
                }
                ListValues(values: values) { dataStore.range($0, a, $1) }
            }
            .padding(.vertical, 12).padding(.horizontal, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            // colored edge on the left and slightly tinted (like .icp-row of the web app)
            .background(labColor(a.lab).opacity(0.05))
            .overlay(alignment: .leading) { Rectangle().fill(labColor(a.lab)).frame(width: 4) }
            .background(via ? Color.primary.opacity(0.04) : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { via = $0 }
    }
}

/// One row of the measurement list. An own measurement linked to an ICP analysis carries the lab's badge.
struct MeasurementRowView: View {
    @Environment(DataStore.self) private var dataStore
    @Environment(\.fontFactor) private var fontFactor
    @AppStorage("measurementView") private var viewMode = "bars"
    @State private var via = false
    /// Note shown (switch „Notizen“ of the list).
    var showNote = true
    let measurement: MeasurementRecord

    var body: some View {
        let m = measurement
        let analyses = dataStore.icp.filter { $0.measurementId == m.id }
        Button {
            dataStore.entryForm = m
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(dateText(m.time)).scaledFont(.headline)
                    ForEach(analyses) { ICPBadge(lab: $0.lab) }
                    if m.id == nil { Chip(tr("measurements.waitingForServer"), color: .orange).help(tr("measurements.recordedOffline")) }
                    // note without values (since 2026-11-27), „Dosierung“ for the automatic log of dosing changes
                    if !m.hasValues && analyses.isEmpty { Chip(m.source == "dosing" ? tr("measurements.dosingNote") : m.source == "salt" ? tr("measurements.saltNote") : tr("measurements.noteOnly"), color: .secondary) }
                    Spacer()
                    Text(m.date.formatted(.dateTime.hour(regionHour).minute(.twoDigits).locale(regionLocale))).foregroundStyle(.secondary)
                }
                // Same values as for a manual measurement, switched-off ones too if the measurement has them stored (history stays
                // visible when a test is no longer done); for ICP measurements the switched-on values and the core ICP values
                // (DataStore.icpCore) also from the analysis
                let fromICP = { (id: String) in dataStore.isEnabled(id) || DataStore.icpCore.contains(id) }
                let values: [(id: String, value: Double, short: String?)] =
                    MeasurementRecord.fixedValues.filter { dataStore.parameters[$0] != nil }.compactMap { id in
                        (m[field: id] ?? (DataStore.icpFixed[id] != nil && fromICP(id) ? dataStore.valueWithICP(m, id) : nil)).map { (id, $0, nil) }
                    }
                    + dataStore.additionalCatalog.compactMap { z in (fromICP(z.key) ? dataStore.valueWithICP(m, z.key) : m.additional?[z.key]).map { (z.key, $0, nil) } }
                    + (m.salinity == nil && dataStore.isEnabled("salinity") ? m.salinityCalculated.map { [("salinity", $0, tr("measurements.salinityApprox"))] } ?? [] : [])
                ListValues(values: values) { dataStore.range($0, analyses.first, $1) }
                if showNote, let n = m.note, !n.isEmpty {
                    // long notes wrap at about 700 pt instead of running across a wide window
                    // shortened to 3 lines with „Show more“ (since 2026-12-01, like the web app)
                    NoteWithMore(text: n, lines: 3, selectable: false).scaledFont(.callout).foregroundStyle(.secondary).scaledFrame(max: 700, alignment: .leading)
                }
            }
            .padding(.vertical, 12).padding(.horizontal, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(via ? Color.primary.opacity(0.04) : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { via = $0 }
    }
}

/// Small gauge with a colored name tag (short name/formula) for the gauge view (like `miniGauge` in app.js).
struct MiniGauge: View {
    @Environment(DataStore.self) private var dataStore
    let id: String
    let value: Double
    var short: String? = nil
    /// Range that rates the value (`DataStore.range`); nil = target range
    var range: ValueRange? = nil

    var body: some View {
        if let w = dataStore.valueInfo(id) {
            let rangePosition = dataStore.rangePosition(id, value, range: range)
            VStack(spacing: 4) {
                ValueGauge(info: w, value: value, rangePosition: rangePosition, range: range, mini: true).scaledFrame(76, 66)
                Text(short ?? w.short)
                    .scaledFont(.caption, .bold).foregroundStyle(.white).lineLimit(1).fixedSize()
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .scaledFrame(min: 34)
                    .background(valueColor(id), in: RoundedRectangle(cornerRadius: 6))
            }
            .scaledFrame(min: 84)
            .help("\(w.name): \(withUnit(value, decimalsOf(value, w.decimals), w.unit))")
        }
    }
}

/// Color of the name tag per value (like `VALUE_COLOR` in app.js); further values from the reserve.
func valueColor(_ id: String) -> Color {
    let fixedColors: [String: UInt32] = ["calcium": 0x2f80c8, "magnesium": 0xe08a1e, "kh": 0x8a4fbf, "potassium": 0x3f9a5a, "nitrate": 0xc2412d,
                                   "phosphate": 0xcf6417, "temperature": 0xd9a21b, "density": 0x7a52b3, "salinity": 0x5b6fc4,
                                   "relativeDensity": 0x7a52b3, "ph": 0x16918a]
    let reserve: [UInt32] = [0x6b7d8f, 0xa0527a, 0x4c8c9e, 0x8c7a3a, 0x5d7f3c, 0x9a5a4a]
    let h = fixedColors[id] ?? reserve[id.unicodeScalars.reduce(0) { $0 + Int($1.value) } % reserve.count]
    return Color(.sRGB, red: Double(h >> 16 & 0xff) / 255, green: Double(h >> 8 & 0xff) / 255, blue: Double(h & 0xff) / 255)
}

/// Compact range bar: abbreviation, value and position on the display scale with target band (like `balken` in app.js).
/// Bar of the measurement form: scale, target range as green band, the value as mark (bordeaux outside the target);
/// without a value only scale and band. Like `formBar` in app.js.
struct FormRangeBar: View {
    @Environment(DataStore.self) private var dataStore
    let id: String
    let value: Double?

    var body: some View {
        if let w = dataStore.valueInfo(id), let a = w.scaleMin, let b = w.scaleMax, b > a {
            let fraction = { (v: Double) in min(1, max(0, (v - a) / (b - a))) }
            let position = dataStore.rangePosition(id, value)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(.quaternary).frame(height: 2)
                    if w.min != nil || w.max != nil {
                        let z0 = fraction(w.min ?? a), z1 = fraction(w.max ?? b)
                        RoundedRectangle(cornerRadius: 2).fill(Color.green.opacity(0.35))
                            .frame(width: max(2, (z1 - z0) * g.size.width), height: 8)
                            .offset(x: z0 * g.size.width)
                    }
                    if let value {
                        Rectangle().fill(position.outside ? position.offColor : Color.primary)
                            .frame(width: 2, height: 12)
                            .offset(x: min(g.size.width - 2, max(0, fraction(value) * g.size.width - 1)))
                    }
                }
                .frame(maxHeight: .infinity)
            }
            .scaledFrame(min: 60)
            .frame(height: 14)
            .accessibilityHidden(true)
        } else {
            Spacer(minLength: 0)
        }
    }
}

struct ValueBar: View {
    @Environment(DataStore.self) private var dataStore
    let id: String
    let value: Double
    var short: String? = nil
    /// Range that rates the value (`DataStore.range`); nil = target range
    var range: ValueRange? = nil

    var body: some View {
        if let w = dataStore.valueInfo(id) {
            let rangePosition = dataStore.rangePosition(id, value, range: range)
            let band = range ?? ValueRange(min: w.min, max: w.max)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(short ?? w.short).bold()
                    Text(withUnit(value, decimalsOf(value, w.decimals), w.unit)).monospacedDigit()
                }
                .scaledFont(.caption)
                .foregroundStyle(rangePosition.outside ? rangePosition.offColor : Color.primary)
                if let a = w.scaleMin, let b = w.scaleMax, b > a {
                    let fraction = { (v: Double) in min(1, max(0, (v - a) / (b - a))) }
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.quaternary).scaledFrame(nil, 2)
                            if !band.isEmpty {
                                let z0 = fraction(band.min ?? a), z1 = fraction(band.max ?? b)
                                RoundedRectangle(cornerRadius: 1).fill(Color.green.opacity(0.35))
                                    .frame(width: max(2, (z1 - z0) * g.size.width), height: 6)
                                    .offset(x: z0 * g.size.width)
                            }
                            Rectangle().fill(rangePosition.outside ? rangePosition.offColor : Color.primary)
                                .scaledFrame(2, 8)
                                .offset(x: min(g.size.width - 2, max(0, fraction(value) * g.size.width - 1)))
                        }
                        .scaledFrame(nil, 8)
                    }
                    .frame(maxWidth: .infinity)
                    .scaledFrame(nil, 8)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 6))
            .help(rangePosition.text)
        }
    }
}

// MARK: - Form

/// Record a new measurement or edit an existing one. Unmeasured values stay empty.
struct MeasurementForm: View {
    @Environment(DataStore.self) private var dataStore
    @Environment(\.dismiss) private var close
    @State private var m: MeasurementRecord
    @State private var date: Date
    @State private var failure: String?
    @State private var confirmDelete = false
    @State private var saving = false

    /// State when opened (for replacing a queued measurement).
    private let original: MeasurementRecord

    init(measurement: MeasurementRecord) {
        original = measurement
        _m = State(initialValue: measurement)
        _date = State(initialValue: measurement.date)
    }

    private var new: Bool { m.id == nil }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                // ICP analyses of the same sample (linked in the analysis): lead there
                let analyses = new ? [] : dataStore.icp.filter { $0.measurementId == m.id }
                if !analyses.isEmpty {
                    Section {
                        ForEach(analyses) { a in
                            Button {
                                close()
                                dataStore.area = .icp
                                dataStore.icpPath = [.analysis(a.id)]
                            } label: {
                                HStack(spacing: 8) { ICPBadge(lab: a.lab); Text(tr("icp.linkedWithAnalysis", ["lab": a.lab, "date": dateText(a.date)])) }
                            }
                            .buttonStyle(.link)
                        }
                    }
                }
                Section {
                    DatePicker(tr("measurements.dateAndTime"), selection: $date)
                } footer: {
                    Text(tr("measurements.leaveUnmeasuredEmpty"))
                }
                groupName(nil, ["calcium", "magnesium", "kh", "potassium", "nitrate", "phosphate"])
                groupName(tr("measurements.salinityAndTemperature"), ["temperature", "density", "salinity", "relativeDensity", "ph"])
                if m.density != nil, dataStore.isEnabled("density") {
                    Text(tr("measurements.densityConverted", ["t": withUnit(m.temperature ?? Units.shownTemperature(25)!, 1, Units.temperatureUnit)]))
                        .scaledFont(.caption).foregroundStyle(.secondary)
                }
                groupName(tr("measurements.otherValues"), dataStore.additionalActive)
                Section(tr("measurements.note")) {
                    TextEditor(text: Binding(get: { m.note ?? "" }, set: { m.note = $0 }))
                        .frame(minHeight: 60)
                        .scaledFont(.body)
                }
                if let failure {
                    Text(failure).foregroundStyle(.red)
                }
            }
            .formStyle(.grouped)

            HStack {
                if !new {
                    Button(tr("common.delete"), role: .destructive) { confirmDelete = true }
                }
                Spacer()
                Button(tr("common.cancel")) { close() }.keyboardShortcut(.cancelAction)
                Button(tr("common.save")) { Task { await save() } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(saving)
            }
            .padding(16)
        }
        .scaledFrame(600, 720)
        .navigationTitle(new ? tr("common.newMeasurement") : tr("measurements.editMeasurement"))
        .confirmationDialog(tr("measurements.deleteConfirm", ["date": dateTimeText(m.time)]), isPresented: $confirmDelete) {
            Button(tr("common.delete"), role: .destructive) { Task { await performDelete() } }
        }
    }

    @ViewBuilder private func groupName(_ heading: String?, _ ids: [String]) -> some View {
        let active = ids.filter(dataStore.isEnabled)
        if !active.isEmpty {
            Section {
                ForEach(active, id: \.self) { id in
                    if let w = dataStore.parameters[id] {
                        // One row per value: name with target, bar to the target range, field and unit (like the web app, decision 2026-11-27)
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(w.name)
                                if let hint = w.targetShort { Text(hint).scaledFont(.caption).foregroundStyle(.secondary) }
                            }
                            .scaledFrame(140, nil, alignment: .leading)
                            FormRangeBar(id: id, value: m[field: id])
                            NumberInput(heading: w.name, value: $m[field: id], decimals: w.decimals + 2,
                                        decimalPointInput: id == "density" || id == "relativeDensity")
                                .scaledFrame(110, nil)
                            Text(w.unit).foregroundStyle(.secondary).scaledFrame(min: 52, alignment: .leading)
                        }
                    }
                }
            } header: {
                if let heading { Text(heading) }
            }
        }
    }

    private func save() async {
        saving = true
        defer { saving = false }
        var x = m
        x.time = date.timeIntervalSince1970
        x.salinityCalculated = nil
        x.source = x.source ?? "app"
        if let n = x.note?.trimmingCharacters(in: .whitespacesAndNewlines) { x.note = n.isEmpty ? nil : n }
        if x.additional?.isEmpty == true { x.additional = nil }
        guard MeasurementRecord.fixedValues.contains(where: { x[field: $0] != nil }) || x.additional != nil || x.note != nil else {
            failure = tr("measurements.enterOneValue")
            return
        }
        let queued = original.id == nil && dataStore.queue.contains(DataStore.stored(original))
        if dataStore.offline {
            guard x.id == nil else {
                failure = tr("measurements.offlineOnlyNew")
                return
            }
            dataStore.enqueue(x, replaced: queued ? original : nil)
            close()
            return
        }
        do {
            if let id = x.id {
                let _: MeasurementRecord = try await dataStore.api.send("measurements/\(id)", method: "PUT", DataStore.stored(x))
            } else {
                let _: MeasurementRecord = try await dataStore.api.send("measurements", DataStore.stored(x))
            }
            // a queued measurement leaves the queue only once it is saved (code review 20)
            if queued { dataStore.discard(original) }
            await dataStore.loadReadings()
            close()
        } catch APIError.noConnection where x.id == nil {
            // Connection lost: queue the new measurement instead of losing it
            dataStore.goOffline()
            dataStore.enqueue(x, replaced: queued ? original : nil)
            close()
        } catch {
            failure = error.localizedDescription
        }
    }

    private func performDelete() async {
        guard let id = m.id else {
            dataStore.discard(original)
            close()
            return
        }
        guard !dataStore.offline else { failure = tr("measurements.deleteNeedsConnection"); return }
        do {
            try await dataStore.api.performDelete("measurements/\(id)")
            await dataStore.loadReadings()
            close()
        } catch {
            failure = error.localizedDescription
        }
    }
}
