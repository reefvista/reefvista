import SwiftUI
import ReefCore

extension Binding where Value == String {
    /// The same text, cut to `limit` characters while typing (`TextLimit` in ReefCore; the server cuts as well).
    func limited(_ limit: Int) -> Binding<String> {
        Binding(get: { wrappedValue }, set: { wrappedValue = String($0.prefix(limit)) })
    }
}

// MARK: - German numbers and dates

/// Words of the selected language (month names, ReefCore `Language.current`: de_DE, it_IT, en_GB).
nonisolated var languageLocale: Locale { Language.current.locale }
/// Numbers, numeric dates and times in the region format of macOS (System Settings → General → Language & Region, since
/// 2026-12-05; `NumberFormat.standardLocale`), e.g. 1.234,5 · 05.12.2026 or 1,234.5 · 12/05/2026 · 3:15 PM.
nonisolated var regionLocale: Locale { NumberFormat.locale }

/// Number with exactly `decimals` decimal places in the region format („1.234,5“); „–“ for a missing value.
nonisolated func fmt(_ x: Double?, _ decimals: Int) -> String {
    guard let x else { return "–" }
    return NumberFormat.de(x, max(0, decimals))
}

/// Decimal places of a stored value: as many as it really has, at most `atMost`
/// (PO₄ 0.5 instead of 0.500; 0.172 stays; like `decimalsOf` in app.js).
nonisolated func decimalsOf(_ x: Double?, _ atMost: Int) -> Int {
    guard let x, x.isFinite else { return atMost }
    for d in 0..<Swift.max(0, atMost) {
        let f = pow(10, Double(d))
        if abs(x - (x * f).rounded() / f) < 1e-9 { return d }
    }
    return atMost
}

/// Value with unit („9,3 °dKH“); without a unit just the number.
nonisolated func withUnit(_ x: Double?, _ decimals: Int, _ unit: String) -> String {
    unit.isEmpty ? fmt(x, decimals) : "\(fmt(x, decimals)) \(unit)"
}

nonisolated func dateText(_ time: Double) -> String {
    Date(timeIntervalSince1970: time).formatted(.dateTime.day(.twoDigits).month(.twoDigits).year().locale(regionLocale))
}

nonisolated func dateTimeText(_ time: Double) -> String {
    Date(timeIntervalSince1970: time).formatted(.dateTime.day(.twoDigits).month(.twoDigits).year().hour(regionHour).minute(.twoDigits).locale(regionLocale))
}

/// Hours „08:05“ with a 24-hour clock, „8:05 AM“ where the region uses 12 hours (like `HOUR` in i18n.js).
nonisolated var regionHour: Date.FormatStyle.Symbol.Hour {
    let twelve = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: regionLocale)?.contains("a") ?? false
    return twelve ? .defaultDigits(amPM: .abbreviated) : .twoDigits(amPM: .omitted)
}

