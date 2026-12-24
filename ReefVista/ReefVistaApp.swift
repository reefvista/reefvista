import SwiftUI
import AppKit
import ReefCore

/// The standard About panel with the version and its stage, and the Ko-fi link under it (credits area, clickable).
enum AboutPanel {
    static func show() {
        let center = NSMutableParagraphStyle()
        center.alignment = .center
        let font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        let credits = NSMutableAttributedString(string: tr("settings.support") + "\n",
                                                attributes: [.font: font, .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: center])
        if let url = URL(string: AppVersion.supportURL) {
            credits.append(NSAttributedString(string: url.host().map { $0 + url.path() } ?? AppVersion.supportURL,
                                              attributes: [.font: font, .link: url, .paragraphStyle: center]))
        }
        // the website (since 2026-12-11), in the app language
        if let url = URL(string: AppVersion.websiteURL(Language.current)) {
            credits.append(NSAttributedString(string: "\n\n", attributes: [.font: font, .paragraphStyle: center]))
            credits.append(NSAttributedString(string: "reefvista.com", attributes: [.font: font, .link: url, .paragraphStyle: center]))
        }
        // version with the pre-release stage („2026.12.0 Beta 5“, since 2026-12-08), the build in brackets as before
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits, .applicationVersion: AppVersion.label,
                                                     .version: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""])
        NSApp.activate()
    }
}

/// Font size of the app (View menu: ⌘+ / ⌘− / ⌘0, or Settings ⌘,), saved per Mac.
/// macOS has no Dynamic Type for apps; therefore a custom factor scales all fonts (`.scaledFont(…)`)
/// and the dimensions that depend on them (input fields, tiles, gauges, pictograms).
enum FontScale {
    static let defaultsKey = "font.level"
    static let standard = 2
    static let factors: [CGFloat] = [0.85, 0.92, 1.0, 1.1, 1.2, 1.35, 1.5, 1.7, 2.0]
    static var names: [String] {
        [tr("app.fontSmall"), tr("app.fontSlightlySmaller"), tr("app.fontNormal"), tr("app.fontSlightlyLarger"), tr("app.fontLarger"), tr("app.fontLarge"), tr("app.fontVeryLarge"), tr("app.fontExtraLarge"), tr("app.fontHuge")]
    }
    static func factor(_ level: Int) -> CGFloat { factors[min(max(level, 0), factors.count - 1)] }
    static var levels: Int { factors.count }

    /// Base sizes of the text styles on macOS (points).
    static func base(_ textStyle: Font.TextStyle) -> CGFloat {
        switch textStyle {
        case .largeTitle: 26
        case .title: 22
        case .title2: 17
        case .title3: 15
        case .headline, .body: 13
        case .callout: 12
        case .subheadline: 11
        case .footnote, .caption, .caption2: 10
        default: 13
        }
    }
}

private struct FontFactorKey: EnvironmentKey { static let defaultValue: CGFloat = 1 }
extension EnvironmentValues {
    /// Font size factor (1 = normal).
    var fontFactor: CGFloat {
        get { self[FontFactorKey.self] }
        set { self[FontFactorKey.self] = newValue }
    }
}

/// Font in a text style, scaled with the app's factor.
private struct ScaledFontStyle: ViewModifier {
    @Environment(\.fontFactor) private var f
    let pointSize: CGFloat
    let fontWeight: Font.Weight?
    let design: Font.Design?
    func body(content: Content) -> some View {
        content.font(.system(size: (pointSize * f).rounded(), weight: fontWeight, design: design))
    }
}

/// Box (GroupBox) with heading in the selected font size.
struct BoxStyle: GroupBoxStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            configuration.label.scaledFont(.headline)
            configuration.content
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator.opacity(0.6)))
        }
    }
}

/// Fixed dimensions (fields, tiles, images), growing with the font size.
private struct ScaledFrame: ViewModifier {
    @Environment(\.fontFactor) private var f
    var breadth: CGFloat? = nil, height: CGFloat? = nil, minBreadth: CGFloat? = nil, maxBreadth: CGFloat? = nil
    var frameAlignment: Alignment
    func body(content: Content) -> some View {
        if minBreadth != nil || maxBreadth != nil {
            content.frame(minWidth: minBreadth.map { $0 * f }, maxWidth: maxBreadth.map { $0 * f }, alignment: frameAlignment)
        } else {
            content.frame(width: breadth.map { $0 * f }, height: height.map { $0 * f }, alignment: frameAlignment)
        }
    }
}

