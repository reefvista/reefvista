import SwiftUI
import ReefCore
import Charts

/// Start page: tiles per value (gauge with target zone, trend, history of the last 6 months) and ongoing dosing.
struct OverviewView: View {
    @Environment(DataStore.self) private var dataStore

    /// Opens the settings at a section (the names in the current dosing lead there, since 2026-12-10).
    private func openSettings(_ section: String) {
        dataStore.settingsJump = section
        dataStore.area = .settings
    }
    @Environment(\.fontFactor) private var fontFactor

    var body: some View {
        if let u = dataStore.overview {
            let e = u.settings
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    UsageQuestion()
                    // dissolved tank (since 2026-12-11): read-only until it is in use again
                    if let d = dataStore.currentTank?.dissolvedOn {
                        Label(tr("tanks.dissolvedNotice", ["date": isoDateText(d) ?? d]), systemImage: "archivebox")
                            .foregroundStyle(.secondary)
                    }
                    Text(tr("common.litresEffective", ["v": Units.volumeText(e.volume)]) + " · " + tr("overview.measurementCount", ["n": "\(dataStore.measurements.count)"])
                         + (dataStore.latestMeasurement.map { " · " + tr("overview.latestOn", ["date": dateTimeText($0.time)]) } ?? ""))
                        .foregroundStyle(.secondary)

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 190 * fontFactor, maximum: 260 * fontFactor), spacing: 14)], spacing: 14) {
                        ForEach(dataStore.tiles, id: \.self) { id in
                            Button {
                                dataStore.historyValue = id
                                dataStore.historyPair = nil   // its own value, not a pair shown before
                                dataStore.area = .history
                            } label: {
                                Tile(id: id)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if let note = dataStore.latestMeasurement?.note, !note.isEmpty {
                        GroupBox(tr("overview.latestNote")) {
                            NoteWithMore(text: note)
                        }
                    }

                    GroupBox {
                        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 24, verticalSpacing: 8) {
                            ForEach(e.dosings ?? [], id: \.self) { d in
                                // Product with form; several components: one row each (like the web app)
                                let p = dataStore.product(d.product), f = p.flatMap { p in p.forms.first { $0.id == d.form } ?? p.forms.first }
                                GridRow {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Button { openSettings("dosing") } label: {
                                            Text(p?.name ?? d.agent).fontWeight(.semibold).foregroundStyle(Color.accentColor)
                                        }
                                        .buttonStyle(.plain).help(tr("overview.editInSettings"))
                                        if let f { Text(f.label).scaledFont(.caption).foregroundStyle(.secondary) }
                                        if let b = d.remarkShown, !b.isEmpty { Text(b).scaledFont(.caption).foregroundStyle(.secondary) }
                                    }
                                    Text(d.parts.count == 1 ? d.parts[0].text : "").monospacedDigit()
                                }
                                if d.parts.count > 1 {
                                    ForEach(Array(d.parts.enumerated()), id: \.offset) { _, q in
                                        GridRow {
                                            Text(f?.components.first { $0.id == q.component }?.name ?? q.name)
                                                .foregroundStyle(.secondary).padding(.leading, 14)
                                            Text(q.text).monospacedDigit()
                                        }
                                    }
                                }
                                Divider().gridCellUnsizedAxes(.horizontal)
                            }
                            GridRow {
                                VStack(alignment: .leading, spacing: 2) {
                                    Button { openSettings("waterChange") } label: {
                                        Text(tr("common.waterChange")).fontWeight(.semibold).foregroundStyle(Color.accentColor)
                                    }
                                    .buttonStyle(.plain).help(tr("overview.editInSettings"))
                                    if let a = e.waterChangeShare {
                                        let week = (e.waterChangeIntervalDays ?? 0) > 0 ? ", " + tr("common.percentPerWeek", ["p": fmt(a * 7 / (e.waterChangeIntervalDays ?? 1), 1)]) : ""
                                        Text(tr("overview.percentOfEffective", ["p": fmt(a, 1)]) + week).scaledFont(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                Text("\(Units.volumeText(e.waterChangeLiters)) \(e.intervalText), " + tr("overview.mixingVolumeLitres", ["v": Units.volumeText(e.batchLiters)])).monospacedDigit()
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(4)
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 8) { Text(tr("common.currentDosing")).scaledFont(.headline); Text(tr("overview.asPerSettings")).foregroundStyle(.secondary) }
                    }
                }
                .padding(20)
            }
            .navigationTitle(e.tankName)
            .toolbar {
                ToolbarElement { HelpButton(page: "overview") }
                ToolbarElement {
                    Button { Task { await dataStore.load() } } label: { Label(tr("common.reload"), systemImage: "arrow.clockwise") }
                        .help(tr("common.reload"))
                }
                ToolbarElement(placement: .primaryAction) {
                    Button { dataStore.entryForm = MeasurementRecord(time: Date().timeIntervalSince1970) } label: { Label(tr("common.newMeasurement"), systemImage: "plus") }
                        .help(tr("common.newMeasurement"))
                        .disabled(dataStore.tankDissolved)
                }
            }
        }
    }
}

