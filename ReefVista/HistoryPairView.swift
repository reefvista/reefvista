import SwiftUI
import Charts

/// Fixed pairs of the history (since 2026-12-11, like `HISTORY_PAIRS` in the web app): one value per axis, so each keeps a scale of
/// its own; any two values through the free choice.
let historyPairs: [[String]] = [["calcium", "magnesium"], ["kh", "calcium"], ["nitrate", "phosphate"], ["salinity", "temperature"], ["kh", "ph"]]

/// Colour of the left (accent) and the right series (orange, dashed, square points) in the history of two values.
private func pairColor(_ i: Int) -> Color { i == 0 ? Color.accentColor : Color(red: 0.85, green: 0.51, blue: 0.17) }

/// Row „Compare two values“: the fixed pairs whose values are switched on, the free choice and, in the pair view, the single value.
struct HistoryPairPicker: View {
    @Environment(DataStore.self) private var dataStore
    /// The pair shown; nil in the history of one value (`single`).
    let current: [String]?
    var single: String = "calcium"

    var body: some View {
        let values = dataStore.historyValues
        let pairs = historyPairs.filter { $0.allSatisfy(values.contains) }
        let free = current.map { c in !pairs.contains(c) } ?? false
        FlowLayout(gap: 6) {
            Text(tr("history.compareTwo")).foregroundStyle(.secondary)
            if current != nil {
                Button(tr("history.singleValue")) { dataStore.historyPair = nil }.buttonStyle(.bordered).tint(.secondary)
            }
            ForEach(pairs, id: \.self) { p in
                Button(pairTitle(p)) { dataStore.historyPair = p }
                    .buttonStyle(.bordered)
                    .tint(p == current ? .accentColor : .secondary)
            }
            Button(tr("history.freeChoice")) {
                dataStore.historyPair = current ?? [single, values.first { $0 != single } ?? single]
            }
            .buttonStyle(.bordered)
            .tint(free ? .accentColor : .secondary)
        }
    }

    private func pairTitle(_ p: [String]) -> String { p.map { dataStore.parameters[$0]?.name ?? $0 }.joined(separator: " · ") }
}

/// History of two values (since 2026-12-11): each on an axis of its own with its target range as a band in its colour, or both as
/// position in their target range (0 % lower, 100 % upper limit). Like `historyPairView` in the web app.
struct HistoryPairView: View {
    let pair: [String]
    @Environment(DataStore.self) private var dataStore
    @AppStorage("reefvista.period") private var period = 365
    /// „axes“ or „range“, like localStorage `reefvista.historyPairMode` in the web app
    @AppStorage("reefvista.historyPairMode") private var mode = "axes"
    /// Target bands in the axes view, can be switched off (like localStorage `reefvista.historyPairBands`, default on)
    @AppStorage("reefvista.historyPairBands") private var bands = true