extension View {
    /// Like `.frame(width:height:)`, but scaled with the selected font size.
    func scaledFrame(_ breadth: CGFloat?, _ height: CGFloat?, alignment: Alignment = .center) -> some View {
        modifier(ScaledFrame(breadth: breadth, height: height, frameAlignment: alignment))
    }
    /// Like `.frame(minWidth:maxWidth:)`, but scaled with the selected font size.
    func scaledFrame(min: CGFloat? = nil, max: CGFloat? = nil, alignment: Alignment = .center) -> some View {
        modifier(ScaledFrame(minBreadth: min, maxBreadth: max, frameAlignment: alignment))
    }
    /// Like `.font(.headline)` etc., but with the selected font size.
    func scaledFont(_ textStyle: Font.TextStyle, _ fontWeight: Font.Weight? = nil, design: Font.Design? = nil) -> some View {
        modifier(ScaledFontStyle(pointSize: FontScale.base(textStyle), fontWeight: fontWeight ?? (textStyle == .headline ? .bold : nil), design: design))
    }
    /// Fixed base size in points, scaled with the selected font size.
    func scaledFont(pointSize: CGFloat, _ fontWeight: Font.Weight? = nil, design: Font.Design? = nil) -> some View {
        modifier(ScaledFontStyle(pointSize: pointSize, fontWeight: fontWeight, design: design))
    }
    /// Set base font and factor for a whole area.
    func fontSize(_ level: Int) -> some View {
        let f = FontScale.factor(level)
        return environment(\.fontFactor, f)
            .font(.system(size: (13 * f).rounded()))
            .controlSize(f >= 1.3 ? .large : .regular)
            .groupBoxStyle(BoxStyle())
    }
}

/// Language of the app (Settings ⌘,): „auto“ follows macOS, otherwise de, it or en. Sets `Language.standard` (ReefCore)
/// for number format, local calculations and the `X-Language` header to the server.
enum LanguageChoice {
    static let defaultsKey = "language"
    /// Language at app start (the macOS system menus stay in this language until restart).
    nonisolated(unsafe) static var atStartup = "auto"

    static func effective(_ choice: String) -> Language {
        if let s = Language(rawValue: choice) { return s }
        // “Automatic”: languages of macOS (global), not the app's own AppleLanguages setting
        let global = UserDefaults(suiteName: UserDefaults.globalDomain)?.stringArray(forKey: "AppleLanguages") ?? Locale.preferredLanguages
        return Language.detect(global)
    }

    /// Tells macOS the app's language (the app's `AppleLanguages`). macOS uses it to translate the system menus
    /// (File, Edit, View, Window, Help) – effective from the next start. „auto“ removes the setting.
    static func setSystemLanguage(_ choice: String) {
        if let s = Language(rawValue: choice) { UserDefaults.standard.set([s.rawValue], forKey: "AppleLanguages") }
        else { UserDefaults.standard.removeObject(forKey: "AppleLanguages") }
    }

    /// Restarts the app (for the system menus in the new language).
    static func restart() {
        let c = NSWorkspace.OpenConfiguration()
        c.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: c) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }
}

@main
struct ReefVistaApp: App {
    @State private var dataStore = DataStore()
    @AppStorage(FontScale.defaultsKey) private var scaledFont = FontScale.standard
    @AppStorage(LanguageChoice.defaultsKey) private var languageChoice = "auto"
    @AppStorage(Units.defaultsKey) private var units = "metric"
    /// Light or dark regardless of the system, only from the launch argument `-appearance light|dark` (for screenshots of
    /// both modes, like `-start` and `-language`); otherwise the app follows the system.
    private let launchScheme: ColorScheme? = switch UserDefaults.standard.string(forKey: "appearance") {
    case "dark": .dark
    case "light": .light
    default: nil
    }

