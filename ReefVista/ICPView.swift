import SwiftUI
import ReefCore

/// Decimal places by magnitude: 10.582 · 92.9 · 4.88 · 0.0584 (like icpStellen in app.js).
func icpDecimals(_ v: Double?) -> Int {
    guard let v, v != 0 else { return 0 }
    let a = abs(v)
    return a >= 100 ? 0 : a >= 10 ? 1 : a >= 1 ? 2 : a >= 0.1 ? 3 : 4
}

/// Tab “ICP analyses”: list with import, analysis in detail, history per element.
struct ICPArea: View {
    @Environment(DataStore.self) private var dataStore
    var body: some View {
        @Bindable var dataStore = dataStore
        NavigationStack(path: $dataStore.icpPages) {
            ICPList()
                .navigationDestination(for: Page.self) { page in
                    Group {
                        switch page {
                        case .icp(.analysis(let id)): ICPDetail(analysisId: id)
                        case .icp(.element(let key)): ICPElementHistory(key: key)
                        case .test: EmptyView()
                        }
                    }
                    .back { back() }
                }
        }
    }
}

extension ICPArea {
    /// Back: from the element history straight to where you came from (list of ICP analyses or analysis) – even if
    /// several elements were opened in a row beforehand; otherwise one step back.
    private func back() {
        guard !dataStore.icpPath.isEmpty else { return }
        if case .element = dataStore.icpPath.last {
            while case .element = dataStore.icpPath.last { dataStore.icpPath.removeLast() }
        } else {
            dataStore.icpPath.removeLast()
        }
    }
}

struct ICPList: View {
    @Environment(DataStore.self) private var dataStore
    @State private var importShown = false

    var body: some View {
        let elements = dataStore.icpElements.filter { e in dataStore.icp.contains { $0.value(e.key)?.measured == true } }
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 6) {
            if !dataStore.icp.isEmpty {
              ListCard(tr("icp.analysesSummary", ["n": "\(dataStore.icp.count)"])) {
                ForEach(Array(dataStore.icp.enumerated()), id: \.element.id) { i, a in
                    let n = a.values.filter(\.measured).count
                    let detect = a.values.filter { $0.rangePosition.outside }.count
                    if i > 0 { Divider() }
                    NavigationLink(value: Page.icp(.analysis(a.id))) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                Text(dateText(a.date)).scaledFont(.headline)
                                ICPBadge(lab: a.lab)
                                Spacer()
                                Text([a.analysisNumber.map { tr("icp.analysisNumber", ["number": $0]) }, a.sampleId.map { tr("icp.sampleNumber", ["number": $0]) }].compactMap { $0 }.joined(separator: " · "))
                                    .foregroundStyle(.secondary)
                            }
                            HStack(spacing: 6) {
                                Chip(tr("icp.valuesCount", ["n": "\(n)"]))
                                if detect > 0 { Chip(tr("icp.outsideIdealCount", ["n": "\(detect)"]), color: .bordeaux) }
                                Chip(a.source == "aquacalculator" ? tr("icp.fromAquaCalculator") : a.source == "import" ? tr("icp.fromFile") : tr("icp.shareLink"))
                            }
                        }
                        // ICP row with lab edge on the left (like .icp-zeile of the web app)
                        .cardRow()
                        .overlay(alignment: .leading) { Rectangle().fill(labColor(a.lab)).frame(width: 4) }
                    }
                    .buttonStyle(.plain)
                }
              }
            }
            if !elements.isEmpty {
                ListCard(tr("icp.historyByElement")) {
                    FlowLayout {
                        ForEach(elements) { e in
                            NavigationLink(value: Page.icp(.element(e.key))) { Text(e.name) }
                                .buttonStyle(.bordered)
                        }
                    }
                    .padding(.vertical, 12).padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
          }
          .padding(.horizontal, 20).padding(.bottom, 20)
        }
        .pageWidth(.table)
        .cardPage()
        .overlay { if dataStore.icp.isEmpty { ContentUnavailableView(tr("icp.noAnalyses"), systemImage: "testtube.2") } }
        .navigationTitle(tr("common.icpAnalyses"))
        .toolbar {
            ToolbarElement { HelpButton(page: "icp") }
            // Back to the measurements (counterpart of the ICP button in the measurements' toolbar)
            ToolbarElement {
                Button { dataStore.area = .measurements } label: {
                    Label(tr("common.measurementsCount", ["n": "\(dataStore.measurements.count)"]), systemImage: Area.measurements.symbol)
                }
                .help(tr("common.measurementsCount", ["n": "\(dataStore.measurements.count)"]))
            }
            ToolbarElement(placement: .primaryAction) {
                Button { importShown = true } label: { Label(tr("icp.importAnalysis"), systemImage: "square.and.arrow.down") }
                    .help(tr("icp.importAnalysis"))
                    .disabled(dataStore.offline)
            }
        }
        .sheet(isPresented: $importShown) { ICPImport().environment(dataStore) }
    }
}

