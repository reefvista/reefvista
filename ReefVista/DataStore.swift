import Foundation
import ReefCore

/// Sidebar sections.
enum Area: String, CaseIterable, Identifiable, Hashable {
    case overview, history, measurements, icp, dose = "dosing", tests, salt, settings   // same order as the web app
    var id: String { rawValue }
    var name: String {
        switch self {
        case .overview: tr("store.overview")
        case .history: tr("common.history")
        case .measurements: tr("common.measurements")
        case .icp: tr("common.icpAnalyses")
        case .dose: tr("common.dosingCalculator")
        case .salt: tr("common.saltCalculator")
        case .tests: tr("common.waterTests")
        case .settings: tr("common.settings")
        }
    }
    var symbol: String {
        switch self {
        case .overview: "gauge.with.dots.needle.67percent"
        case .history: "chart.xyaxis.line"
        case .measurements: "list.bullet.rectangle"
        case .icp: "testtube.2"
        case .dose: "drop.fill"
        case .salt: "shippingbox.fill"
        case .tests: "flask"   // like the flask icon of the web app
        case .settings: "gearshape"
        }
    }
}

/// Order and visibility of the sidebar sections, per Mac (UserDefaults `sidebar.order` and `sidebar.hidden`, comma-separated area ids; since
/// 2026-12-15, like Settings → Menu of the web app). The overview stays first, the settings last; the sections in between can be dragged and
/// hidden (context menu of the sidebar).
enum SidebarLayout {
    static let movable: [Area] = [.history, .measurements, .icp, .dose, .tests, .salt]
    static func order(_ saved: String) -> [Area] {
        var seen = Set<Area>()
        let chosen = ids(saved).filter { seen.insert($0).inserted }
        return chosen + movable.filter { !chosen.contains($0) }
    }
    static func hidden(_ saved: String) -> Set<Area> { Set(ids(saved)) }
    static func text(_ areas: [Area]) -> String { areas.map(\.rawValue).joined(separator: ",") }
    private static func ids(_ saved: String) -> [Area] {
        saved.split(separator: ",").compactMap { Area(rawValue: String($0)) }.filter(movable.contains)
    }
}

/// All data from the server (like the object `S` in app.js) and the navigation state.
@Observable
final class DataStore {
    enum LoadState: Equatable { case loading, ready, login, failure(String) }

    let api = ReefAPI()
    var loadState = LoadState.loading

    var overview: Overview?
    var measurements: [MeasurementRecord] = []
    var agent: [AgentInfo] = [] { didSet { productsCache = nil } }
    var salts: [SaltProfile] = []
    var testInstructions: [TestInstruction] = []
    var icp: [ICPAnalysis] = []
    var icpElements: [ICPElement] = []
    /// Values by ID (from `overview.parameters`).
    var parameters: [String: ValueInfo] = [:]
    /// Full settings and dosing profiles: basis of the calculators (calculation runs on the Mac with ReefCore).
    var fullSettings: FullSettings? {
        didSet {
            if oldValue?.agent != fullSettings?.agent { productsCache = nil }
            if let s = fullSettings?.agent.doseStepMl { DoseStep.ml = s }
        }
    }
    @ObservationIgnored private var agentSaveTask: Task<Void, Never>?
    /// Agent settings before the first change that is not saved yet (only the changes against it are written, see `ReefAPI.saveAgentSettings`).
    @ObservationIgnored private var agentSaveBase: AgentSettings?
    @ObservationIgnored private var agentSaveRunning: Task<Void, Never>?
    var dosingProfiles: [DosingProfile] = [] { didSet { productsCache = nil } }
    /// Additives catalog of the server (since 2026-11-28), for the dosing calculator.
    var additives: [Additive] = [] { didSet { productsCache = nil } }
    /// Catalog of further values (including switched-off ones), for names of switched-off values in the water tests
    var additionalCatalog: [AdditionalParameter] = []

    /// No connection: display from the cache (state as of `snapshotTime`).
    var offline = false
    /// Version of the server (`/api/version`); `nil` = not known (older server without the endpoint, or not loaded yet).
    var serverVersion: ServerVersion?
    /// Result of the server's voluntary check for new versions (`/api/update`), nil on older servers.
    var updateState: UpdateState?
    /// Server version at the last „What's new“ (since 2026-12-11, per Mac): another version on the server shows the notice once.
    var seenVersion: String? = UserDefaults.standard.string(forKey: "news.seenVersion") {
        didSet { UserDefaults.standard.set(seenVersion, forKey: "news.seenVersion") }
    }
    /// Version the server was updated to since the last visit; nil on the first start (it only remembers the version).
    var updatedTo: String? {
        guard let v = serverVersion.map({ $0.label ?? $0.version }), let seen = seenVersion, seen != v else { return nil }
        return v
    }
    func markVersionSeen() { if let v = serverVersion.map({ $0.label ?? $0.version }) { seenVersion = v } }
    /// Later version the bar at the top offers (since 2026-12-12): the one the update check found, unless hidden with ✕ for it.
    var laterVersion: UpdateState.Release? {
        guard let u = updateState, u.newer, let r = u.latest, UserDefaults.standard.string(forKey: "update.dismissed") != r.label else { return nil }
        _ = updateDismissedTick
        return r
    }
    /// Changes when ✕ hides the offered version, so the bar disappears (UserDefaults is not observed).
    var updateDismissedTick = 0
    func dismissLaterVersion() {
        UserDefaults.standard.set(updateState?.latest?.label, forKey: "update.dismissed")
        updateDismissedTick += 1
    }
    /// Progress of an update started from the app (bar at the top or Settings → Data).
    var updateProgress: String?
    private struct NoBody: Encodable {}
    /// Starts the update on the server, then asks until the server's next start has settled it (installed or failed) and loads
    /// everything again from the new server (like `waitForUpdate` in app.js).
    func installUpdate() async throws {
        updateProgress = tr("update.installLoading")
        do {
            let state: UpdateState = try await api.send("update/install", method: "POST", NoBody())
            updateState = state
            updateProgress = tr("update.installStarted", ["version": state.install?.label ?? state.latest?.label ?? ""])
        } catch {
            updateProgress = nil
            throw error
        }
        let until = Date().addingTimeInterval(10 * 60)
        try? await Task.sleep(for: .seconds(5))
        while Date() < until {
            if let u: UpdateState = try? await api.get("update"), let i = u.install, i.state != "running" {
                updateProgress = nil
                await load(reconnect: true)
                return
            }
            try? await Task.sleep(for: .seconds(3))
        }
        updateProgress = nil
    }
    @ObservationIgnored private var updateStateFetched: Date?
    /// Voluntary anonymous usage statistics (since 2026-12-09); older servers have none
    var usageState: UsageStatsState?
    @ObservationIgnored private var inactiveSince: Date?
    /// The app went to the background (another app in front).
    func appResigned() { inactiveSince = Date() }
    /// Back in front after at least a minute (since 2026-12-11): values entered on another device appear without “Reload”. Only the
    /// readings (overview, measurements, ICP), like after a new measurement; open forms keep their own state.
    func appBecameActive() async {
        guard let since = inactiveSince else { return }
        inactiveSince = nil
        guard Date().timeIntervalSince(since) >= 60, loadState == .ready, !offline else { return }
        await loadReadings()
    }