/// One tile of the overview.
struct Tile: View {
    @Environment(DataStore.self) private var dataStore
    let id: String

    var body: some View {
        if let w = dataStore.parameters[id], dataStore.overview != nil {
            let reading = dataStore.overviewReading(id), st = reading?.status
            // Range that rates the value: from the ICP analysis of the value or of its measurement, if the setting says so
            let m = dataStore.measurements.first { $0.time == st?.time }
            let range = dataStore.range(id, reading?.analysis ?? dataStore.icpAnalysis(of: m), st?.value,
                                        notDetectable: reading?.notDetectable ?? false)
            let rangePosition = dataStore.rangePosition(id, st?.value, range: range)
            VStack(spacing: 6) {
                HStack {
                    Text(w.name).scaledFont(.headline)
                    Spacer()
                    RangeDot(rangePosition: rangePosition)
                }
                ValueGauge(info: w, value: st?.value, rangePosition: rangePosition, range: range,
                           label: reading?.notDetectable == true ? tr("overview.notDetectableShort") : nil)
                    .scaledFrame(nil, 104)
                trendRow
                Text(reading?.analysis != nil ? tr("overview.icpOn", ["date": dateText(st?.time ?? 0)]) : st.flatMap { s in (dataStore.latestMeasurement.map { s.time < $0.time - 60 } ?? false) ? dateText(s.time) : nil } ?? " ")
                    .scaledFont(.caption2).foregroundStyle(.secondary)
                Sparkline(id: id).scaledFrame(nil, 34)
            }
            .padding(12)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.separator))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
    }

    @ViewBuilder private var trendRow: some View {
        if let t = dataStore.trend(id) {
            let threshold = pow(10, -Double(t.decimals)) / 2
            let arrow = t.difference > threshold ? "↑" : t.difference < -threshold ? "↓" : "→"
            let beforeValue = Date(timeIntervalSince1970: t.timeBefore).formatted(.dateTime.day(.twoDigits).month(.twoDigits).year(.twoDigits).locale(regionLocale))
            Text("\(arrow) " + tr("overview.diffSince", ["diff": "\(t.difference > 0 ? "+" : "")\(fmt(t.difference, t.decimals))", "date": beforeValue]))
                .scaledFont(.caption).monospacedDigit()
                .foregroundStyle(t.better == true ? Color.green : t.better == false ? Color.bordeaux : Color.secondary)
                .help(tr("overview.previouslyValue", ["value": withUnit(t.beforeValue, t.decimals, dataStore.parameters[id]?.unit ?? ""), "date": dateText(t.timeBefore)]))
        } else {
            Text(" ").scaledFont(.caption)
        }
    }
}

/// 270° gauge: gray scale, green target zone, dot at the measured value, value in the center (like `gauge` in app.js).
struct ValueGauge: View {
    let info: ValueInfo
    let value: Double?
    let rangePosition: RangePosition
    /// Range of the green zone (`DataStore.range`); nil = the target range of `info`
    var range: ValueRange? = nil
    /// small for the gauge view of the measurement list: thinner arc, smaller font
    var mini = false
    /// Text instead of the value, e.g. "n. d." for a value the lab did not detect
    var label: String? = nil