/// Import by analysis ID or share link (the server loads the lab page).
struct ICPImport: View {
    @Environment(DataStore.self) private var dataStore
    @Environment(\.dismiss) private var close
    @State private var lab = "lab.faunamarin.de"
    @State private var input = ""
    @State private var withSampling = false
    @State private var sampling = Date()
    @State private var failure: String?
    @State private var running = false

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    Picker(tr("common.lab"), selection: $lab) {
                        Text(verbatim: "Fauna Marin").tag("lab.faunamarin.de")
                        Text(verbatim: "Tropic Marin").tag("lab.tropic-marin.com")
                        Text(verbatim: "ATI").tag("lab.atiaquaristik.com")
                    }
                    // Label above, bordered field across the full width: a long share link (ATI) otherwise ran into the label
                    VStack(alignment: .leading, spacing: 6) {
                        Text(tr("icp.analysisIdOrLink"))
                        TextField(tr("icp.analysisIdOrLink"), text: $input,
                                  prompt: Text(verbatim: lab == "lab.atiaquaristik.com" ? "https://lab.atiaquaristik.com/share/…" : "2345678"))
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                    }
                    Toggle(tr("icp.specifySamplingDate"), isOn: $withSampling)
                    if withSampling { DatePicker(tr("icp.samplingDate"), selection: $sampling, displayedComponents: .date) }
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(tr("icp.analysisIdHelp"))
                        Text(tr("icp.fileImportHint"))
                    }
                }
                if let failure { MessagesView(messages: [Message(.danger, failure)]) }
            }
            .formStyle(.grouped)
            HStack {
                // Instead of the ID: the CSV export of the analysis (or another file) with the same preview as in the settings
                FileImportButton(title: tr("icp.chooseCsv")) { close() }
                Spacer()
                Button(tr("common.cancel")) { close() }.keyboardShortcut(.cancelAction)
                Button(running ? tr("icp.loading") : tr("icp.import")) { Task { await importData() } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(running || input.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(16)
        }
        .scaledFrame(560, 420)
    }

    private struct PendingRequest: Encodable {
    enum CodingKeys: String, CodingKey { case link, lab, analysisNumber = "number", sampling }; var link: String?; var lab: String?; var analysisNumber: String?; var sampling: String? }

    private func importData() async {
        let e = input.trimmingCharacters(in: .whitespaces)
        var a = e.allSatisfy(\.isNumber) ? PendingRequest(lab: lab, analysisNumber: e) : PendingRequest(link: e)
        if withSampling {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
            a.sampling = f.string(from: sampling)
        }
        running = true
        defer { running = false }
        do {
            let r: ICPResult = try await dataStore.api.send("icp/import", a)
            await dataStore.loadReadings()
            close()
            dataStore.icpPath = [.analysis(r.analysis.id)]
        } catch {
            failure = error.localizedDescription
        }
    }
}

/// „Measurement of the same sample“ (since 2026-12-08, like icpLinkCard in app.js): link an own measurement by hand, nearest to
/// the sampling date first, to compare its home tests with the lab (columns in the analysis); the measurement is not changed.
struct ICPLinkBox: View {
    @Environment(DataStore.self) private var dataStore
    let analysis: ICPAnalysis
    @Binding var failure: String?
    @State private var saving = false
    /// Days around the sampling date in which own measurements are offered.
    static let days = 7.0

    private struct LinkRequest: Encodable { var measurementId: Int? }