    init() {
        let choice = UserDefaults.standard.string(forKey: LanguageChoice.defaultsKey) ?? "auto"
        LanguageChoice.atStartup = choice
        LanguageChoice.setSystemLanguage(choice)
        Language.standard = LanguageChoice.effective(choice)
        NumberFormat.standardLocale = .autoupdatingCurrent   // numbers and dates in the region format of macOS
        UnitSystem.standard = Units.imperial ? .imperial : .metric   // messages of the local calculators
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(dataStore)
                .environment(\.locale, regionLocale)   // date pickers and formatted values in the region format
                .fontSize(scaledFont)
                .preferredColorScheme(launchScheme)
                .id(languageChoice + units)   // rebuild everything on a change of language or units
                .onChange(of: languageChoice) { _, new in
                    Language.standard = LanguageChoice.effective(new)
                    LanguageChoice.setSystemLanguage(new)
                    Task { await dataStore.load() }   // names and messages from the server in the new language
                }
                .onChange(of: units) { old, new in
                    UnitSystem.standard = Units.imperial ? .imperial : .metric
                    // an open measurement form holds the temperature in the old unit: convert it, or saving would store a wrong value
                    if old != new, let t = dataStore.entryForm?.temperature {
                        dataStore.entryForm?.temperature = new == "imperial" ? t * 9 / 5 + 32 : (((t - 32) * 5 / 9) * 1e6).rounded() / 1e6
                    }
                    Task { await dataStore.load() }   // values converted again for the new units
                }
        }
        .defaultSize(width: 1180, height: 820)
        .defaultLaunchBehavior(.presented)   // always open the main window at start
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button(tr("app.about")) { AboutPanel.show() }
                Button(tr("app.checkForUpdates")) { dataStore.checkForUpdates() }
                    .disabled(dataStore.loadState != .ready)
            }
            CommandGroup(replacing: .help) {
                HelpMenuButton()
                // the website (since 2026-12-11), where a Mac app usually has it
                Button(tr("app.website")) { if let u = URL(string: AppVersion.websiteURL(Language.current)) { NSWorkspace.shared.open(u) } }
            }
            CommandGroup(after: .newItem) {
                Button(tr("common.newMeasurement")) { dataStore.entryForm = MeasurementRecord(time: Date().timeIntervalSince1970) }
                    .keyboardShortcut("n")
                    .disabled(dataStore.loadState != .ready || dataStore.tankDissolved)
            }
            CommandGroup(after: .toolbar) {
                Button(tr("common.reload")) { Task { await dataStore.load() } }
                    .keyboardShortcut("r")
                Divider()
                Button(tr("app.largerText")) { scaledFont = min(scaledFont + 1, FontScale.levels - 1) }
                    .keyboardShortcut("+")
                    .disabled(scaledFont >= FontScale.levels - 1)
                Button(tr("app.smallerText")) { scaledFont = max(scaledFont - 1, 0) }
                    .keyboardShortcut("-")
                    .disabled(scaledFont <= 0)
                Button(tr("app.normalTextSize")) { scaledFont = FontScale.standard }
                    .keyboardShortcut("0")
                    .disabled(scaledFont == FontScale.standard)
            }
        }

        // help window (since 2026-12-03): menu Help and the „?“ buttons
        Window(tr("help.title"), id: "help") {
            HelpView()
                .environment(dataStore)
                .environment(\.locale, regionLocale)   // date pickers and formatted values in the region format
                .fontSize(scaledFont)
                .id(languageChoice + units)
        }
        .defaultSize(width: 980, height: 720)

        Settings {
            ConnectionView()
                .environment(dataStore)
                .environment(\.locale, regionLocale)   // date pickers and formatted values in the region format
                .fontSize(scaledFont)
                .id(languageChoice + units)
        }
    }
}

struct ContentView: View {
    @Environment(DataStore.self) private var dataStore
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @Environment(\.fontFactor) private var fontFactor
    /// Visibility of the sidebar; own button instead of the system button (which has a glass capsule on macOS 26).
    @State private var cols: NavigationSplitViewVisibility = .all
    /// First-time setup when no server address is known yet (`FirstSetup.needed`).
    @State private var setupShown = FirstSetup.needed
    @AppStorage("sidebar.order") private var sidebarOrder = ""
    @AppStorage("sidebar.hidden") private var sidebarHidden = ""