/// Reads a number in the region's notation (like `read` in app.js): decimal comma „9,3“, „1.300“ (= 1300);
/// decimal point „9.3“, „1,300“; spaces and apostrophes („1'300“) as thousands separators are ignored.
/// `decimalPoint`: the period is always the decimal separator (density 1.0234).
nonisolated func readDE(_ text: String, decimalPoint: Bool = false) -> Double? {
    var t = text.trimmingCharacters(in: .whitespaces).replacing(/[\s'’\u{202F}\u{00A0}]/, with: "")
    guard !t.isEmpty else { return nil }
    if !NumberFormat.decimalComma {
        if t.range(of: #"^[1-9]\d{0,2}(,\d{3})+(\.\d+)?$"#, options: .regularExpression) != nil { t = t.replacingOccurrences(of: ",", with: "") }
        else { t = t.replacingOccurrences(of: ",", with: ".") }
    } else if t.contains(",") {
        t = t.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
    } else if !decimalPoint, t.range(of: #"^[1-9]\d{0,2}(\.\d{3})+$"#, options: .regularExpression) != nil {
        t = t.replacingOccurrences(of: ".", with: "")
    }
    guard let x = Double(t), x.isFinite else { return nil }
    return x
}

/// Text for an input field: at most `decimals` decimal places, without thousands separator.
nonisolated func inputText(_ x: Double?, _ decimals: Int) -> String {
    guard let x else { return "" }
    return x.formatted(.number.precision(.fractionLength(0...max(0, decimals))).grouping(.never).locale(regionLocale))
}

/// Units shown on this Mac (Settings window, since 2026-12-04): metric or US imperial. The server and the cache always hold
/// metric values; `DataStore` converts what it shows and converts entries back before sending (like `unitsIn`/`unitsOut` in app.js).
nonisolated enum Units {
    static let defaultsKey = "units"
    static var imperial: Bool { UserDefaults.standard.string(forKey: defaultsKey) == "imperial" }
    static var temperatureUnit: String { imperial ? "°F" : "°C" }
    /// °C → shown unit, unrounded, so an unchanged value converts back exactly.
    static func shownTemperature(_ c: Double?) -> Double? {
        guard let c, imperial else { return c }
        return c * 9 / 5 + 32
    }
    /// Shown unit → °C, rounded to 6 decimals (removes the floating-point rest of the round trip).
    static func celsius(_ shown: Double?) -> Double? {
        guard let shown, imperial else { return shown }
        return (((shown - 32) * 5 / 9) * 1e6).rounded() / 1e6
    }

    /// Volumes and lengths: stored in litres, cm and mm, shown in US gallons and inches.
    enum Kind {
        case volume, length, wall
        /// Metric per shown unit: 1 US gallon = 3.785411784 l (`UnitSystem.litersPerGallon`), 1 in = 2.54 cm (exact).
        var factor: Double {
            switch self {
            case .volume: UnitSystem.litersPerGallon
            case .length: 2.54
            case .wall: 25.4
            }
        }
        var unit: String {
            switch self {
            case .volume: Units.imperial ? "gal" : "l"
            case .length: Units.imperial ? "in" : "cm"
            case .wall: Units.imperial ? "in" : "mm"
            }
        }
        /// Decimals of a field: one more for gallons and inches than for litres and millimetres.
        func decimals(_ metric: Int) -> Int { Units.imperial ? metric + 1 : metric }
    }
    static func shown(_ x: Double?, _ kind: Kind) -> Double? {
        guard let x, imperial else { return x }
        return x / kind.factor
    }
    static func metric(_ shown: Double?, _ kind: Kind) -> Double? {
        guard let shown, imperial else { return shown }
        return (shown * kind.factor * 1e6).rounded() / 1e6
    }
    /// A volume of water given in litres: „80 l“ or „21,1 gal“ (gallons with at least one decimal).
    static func volumeText(_ liters: Double?, _ decimals: Int = 0) -> String {
        "\(fmt(shown(liters, .volume), imperial ? max(decimals, 1) : decimals)) \(Kind.volume.unit)"
    }
}

extension Units {
    /// Salt amounts stay in grams; imperial adds pounds (1 lb = 453.59237 g, exact by definition).
    static func saltUnit(_ grams: Double) -> String {
        imperial ? "g (\(fmt(grams / 453.59237, grams < 453.59237 ? 2 : 1)) lb)" : "g"
    }
    /// „2.500 g“, on imperial „2.500 g (5,5 lb)“.
    static func saltGrams(_ grams: Double) -> String { "\(fmt(grams, 0)) \(saltUnit(grams))" }
}

/// A field binding in litres, cm or mm, shown and typed in the units of this Mac.
func inShownUnits(_ b: Binding<Double?>, _ kind: Units.Kind) -> Binding<Double?> {
    Binding(get: { Units.shown(b.wrappedValue, kind) }, set: { b.wrappedValue = Units.metric($0, kind) })
}

/// Decimal places for dosing amounts: ml and g from 100 upward whole numbers; other units (measuring spoons, in every language)
/// always one decimal. Language-independent because the server sends the unit symbol already translated.
/// Dosing step in ml from the settings (Settings → Agents, since 2026-11-29), set by `DataStore` when the settings arrive.
enum DoseStep {
    nonisolated(unsafe) static var ml = 0.1
}

nonisolated func amountDecimals(_ x: Double, _ unit: String) -> Int {
    // grams to 0,1 g also above 100 g where there is a tenth (126,9 g when weighing, since 2026-12-06); whole scoops without „,0“
    unit == "g" ? (abs(x) >= 100 && abs(x - x.rounded()) < 1e-9 ? 0 : 1)
        : unit == "ml" ? (abs(x) >= 100 || DoseStep.ml >= 1 ? 0 : 1) : (abs(x - x.rounded()) < 1e-9 ? 0 : 1)
}

extension Text {
    /// Text with Markdown (**bold**) from a translated string (`Text(String)` otherwise shows Markdown literally).
    init(markdown s: String) {
        self.init((try? AttributedString(markdown: s)) ?? AttributedString(s))
    }
}

// MARK: - Links in source texts

/// Web address for a link, or nil: only http(s) with a host, so that an imported or edited value (`javascript:`, `file:`, another
/// app's scheme) never becomes a clickable link.
nonisolated func webURL(_ s: String?) -> URL? {
    guard let t = s?.trimmingCharacters(in: .whitespaces), let u = URL(string: t),
          let scheme = u.scheme?.lowercased(), scheme == "http" || scheme == "https", u.host() != nil else { return nil }
    return u
}

/// A link run that looks like a link (accent colour, underlined) also inside grey caption text (since 2026-11-27; before, the
/// sources of the dosing calculator were grey and not recognisable as links).
nonisolated func linkRun(_ title: String, _ url: URL) -> AttributedString {
    var a = AttributedString(title)
    a.link = url
    a.foregroundColor = .accentColor
    a.underlineStyle = .single
    return a
}

/// Source text with its web addresses as links (like the web app); other text stays as it is.
nonisolated func linkedText(_ s: String) -> AttributedString {
    var out = AttributedString()
    var rest = s[...]
    while let r = rest.range(of: #"https?://\S+"#, options: .regularExpression) {
        out += AttributedString(String(rest[..<r.lowerBound]))
        var u = String(rest[r])
        var tail = ""
        while let c = u.last, ".,;:)".contains(c) { tail = String(c) + tail; u.removeLast() }   // trailing punctuation is no part of the address
        if let url = webURL(u) { out += linkRun(u, url) } else { out += AttributedString(u) }
        out += AttributedString(tail)
        rest = rest[r.upperBound...]
    }
    out += AttributedString(String(rest))
    return out
}

// MARK: - Colors

extension Color {
    /// Outside the target/ideal range: muted wine red, lighter in dark mode (like `--bordeaux` in app.css).
    /// Variant at the end of a step (e.g. diluted sample): violet, lighter in dark mode (like `--variant` in app.css).
    static let variant = Color(nsColor: NSColor(name: nil) { a in
        a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0xB3 / 255, green: 0xA9 / 255, blue: 0xF2 / 255, alpha: 1)
            : NSColor(srgbRed: 0x5B / 255, green: 0x4B / 255, blue: 0xB7 / 255, alpha: 1)
    })
    static let bordeaux = Color(nsColor: NSColor(name: nil) { a in
        a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0xE0 / 255, green: 0x8A / 255, blue: 0xA0 / 255, alpha: 1)
            : NSColor(srgbRed: 0x8E / 255, green: 0x2B / 255, blue: 0x47 / 255, alpha: 1)
    })
    /// Just outside the target/ideal range (since 2026-12-01): old gold, lighter in dark mode (like `--gold` in app.css).
    static let gold = Color(nsColor: NSColor(name: nil) { a in
        a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0xEB / 255, green: 0xCF / 255, blue: 0x7A / 255, alpha: 1)
            : NSColor(srgbRed: 0xB0 / 255, green: 0x8D / 255, blue: 0x1E / 255, alpha: 1)
    })
}