    var body: some View {
        let a = analysis
        let linked = a.measurementId.flatMap { mid in dataStore.measurements.first { $0.id == mid } }
        let own = candidates(a, linked)
            GroupBox(tr("icp.sameSampleMeasurement")) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(tr("icp.linkHint", ["days": "\(Int(Self.days))"])).scaledFont(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if own.isEmpty {
                        Text(tr("icp.noOwnMeasurementNearby", ["days": "\(Int(Self.days))"])).foregroundStyle(.secondary)
                    } else {
                        Picker(tr("icp.sameSampleMeasurement"), selection: Binding(get: { a.measurementId }, set: { link($0) })) {
                            Text(tr("icp.notLinked")).tag(Int?.none)
                            ForEach(own, id: \.id) { m in Text(label(m)).tag(m.id) }
                        }
                        .labelsHidden()
                        .scaledFrame(max: 480, alignment: .leading)
                        .disabled(saving || dataStore.offline)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(4)
            }
    }

    private func candidates(_ a: ICPAnalysis, _ linked: MeasurementRecord?) -> [MeasurementRecord] {
        var own = dataStore.measurements.filter { m in
            m.id != nil && m.source != "icp" && abs(m.time - a.date) <= Self.days * 86400
                && (MeasurementRecord.fixedValues.contains { m[field: $0] != nil } || !(m.additional ?? [:]).isEmpty)
        }
        .sorted { abs($0.time - a.date) < abs($1.time - a.date) }
        if let linked, !own.contains(where: { $0.id == linked.id }) { own.insert(linked, at: 0) }
        return own
    }

    private func label(_ m: MeasurementRecord) -> String {
        let values = ["calcium", "magnesium", "kh"].compactMap { id in
            m[field: id].map { v in "\(dataStore.parameters[id]?.short ?? dataStore.parameters[id]?.name ?? id) \(fmt(v, dataStore.parameters[id]?.decimals ?? 0))" }
        }
        return ([dateText(m.time) + " " + m.date.formatted(.dateTime.hour(regionHour).minute(.twoDigits).locale(regionLocale))] + values).joined(separator: " · ")
    }

    private func link(_ mid: Int?) {
        guard mid != analysis.measurementId else { return }
        saving = true
        Task {
            defer { saving = false }
            do {
                let path = "icp/\(analysis.id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? analysis.id)/measurement"
                let _: ICPAnalysis = try await dataStore.api.send(path, method: "PUT", LinkRequest(measurementId: mid))
                failure = nil
                await dataStore.loadReadings()
            } catch { failure = error.localizedDescription }
        }
    }
}

/// One analysis: values per group with the ideal range (lab or ReefVista default).
struct ICPDetail: View {
    @Environment(DataStore.self) private var dataStore
    let analysisId: String
    @State private var confirmDelete = false
    @State private var failure: String?