    /// Position on the display scale (0…1, set to the edge when outside).
    private func fraction(_ v: Double?) -> Double? {
        guard let v, let a = info.scaleMin, let b = info.scaleMax, b > a else { return nil }
        return min(1, max(0, (v - a) / (b - a)))
    }

    var body: some View {
        GeometryReader { g in
            let d = min(g.size.width, g.size.height * 1.12)
            let r = d / 2 - (mini ? 5 : 8)
            let dashPattern: CGFloat = mini ? 6 : 8
            let midpoint = CGPoint(x: g.size.width / 2, y: d / 2 + 2)
            ZStack {
                if let a = fraction(value) {
                    arc(0, 0.75, r: r, midpoint: midpoint).stroke(.quaternary, style: StrokeStyle(lineWidth: dashPattern, lineCap: .round))
                    let zone = range ?? ValueRange(min: info.min, max: info.max)
                    if !zone.isEmpty, let z0 = fraction(zone.min ?? info.scaleMin), let z1 = fraction(zone.max ?? info.scaleMax) {
                        arc(z0 * 0.75, max(z1, z0 + 0.005) * 0.75, r: r, midpoint: midpoint)
                            .stroke(Color.green.opacity(0.75), style: StrokeStyle(lineWidth: dashPattern, lineCap: .butt))
                    }
                    let angle = (135 + a * 270) * .pi / 180
                    // outside the target range: ring in bordeaux (like app.js), otherwise filled dot
                    Group {
                        if rangePosition.outside {
                            Circle().fill(.background).overlay(Circle().strokeBorder(rangePosition.offColor, lineWidth: 3.5))
                        } else {
                            Circle().fill(Color.accentColor).overlay(Circle().stroke(.background, lineWidth: 2))
                        }
                    }
                        .scaledFrame(mini ? 11 : 14, mini ? 11 : 14)
                        .position(x: midpoint.x + r * cos(angle), y: midpoint.y + r * sin(angle))
                }
                VStack(spacing: 0) {
                    let text = label ?? fmt(value, decimalsOf(value, info.decimals))
                    Text(text)
                        .scaledFont(pointSize: mini ? (text.count > 5 ? 12 : text.count > 4 ? 14 : 16) : text.count > 5 ? 20 : 24, .semibold, design: .rounded)
                        .monospacedDigit()
                        .foregroundStyle(rangePosition.outside ? rangePosition.offColor : Color.primary)
                    Text(info.unit).scaledFont(pointSize: mini ? 9 : 10).foregroundStyle(.secondary)
                }
                .position(x: midpoint.x, y: midpoint.y + 4)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(info.name) \(label ?? withUnit(value, decimalsOf(value, info.decimals), info.unit))")
    }

    /// Circular arc starting at „bottom left“ (135°) clockwise; `start`/`end` as a fraction of the full circle.
    private func arc(_ start: Double, _ end: Double, r: CGFloat, midpoint: CGPoint) -> Path {
        Path { p in
            p.addArc(center: midpoint, radius: r, startAngle: .degrees(135 + start * 360), endAngle: .degrees(135 + end * 360), clockwise: false)
        }
    }
}

/// Small history of the last 180 days with target band.
struct Sparkline: View {
    @Environment(DataStore.self) private var dataStore
    let id: String

    var body: some View {
        let p = dataStore.sparkPoints(id).map { (Date(timeIntervalSince1970: $0.time), $0.value) }
        if p.count >= 2, let w = dataStore.parameters[id] {
            let values = p.map(\.1) + [w.min, w.max].compactMap { $0 }
            let lo = values.min()!, hi = values.max()!
            let pad = (hi - lo) * 0.1 == 0 ? 1 : (hi - lo) * 0.1
            Chart {
                if let a = w.min, let b = w.max {
                    RectangleMark(xStart: .value("from", p.first!.0), xEnd: .value("to", p.last!.0), yStart: .value("min", a), yEnd: .value("max", b))
                        .foregroundStyle(Color.green.opacity(0.12))
                }
                ForEach(Array(p.enumerated()), id: \.offset) { _, x in
                    LineMark(x: .value(tr("common.date"), x.0), y: .value(w.name, x.1))
                        .interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: 1.6))
                }
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartYScale(domain: (lo - pad)...(hi + pad))
            .chartLegend(.hidden)
        } else {
            Color.clear
        }
    }
}