    /// The movable sections that are shown, in the chosen order (`SidebarLayout`).
    private var shownSections: [Area] {
        let hidden = SidebarLayout.hidden(sidebarHidden)
        return SidebarLayout.order(sidebarOrder).filter { !hidden.contains($0) }
    }

    private func sidebarRow(_ b: Area) -> some View {
        Label(b.name, systemImage: b.symbol).scaledFont(.body).tag(b)
            .contextMenu { sidebarMenu(b) }
    }

    /// Context menu of every sidebar row: hide this section, show a hidden one again, reset order and visibility.
    @ViewBuilder private func sidebarMenu(_ b: Area) -> some View {
        let hidden = SidebarLayout.order(sidebarOrder).filter(SidebarLayout.hidden(sidebarHidden).contains)
        if SidebarLayout.movable.contains(b) {
            Button(tr("sidebar.hide", ["name": b.name])) {
                sidebarHidden = SidebarLayout.text(hidden + [b])
                if dataStore.area == b { dataStore.area = .overview }
            }
        }
        if !hidden.isEmpty {
            Menu(tr("sidebar.showHidden")) {
                ForEach(hidden) { h in
                    Button(h.name) { sidebarHidden = SidebarLayout.text(hidden.filter { $0 != h }) }
                }
            }
        }
        if !sidebarOrder.isEmpty || !sidebarHidden.isEmpty {
            Divider()
            Button(tr("sidebar.reset")) { sidebarOrder = ""; sidebarHidden = "" }
        }
    }

    /// Dragging in the sidebar moves among the shown sections; hidden ones keep their place in the saved order.
    private func moveSections(from source: IndexSet, to destination: Int) {
        var shown = shownSections
        shown.move(fromOffsets: source, toOffset: destination)
        var next = shown.makeIterator()
        sidebarOrder = SidebarLayout.text(SidebarLayout.order(sidebarOrder).map { shownSections.contains($0) ? next.next()! : $0 })
    }