    /// Fetches only the update state (since 2026-12-11): every few hours and when the app comes to the front, so an app left open
    /// learns of a new version without a full reload. At most every 10 minutes; nothing while offline or not loaded.
    func refreshUpdateState() async {
        guard loadState == .ready, !offline else { return }
        if let t = updateStateFetched, Date().timeIntervalSince(t) < 600 { return }
        updateStateFetched = Date()
        if let state: UpdateState = try? await api.get("update") { updateState = state }
    }
    /// The server is older than this app needs (lower API version, or too old to report one).
    var serverTooOld: Bool { loadState == .ready && !offline && (serverVersion?.apiVersion ?? 0) < AppVersion.apiVersion }
    /// The server has a later version than this app (since 2026-12-02): a new Mac app is on the release page. Asks only the own server.
    /// Betas of one version are compared by their stage; a server before 2026-12-08 does not send its stage, then only the number counts.
    var appOutdated: Bool {
        guard loadState == .ready, !offline, let s = serverVersion else { return false }
        let knowsStage = s.stage != nil || s.label == nil || s.label == s.version
        return knowsStage ? AppVersion.isNewer(s.version, stage: s.stage, than: AppVersion.version, stage: AppVersion.stage)
                          : AppVersion.isNewer(s.version, than: AppVersion.version)
    }
    var snapshotTime: Double?
    /// New measurements taken offline; sent as soon as the server is reachable.
    var queue: [MeasurementRecord] = Cache.loadQueue()
    @ObservationIgnored private var reconnectTask: Task<Void, Never>?

    // Navigation
    var area: Area? = .overview
    var historyValue = "calcium"
    /// Two values shown together in the history (since 2026-12-11); nil = one value (`historyValue`).
    var historyPair: [String]?
    var icpPath: [ICPDestination] = []
    var testPath: [String] = []
    /// The two paths as bound by the navigation stacks (see `Page`).
    var testPages: [Page] {
        get { testPath.map(Page.test) }
        set { testPath = newValue.compactMap { if case .test(let id) = $0 { id } else { nil } } }
    }
    var icpPages: [Page] {
        get { icpPath.map(Page.icp) }
        set { icpPath = newValue.compactMap { if case .icp(let d) = $0 { d } else { nil } } }
    }
    /// Settings section to jump to the next time they are opened (e.g. `testParameters`).
    var settingsJump: String?

    /// App menu → Check for Updates… (since 2026-12-16): opens Settings → Data, where the result, the update steps and the install button
    /// are, and lets the server check right away when its update check is switched on (otherwise the switch is right there).
    func checkForUpdates() {
        settingsJump = "data"; area = .settings
        guard loadState == .ready, !offline, let u = updateState, u.supported, u.enabled else { return }
        struct Nothing: Encodable {}
        Task { if let state: UpdateState = try? await api.send("update/check", method: "POST", Nothing()) { updateState = state } }
    }
    /// Measurement currently being edited in the form (`Measurement(time:)` without ID = new).
    var entryForm: MeasurementRecord?

    let timers = TestTimers()

    /// Start view, e.g. `open ReefVista.app --args -start history -startParameter kh` (for checking the views).
    init() {
        let d = UserDefaults.standard
        if let b = d.string(forKey: "start").flatMap(Area.init(rawValue:)) { area = b }
        if let w = d.string(forKey: "startParameter") {
            // „nitrate+phosphate“ opens the history of two values (since 2026-12-11)
            if w.contains("+") { historyPair = w.split(separator: "+").map(String.init) } else { historyValue = w }
        }
        if let z = d.string(forKey: "startICP") { icpPath = [z.hasPrefix("el:") ? .element(String(z.dropFirst(3))) : .analysis(z)] }
        if let t = d.string(forKey: "startTest") { testPath = [t] }
    }

    var basicSettings: BasicSettings? { overview?.settings }

    // MARK: Tanks

    /// All tanks (from the overview); the switcher appears with more than one.
    var tanks: [TankInfo] { overview?.tanks ?? [] }
    var tankId: Int? { overview?.tankId ?? api.tankId }

    /// Shows tank `id`: detail views of the previous tank are closed, then everything is loaded for it.
    func switchTank(_ id: Int) async {
        guard id != tankId else { return }
        api.tankId = id
        icpPath = []
        entryForm = nil
        await load()
    }

    /// Creates a tank (name and volume; the rest as in the tank shown) and shows it.
    func createTank(name: String, volume: Double) async throws {
        struct New: Encodable { var name: String; var volume: Double }
        let t: TankInfo = try await api.send("tanks", New(name: name, volume: volume))
        await switchTank(t.id)
    }

    /// The tank shown, and whether it was dissolved (since 2026-12-11): then it is read-only.
    var currentTank: TankInfo? { tanks.first { $0.id == tankId } }
    var tankDissolved: Bool { currentTank?.dissolvedOn != nil }
    /// End of the time axis of the history: now, for a dissolved tank the end of the dissolution day („3 months“ = the three months
    /// before it; like the web app).
    var historyEnd: Double {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"   // local day, ends at 23:59:59 here
        guard let d = currentTank?.dissolvedOn, let day = f.date(from: d) else { return Date().timeIntervalSince1970 }
        return day.timeIntervalSince1970 + 86_399
    }
    /// Dissolves the tank shown on `day` (ISO) or, with nil, puts it back in use; then everything is loaded again (list, read-only state).
    func setTankDissolved(_ day: String?) async throws {
        _ = try await api.changeSettings(tank: tankId) { json in
            if let day { json["dissolvedOn"] = day } else { json.removeValue(forKey: "dissolvedOn") }
        }
        await load()
    }