    var body: some View {
        if let a = dataStore.icp.first(where: { $0.id == analysisId }) {
            let groups = dataStore.icpElements.map(\.groupName).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
            let detect = a.values.filter { $0.rangePosition.outside }
            // Where the ideal ranges come from: lab, target range from Settings → Test parameters, or both (settings marked *)
            let fromLab = a.values.contains { $0.idealSource == "lab" }, fromApp = a.values.contains { $0.idealSource == "app" }
            let mixed = fromLab && fromApp
            // Setting icpRangeSource = target: your target ranges rate the values, the lab's stand beside them for information
            let byTarget = dataStore.icpRangeSource == .target, hasLab = a.values.contains { $0.labMin != nil || $0.labMax != nil }
            let labColumn = byTarget && hasLab
            // * marks a range from the settings among the lab's ranges (own column, see below)
            let starColumn = !byTarget && mixed
            let home = homeValues(a)
            let homeColumns = !home.isEmpty
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text([a.lab, a.analysisNumber.map { tr("icp.analysisNumber", ["number": $0]) }, a.sampleId.map { tr("icp.sampleNumber", ["number": $0]) },
                          tr("icp.sampledOn", ["date": dateText(a.date)]) + (a.analysisDate.map { ", " + tr("icp.analysedOn", ["date": dateText($0)]) } ?? ""),
                          a.source == "aquacalculator" ? tr("icp.importedFromAquaCalculator") : a.source == "import" ? tr("icp.importedFromFile") : tr("icp.importedViaShareLink")]
                        .compactMap { $0 }.joined(separator: " · "))
                        .foregroundStyle(.secondary)
                    if byTarget {
                        Text(hasLab ? tr("icp.ratedByTarget", ["lab": a.lab]) : tr("icp.idealFromApp"))
                            .scaledFont(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    } else if fromLab || fromApp {
                        Text(fromApp ? (mixed ? tr("icp.idealMixed", ["lab": a.lab]) : tr("icp.idealFromApp"))
                             : tr("icp.idealFromLab", ["lab": a.lab]))
                            .scaledFont(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    if !detect.isEmpty {
                        MessagesView(messages: [Message(.warning, tr("icp.outsideIdealRange") + " " + detect.map { "\(dataStore.icpElement($0.element).name) \(valueText($0))" }.joined(separator: ", "))])
                    }
                    if let failure { Text(failure).foregroundStyle(.red) }
                    ICPLinkBox(analysis: a, failure: $failure)
                    ForEach(groups, id: \.self) { g in
                        let rows = dataStore.icpElements.filter { $0.groupName == g }.compactMap { e in a.value(e.key).map { (e, $0) } }
                        if !rows.isEmpty {
                            GroupBox(g) {
                                // Columns share the width (up to a maximum, so the values stay close to their names);
                                // the * of a range from the settings stands in a column of its own, so the units stay aligned
                                Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 6) {
                                    GridRow {
                                        Text(tr("icp.element")).icpColumn(fixed: homeColumns, width: 140, min: 150, alignment: .leading)
                                        Text(tr("common.value")).icpColumn(fixed: homeColumns, width: 110, min: 140, alignment: .trailing).gridColumnAlignment(.trailing)
                                        if homeColumns {
                                            Text(tr("icp.homeTest")).scaledFrame(100, nil, alignment: .trailing).gridColumnAlignment(.trailing)
                                            Text(tr("icp.deviation")).scaledFrame(130, nil, alignment: .trailing).gridColumnAlignment(.trailing)
                                        }
                                        Text(tr(byTarget ? "icp.target" : "icp.ideal")).icpColumn(fixed: homeColumns, width: 150, min: 190, alignment: .trailing).gridColumnAlignment(.trailing)
                                        if labColumn { Text(tr("icp.lab")).icpColumn(fixed: homeColumns, width: 150, min: 190, alignment: .trailing).gridColumnAlignment(.trailing) }
                                        if starColumn { Text("") }
                                        Text("")
                                    }
                                    .scaledFont(.caption).foregroundStyle(.secondary)
                                    ForEach(rows, id: \.0.key) { e, w in
                                        GridRow {
                                            Button(e.name) { dataStore.icpPath.append(.element(e.key)) }.buttonStyle(.link)
                                            Text(valueText(w)).monospacedDigit()
                                                .foregroundStyle(w.rangePosition.outside ? w.rangePosition.offColor : w.measured ? Color.primary : Color.secondary)
                                            if homeColumns {
                                                let c = comparison(w, home[w.element], e.unit)
                                                Text(c.home).monospacedDigit()
                                                Text(c.deviation).monospacedDigit().foregroundStyle(.secondary)
                                            }
                                            Text(rangeText(w.idealMin, w.idealMax, e.unit))
                                                .monospacedDigit().foregroundStyle(.secondary)
                                                .help(w.idealSource == "app" ? tr("icp.rangeSourceApp") : w.idealSource == "lab" ? tr("icp.rangeSourceLab") : "")
                                            if labColumn {
                                                Text(rangeText(w.labMin, w.labMax, e.unit)).monospacedDigit().foregroundStyle(.secondary)
                                            }
                                            if starColumn {
                                                Text(w.idealSource == "app" ? "*" : "").foregroundStyle(.secondary)
                                                    .help(w.idealSource == "app" ? tr("icp.rangeSourceApp") : "")
                                                    .gridCellAnchor(.leading)
                                            }
                                            RangeDot(rangePosition: w.rangePosition == .noRange ? .noRange : w.rangePosition)
                                        }
                                    }
                                }
                                .scaledFrame(max: 1000, alignment: .leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(4)
                            }
                        }
                    }
                }
                .padding(20)
            }
            .pageWidth(.table)
            .navigationTitle("ICP \(dateText(a.date)) · \(a.lab)")
            .toolbar {
                ToolbarElement { HelpButton(page: "icp") }
                if let mid = a.measurementId, let m = dataStore.measurements.first(where: { $0.id == mid }) {
                    ToolbarElement { Button(tr("icp.linkedMeasurement")) { dataStore.entryForm = m }.toolbarText() }
                }
                if let u = webURL(a.link) {
                    ToolbarElement { Button(tr("icp.labReport")) { NSWorkspace.shared.open(u) }.toolbarText().help(u.absoluteString) }
                }
                ToolbarElement { Button(tr("common.delete"), role: .destructive) { confirmDelete = true }.disabled(dataStore.offline).toolbarText() }
            }
            .confirmationDialog(tr("icp.deleteAnalysisConfirm", ["date": dateText(a.date)]), isPresented: $confirmDelete) {
                Button(tr("common.delete"), role: .destructive) {
                    Task {
                        do {
                            try await dataStore.api.performDelete("icp/\(a.id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? a.id)")
                            await dataStore.loadReadings()
                            dataStore.icpPath = []
                        } catch { failure = error.localizedDescription }
                    }
                }
            }
        } else {
            ContentUnavailableView(tr("icp.analysisNotFound"), systemImage: "questionmark")
        }
    }

    /// Home tests of the own measurement linked to the analysis, per ICP element in the element's unit (since 2026-12-08); only
    /// values that are the same quantity (not phosphate ↔ total phosphate, not silicate ↔ silicon).
    private func homeValues(_ a: ICPAnalysis) -> [String: Double] {
        guard let mid = a.measurementId, let m = dataStore.measurements.first(where: { $0.id == mid }) else { return [:] }
        var r: [String: Double] = [:]
        for id in MeasurementRecord.fixedValues.filter({ DataStore.icpFixed[$0] != nil }) + dataStore.additionalCatalog.map(\.key) {
            guard id != "phosphate", id != "sio4", let el = dataStore.icpElementKey(id), let v = m.value(id) else { continue }
            r[el] = v * (dataStore.icpElement(el).unit == "µg/l" && dataStore.valueInfo(id)?.unit != "µg/l" ? 1000 : 1)
        }
        return r
    }

    /// Home test and its deviation from the lab value („+12 (+2,7 %)“), empty without a home test.
    private func comparison(_ w: ICPValue, _ home: Double?, _ unit: String) -> (home: String, deviation: String) {
        guard let h = home else { return ("", "") }
        let dec = icpDecimals(abs(w.value ?? h))
        guard w.measured, let lab = w.value else { return (withUnit(h, dec, unit), "") }
        let d = h - lab
        let pct = lab != 0 ? " (\(d > 0 ? "+" : "")\(fmt(d / lab * 100, 1)) %)" : ""
        return (withUnit(h, dec, unit), "\(d > 0 ? "+" : "")\(fmt(d, dec))" + pct)
    }

    /// „min–max unit“, empty without a range.
    private func rangeText(_ min: Double?, _ max: Double?, _ unit: String) -> String {
        guard min != nil || max != nil else { return "" }
        return "\(fmt(min, icpDecimals(min)))–\(fmt(max, icpDecimals(max)))\(unit.isEmpty ? "" : " " + unit)"
    }

    private func valueText(_ w: ICPValue) -> String {
        switch w.status {
        case "measured": withUnit(w.value, icpDecimals(w.value), dataStore.icpElement(w.element).unit)
        case "notDetectable": tr("icp.notDetectable")
        default: tr("icp.notMeasured")
        }
    }
}

/// History of one element across all analyses; ideal range from the latest analysis (lab or ReefVista default).
struct ICPElementHistory: View {
    @Environment(DataStore.self) private var dataStore
    @AppStorage("icpLine") private var line = false
    @AppStorage("icpTrend") private var trend = false
    let key: String

