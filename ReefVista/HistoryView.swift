import SwiftUI
import Charts

/// History per value: chart with target range, optionally with ICP analyses (diamond in lab color), plus the list.
struct HistoryView: View {
    @Environment(DataStore.self) private var dataStore
    @AppStorage("reefvista.period") private var period = 365
    /// Like localStorage `reefvista.icpInHistory` in the web app (default on).
    @AppStorage("reefvista.icpInHistory") private var icpOn = true
    /// Connect the ICP points with a line: the same setting as in the ICP history per element (web `reefvista.icpLine`), default off
    @AppStorage("icpLine") private var icpLine = false
    /// Trend line (like localStorage `reefvista.historyTrend` in the web app, default off)
    @AppStorage("reefvista.historyTrend") private var trendOn = false
    /// Total phosphate of the ICP analyses in the phosphate history (like localStorage `reefvista.po4gesInHistory`, default on)
    @AppStorage("reefvista.po4gesInHistory") private var totalPhosphateOn = true
    /// Silicon as SiO₄ in the silicate history (like localStorage `reefvista.siInHistory`, default on)
    @AppStorage("reefvista.siInHistory") private var siliconOn = true

    var body: some View {
        if let pair = dataStore.historyPair { HistoryPairView(pair: pair) } else { single }
    }