    /// Deletes the tank shown with its measurements and ICP analyses, then shows the first remaining tank.
    func deleteTank() async throws {
        guard let id = tankId, let other = tanks.first(where: { $0.id != id }) else { return }
        try await api.performDelete("tanks/\(id)")
        await switchTank(other.id)
    }

    // MARK: Loading

    /// Reloads everything; connects on first use (home network or internet). Queued measurements go to the
    /// server first. Without a connection the app shows the last state from the cache and retries
    /// every minute.
    func load(reconnect: Bool = false) async {
        if overview == nil { loadState = .loading }
        // tank asked for when this load started: if another tank is chosen meanwhile, a later load shows it and this one must not
        // put the old tank back (code review 21)
        let requested = api.tankId
        do {
            if reconnect || offline || api.base == nil { try await api.connect() }
            try await sendQueue()
            async let u: Overview = api.get("overview")
            async let m: [MeasurementRecord] = api.get("measurements")
            async let mi: [AgentInfo] = api.get("agents")
            async let sa: [SaltProfile] = api.get("salts")
            async let mt: [TestInstruction] = api.get("test-instructions")
            async let ic: [ICPAnalysis] = api.get("icp")
            async let ie: [ICPElement] = api.get("icp/elements")
            async let ev: FullSettings = api.get("settings")
            async let dp: [DosingProfile] = api.get("dosing-profiles")
            async let zk: [AdditionalParameter] = api.get("additional-parameters")
            async let ad: [Additive]? = try? api.get("additives")   // older servers have no additives
            let state = try await Snapshot(time: Date().timeIntervalSince1970, overview: u, measurements: m, agent: mi, salts: sa,
                                        testInstructions: mt, icp: ic, icpElements: ie, settings: ev, dosingProfiles: dp, additionalParameters: zk,
                                        additives: await ad)
            guard api.tankId == requested else { return }
            if let t = state.overview.tankId, t != api.tankId { api.tankId = t }
            apply(state)
            serverVersion = try? await api.get("version")
            if seenVersion == nil { markVersionSeen() }
            updateState = try? await api.get("update")   // voluntary update check (since 2026-12-08); older servers have none
            updateStateFetched = Date()
            usageState = try? await api.get("usage-stats")
            // No internet address on this Mac: take the one the server knows (set up in the web or Mac app)
            if ConnectionSetting.externalDefault.isEmpty, (UserDefaults.standard.string(forKey: ConnectionSetting.external) ?? "").isEmpty,
               let s: SetupState = try? await api.get("setup"), let i = s.internetAddress, !i.isEmpty {
                UserDefaults.standard.set(i, forKey: ConnectionSetting.external)
            }
            offline = false
            reconnectTask?.cancel()
            Cache.persist(state)
            loadState = .ready
        } catch is CancellationError {
            return   // the view that asked is gone: no statement about the connection
        } catch APIError.notLoggedIn {
            loadState = .login
        } catch APIError.noConnection(let text) {
            if goOffline() { return }
            loadState = .failure(text)
        } catch {
            loadState = .failure(error.localizedDescription)
        }
    }

    /// After a measurement, test result or ICP analysis was saved or deleted (since 2026-12-06): only overview, measurements and ICP
    /// analyses again, not the catalogs (agents, profiles, test instructions …) a measurement does not change. Offline or on an error
    /// everything is loaded as before.
    func loadReadings() async {
        guard !offline, overview != nil, fullSettings != nil else { await load(); return }
        let requested = api.tankId
        do {
            try await sendQueue()
            async let u: Overview = api.get("overview")
            async let m: [MeasurementRecord] = api.get("measurements")
            async let ic: [ICPAnalysis] = api.get("icp")
            let (o, ms, i) = try await (u, m, ic)
            guard api.tankId == requested, let settings = fullSettings else { return }
            await adopt(Snapshot(time: Date().timeIntervalSince1970, overview: o, measurements: ms, agent: agent, salts: salts,
                                 testInstructions: testInstructions, icp: i, icpElements: icpElements,
                                 // the settings as they are now: a change saved while the readings loaded stays
                                 settings: settings, dosingProfiles: dosingProfiles, additionalParameters: additionalCatalog,
                                 additives: additives))
        } catch {
            await load()
        }
    }

    /// After a test instruction was changed (since 2026-12-06): only the test instructions again (also into the offline cache).
    func loadTests() async {
        guard !offline, overview != nil else { await load(); return }
        do {
            let t: [TestInstruction] = try await api.get("test-instructions")
            testInstructions = t
            if var c = Cache.load(tank: api.tankId) { c.testInstructions = t; Cache.persist(c) }
        } catch {
            await load()
        }
    }

    /// A state loaded in parts: shown and kept as the offline cache.
    private func adopt(_ state: Snapshot) async {
        apply(state)
        Cache.persist(state)
    }