    var body: some View {
        let values = dataStore.historyValues
        let a = values.contains(pair.first ?? "") ? pair[0] : values.first ?? "calcium"
        let b = pair.count > 1 && values.contains(pair[1]) && pair[1] != a ? pair[1] : values.first { $0 != a } ?? a
        if let wa = dataStore.parameters[a], let wb = dataStore.parameters[b] {
            let end = dataStore.historyEnd, since = period > 0 ? end - Double(period) * 86400 : 0
            let rows = dataStore.measurements
                .filter { $0.time >= since && $0.time <= end && $0.source != "icp" && ($0.value(a) != nil || $0.value(b) != nil) }
                .sorted { $0.time < $1.time }
            let ranges = [wa, wb].allSatisfy { w in w.min.flatMap { a in w.max.map { $0 > a } } ?? false }   // min = max has no position in the range
            let ranged = ranges && mode == "range"
            let series = [(a, wa), (b, wb)].map { id, w in
                PairChart.Series(name: w.name, unit: w.unit, decimals: w.decimals, min: w.min, max: w.max,
                                 points: rows.compactMap { m in m.value(id).map { (m.time, $0) } })
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(ranged ? tr("history.inTargetRangeHint") : tr("history.axesHint")).foregroundStyle(.secondary)
                    HistoryPairPicker(current: [a, b])
                    HStack(spacing: 20) {
                        // choosing on one side the value of the other side swaps the two
                        Picker(tr("history.leftValue"), selection: Binding(get: { a }, set: { dataStore.historyPair = [$0, $0 == b ? a : b] })) {
                            ForEach(values, id: \.self) { Text(dataStore.parameters[$0]?.name ?? $0).tag($0) }
                        }
                        Picker(tr("history.rightValue"), selection: Binding(get: { b }, set: { dataStore.historyPair = [$0 == a ? b : a, $0] })) {
                            ForEach(values, id: \.self) { Text(dataStore.parameters[$0]?.name ?? $0).tag($0) }
                        }
                    }
                    .fixedSize()
                    GroupBox {
                        PairChart(series: series, since: since > 0 ? since : nil, until: end, ranged: ranged, bands: bands)
                            .scaledFrame(nil, 340)
                            .padding(6)
                    }
                    GroupBox(tr("history.readings")) {
                        if rows.isEmpty {
                            Text(tr("history.noReadingsInPeriod")).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            LazyVStack(spacing: 0) {
                                ForEach(rows.reversed(), id: \.time) { m in
                                    HStack {
                                        Text(dateTimeText(m.time))
                                        Spacer()
                                        ForEach([(a, wa), (b, wb)], id: \.0) { id, w in
                                            let v = m.value(id), r = dataStore.rangePosition(id, v)
                                            Text(v.map { withUnit($0, w.decimals, w.unit) } ?? "–")
                                                .monospacedDigit()
                                                .foregroundStyle(v == nil ? Color.secondary : r.outside ? r.offColor : Color.primary)
                                                .scaledFrame(140, nil, alignment: .trailing)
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
            .navigationTitle("\(wa.name) · \(wb.name)")
            .toolbar {
                ToolbarElement { HelpButton(page: "history") }
                ToolbarElement {
                    Toggle(tr("history.targetBands"), isOn: $bands).toggleStyle(.checkbox).toolbarToggle().disabled(ranged)
                }
                if ranges {
                    ToolbarElement {
                        Picker(tr("history.axes"), selection: $mode) {
                            Text(tr("history.axes")).tag("axes")
                            Text(tr("history.inTargetRange")).tag("range")
                        }
                        .pickerStyle(.segmented)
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

/// Chart of two values. Swift Charts has one y scale: the right series is drawn on the scale of the left one, and the right axis
/// labels show its own numbers. With `ranged` both series are positions in their target range (one scale in %).
struct PairChart: View {
    struct Series {
        let name: String
        let unit: String
        let decimals: Int
        let min: Double?
        let max: Double?
        /// (Unix time, value), sorted by time
        let points: [(Double, Double)]
    }
    let series: [Series]
    let since: Double?
    let until: Double
    let ranged: Bool
    /// Target bands of the axes view
    var bands = true
    @State private var selectedDate: Date?

    private func span(_ vs: [Double]) -> (lo: Double, hi: Double) {
        let lo = vs.min() ?? 0, hi = vs.max() ?? 1
        let pad = (hi - lo) * 0.08 == 0 ? Swift.max(abs(hi) * 0.02, 1) : (hi - lo) * 0.08
        return (lo - pad, hi + pad)
    }
    /// Step of about five axis labels (1, 2, 2.5, 5 × 10ⁿ), like `niceSteps` in the web app.
    private func ticks(_ s: (lo: Double, hi: Double)) -> (values: [Double], decimals: Int) {
        let raw = (s.hi - s.lo) / 5, pot = pow(10, floor(log10(raw)))
        let step = [1, 2, 2.5, 5, 10].map { $0 * pot }.first { $0 >= raw } ?? raw
        var v = (s.lo / step).rounded(.up) * step, r: [Double] = []
        while v <= s.hi + 1e-9 { r.append(v); v += step }
        return (r, Swift.max(0, -Int(floor(log10(step)))))
    }

    var body: some View {
        let all = series.flatMap(\.points)
        if all.isEmpty || series.count < 2 {
            Text(tr("history.noReadingsInPeriod")).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let pos = { (s: Series, v: Double) -> Double in ranged ? (v - s.min!) / (s.max! - s.min!) * 100 : v }
            let left = ranged ? span(series.flatMap { s in s.points.map { pos(s, $0.1) } } + [0, 100])
                : span(series[0].points.map(\.1) + [series[0].min, series[0].max].compactMap { $0 })   // with or without bands
            let right = ranged ? left : span(series[1].points.map(\.1) + [series[1].min, series[1].max].compactMap { $0 })
            // value of series i on the drawn (left) scale
            let y = { (i: Int, v: Double) -> Double in
                i == 0 || ranged ? pos(series[i], v) : left.lo + (v - right.lo) / (right.hi - right.lo) * (left.hi - left.lo)
            }
            let back = { (v: Double) -> Double in right.lo + (v - left.lo) / (left.hi - left.lo) * (right.hi - right.lo) }
            let lt = ticks(left), rt = ticks(right)
            let t0 = Date(timeIntervalSince1970: since ?? all.map(\.0).min()!)
            let t1 = Date(timeIntervalSince1970: Swift.max(all.map(\.0).max()!, until))
            let selected = selectedDate.flatMap { d in all.min { abs($0.0 - d.timeIntervalSince1970) < abs($1.0 - d.timeIntervalSince1970) } }
            VStack(alignment: .leading, spacing: 8) {
                Chart {
                    if ranged {
                        RectangleMark(xStart: .value("from", t0), xEnd: .value("to", t1), yStart: .value("0", 0), yEnd: .value("100", 100))
                            .foregroundStyle(Color.green.opacity(0.12))
                    } else if bands {
                        ForEach(0..<2, id: \.self) { i in
                            if let lo = series[i].min, let hi = series[i].max {
                                RectangleMark(xStart: .value("from", t0), xEnd: .value("to", t1), yStart: .value("min", y(i, lo)), yEnd: .value("max", y(i, hi)))
                                    .foregroundStyle(pairColor(i).opacity(i == 0 ? 0.09 : 0.12))
                            }
                        }
                    }
                    ForEach(0..<2, id: \.self) { i in
                        ForEach(Array(series[i].points.enumerated()), id: \.offset) { _, p in
                            LineMark(x: .value(tr("common.date"), Date(timeIntervalSince1970: p.0)), y: .value(series[i].name, y(i, p.1)),
                                     series: .value("Reihe", "\(i)"))
                                .foregroundStyle(pairColor(i))
                                .lineStyle(StrokeStyle(lineWidth: 2, dash: i == 1 ? [9, 5] : []))
                            PointMark(x: .value(tr("common.date"), Date(timeIntervalSince1970: p.0)), y: .value(series[i].name, y(i, p.1)))
                                .foregroundStyle(pairColor(i))
                                .symbol(i == 1 ? .square : .circle)
                                .symbolSize(26)
                        }
                    }
                    if let s = selected {
                        RuleMark(x: .value(tr("common.date"), Date(timeIntervalSince1970: s.0))).foregroundStyle(Color.secondary.opacity(0.5))
                    }
                }
                .chartXScale(domain: t0...t1)
                .chartYScale(domain: left.lo...left.hi)
                .chartYAxis {
                    AxisMarks(position: .leading, values: lt.values) { v in
                        AxisGridLine()
                        AxisValueLabel {
                            if let d = v.as(Double.self) {
                                Text(ranged ? "\(fmt(d, 0)) %" : fmt(d, lt.decimals)).foregroundStyle(ranged ? Color.secondary : pairColor(0))
                            }
                        }
                    }
                    AxisMarks(position: .trailing, values: ranged ? [] : rt.values.map { left.lo + ($0 - right.lo) / (right.hi - right.lo) * (left.hi - left.lo) }) { v in
                        AxisValueLabel {
                            if let d = v.as(Double.self) { Text(fmt(back(d), rt.decimals)).foregroundStyle(pairColor(1)) }
                        }
                    }
                }
                .chartXSelection(value: $selectedDate)
                // both values of the chosen day (within 12 hours), „–“ when one was not measured then; the line is always there (empty
                // without a selection), so the chart does not change its height when a day is chosen
                Text(selected.map { s in dateText(s.0) + ": " + series.map { ser in
                    ser.name + " " + (ser.points.first { abs($0.0 - s.0) < 43_200 }.map { withUnit($0.1, ser.decimals, ser.unit) } ?? "–")
                }.joined(separator: " · ") } ?? " ")
                .scaledFont(.caption).monospacedDigit().lineLimit(1)
                HStack(spacing: 16) {
                    ForEach(0..<2, id: \.self) { i in
                        let s = series[i]
                        HStack(spacing: 6) {
                            Capsule().fill(pairColor(i)).scaledFrame(14, 3)
                            Text(s.name + (ranged ? "" : " (\(tr(i == 0 ? "history.leftAxis" : "history.rightAxis")))")
                                 + (s.min != nil && s.max != nil ? " · \(withUnit(s.min, s.decimals, "")) – \(withUnit(s.max, s.decimals, s.unit))" : ""))
                        }
                    }
                }
                .scaledFont(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