extension RangePosition {
    var color: Color {
        switch self {
        case .ok: .green
        case .low, .high: .bordeaux
        case .nearLow, .nearHigh: .gold
        case .noRange: .secondary
        }
    }
    /// Color of an outside value: gold just outside, otherwise bordeaux.
    var offColor: Color { near ? .gold : .bordeaux }
}

/// Color per lab (Fauna Marin green, Tropic Marin orange, ATI blue; like labClass in app.js).
func labColor(_ lab: String?) -> Color {
    let l = (lab ?? "").lowercased()
    if l.contains("tropic") { return Color(red: 0.90, green: 0.47, blue: 0.10) }
    if l.contains("fauna") { return Color(red: 0.16, green: 0.62, blue: 0.36) }
    if l == "ati" || l.hasPrefix("ati ") { return Color(red: 0.17, green: 0.45, blue: 0.80) }
    return .purple
}

// MARK: - Input

/// Text input for a number (German comma; empty = `nil`), without a label.
struct NumberInput: View {
    let heading: String
    @Binding var value: Double?
    var decimals = 2
    /// Period is the decimal separator (density).
    var decimalPointInput = false
    /// Raising this number puts the cursor into the field (e.g. after the last test step).
    var focusRequest = 0
    /// Trailing like a column of numbers; leading for the second number of a ratio „2 : 1“ (so both stand close to the colon).
    var alignment: TextAlignment = .trailing
    @State private var text = ""
    @FocusState private var focus: Bool