    /// Adopt the data of a state; queued measurements appear in the list (without ID).
    private func apply(_ s: Snapshot) {
        overview = s.overview; agent = s.agent; salts = s.salts; testInstructions = s.testInstructions
        icp = s.icp; icpElements = s.icpElements; dosingProfiles = s.dosingProfiles
        var settings = s.settings
        if agentSaveBase != nil, let local = fullSettings?.agent { settings.agent = local }   // a save of the recipes is still pending
        fullSettings = settings
        additionalCatalog = s.additionalParameters ?? []
        additives = s.additives ?? []
        let tank = s.overview.tankId
        measurements = (s.measurements + queue.filter { $0.tankId == nil || tank == nil || $0.tankId == tank }).map(Self.shown).sorted { $0.time > $1.time }
        if Units.imperial { overview = Self.shown(s.overview) }
        parameters = Dictionary((overview ?? s.overview).parameters.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        snapshotTime = s.time
    }

    /// Switches to the cache; `false` if there is none.
    @discardableResult
    func goOffline() -> Bool {
        if !offline || overview == nil {
            guard let s = Cache.load(tank: api.tankId) else { return false }
            apply(s)
        }
        offline = true
        loadState = .ready
        if reconnectTask == nil || reconnectTask!.isCancelled {
            reconnectTask = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(60))
                    guard let self, self.offline, !Task.isCancelled else { return }
                    await self.load(reconnect: true)
                }
            }
        }
        return true
    }

    // MARK: Units

    /// A measurement in the units of this Mac (`Units`); the server and the cache hold °C.
    nonisolated static func shown(_ m: MeasurementRecord) -> MeasurementRecord {
        var x = m
        x.temperature = Units.shownTemperature(m.temperature)
        return x
    }

    /// A measurement shown in the units of this Mac, back in the units of the server (before sending or queueing).
    nonisolated static func stored(_ m: MeasurementRecord) -> MeasurementRecord {
        var x = m
        x.temperature = Units.celsius(m.temperature)
        return x
    }

    /// Target range of a fixed value in the units of this Mac, and back.
    nonisolated static func shown(_ r: TargetRange) -> TargetRange { convert(r, Units.shownTemperature) }
    nonisolated static func stored(_ r: TargetRange) -> TargetRange { convert(r, Units.celsius) }
    private nonisolated static func convert(_ r: TargetRange, _ f: (Double?) -> Double?) -> TargetRange {
        guard r.parameter == "temperature" else { return r }
        var x = r
        (x.min, x.max, x.scaleMin, x.scaleMax) = (f(r.min), f(r.max), f(r.scaleMin), f(r.scaleMax))
        x.defaults = r.defaults.map { RangeDefaults(min: f($0.min), max: f($0.max), scaleMin: f($0.scaleMin), scaleMax: f($0.scaleMax)) }
        return x
    }

    /// Overview with the temperature (latest values, target range, scale and unit) in the units of this Mac.
    private nonisolated static func shown(_ o: Overview) -> Overview {
        var x = o
        x.latest = o.latest.map(shown)
        if let t = o.latestPerValue["temperature"] { x.latestPerValue["temperature"]?.value = Units.shownTemperature(t.value) ?? t.value }
        x.parameters = o.parameters.map { p in
            guard p.id == "temperature" else { return p }
            var q = p
            q.unit = Units.temperatureUnit
            (q.min, q.max, q.scaleMin, q.scaleMax) = (Units.shownTemperature(p.min), Units.shownTemperature(p.max),
                                                      Units.shownTemperature(p.scaleMin), Units.shownTemperature(p.scaleMax))
            return q
        }
        return x
    }

    // MARK: Queue

    /// Queue a new measurement without a connection. Salinity is computed from density for display (EOS-80, ReefCore).
    func enqueue(_ m: MeasurementRecord, replaced old: MeasurementRecord? = nil) {
        var x = Self.stored(m)
        x.id = nil
        x.source = x.source ?? "app"
        x.tankId = x.tankId ?? tankId
        if x.salinity == nil {
            let t = x.temperature ?? 25
            x.salinityCalculated = x.density.flatMap { Density.salinity(densityKgPerLiter: $0, temperature: t) }
                ?? x.relativeDensity.flatMap { Density.salinity(relativeDensity: $0, temperature: t) }
        } else {
            x.salinityCalculated = nil
        }
        if let old, let i = queue.firstIndex(of: Self.stored(old)) { queue[i] = x } else { queue.append(x) }
        Cache.persistQueue(queue)
        if let old, let i = measurements.firstIndex(of: old) { measurements.remove(at: i) }
        measurements.append(Self.shown(x))
        measurements.sort { $0.time > $1.time }
    }

    /// Discard a queued measurement.
    func discard(_ m: MeasurementRecord) {
        queue.removeAll { $0 == Self.stored(m) }
        Cache.persistQueue(queue)
        measurements.removeAll { $0.id == nil && $0 == m }
    }

    /// Error message when the server rejects a queued measurement (it stays queued).
    var queueError: String?
    /// A change of the agent settings (recipes, batch volumes) that the server did not save.
    var saveError: String?

    /// Sends queued measurements in order; aborts without a connection (the rest stays queued).
    /// If the server rejects one, it stays queued with a message, without blocking the load.
    /// Only one run at a time (code review 19: two loads at once sent the first entry twice and then dropped the second one).
    private var queueRun: Task<Void, Error>?
    private func sendQueue() async throws {
        if let running = queueRun { try await running.value; return }
        let run = Task { try await sendQueueNow() }
        queueRun = run
        defer { queueRun = nil }
        try await run.value
    }

    private func sendQueueNow() async throws {
        queueError = nil
        // an entry the server refuses (e.g. its tank was dissolved meanwhile) stays queued with its message; the others still go
        // (since 2026-12-11, before one refused entry held up all after it)
        for m in queue {
            var x = m
            x.salinityCalculated = nil
            // the answer to an earlier send may have been lost: then the server has it already (code review 52)
            if try await isOnServer(x) {
                dequeue(m)
                continue
            }
            do {
                let _: MeasurementRecord = try await api.send("measurements", x)
            } catch APIError.server(_, let text) {
                queueError = tr("store.queuedNotSaved", ["date": dateTimeText(m.time), "error": text])
                continue
            }
            dequeue(m)
        }
    }

    private func dequeue(_ m: MeasurementRecord) {
        if let i = queue.firstIndex(of: m) { queue.remove(at: i) }
        Cache.persistQueue(queue)
    }

    /// The same measurement (time to the second, values and note) is already stored in its tank.
    private func isOnServer(_ m: MeasurementRecord) async throws -> Bool {
        let data = try await api.request("measurements?since=\(Int(m.time) - 1)&limit=100", tank: m.tankId)
        let list = (try? JSONDecoder().decode([MeasurementRecord].self, from: data)) ?? []
        return list.contains { o in
            abs(o.time - m.time) < 1 && o.note == m.note && o.additional == m.additional
                && MeasurementRecord.fixedValues.allSatisfy { o[field: $0] == m[field: $0] || $0 == "salinity" && m.salinity == nil }
        }
    }

    // MARK: Values

    /// Main values of the overview (like HAUPTWERTE in app.js).
    static let mainValues = ["calcium", "magnesium", "kh", "nitrate", "phosphate", "potassium", "salinity", "temperature", "ph"]
    /// Values with test instructions (like TESTFEST in app.js).
    static let fixedTestKeys = ["calcium", "magnesium", "kh", "potassium", "nitrate", "phosphate", "ph"]

    /// Value switched on in the settings (fixed values can be switched off; data is kept).
    func isEnabled(_ id: String) -> Bool { parameters[id].map { $0.active != false } ?? false }
    /// Active further values from home tests, in the server's order.
    var additionalActive: [String] { (overview?.parameters ?? []).filter { $0.additional == true }.map(\.id) }
    /// Values for history and selection.
    var historyValues: [String] { (Self.mainValues + ["density"] + additionalActive).filter(isEnabled) }
    var testValues: [String] { Self.fixedTestKeys.filter(isEnabled) + additionalActive }
    /// All values that have instructions – including switched-off ones (water tests with “Show switched-off values”).
    var allTestValues: [String] {
        (Self.fixedTestKeys + additionalCatalog.map(\.key)).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
            .filter { w in testInstructions.contains { $0.parameter == w } }
    }
    /// Name or short name of a value, even if it is switched off (then from the catalog of further values).
    func valueName(_ id: String) -> String { parameters[id]?.name ?? additionalCatalog.first { $0.key == id }?.name ?? id }
    func valueShort(_ id: String) -> String { parameters[id]?.short ?? additionalCatalog.first { $0.key == id }?.short ?? id }

    /// Details of a value, even if it is switched off: from the overview, otherwise from the catalog of additional values
    /// (like valueInfo in app.js).
    func valueInfo(_ id: String) -> ValueInfo? {
        if let w = parameters[id] { return w }
        guard let k = additionalCatalog.first(where: { $0.key == id }) else { return nil }
        return ValueInfo(id: id, name: k.name, short: k.short, unit: k.unit, decimals: k.decimals, min: k.min, max: k.max,
                         scaleMin: k.scaleMin, scaleMax: k.scaleMax, additional: true, active: false, tests: nil)
    }

    /// Position of a value relative to `range` (see `range(_:_:_:)`), default the target range of the test parameters.
    func rangePosition(_ id: String, _ v: Double?, range: ValueRange? = nil) -> RangePosition {
        guard let v, let w = valueInfo(id) else { return .noRange }
        let r = range ?? ValueRange(min: w.min, max: w.max)
        if r.isEmpty { return .noRange }
        if let a = r.min, v < a { return nearRange(v, r.min, r.max) ? .nearLow : .low }
        if let b = r.max, v > b { return nearRange(v, r.min, r.max) ? .nearHigh : .high }
        return .ok
    }

    /// Range that rates value `v` of a parameter (status, gauge zone, bar band; like `rangeFor` in app.js): for a value from the
    /// ICP analysis `a` the lab's ideal range, if the setting `icpRangeSource` is lab (the server then marks it idealSource
    /// "lab"); otherwise the target range from the test parameters. A value counts as from the analysis if it matches the
    /// analysis value (± 0.5 %, like the linking on import).
    func range(_ id: String, _ a: ICPAnalysis?, _ v: Double?, notDetectable: Bool = false) -> ValueRange {
        if let v, let r = icpReading(a, id, notDetectable: notDetectable), r.source == "lab", abs(r.value - v) <= abs(v) * 0.005 + 1e-9 { return r.range }
        return ValueRange(min: valueInfo(id)?.min, max: valueInfo(id)?.max)
    }

    /// ICP analysis linked to a measurement.
    func icpAnalysis(of m: MeasurementRecord?) -> ICPAnalysis? {
        guard let mid = m?.id else { return nil }
        return icp.first { $0.measurementId == mid }
    }

    /// Range that rates ICP values (setting `icpRangeSource`, applies on all devices).
    var icpRangeSource: ICPRangeSource { basicSettings?.icpRangeSource ?? .lab }

    /// Products with forms and components (since 2026-11-27), built like on the server from the built-in agents and the dosing
    /// profiles of the last load (`DosingProducts` in ReefCore); groups of the profiles as the server names them in `/api/agents`.
    /// Built once per change of agents, agent settings, profiles or language (views ask for it many times per update).
    var products: [DosingProductInfo] {
        // read the sources so that views depending on the products are updated when they change
        let (agentInfos, agentSettings, profiles, catalog) = (agent, fullSettings?.agent ?? AgentSettings(), dosingProfiles, additives)
        if let c = productsCache, c.language == Language.current { return c.products }
        let groups = Dictionary(agentInfos.map { ($0.id, $0.groupName) }, uniquingKeysWith: { a, _ in a })
        let built = DosingProducts.all(settings: agentSettings, profiles: profiles, additives: catalog) { d in groups[d.id] ?? d.manufacturer ?? "" }
        productsCache = (Language.current, built, Dictionary(built.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }))
        return built
    }
    @ObservationIgnored private var productsCache: (language: Language, products: [DosingProductInfo], byId: [String: DosingProductInfo])?
    /// Loads agents and dosing profiles again after a catalog product was deleted or restored (since 2026-12-02).
    func reloadDosingProfiles() async throws {
        async let a: [AgentInfo] = api.get("agents")
        async let p: [DosingProfile] = api.get("dosing-profiles")
        async let d: [Additive] = api.get("additives")   // catalog additives can be deleted too
        (agent, dosingProfiles, additives) = try await (a, p, d)
    }

    func product(_ id: String?) -> DosingProductInfo? {
        guard let id else { return nil }
        _ = products
        return productsCache?.byId[id]
    }

    /// Changes the agent settings (own recipes: Balling, spoon weight, own solutions from catalog powders) right away on this Mac
    /// and saves them on the server; the calculator uses them immediately.
    func changeAgentSettings(_ modify: (inout AgentSettings) -> Void) {
        guard var e = fullSettings else { return }
        if agentSaveBase == nil { agentSaveBase = e.agent }
        modify(&e.agent)
        fullSettings = e
        agentSaveTask?.cancel()   // only the pause: a request under way runs to its end (code review 2026-12-24)
        agentSaveTask = Task {
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            let previous = agentSaveRunning
            agentSaveRunning = Task { await previous?.value; await saveAgentSettings() }
        }
    }

    private func saveAgentSettings() async {
            guard let base = agentSaveBase, let agentData = fullSettings?.agent else { return }
            // the base stays until the save went through: a load meanwhile keeps the local recipe instead of jumping back, and an
            // error is shown and the server's state loaded instead of being swallowed (code review 51)
            do {
                try await api.saveAgentSettings(agentData, base: base)
                // changed again while this was sent: the next save starts from what the server has now
                agentSaveBase = fullSettings?.agent == agentData ? nil : agentData
                saveError = nil
            } catch {
                agentSaveBase = nil
                saveError = tr("settings.notSaved", ["error": error.localizedDescription])
                await load()
            }
    }

    /// Tank type or set-up date of the current tank from the dosing calculator (since 2026-11-29; all devices).
    func setTankCondition(tankType: String? = nil, setupDate: String?? = nil) {
        guard var e = fullSettings else { return }
        if let t = tankType { e.tankType = t }
        if let d = setupDate { e.setupDate = d }
        fullSettings = e
        let (t, d) = (e.tankType, e.setupDate)
        Task {
            _ = try? await api.changeSettings { json in
                json["tankType"] = t
                if let d { json["setupDate"] = d } else { json.removeValue(forKey: "setupDate") }
            }
        }
    }

    /// Calcium the ongoing dosing adds per day in mg/l (for Red Sea Trace-Colors), nil if nothing with calcium is dosed.
    var calciumFromDosing: Double? {
        guard let e = fullSettings else { return nil }
        let parts = e.dosings.flatMap { d in d.parts.compactMap { p -> DosingProducts.DailyPart? in
            guard let f = d.form, let a = p.amount else { return nil }
            return DosingProducts.DailyPart(form: f, component: p.component, perDay: p.rhythm == "week" ? a / 7 : a, unit: p.unit)
        } }
        return DosingProducts.calciumPerDay(parts, products: products, profiles: dosingProfiles, settings: e.agent, volume: e.volume)
            .map { ($0 * 100).rounded() / 100 }
    }

    /// Last measurement with values (notes without values do not count as the latest measurement).
    var latestMeasurement: MeasurementRecord? { measurements.first(where: \.hasValues) }

    /// Switch „Test in der Notiz vermerken“ of the result card (all tanks and devices, since 2026-11-28).
    func setLogTestResults(_ on: Bool) async throws {
        _ = try await api.changeSettings { json in json["logTestResults"] = on }
        await load()
    }

    /// One-off dose from the dosing calculator as a line of a note without values (since 2026-11-28).
    func recordDosingCalculatorNote(_ note: String) async throws {
        // the server adds it to the one-off note of the last 3 hours or starts a new one
        struct Body: Encodable { var entry: String }
        let _: MeasurementRecord = try await api.send("dosing-once", Body(entry: note))
        await load()
    }

    /// Water change (`kind` "waterChange") or salinity adjustment ("salinity") from the salt calculator as a note (since 2026-11-29).
    func recordSaltNote(kind: String, lines: [String]) async throws {
        struct Body: Encodable { var kind: String; var lines: [String] }
        let _: MeasurementRecord = try await api.send("salt-note", Body(kind: kind, lines: lines))
        await load()
    }

    /// Daily dose from the calculator into the ongoing dosing, with a note naming the change against `previous` (since 2026-11-28).
    func adoptDosings(_ dosings: [CurrentDosing], previous: [CurrentDosing]) async throws {
        // only the entries the calculator changed go onto the server's current list (code review 23: the whole list would undo
        // changes another device made meanwhile)
        func key(_ d: CurrentDosing) -> String { "\(d.product ?? "free:" + d.agent)|\(d.form ?? "")" }
        let changed = dosings.filter { !previous.contains($0) }
        var result = dosings
        _ = try await api.changeSettings { json in
            var current = json["dosings"].flatMap { try? JSONSerialization.data(withJSONObject: $0) }
                .flatMap { try? JSONDecoder().decode([CurrentDosing].self, from: $0) } ?? previous
            for d in changed {
                if let i = current.firstIndex(where: { key($0) == key(d) }) { current[i] = d } else { current.append(d) }
            }
            result = current
            if let obj = try? JSONSerialization.jsonObject(with: JSONEncoder().encode(current)) { json["dosings"] = obj }
        }
        struct Body: Encodable { var dosings: [CurrentDosing]; var previous: [CurrentDosing] }
        let _: MeasurementRecord = try await api.send("dosing-note", Body(dosings: result, previous: previous))
        await load()
    }

    /// Records the ongoing dosing shown as a note with the changes since the last such note (`POST /api/dosing-note`, since 2026-11-28).
    func recordDosingNote(_ dosings: [CurrentDosing]) async throws {
        struct Body: Encodable { var dosings: [CurrentDosing] }
        let _: MeasurementRecord = try await api.send("dosing-note", Body(dosings: dosings.filter { !$0.agent.trimmingCharacters(in: .whitespaces).isEmpty }))
        await load()
    }

    func setICPRangeSource(_ source: ICPRangeSource) async throws {
        _ = try await api.changeSettings { json in json["icpRangeSource"] = source.rawValue }
        await load()   // analyses with the ranges of the new rule
    }

    func targetMid(_ id: String) -> Double? {
        guard let w = parameters[id], let a = w.min, let b = w.max else { return nil }
        return (a + b) / 2
    }

    /// Latest measured value of a value (from the measurements, including queued ones; like `latestPerValue` on the server).
    /// Lab-only ICP values: only the latest measurement (or its ICP analysis) counts.
    func latestReading(_ id: String) -> ValueStatus? {
        if isLabOnly(id) { return latestMeasurement.flatMap { m in valueWithICP(m, id).map { ValueStatus(value: $0, time: m.time) } } }
        return measurements.lazy.compactMap { m in m.value(id).map { ValueStatus(value: $0, time: m.time) } }.first
    }

    /// Value of an overview tile (like overviewReading in app.js): the newer of the latest own measurement (`latestReading`) and
    /// the newest ICP analysis with this value; a value the lab did not detect counts as 0 and is shown as "n. d.".
    func overviewReading(_ id: String) -> (status: ValueStatus, analysis: ICPAnalysis?, notDetectable: Bool)? {
        // Own measurements only (`latestReading` would take a lab-only value from the latest measurement's analysis)
        let own = measurements.lazy.compactMap { m in m.value(id).map { ValueStatus(value: $0, time: m.time) } }.first
        let a = icp.filter { icpReading($0, id, notDetectable: true) != nil }.max { $0.date < $1.date }
        // The analysis linked to the own measurement is the same sample (its date may lie up to a day later)
        let sameSample = own.map { s in icpAnalysis(of: measurements.first { $0.time == s.time })?.id == a?.id } ?? false
        guard let a, let x = icpReading(a, id, notDetectable: true), !sameSample, own.map({ $0.time < a.date }) ?? true else {
            return own.map { ($0, nil, false) }
        }
        let notDetectable = icpElementKey(id).flatMap { a.value($0)?.status } == "notDetectable"
        return (ValueStatus(value: x.value, time: a.date), a, notDetectable)
    }

    /// Points of a tile's sparkline, oldest first (like sparkPoints in app.js): own measurements and the values of the ICP analyses
    /// (a value the lab did not detect as 0, like on the tile; an analysis whose linked measurement has the value itself counts
    /// once). The last 180 days, at least the last 5 points, so values measured only now and then by a lab still get a line.
    func sparkPoints(_ id: String) -> [(time: Double, value: Double)] {
        var p = measurements.compactMap { m in m.value(id).map { (time: m.time, value: $0) } }
        for a in icp {
            guard let r = icpReading(a, id, notDetectable: true) else { continue }
            if let mid = a.measurementId, measurements.first(where: { $0.id == mid })?.value(id) != nil { continue }
            p.append((a.date, r.value))
        }
        p.sort { $0.time < $1.time }
        let since = Date().timeIntervalSince1970 - 180 * 86400
        return p.enumerated().filter { $0.element.time >= since || $0.offset >= p.count - 5 }.map(\.element)
    }

    /// Overview tiles in the saved order (`tileOrder`); new values at the end.
    var tiles: [String] {
        // Lab-only ICP values only when an analysis (or an own measurement) has them
        let ids = Self.mainValues.filter(isEnabled) + additionalActive.filter { !isLabOnly($0) || overviewReading($0) != nil }
        let r = basicSettings?.tileOrder ?? []
        func pos(_ id: String) -> Int { r.firstIndex(of: id) ?? (1000 + (ids.firstIndex(of: id) ?? 0)) }
        return ids.sorted { pos($0) < pos($1) }
    }

    /// Change from the previous measurement of the same value; `better` if the distance to the target range shrinks.
    struct Trend { var difference: Double; var beforeValue: Double; var timeBefore: Double; var better: Bool?; var decimals: Int }
    func trend(_ id: String) -> Trend? {
        guard let w = parameters[id] else { return nil }
        let withValue = measurements.filter { $0.value(id) != nil }
        guard withValue.count >= 2, let new = withValue[0].value(id), let old = withValue[1].value(id) else { return nil }
        func gap(_ v: Double, _ m: MeasurementRecord) -> Double {
            let r = range(id, icpAnalysis(of: m), v)
            if let a = r.min, v < a { return a - v }
            if let b = r.max, v > b { return v - b }
            return 0
        }
        let da = gap(new, withValue[0]) - gap(old, withValue[1])
        return Trend(difference: new - old, beforeValue: old, timeBefore: withValue[1].time,
                     better: da < -1e-9 ? true : da > 1e-9 ? false : nil, decimals: w.decimals)
    }

    // MARK: ICP in the history

    /// ICP analysis element of the fixed values (key as in /api/icp/elements; like ICP_FIXED in app.js).
    static let icpFixed = ["calcium": "ca", "magnesium": "mg", "potassium": "k", "nitrate": "no3", "phosphate": "po4"]
    /// ICP element of a value: fixed values plus additional values linked to an element (`icp` in /api/additional-parameters).
    func icpElementKey(_ id: String) -> String? { Self.icpFixed[id] ?? additionalCatalog.first { $0.key == id }?.icp }
    /// Silicate from silicon, if the lab only reports Si: M(SiO₄)/M(Si) = 96.08/28.09 = 3.42 (derived).
    static let sio4PerSi = 96.08 / 28.09

    /// Lab values shown beside the home tests as a series of their own (like LAB_SERIES in app.js), because they are not the same
    /// quantity: phosphate ← total phosphate (P × 3.066, with organic phosphate); silicate ← silicon as SiO₄ (Si × 3.42, all
    /// silicon; derived). Rated by the lab's range of that element (converted the same way), not part of the trend line.
    static let labSeries: [String: (element: String, factor: Double, text: String)] = [
        "phosphate": ("po4ges", 1, "totalPhosphate"), "sio4": ("si", sio4PerSi, "silicon")]

    /// Points of the lab series of a value (empty if it has none).
    func labSeriesPoints(_ id: String) -> [Point] {
        guard let s = Self.labSeries[id] else { return [] }
        return icp.compactMap { a in
            guard let x = a.value(s.element), x.measured, let v = x.value else { return nil }
            return Point(time: a.date, value: v * s.factor, icp: a, lab: a.lab,
                         range: ValueRange(min: x.idealMin.map { $0 * s.factor }, max: x.idealMax.map { $0 * s.factor }), total: s.text)
        }
    }

    struct Point: Identifiable {
        var time: Double
        var value: Double
        /// Set for ICP points.
        var icp: ICPAnalysis?
        var lab: String?
        /// Set for own measurements.
        var measurement: MeasurementRecord?
        /// Range that rates the point (`DataStore.range`); nil = the band of the chart.
        var range: ValueRange? = nil
        /// Lab value as a series of its own (`DataStore.labSeries`: total phosphate, silicon as SiO₄), its text key; hollow
        /// diamond, not part of the trend line.
        var total: String? = nil
        var id: String { "\(time)-\(icp?.id ?? "")-\(measurement?.id ?? -1)\(total.map { "-" + $0 } ?? "")" }
        var date: Date { Date(timeIntervalSince1970: time) }
    }

    /// Core ICP values of the measurement list (like ICP_CORE in app.js, decision 2026-11-24): shown for ICP measurements even
    /// when switched off – consumed or dosed major elements, iodine, nutrients, often dosed trace elements, frequent pollutants.
    static let icpCore: Set<String> = ["calcium", "magnesium", "potassium", "sr", "boron", "iodine", "nitrate", "phosphate", "po4ges", "fe", "mn", "zn", "cu", "al"]

    /// Value measured only by a lab (block „ICP values (lab)“ in the test parameters).
    func isLabOnly(_ id: String) -> Bool { additionalCatalog.first { $0.key == id }?.labOnly == true }

    /// Value of a parameter in an ICP analysis, in the parameter's unit (µg/l of the analysis → mg/l; lab-only trace values stay µg/l).
    func icpValue(_ a: ICPAnalysis?, _ id: String) -> Double? { icpReading(a, id)?.value }

    /// Value of a parameter in an ICP analysis with the range that rates it (`idealMin`/`idealMax`, delivered by the server
    /// according to the setting `icpRangeSource`; `source` "lab" or "app"), both in the parameter's unit (like icpReading in app.js).
    /// `notDetectable`: a value the lab did not detect counts as 0 (overview tile, like the rating in the analysis).
    func icpReading(_ a: ICPAnalysis?, _ id: String, notDetectable: Bool = false) -> (value: Double, range: ValueRange, source: String?)? {
        guard let a, let el = icpElementKey(id) else { return nil }
        let unit = parameters[id]?.unit ?? additionalCatalog.first { $0.key == id }?.unit
        func read(_ key: String, _ factor: Double = 1) -> (value: Double, range: ValueRange, source: String?)? {
            guard let x = a.value(key),
                  let v = notDetectable && x.status == "notDetectable" ? 0 : x.measured ? x.value : nil else { return nil }
            let f = factor * (icpElements.first { $0.key == key }?.unit == "µg/l" && unit != "µg/l" ? 0.001 : 1)
            return (v * f, ValueRange(min: x.idealMin.map { $0 * f }, max: x.idealMax.map { $0 * f }), x.idealSource)
        }
        // No ICP value counts as the home tests' silicate or phosphate: the labs' "silicate" is Si × 2.14 (as SiO₂, the app uses
        // SiO₄) and total phosphate includes organic phosphate. Both appear in the history as a series of their own (labSeries).
        // Phosphate only from orthophosphate.
        return id == "sio4" ? nil : read(el)
    }

    /// Value of a measurement, for an ICP measurement (copy of the lab values) also from its analysis (list and overview only;
    /// the form keeps the stored values; like valueWithICP in app.js). An own measurement linked by hand shows only its values.
    func valueWithICP(_ m: MeasurementRecord?, _ id: String) -> Double? {
        guard let m else { return nil }
        if let v = m.value(id) { return v }
        return m.source == "icp" ? icpValue(icpAnalysis(of: m), id) : nil
    }

    /// ICP points of a value: directly from the analyses (µg/l → mg/l), plus ICP measurements without a matching analysis.
    func icpPoints(_ id: String) -> [Point] {
        var points: [Point] = []
        var covered = Set<Int>()
        for a in icp {
            guard let v = icpValue(a, id) else { continue }
            points.append(Point(time: a.date, value: v, icp: a, lab: a.lab))
            if let m = a.measurementId { covered.insert(m) }
        }
        for m in measurements where m.source == "icp" && !covered.contains(m.id ?? -1) {
            guard let v = m.value(id) else { continue }
            let a = icp.first { $0.measurementId == m.id }
            points.append(Point(time: m.time, value: v, icp: a, lab: a?.lab ?? "ICP", measurement: m))
        }
        return points
    }

    func icpElement(_ key: String) -> ICPElement {
        icpElements.first { $0.key == key } ?? ICPElement(key: key, name: key, unit: "", groupName: "")
    }

    // MARK: Salts

    /// Data set of the salt profiles for the calculators (setting `saltDataSet`, applies on all devices).
    var saltDataSet: SaltDataSet { basicSettings?.saltDataSet ?? .manufacturer }

    func setSaltDataSet(_ set: SaltDataSet) async throws {
        let e = try await api.changeSettings { json in json["saltDataSet"] = set.rawValue }
        overview?.settings = e
    }

    // MARK: Tests

    func isFavorite(_ id: String) -> Bool { basicSettings?.favoriteTests?.contains(id) ?? false }

    func toggleFavorite(_ id: String) async throws {
        let was = isFavorite(id)
        let e = try await api.changeSettings { json in
            var list = json["favoriteTests"] as? [String] ?? []
            if was { list.removeAll { $0 == id } } else if !list.contains(id) { list.append(id) }
            json["favoriteTests"] = list
        }
        overview?.settings = e
    }

    /// Favourite dosing products (since 2026-12-11), for all tanks; like the favourite tests.
    func toggleFavoriteProduct(_ id: String) async throws {
        let was = basicSettings?.favoriteProducts?.contains(id) ?? false
        let e = try await api.changeSettings { json in
            var list = json["favoriteProducts"] as? [String] ?? []
            if was { list.removeAll { $0 == id } } else if !list.contains(id) { list.append(id) }
            json["favoriteProducts"] = list
        }
        overview?.settings = e
    }

    /// Test instruction for a test kit name: same value and same manufacturer (first word, e.g. „Red“ for Red Sea);
    /// if several match, the one whose name contains another word of the kit (e.g. HI781). Like `testForKit` in app.js.
    func testForKit(parameter: String, kit: String) -> TestInstruction? {
        let brand = kit.split(separator: " ").first.map { $0.lowercased() } ?? ""
        let candidates = testInstructions.filter { $0.parameter == parameter && ($0.manufacturer.split(separator: " ").first.map { $0.lowercased() } ?? "") == brand }
        guard candidates.count > 1 else { return candidates.first }
        let words = kit.lowercased().split(whereSeparator: { (c: Character) in c == " " || c == "/" || c == "+" }).map(String.init).dropFirst().filter { $0.count > 2 }
        func matchCount(_ t: TestInstruction) -> Int { words.filter { t.name.lowercased().contains($0) }.count }
        return candidates.reduce(candidates[0]) { matchCount($1) > matchCount($0) ? $1 : $0 }
    }

    /// Measurement of the app from the last 3 hours: test results are merged into it (like in app.js).
    var testSession: MeasurementRecord? {
        let limit = Date().timeIntervalSince1970 - 3 * 3600
        return measurements.first { $0.source == "app" && $0.time >= limit }
    }
}