    @ViewBuilder private var single: some View {
        @Bindable var dataStore = dataStore
        let values = dataStore.historyValues
        let id = values.contains(dataStore.historyValue) ? dataStore.historyValue : (values.first ?? "calcium")
        if let w = dataStore.parameters[id] {
            // up to now, or to the day a dissolved tank was dissolved (since 2026-12-11)
            let end = dataStore.historyEnd
            let since = period > 0 ? end - Double(period) * 86400 : 0
            let inRange = { (t: Double) in t >= since && t <= end }
            let icpAll = dataStore.icpPoints(id)
            // Own measurements; measurements from ICP analyses are added (marked) only via the toggle
            let own = dataStore.measurements.filter { inRange($0.time) && $0.source != "icp" }
                .compactMap { m in m.value(id).map { DataStore.Point(time: m.time, value: $0, measurement: m) } }
            // Phosphate and silicate: a lab value as a series of its own (DataStore.labSeries), for comparison with the home tests
            let totalAll = dataStore.labSeriesPoints(id)
            let seriesText = DataStore.labSeries[id]?.text ?? ""
            let totalOnBinding = id == "sio4" ? $siliconOn : $totalPhosphateOn
            let totalOn = totalOnBinding.wrappedValue
            let points = ((own + (icpOn ? icpAll.filter { inRange($0.time) } : []))
                .map { p in var p = p; p.range = dataStore.range(id, p.icp ?? dataStore.icpAnalysis(of: p.measurement), p.value); return p }
                + (totalOn ? totalAll.filter { inRange($0.time) } : [])).sorted { $0.time < $1.time }

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(w.targetText).foregroundStyle(.secondary)
                    // Buttons that wrap instead of a row scrolling sideways (like the web app)
                    FlowLayout(gap: 6) {
                        ForEach(values, id: \.self) { x in
                            Button(dataStore.parameters[x]?.name ?? x) { dataStore.historyValue = x }
                                .buttonStyle(.bordered)
                                .tint(x == id ? .accentColor : .secondary)
                        }
                    }
                    HistoryPairPicker(current: nil, single: id)
                    GroupBox {
                        HistoryChart(points: points, name: w.name, unit: w.unit, decimals: w.decimals,
                                        min: w.min, max: w.max, since: since > 0 ? since : nil, until: end, icpLine: icpOn && icpLine, trend: trendOn)
                            .scaledFrame(nil, 320)
                            .padding(6)
                    }
                    if totalOn && !totalAll.isEmpty {
                        Text(tr("history.\(seriesText)Hint")).scaledFont(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    GroupBox(tr("history.readings")) {
                        if points.isEmpty {
                            Text(tr("history.noReadingsInPeriod")).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            LazyVStack(spacing: 0) {
                                ForEach(points.reversed()) { p in
                                    HStack {
                                        if p.icp != nil || p.measurement?.source == "icp" {
                                            if let a = p.icp {
                                                Button(dateText(p.time)) { dataStore.area = .icp; dataStore.icpPath = [.analysis(a.id)] }
                                                    .buttonStyle(.link)
                                            } else {
                                                Text(dateText(p.time))
                                            }
                                            ICPBadge(lab: p.lab)
                                            if let s = p.total { Text(tr("history.\(s)Short")).scaledFont(.caption).foregroundStyle(.secondary) }
                                        } else {
                                            Text(dateTimeText(p.time))
                                        }
                                        Spacer()
                                        Text(withUnit(p.value, w.decimals, w.unit))
                                            .monospacedDigit()
                                            .foregroundStyle(dataStore.rangePosition(id, p.value, range: p.range).outside ? dataStore.rangePosition(id, p.value, range: p.range).offColor : Color.primary)
                                        if id == "salinity", let m = p.measurement, m.salinity == nil {
                                            Text(tr("history.fromDensity")).scaledFont(.caption).foregroundStyle(.secondary)
                                        }
                                    }
                                    .padding(.vertical, 5)
                                    Divider()
                                }
                            }
                        }
                    }
                }
                .padding(20)
            }
            .navigationTitle(w.name)
            .toolbar {
                ToolbarElement { HelpButton(page: "history") }
                ToolbarElement {
                    Toggle(tr("common.trendLine"), isOn: $trendOn).toggleStyle(.checkbox).toolbarToggle()
                }
                if !totalAll.isEmpty {
                    ToolbarElement {
                        Toggle(isOn: totalOnBinding) { Text(tr("history.\(seriesText)") + " (\(totalAll.count))") }
                            .toggleStyle(.checkbox)
                            .toolbarToggle()
                    }
                }
                if !icpAll.isEmpty {
                    ToolbarElement {
                        Toggle(isOn: $icpOn) { Text(tr("common.icpAnalysesCount", ["n": "\(icpAll.count)"])) }
                            .toggleStyle(.checkbox)
                            .toolbarToggle()
                            .help(tr("history.icpAsDiamondsHelp"))
                    }
                    if icpAll.count > 1 {
                        ToolbarElement {
                            Toggle(tr("history.icpGraph"), isOn: $icpLine).toggleStyle(.checkbox).toolbarToggle().disabled(!icpOn)
                        }
                    }
                }
                ToolbarElement {
                    Picker(tr("history.period"), selection: $period) {
                        Text(tr("history.threeMonths")).tag(90)
                        Text(tr("history.sixMonths")).tag(180)
                        Text(tr("history.oneYear")).tag(365)
                        Text(tr("history.all")).tag(0)
                    }
                    .pickerStyle(.segmented)
                }
            }
        }
    }
}

/// Line chart of own measurements with target band; ICP points as diamonds, connected only with `icpLine`.
struct HistoryChart: View {
    let points: [DataStore.Point]
    let name: String
    let unit: String
    let decimals: Int
    let min: Double?
    let max: Double?
    /// Start of the period (Unix time); `nil` = from the first point.
    let since: Double?
    /// End of the time axis (since 2026-12-11): the day a dissolved tank was dissolved; nil = now
    var until: Double? = nil
    /// Connect ICP points with a line (ICP history per element)
    var icpLine = false
    /// Trend line: regression over all points, slope per year in the legend
    var trend = false
    /// Decimal places of the slope; nil = like `decimals`
    var trendDecimals: Int? = nil
    @State private var selectedDate: Date?