    private var invalid: Bool { !text.trimmingCharacters(in: .whitespaces).isEmpty && readDE(text, decimalPoint: decimalPointInput) == nil }

    var body: some View {
        TextField(heading, text: $text, prompt: Text(""))
            .labelsHidden()
            .multilineTextAlignment(alignment)
            .monospacedDigit()
            .focused($focus)
            .foregroundStyle(invalid ? .red : .primary)
            .onAppear { text = inputText(value, decimals) }
            .onChange(of: text) { _, new in
                // If the field only contains the rounded display of the value, the exact value is kept
                // (otherwise e.g. 73.507 would be written back as 73.51 on merely opening).
                guard new != inputText(value, decimals) else { return }
                let x = readDE(new, decimalPoint: decimalPointInput)
                if x != value { value = x }
            }
            .onChange(of: value) { _, new in
                // also with the cursor in the field: a button may change the value (code review 39); while typing the text already
                // reads as the new value, so it is not reformatted
                if readDE(text, decimalPoint: decimalPointInput) != new { text = inputText(new, decimals) }
            }
            .onChange(of: focusRequest) { focus = true }
    }
}

/// Number field for an optional value: empty stays empty (not 0), German comma, unit behind it.
struct ValueField: View {
    let heading: String
    @Binding var value: Double?
    var unit = ""
    var decimals = 2
    /// Period is the decimal separator (density).
    var decimalPointInput = false
    var hint: String? = nil
    /// Shown after the heading, e.g. an info button.
    var headingAccessory: AnyView? = nil

    var body: some View {
        LabeledContent {
            HStack(spacing: 6) {
                NumberInput(heading: heading, value: $value, decimals: decimals, decimalPointInput: decimalPointInput)
                    .scaledFrame(110, nil)
                // the unit ends at the trailing edge like a toggle in the same section (no fixed column: short units left a gap)
                if !unit.isEmpty { Text(unit).foregroundStyle(.secondary).fixedSize() }
            }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(heading)
                    if let headingAccessory { headingAccessory }
                }
                if let hint { Text(hint).scaledFont(.caption).foregroundStyle(.secondary) }
            }
        }
    }
}

/// A text with one part in the warning color and semibold (like `.by-users` in the web app), e.g. a catalog value measured by users.
func highlighted(_ text: String, _ part: String?) -> AttributedString {
    var a = AttributedString(text)
    if let part, !part.isEmpty, let r = a.range(of: part) {
        a[r].foregroundColor = .orange
        a[r].inlinePresentationIntent = .stronglyEmphasized
    }
    return a
}

/// A text with parts in the accent color and semibold, e.g. the versions under Settings → Data (like `.version` in the web app).
func accented(_ text: String, _ parts: [String]) -> AttributedString {
    var a = AttributedString(text)
    for part in parts where !part.isEmpty {
        if let r = a.range(of: part) {
            a[r].foregroundColor = .accentColor
            a[r].inlinePresentationIntent = .stronglyEmphasized
        }
    }
    return a
}