/// Target in the ICP range.
enum ICPDestination: Hashable {
    case analysis(String)
    case element(String)
}

/// Page of the navigation stacks with a bound path (tests and ICP analyses). Both stacks bind a path of this one type: when
/// switching areas the detail column compares the path of the area left with the new one, and with different types ([String] and
/// [ICPDestination]) SwiftUI stopped the app (crash 2026-12-04, a test and an ICP analysis open). `DataStore.testPath`/`icpPath`
/// keep their own types; `testPages`/`icpPages` translate.
enum Page: Hashable {
    case test(String)
    case icp(ICPDestination)
}

/// Answer of `/api/update` (voluntary check for new versions, since 2026-12-08).
nonisolated struct UpdateState: Codable, Sendable {
    struct Release: Codable, Sendable {
        var label: String
        var url: String
        /// Pre-release stage („beta.6“), nil for a release: picks the image tag in the Docker steps
        var stage: String?
    }
    var supported: Bool
    var installation: String
    var enabled: Bool
    var includeBetas: Bool
    var checkedAt: Double?
    var failed: Bool
    var latest: Release?
    var newer: Bool
    var current: String
    /// The server can install the newer version itself (install.sh installation); missing on servers before 2026-12-09
    var canInstall: Bool?
    /// The last update started from an app
    var install: Install?
    struct Install: Codable, Sendable {
        var label: String
        /// running, installed or failed
        var state: String
        var finishedAt: Double?
        var log: String?
    }
}

/// Answer of `/api/version`.
nonisolated struct ServerVersion: Decodable, Sendable {
    var version: String
    /// Version as shown, with the pre-release stage („2026.12.0 Beta“); missing on servers before 2026.12.0
    var label: String?
    /// Pre-release stage („beta.5“), nil for a release; sent since 2026-12-08
    var stage: String?
    var apiVersion: Int
}