    var body: some View {
        let e = dataStore.icpElement(key)
        let p = dataStore.icp.compactMap { a -> (ICPAnalysis, ICPValue)? in
            guard let w = a.value(key), w.measured else { return nil }
            return (a, w)
        }.sorted { $0.0.date < $1.0.date }
        let latest = p.last { $0.1.idealMin != nil || $0.1.idealMax != nil }?.1
        // Each point rated by the range of its own analysis
        let points = p.map { DataStore.Point(time: $0.0.date, value: $0.1.value ?? 0, icp: $0.0, lab: $0.0.lab, range: ValueRange(min: $0.1.idealMin, max: $0.1.idealMax)) }
        let decimals = icpDecimals(p.last?.1.value)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(tr("icp.icpHistoryCount", ["n": "\(p.count)"]) + (latest.map { " · " + tr("icp.idealRangeLatest", ["range": "\(fmt($0.idealMin, icpDecimals($0.idealMin)))–\(fmt($0.idealMax, icpDecimals($0.idealMax))) \(e.unit)", "source": tr($0.idealSource == "app" ? "icp.rangeSourceApp" : "icp.rangeSourceLab")]) } ?? ""))
                    .foregroundStyle(.secondary)
                GroupBox {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 18) {
                            Toggle(tr("history.icpGraph"), isOn: $line)
                            Toggle(tr("common.trendLine"), isOn: $trend)
                        }
                        .toggleStyle(.checkbox)
                        HistoryChart(points: points, name: e.name, unit: e.unit, decimals: decimals,
                                        min: latest?.idealMin, max: latest?.idealMax, since: nil, until: dataStore.historyEnd,
                                        icpLine: line, trend: trend,
                                        trendDecimals: linearTrend(points.map { ($0.time, $0.value) }).map { g in
                                            // Decimal places by magnitude of the displayed slope (per month if < 180 days, otherwise per year)
                                            let monthLabel = (points.last?.time ?? 0) - (points.first?.time ?? 0) < 180 * 86_400
                                            return icpDecimals(abs(monthLabel ? g.perYear / 12 : g.perYear))
                                        })
                            .scaledFrame(nil, 300)
                    }
                    .padding(6)
                }
                GroupBox(tr("icp.values")) {
                    LazyVStack(spacing: 0) {
                        ForEach(p.reversed(), id: \.0.id) { a, w in
                            HStack {
                                Button(dateText(a.date)) { dataStore.icpPath.append(.analysis(a.id)) }.buttonStyle(.link)
                                ICPBadge(lab: a.lab)
                                Spacer()
                                Text(withUnit(w.value, icpDecimals(w.value), e.unit)).monospacedDigit()
                                    .foregroundStyle(w.rangePosition.outside ? w.rangePosition.offColor : Color.primary)
                            }
                            .padding(.vertical, 5)
                            Divider()
                        }
                    }
                }
            }
            .padding(20)
        }
        .navigationTitle(e.name)
        .toolbar {
            ToolbarElement { HelpButton(page: "icp") }
            elementSwitch(e)
        }
    }

    /// Measured elements in the order of the list “History by element”.
    private var measuredElements: [ICPElement] {
        dataStore.icpElements.filter { el in dataStore.icp.contains { $0.value(el.key)?.measured == true } }
    }

    /// Switch to the previous/next measured element or via menu to any other; replaces the entry in the
    /// navigation path so that “Back” does not page through the elements.
    @ToolbarContentBuilder private func elementSwitch(_ e: ICPElement) -> some ToolbarContent {
        let list = measuredElements
        let i = list.firstIndex { $0.key == key }
        let beforeValue = i.flatMap { $0 > 0 ? list[$0 - 1] : nil }
        let afterValue = i.flatMap { $0 + 1 < list.count ? list[$0 + 1] : nil }
        ToolbarElement {
            Button { beforeValue.map(switchTo) } label: { Label(tr("icp.previousElement"), systemImage: "chevron.up") }
                .disabled(beforeValue == nil)
                .help(beforeValue.map { tr("icp.previousElementName", ["name": $0.name]) } ?? tr("icp.previousElement"))
                .keyboardShortcut(.upArrow, modifiers: [.command, .option])
        }
        ToolbarElement {
            Menu {
                ForEach(list) { el in
                    Button { switchTo(el) } label: {
                        if el.key == key { Label(el.name, systemImage: "checkmark") } else { Text(el.name) }
                    }
                }
            } label: {
                Text(i.map { "\(e.name) · \($0 + 1)/\(list.count)" } ?? e.name)
            }
            .menuIndicator(.visible).toolbarText()
            .help(tr("icp.chooseElement"))
        }
        ToolbarElement {
            Button { afterValue.map(switchTo) } label: { Label(tr("icp.nextElement"), systemImage: "chevron.down") }
                .disabled(afterValue == nil)
                .help(afterValue.map { tr("icp.nextElementName", ["name": $0.name]) } ?? tr("icp.nextElement"))
                .keyboardShortcut(.downArrow, modifiers: [.command, .option])
        }
    }

    private func switchTo(_ el: ICPElement) {
        if case .element = dataStore.icpPath.last { dataStore.icpPath[dataStore.icpPath.count - 1] = .element(el.key) }
        else { dataStore.icpPath.append(.element(el.key)) }
    }
}

private extension View {
    /// Column width of the analysis table: shared flexibly, or fixed while the comparison columns are shown. With them the
    /// minimum widths of flexible columns could exceed the width, and SwiftUI's grid layout then never settled (hang, 2026-12-08).
    @ViewBuilder func icpColumn(fixed: Bool, width: CGFloat, min: CGFloat, alignment: Alignment) -> some View {
        if fixed { scaledFrame(width, nil, alignment: alignment) } else { scaledFrame(min: min, max: .infinity, alignment: alignment) }
    }
}