/// Compact number field with a label above (for rows with many fields).
struct SmallField: View {
    let heading: String
    @Binding var value: Double?
    var unit = ""
    var decimals = 1
    var breadth: CGFloat = 64
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(heading).scaledFont(.caption).foregroundStyle(.secondary)
            HStack(spacing: 4) {
                NumberInput(heading: heading, value: $value, decimals: decimals).scaledFrame(breadth, nil)
                if !unit.isEmpty { Text(unit).scaledFont(.caption).foregroundStyle(.secondary) }
            }
        }
    }
}

/// `Binding<Double>` as an optional binding for number fields (empty input changes nothing).
func optional(_ b: Binding<Double>, accept: @escaping (Double) -> Bool = { _ in true }) -> Binding<Double?> {
    Binding(get: { b.wrappedValue }, set: { if let v = $0, accept(v) { b.wrappedValue = v } })
}
/// Accepted values of amounts that must be above 0 (grams of the own Balling batch, scoop weight; the server refuses others).
let aboveZero: (Double) -> Bool = { $0 > 0 }

/// `Binding<Int?>` as a number field (rounded, non-negative).
func intBinding(_ b: Binding<Int?>) -> Binding<Double?> {
    Binding(get: { b.wrappedValue.map(Double.init) }, set: { b.wrappedValue = $0.map { max(0, Int($0.rounded())) } })
}

// MARK: - Results

/// Row in the result: label on the left, value with unit on the right.
struct ResultRow: View {
    let heading: String
    let value: String
    init(_ heading: String, _ value: String) {
        self.heading = heading
        self.value = value
    }
    var body: some View {
        LabeledContent(heading) {
            Text(value).monospacedDigit().textSelection(.enabled)
        }
    }
}

/// Large main value of a result.
struct MainValue: View {
    let value: String
    let unit: String
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(value).scaledFont(.largeTitle, .bold, design: .rounded).monospacedDigit()
            Text(unit).scaledFont(.title3).foregroundStyle(.secondary)
        }
        .textSelection(.enabled)
    }
}

/// Messages colored by level.
struct MessagesView: View {
    let messages: [Message]
    var body: some View {
        // Identifier from the text: several MeldungenView in one Form section would otherwise share the identifiers 0, 1, …
        ForEach(Array(messages.enumerated()), id: \.element.text) { _, m in
            if m.level == .warning || m.level == .danger {
                // warnings and dangers stand out (since 2026-11-29, like the web app): tinted box with a colored bar on the left
                let c = Self.color(m.level)
                Label {
                    Text(m.text).fontWeight(.medium).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                } icon: {
                    Image(systemName: Self.symbol(m.level)).foregroundStyle(c).imageScale(.large)
                }
                .scaledFont(.callout)
                .padding(.vertical, 8).padding(.leading, 12).padding(.trailing, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(c.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(c.opacity(0.45)))
                .overlay(alignment: .leading) { UnevenRoundedRectangle(topLeadingRadius: 8, bottomLeadingRadius: 8).fill(c).frame(width: 5) }
            } else {
                Label {
                    Text(m.text).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                } icon: {
                    Image(systemName: Self.symbol(m.level)).foregroundStyle(Self.color(m.level))
                }
                .scaledFont(.callout)
            }
        }
    }

    static func symbol(_ s: Message.Level) -> String {
        switch s {
        case .info: "info.circle"
        case .ok: "checkmark.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .danger: "xmark.octagon.fill"
        }
    }

    static func color(_ s: Message.Level) -> Color {
        switch s {
        case .info: .secondary
        case .ok: .green
        case .warning: .orange
        case .danger: .red
        }
    }
}

/// Small badge „ICP · Fauna Marin“ in the lab color.
struct ICPBadge: View {
    let lab: String?
    var body: some View {
        Text("ICP · \(lab ?? tr("common.lab"))")
            .scaledFont(.caption2, .semibold)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(labColor(lab).opacity(0.15), in: Capsule())
            .foregroundStyle(labColor(lab))
    }
}

/// Dot in the color of the position relative to the target range.
struct RangeDot: View {
    let rangePosition: RangePosition
    var body: some View {
        Circle().fill(rangePosition.color).scaledFrame(9, 9).opacity(rangePosition == .noRange ? 0 : 1)
            .help(rangePosition.text)
    }
}

/// Flowing layout (line wrapping), e.g. for value chips.
struct FlowLayout: Layout {
    var gap: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let breadth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, maxX: CGFloat = 0
        for s in subviews {
            let g = s.sizeThatFits(.unspecified)
            if x > 0, x + g.width > breadth { x = 0; y += row + gap; row = 0 }
            x += g.width + gap
            row = max(row, g.height)
            maxX = max(maxX, x - gap)
        }
        return CGSize(width: proposal.width ?? maxX, height: y + row)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, row: CGFloat = 0
        for s in subviews {
            let g = s.sizeThatFits(.unspecified)
            if x > bounds.minX, x + g.width > bounds.maxX { x = bounds.minX; y += row + gap; row = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(g))
            x += g.width + gap
            row = max(row, g.height)
        }
    }
}