    var body: some View {
        @Bindable var dataStore = dataStore
        NavigationSplitView(columnVisibility: $cols) {
            List(selection: $dataStore.area) {
                sidebarRow(.overview)
                ForEach(shownSections) { sidebarRow($0) }
                    .onMove(perform: moveSections)
                sidebarRow(.settings)
            }
            .navigationSplitViewColumnWidth(min: 180 * fontFactor, ideal: 200 * fontFactor)
            .environment(\.sidebarRowSize, fontFactor >= 1.2 ? .large : fontFactor < 0.95 ? .small : .medium)
            .safeAreaInset(edge: .top) { tankPicker }
            .safeAreaInset(edge: .bottom) { connectionRow }
            .toolbar(removing: .sidebarToggle)
            .toolbar {
                // Stays next to the window buttons even when the sidebar is collapsed.
                ToolbarElement { SidebarButton(columns: $cols) }
            }
        } detail: {
            innerContent
                .safeAreaInset(edge: .top, spacing: 0) { VStack(spacing: 0) { NewsBar(); OfflineBar() } }
        }
        .safeAreaInset(edge: .bottom) { TimerBar() }
        .task {
            // start with the help open at a page, for checking (`--args -startHelp dosing`)
            if let page = UserDefaults.standard.string(forKey: "startHelp") { HelpNavigator.shared.page = page; openWindow(id: "help") }
            // start with the Settings window (⌘,) open, for checking (`--args -startSettingsWindow YES`)
            if UserDefaults.standard.bool(forKey: "startSettingsWindow") { openSettings() }
            // fixed window size for screenshots (`--args -windowSize 1280x800`, like -appearance); otherwise the saved size
            if let size = UserDefaults.standard.string(forKey: "windowSize")?.split(separator: "x").compactMap({ Double($0) }), size.count == 2,
               let window = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }) {
                window.setFrame(NSRect(x: 40, y: 60, width: size[0], height: size[1]), display: true)
            }
            await dataStore.load()
        }
        // the server checks for new versions about once a day: look at its result every 3 hours and when the app comes to the front
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3 * 3600))
                await dataStore.refreshUpdateState()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task {
                await dataStore.appBecameActive()   // readings entered on another device meanwhile
                await dataStore.refreshUpdateState()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            dataStore.appResigned()
        }
        .sheet(isPresented: $setupShown) { SetupView().environment(dataStore) }
        .sheet(item: $dataStore.entryForm) { m in
            MeasurementForm(measurement: m)
                .environment(dataStore)
        }
    }

    @ViewBuilder private var innerContent: some View {
        switch dataStore.loadState {
        case .loading:
            ProgressView(tr("app.connectingToServer")).frame(maxWidth: .infinity, maxHeight: .infinity)
        case .login:
            LoginView()
        case .failure(let text):
            ContentUnavailableView {
                Label(tr("app.noConnection"), systemImage: "wifi.exclamationmark")
            } description: {
                Text(text)
            } actions: {
                Button(tr("app.tryAgain")) { Task { await dataStore.load(reconnect: true) } }
                SettingsLink { Text(tr("common.connectionSettings")) }
            }
        case .ready:
            switch dataStore.area ?? .overview {
            case .overview: NavigationStack { OverviewView() }
            case .history: NavigationStack { HistoryView() }
            case .measurements: NavigationStack { MeasurementsView() }
            case .icp: ICPArea()
            case .dose: NavigationStack { DosingView() }
            case .salt: NavigationStack { SaltView() }
            case .tests: TestsArea()
            case .settings: NavigationStack { SettingsView() }
            }
        }
    }

    /// Tank switcher above the sections (only with more than one tank; not offline, because the data comes from the server).
    @ViewBuilder private var tankPicker: some View {
        if dataStore.tanks.count > 1 {
            Picker(tr("tanks.tank"), selection: Binding(get: { dataStore.tankId ?? 0 }, set: { id in Task { await dataStore.switchTank(id) } })) {
                ForEach(dataStore.tanks) { Text($0.label).tag($0.id) }
            }
            .pickerStyle(.menu)
            .disabled(dataStore.offline)
            .help(dataStore.offline ? tr("tanks.offlineNoSwitch") : tr("tanks.switchHelp"))
            .padding(.horizontal, 12).padding(.vertical, 6)
        }
    }

    private var connectionRow: some View {
        VStack(alignment: .leading, spacing: 4) {
        HStack(spacing: 6) {
            Circle().fill(dataStore.loadState == .ready && !dataStore.offline && !dataStore.serverTooOld ? Color.green : Color.orange).scaledFrame(7, 7)
            Text(dataStore.offline ? tr("app.offline") : dataStore.serverTooOld ? tr("app.serverTooOld")
                 : dataStore.loadState == .ready ? tr("app.connectedTo", ["via": dataStore.api.via]) : tr("app.notConnected"))
                .scaledFont(.caption).foregroundStyle(.secondary)
                .help(dataStore.serverTooOld ? tr("app.serverTooOldHelp") : "")
            Spacer()
        }
        // the server is newer than this app: link to the release page with the matching Mac app (since 2026-12-02)
        if dataStore.appOutdated, !dataStore.serverTooOld, let u = URL(string: AppVersion.releasesURL) {
            Button(tr("app.newAppAvailable")) { NSWorkspace.shared.open(u) }
                .buttonStyle(.link).scaledFont(.caption)
                .help(tr("app.newAppHelp", ["server": dataStore.serverVersion.map { $0.label ?? $0.version } ?? "", "app": AppVersion.label]))
        }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
    }
}

/// Notice at the top of the window: without connection (state as of …, queued measurements) or rejected measurement.
struct OfflineBar: View {
    @Environment(DataStore.self) private var dataStore
    @State private var connecting = false
    var body: some View {
        if dataStore.offline || dataStore.queueError != nil || dataStore.saveError != nil {
            HStack(spacing: 10) {
                Image(systemName: dataStore.offline ? "wifi.slash" : "exclamationmark.triangle.fill").foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    if dataStore.offline {
                        Text(tr("app.offlineDataAsOf", ["date": dataStore.snapshotTime.map(dateTimeText) ?? "–"])).bold()
                        Text(dataStore.queue.isEmpty
                             ? tr("app.offlineStillWorks")
                             : dataStore.queue.count == 1
                                ? tr("app.oneQueued")
                                : tr("app.manyQueued", ["n": "\(dataStore.queue.count)"]))
                            .scaledFont(.caption).foregroundStyle(.secondary)
                    }
                    if let f = dataStore.queueError { Text(f).scaledFont(.caption).foregroundStyle(.orange) }
                    if let f = dataStore.saveError { Text(f).scaledFont(.caption).foregroundStyle(.orange) }
                }
                Spacer()
                Button(connecting ? tr("app.connecting") : tr("app.reconnect")) {
                    Task { connecting = true; await dataStore.load(reconnect: true); connecting = false }
                }
                .disabled(connecting)
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(Color.orange.opacity(0.12))
            .overlay(alignment: .bottom) { Divider() }
        }
    }
}