    var body: some View {
        if points.isEmpty {
            Text(tr("history.noReadingsInPeriod")).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let own = points.filter { $0.icp == nil && $0.measurement?.source != "icp" }
            let icp = points.filter { $0.total == nil && ($0.icp != nil || $0.measurement?.source == "icp") }
            // Total phosphate (phosphate history): hollow diamonds, not part of the trend line
            let total = points.filter { $0.total != nil }, trendPoints = points.filter { $0.total == nil }
            let totalLabs = Array(Set(total.compactMap(\.lab))).sorted()
            let t0 = Date(timeIntervalSince1970: since ?? points.first!.time)
            let t1 = Swift.max(points.last!.date, until.map { Date(timeIntervalSince1970: $0) } ?? Date())
            let values = points.map(\.value) + [min, max].compactMap { $0 }
            let lo = values.min()!, hi = values.max()!
            let pad = (hi - lo) * 0.08 == 0 ? Swift.max(abs(hi) * 0.02, 1) : (hi - lo) * 0.08
            let selected = selectedDate.flatMap { d in points.min { abs($0.date.timeIntervalSince(d)) < abs($1.date.timeIntervalSince(d)) } }
            let labs = Array(Set(icp.compactMap(\.lab))).sorted()
            let trendLine = trend ? linearTrend(trendPoints.map { ($0.time, $0.value) }) : nil

            VStack(alignment: .leading, spacing: 8) {
                Chart {
                    if let a = min, let b = max {
                        RectangleMark(xStart: .value("from", t0), xEnd: .value("to", t1), yStart: .value("min", a), yEnd: .value("max", b))
                            .foregroundStyle(Color.green.opacity(0.12))
                    }
                    ForEach([min, max].compactMap { $0 }, id: \.self) { v in
                        RuleMark(y: .value(tr("history.target"), v)).foregroundStyle(Color.green.opacity(0.5)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    }
                    ForEach(own) { p in
                        LineMark(x: .value(tr("common.date"), p.date), y: .value(name, p.value), series: .value("Reihe", "custom"))
                            .foregroundStyle(Color.accentColor)
                            .lineStyle(StrokeStyle(lineWidth: 2))
                        PointMark(x: .value(tr("common.date"), p.date), y: .value(name, p.value))
                            .foregroundStyle(offColor(p) ?? Color.accentColor)
                            .symbolSize(own.count > 60 ? 14 : 26)
                    }
                    if icpLine && icp.count > 1 {
                        ForEach(icp) { p in
                            LineMark(x: .value(tr("common.date"), p.date), y: .value(name, p.value), series: .value("Reihe", "icp"))
                                .foregroundStyle(Color.secondary.opacity(0.8))
                                .lineStyle(StrokeStyle(lineWidth: 1.5))
                        }
                    }
                    if let g = trendLine, let a = trendPoints.first, let b = trendPoints.last {
                        ForEach([a.time, b.time], id: \.self) { t in
                            LineMark(x: .value(tr("common.date"), Date(timeIntervalSince1970: t)), y: .value(name, g.value(t)), series: .value("Reihe", "trend"))
                                .foregroundStyle(Color.primary.opacity(0.7))
                                .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                        }
                    }
                    ForEach(icp) { p in
                        PointMark(x: .value(tr("common.date"), p.date), y: .value(name, p.value))
                            .symbol(.diamond)
                            .symbolSize(110)
                            .foregroundStyle(labColor(p.lab))
                    }
                    ForEach(total) { p in
                        PointMark(x: .value(tr("common.date"), p.date), y: .value(name, p.value))
                            .symbol { Image(systemName: "diamond").scaledFont(pointSize: 13, .bold).foregroundStyle(labColor(p.lab)) }
                    }
                    if let g = selected {
                        RuleMark(x: .value("Auswahl", g.date))
                            .foregroundStyle(.secondary.opacity(0.5))
                            .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                                Text("\(dateText(g.time))\(g.lab.map { " · ICP \($0)" } ?? "")\(g.total.map { " · " + tr("history.\($0)Short") } ?? ""): \(withUnit(g.value, decimals, unit))")
                                    .scaledFont(.caption).monospacedDigit()
                                    .foregroundStyle(offColor(g) ?? Color.primary)
                                    .padding(.horizontal, 8).padding(.vertical, 4)
                                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
                                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(offColor(g) ?? Color.clear, lineWidth: 1))
                            }
                    }
                }
                .chartXScale(domain: t0...t1)
                .chartYScale(domain: (lo - pad)...(hi + pad))
                .chartXSelection(value: $selectedDate)
                .chartYAxis {
                    AxisMarks(position: .leading) { v in
                        AxisGridLine()
                        AxisValueLabel { if let x = v.as(Double.self) { Text(fmt(x, axisDecimals(lo, hi))).scaledFont(.caption) } }
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 8)) { v in
                        AxisGridLine()
                        AxisValueLabel {
                            if let d = v.as(Date.self) { Text(d.formatted(.dateTime.month(.abbreviated).year(.twoDigits).locale(languageLocale))).scaledFont(.caption) }
                        }
                    }
                }

                if !icp.isEmpty || !total.isEmpty || trendLine != nil {
                    HStack(spacing: 14) {
                        if !own.isEmpty && (!icp.isEmpty || !total.isEmpty) {
                            Label { Text(tr("history.ownMeasurement")) } icon: { Circle().fill(Color.accentColor).scaledFrame(8, 8) }
                        }
                        ForEach(labs, id: \.self) { l in
                            Label { Text("ICP \(l)") } icon: { Image(systemName: "diamond.fill").foregroundStyle(labColor(l)) }
                        }
                        ForEach(totalLabs, id: \.self) { l in
                            Label { Text(tr("history.\(total.first?.total ?? "")Legend", ["lab": l])) } icon: { Image(systemName: "diamond").foregroundStyle(labColor(l)) }
                        }
                        if let g = trendLine {
                            // short period (< 180 days): per month, otherwise per year (like trendText in app.js)
                            let monthLabel = (trendPoints.last?.time ?? 0) - (trendPoints.first?.time ?? 0) < 180 * 86_400
                            let v = monthLabel ? g.perYear / 12 : g.perYear
                            let value = (v > 0 ? "+" : "") + withUnit(v, trendDecimals ?? decimals, unit)
                            Label { Text(monthLabel ? tr("history.trendPerMonth", ["value": value]) : tr("history.trendPerYear", ["value": value])).bold().foregroundStyle(.primary) } icon: {
                                Image(systemName: "line.diagonal").foregroundStyle(.primary)
                            }
                        }
                    }
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    /// Color of a point outside the range that rates it (`Point.range`, otherwise the band of the chart): gold just outside, else
    /// bordeaux; nil inside.
    private func offColor(_ p: DataStore.Point) -> Color? {
        let r = p.range ?? ValueRange(min: min, max: max)
        guard (r.min.map { p.value < $0 } ?? false) || (r.max.map { p.value > $0 } ?? false) else { return nil }
        return nearRange(p.value, r.min, r.max) ? .gold : .bordeaux
    }
}

/// Linear regression (least squares) time → value; slope per year (365.25 days). nil for fewer than 2 points
/// or without a time span. Same calculation as `trendLine` in app.js.
func linearTrend(_ p: [(time: Double, value: Double)]) -> (value: (Double) -> Double, perYear: Double)? {
    guard p.count >= 2 else { return nil }
    let n = Double(p.count)
    let mt = p.reduce(0) { $0 + $1.time } / n, mv = p.reduce(0) { $0 + $1.value } / n
    let sxx = p.reduce(0) { $0 + ($1.time - mt) * ($1.time - mt) }
    let sxy = p.reduce(0) { $0 + ($1.time - mt) * ($1.value - mv) }
    guard sxx > 0 else { return nil }
    let b = sxy / sxx
    return ({ mv + b * ($0 - mt) }, b * 365.25 * 86_400)
}

private extension HistoryChart {

    /// Decimal places of the y-axis from the span.
    private func axisDecimals(_ lo: Double, _ hi: Double) -> Int {
        let step = (hi - lo) / 5
        guard step > 0 else { return decimals }
        return Swift.max(0, -Int(floor(log10(step))))
    }
}