extension Parameter {
    func text(_ x: Double, _ extra: Int = 1) -> String { NumberFormat.de(x, decimals + extra, unit) }
    func riseText(_ x: Double, _ extra: Int = 1) -> String { "+" + NumberFormat.de(x, decimals + extra, unit) }
}


// MARK: Toolbar

/// Toolbar appearance: elements in the glass capsules of macOS 26 (decided 2026-11-13, instead of no capsules at all).
enum Toolbar {
    /// Minimum width of a capsule's content so that it is never narrower than tall (capsule height of the toolbar
    /// on macOS 26 about 36 pt, minus padding; matched on screen).
    static let minimumWidth: CGFloat = 34
    /// Distance from text to the capsule edge, left and right (matched on screen).
    static let textSpacing: CGFloat = 10
}

/// Toolbar element in a capsule that is never narrower than tall (a single symbol = circle).
struct ToolbarElement<InnerContent: View>: ToolbarContent {
    private let placement: ToolbarItemPlacement
    private let innerContent: InnerContent

    init(placement: ToolbarItemPlacement = .automatic, @ViewBuilder _ innerContent: () -> InnerContent) {
        self.placement = placement
        self.innerContent = innerContent()
    }

    var body: some ToolbarContent {
        ToolbarItem(placement: placement) {
            innerContent.frame(minWidth: Toolbar.minimumWidth)
        }
    }
}

extension View {
    /// Own back button instead of the system's, so it looks like the other toolbar elements.
    func back(_ handler: @escaping () -> Void) -> some View {
        self.navigationBarBackButtonHidden(true)
            .toolbar {
                ToolbarElement(placement: .navigation) {
                    Button(action: handler) { Label(tr("components.back"), systemImage: "chevron.left") }
                        .keyboardShortcut("[", modifiers: .command)
                        .help(tr("components.back"))
                }
            }
    }

    /// Toggle with text in the toolbar: somewhat smaller and with distance to the capsule edge.
    func toolbarToggle() -> some View {
        self.controlSize(.small).scaledFont(.callout).toolbarText()
    }

    /// Text element in the toolbar: distance left and right to the capsule edge (the capsule itself has hardly any padding).
    func toolbarText() -> some View {
        self.padding(.horizontal, Toolbar.textSpacing)
    }
}

// MARK: - Lists as cards (like .messliste of the web app)

/// Section of a list as a card: heading in capital letters, below it a white card with border and rounded corners.
/// The caller separates rows with `Divider()`; each row gets `.cardRow()`. Deliberately no `List`: its style
/// (.inset) shows only separator lines without a frame.
struct ListCard<InnerContent: View>: View {
    let heading: String?
    let innerContent: InnerContent
    init(_ heading: String? = nil, @ViewBuilder innerContent: () -> InnerContent) {
        self.heading = heading
        self.innerContent = innerContent()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let heading {
                Text(heading.uppercased())
                    .scaledFont(.caption, .medium).tracking(0.6).foregroundStyle(.secondary)
                    .padding(.leading, 4).padding(.top, 12)
            }
            VStack(spacing: 0) { innerContent }
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.separator))
        }
    }
}