// MARK: - Login

/// Login to the server (only needed via the internet address; free on the home network).
struct LoginView: View {
    @Environment(DataStore.self) private var dataStore
    @AppStorage(ConnectionSetting.user) private var user = ""
    @State private var passwordText = ""
    @State private var failure: String?
    @State private var running = false

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "lock.shield").scaledFont(pointSize: 44).foregroundStyle(.tint)
            Text(verbatim: "ReefVista").scaledFont(.largeTitle, .bold)
            Text(tr("app.signInRequired", ["via": dataStore.api.via]))
                .multilineTextAlignment(.center).foregroundStyle(.secondary).scaledFrame(max: 380)
            Form {
                TextField(tr("common.user"), text: $user).textContentType(.username)
                SecureField(tr("app.password"), text: $passwordText).textContentType(.password)
                    .onSubmit { Task { await login() } }
                if let failure { Text(failure).foregroundStyle(.red) }
            }
            .formStyle(.grouped)
            .frame(maxWidth: 380, maxHeight: 170)
            HStack {
                SettingsLink { Text(tr("app.connectionMenu")) }
                // On first start macOS first asks for access to the local network
                Button(tr("app.reconnectFresh")) { Task { await dataStore.load(reconnect: true) } }
                Button(tr("app.signIn")) { Task { await login() } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(user.isEmpty || passwordText.isEmpty || running)
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func login() async {
        running = true
        defer { running = false }
        do {
            try await dataStore.api.login(user: user.trimmingCharacters(in: .whitespaces), passwordText: passwordText)
            passwordText = ""
            failure = nil
            await dataStore.load()
        } catch APIError.notLoggedIn {
            failure = tr("app.wrongCredentials")
        } catch {
            failure = error.localizedDescription
        }
    }
}

// MARK: - Settings (connection)

/// Settings window (⌘,): connection to the server, font size and timer sound of this Mac. Tank, target ranges, test parameters,
/// dosing and salts are in the “Settings” section and apply to all devices.
struct ConnectionView: View {
    @Environment(DataStore.self) private var dataStore
    @AppStorage(ConnectionSetting.mode) private var mode = ConnectionMode.auto
    @AppStorage(ConnectionSetting.home) private var home = ConnectionSetting.homeDefault
    @AppStorage(ConnectionSetting.external) private var external = ConnectionSetting.externalDefault
    @AppStorage(FontScale.defaultsKey) private var scaledFont = FontScale.standard
    @AppStorage(LanguageChoice.defaultsKey) private var languageChoice = "auto"
    @AppStorage(TimerSound.defaultsKey) private var timerSound = TimerSound.standard
    @AppStorage(TimerSound.volumeKey) private var timerVolume = 1.0
    @AppStorage(Units.defaultsKey) private var units = "metric"
    @State private var loggedIn: String?

    var body: some View {
        Form {
            Section {
                Picker(tr("app.language"), selection: $languageChoice) {
                    Text(tr("app.automaticMacOS")).tag("auto")
                    ForEach(Language.allCases) { Text($0.nativeName).tag($0.rawValue) }
                }
                if languageChoice != LanguageChoice.atStartup {
                    HStack {
                        Text(tr("app.menuBarRestartNote"))
                            .scaledFont(.callout).foregroundStyle(.secondary)
                        Spacer()
                        Button(tr("app.restartNow")) { LanguageChoice.restart() }
                    }
                }
                LabeledContent {
                    Text(fmt(1234.5, 1) + " · " + dateTimeText(Date().timeIntervalSince1970)).monospacedDigit()
                } label: {
                    Text(tr("app.numberFormat"))
                    Text(tr("app.numberFormatHelp"))   // numbers and dates follow macOS, not the app language (since 2026-12-05)
                }
                Picker(tr("app.textSize"), selection: $scaledFont) {
                    ForEach(FontScale.names.indices, id: \.self) { Text(FontScale.names[$0]).tag($0) }
                }
            } header: {
                Text(tr("app.view"))
            } footer: {
                Text(tr("app.textSizeHelp"))
            }
            Section {
                Picker(tr("app.units"), selection: $units) {
                    Text(tr("app.units.metric")).tag("metric")
                    Text(tr("app.units.imperial")).tag("imperial")
                }
            } footer: {
                Text(tr("app.unitsHelp"))
            }
            Section {
                Picker(tr("app.alarmSound"), selection: soundChoice) {
                    Text(tr("app.noSound")).tag(TimerSound.silent)
                    Section(tr("app.alertSounds")) {
                        ForEach(TimerSound.alertSounds) { Text($0.name).tag($0.id) }
                    }
                    let ringtones = TimerSound.ringtones, encore = TimerSound.encoreRingtones
                    if !ringtones.isEmpty {
                        Section(tr("app.ringtones")) {
                            ForEach(ringtones) { Text($0.name).tag($0.id) }
                        }
                    }
                    if !encore.isEmpty {
                        Section(tr("app.ringtonesEncore")) {
                            ForEach(encore) { Text($0.name).tag($0.id) }
                        }
                    }
                }
                .onChange(of: timerSound) { TimerSound.play(timerSound, volume: timerVolume) }
                if !timerSound.isEmpty {
                    LabeledContent(tr("app.volume")) {
                        HStack {
                            Image(systemName: "speaker.fill").foregroundStyle(.secondary)
                            Slider(value: $timerVolume, in: 0.1...1) { editing in
                                if !editing { TimerSound.play(timerSound, volume: timerVolume) }
                            }
                            Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
                            Button { TimerSound.play(timerSound, volume: timerVolume) } label: { Label(tr("app.playSound"), systemImage: "speaker.wave.2") }
                        }
                    }
                }
            } header: {
                Text(tr("app.timer"))
            } footer: {
                Text(tr("app.timerSoundHelp"))
            }
            Section {
                Picker(tr("app.findServer"), selection: $mode) {
                    ForEach(ConnectionMode.allCases) { Text($0.name).tag($0) }
                }
                TextField(tr("common.homeNetwork"), text: $home)
                TextField(tr("app.internet"), text: $external)
            } header: {
                Text(tr("app.connection"))
            } footer: {
                Text(tr("app.automaticHelp"))
            }
            Section(tr("app.status")) {
                LabeledContent(tr("common.connectedVia"), value: dataStore.api.via)
                if dataStore.api.homeMismatch {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(tr("connection.otherServerAtHome")).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                        Button(tr("connection.trustNewServer")) {
                            dataStore.api.trustNewHomeServer()
                            Task { await dataStore.load(reconnect: true); await checkAuthentication() }
                        }
                        Text(tr("connection.trustNewServerHint")).scaledFont(.caption).foregroundStyle(.secondary)
                    }
                }
                if let loggedIn { LabeledContent(tr("common.signedInAs"), value: loggedIn) }
                HStack {
                    Button(tr("app.reconnectFresh")) { Task { await dataStore.load(reconnect: true); await checkAuthentication() } }
                    if loggedIn != nil {
                        Button(tr("common.signOut")) {
                            Task { await dataStore.api.logout(); loggedIn = nil; await dataStore.load(reconnect: true) }
                        }
                    }
                    Spacer()
                    if let base = dataStore.api.base {
                        Link(tr("app.openWebApp"), destination: base)
                    }
                }
            }
            Section {
                Text(tr("app.settingsInApp"))
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .scaledFrame(520, nil)
        .task { await checkAuthentication() }
    }

    /// Selected sound; a choice this Mac does not have shows (and plays) the default.
    private var soundChoice: Binding<String> {
        Binding(get: { TimerSound.isAvailable(timerSound) ? timerSound : TimerSound.standard }, set: { timerSound = $0 })
    }

    private func checkAuthentication() async {
        loggedIn = (try? await dataStore.api.me())?.user
    }
}