/// Row of a `ListCard`: padding, full width, slightly highlighted under the mouse pointer.
private struct CardRowStyle: ViewModifier {
    @State private var via = false
    func body(content: Content) -> some View {
        content
            .padding(.vertical, 12).padding(.horizontal, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(via ? Color.primary.opacity(0.04) : Color.clear)
            .contentShape(Rectangle())
            .onHover { via = $0 }
    }
}

extension View {
    func cardRow() -> some View { modifier(CardRowStyle()) }

    /// Page with card lists: gray window background so that the white cards stand out.
    func cardPage() -> some View { background(Color(nsColor: .windowBackgroundColor)) }
    /// Width class of a page (since 2026-11-29): see `PageWidth`.
    func pageWidth(_ width: PageWidth) -> some View { modifier(PageWidthModifier(width: width)) }
}

/// Width classes of the pages (since 2026-11-29): charts and grids use the whole window (no modifier); tables (ICP analyses, settings)
/// at most 1000 pt and forms and texts (dosing and salt calculator, water tests) at most 720 pt, grown with the font size and centered.
/// Applied as horizontal content margins of the scroll view, so the scroll bar stays at the window edge.
enum PageWidth: CGFloat {
    case form = 720
    case table = 1000
}

private struct PageWidthModifier: ViewModifier {
    @Environment(\.fontFactor) private var f
    let width: PageWidth
    @State private var available: CGFloat = 0
    func body(content: Content) -> some View {
        content
            .contentMargins(.horizontal, max(0, ((available - width.rawValue * f) / 2).rounded(.down)), for: .scrollContent)
            // Whole points and only changes of 2 pt or more: the margins themselves moved the measured width by fractions of a point
            // (1241.5 ↔ 1242.0), which re-laid out the page endlessly (hang on opening the Salifert calcium test, 2026-12-04).
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { w in
                if abs(w - available) >= 2 { available = w.rounded(.down) }
            }
    }
}

/// Long text (note of the latest measurement in the overview) shortened to `lines` lines with “Show more” / “Show less”;
/// the button only appears when the text is really longer (full height measured on a hidden copy).
struct NoteWithMore: View {
    let text: String
    var lines = 6
    /// Text selectable (not inside a button row such as the measurement list, where a click opens the measurement).
    var selectable = true
    @State private var expanded = false
    @State private var fullHeight: CGFloat = 0
    @State private var shownHeight: CGFloat = 0
    /// Text longer than `lines`, decided once per text: the button must not disappear again when its own appearance changes the
    /// layout (in the measurement list the row height feeds back into the measurement and could loop; hang on 2026-12-01).
    @State private var truncated = false
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Group {
                if selectable { Text(text).textSelection(.enabled) } else { Text(text) }
            }
                .lineLimit(expanded ? nil : lines)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { shownHeight = $0; checkTruncated() }
                .background(alignment: .topLeading) {
                    Text(text).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading).hidden()
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { fullHeight = $0; checkTruncated() }
                }
            if expanded || truncated {
                Button(expanded ? tr("overview.showLess") : tr("overview.showMore")) { withAnimation { expanded.toggle() } }
                    .buttonStyle(.link)
                    .foregroundStyle(.tint)   // accent also where the note itself is secondary (measurement list)
            }
        }
        .onChange(of: text) { truncated = false }
    }
    /// Only ever switches on (until the text changes), so measuring cannot toggle the button back and forth.
    private func checkTruncated() {
        if !truncated, !expanded, shownHeight > 0, fullHeight > shownHeight + 1 { truncated = true }
    }
}

/// Own button to show or hide the sidebar (main window and help window look the same): round in the toolbar of the sidebar,
/// next to the window buttons even when the sidebar is collapsed. Use with `.toolbar(removing: .sidebarToggle)`.
struct SidebarButton: View {
    @Binding var columns: NavigationSplitViewVisibility
    var body: some View {
        Button {
            withAnimation { columns = columns == .detailOnly ? .all : .detailOnly }
        } label: {
            Label(columns == .detailOnly ? tr("app.showSidebar") : tr("app.hideSidebar"), systemImage: "sidebar.left")
        }
        .help(columns == .detailOnly ? tr("app.showSidebar") : tr("app.hideSidebar"))
    }
}
