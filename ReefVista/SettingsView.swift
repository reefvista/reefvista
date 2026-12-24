import SwiftUI
import ReefCore

/// Row of a list with a fixed identifier (so fields keep focus while typing and deleting is safe).
struct Entry<T: Hashable>: Identifiable, Hashable {
    let id = UUID()
    var value: T
}

/// Settings like in the web app. Changes are saved to the server after a short pause
/// and apply on all devices.
struct SettingsView: View {
    @Environment(DataStore.self) private var dataStore

    @State private var e: FullSettings?
    /// Last settings shown: a field that still has the cursor while another tank loads reads these instead of crashing on nil (code review 53).
    @State private var lastShown: FullSettings?
    @State private var parts: [Entry<TankPart>] = []
    @State private var doses: [Entry<CurrentDosing>] = []
    @State private var targetEntries: [TargetRange] = []
    @State private var additional: [AdditionalParameter] = []
    /// Test parameters as last loaded or saved: only entries that differ from it are sent (code review 23).
    @State private var tpBase: (fixed: [TargetRange], extra: [AdditionalParameter]) = ([], [])
    @State private var user: String?
    @State private var statusMessage: String?
    @State private var failure: String?
    @State private var ready = false
    /// Last saved state (send nothing as long as nothing has changed).
    @State private var saved: FullSettings?
    @State private var save: Task<Void, Never>?
    @State private var tpSave: Task<Void, Never>?
    @State private var running: Task<Void, Never>?
    @State private var passwordShown = false
    @State private var deductionHelp: UUID?
    /// Tank whose settings are loaded (reload when another tank is shown).
    @State private var loadedTank: Int?
    /// Water change in the calendar (since 2026-12-16): sheet, series found again, last message.
    @State private var calendarRequest: CalendarRequest?
    @State private var calendarSeries: String?
    @State private var calendarMessage: String?
    @State private var newTankShown = false
    @State private var deleteTankAsked = false
    /// Dissolving the tank shown (since 2026-12-11): popover with the day, today by default
    @State private var dissolveShown = false
    @State private var dissolveDay = Date()
    @AppStorage(CollapsedSections.key) private var collapsedRaw = ""

    /// Sections for the jump bar.
    private static var sections: [(String, String)] {
        [("tanks", tr("tanks.title")), ("tank", tr("common.tank")), ("dosing", tr("settings.dosing")), ("waterChange", tr("common.waterChange")),
         ("testParameters", tr("settings.testParameters")), ("agents", tr("common.product")), ("ownAdditives", tr("additive.groupOwn")),
         ("limits", tr("settings.limits")),
         ("salts", tr("settings.salts")), ("login", tr("settings.loginSection")), ("exchange", tr("exchange.title")), ("mcp", tr("mcp.title")), ("caldav", tr("caldav.title")), ("backup", tr("backup.title")), ("usage", tr("usage.title")), ("data", tr("settings.data"))]
    }

    var body: some View {
        ScrollViewReader { proxy in
            Group {
                if dataStore.offline {
                    ContentUnavailableView(tr("settings.noServerConnection"), systemImage: "wifi.slash",
                                           description: Text(tr("settings.offlineReadOnly")))
                } else if e != nil { entryForm.onChange(of: e) { _, new in if let new { lastShown = new } }.onAppear { lastShown = e } } else if let failure { Text(failure).foregroundStyle(.red) } else { ProgressView() }
            }
            .toolbar {
                ToolbarElement { HelpButton(page: "settings") }
                ToolbarElement {
                    Menu {
                        ForEach(Self.sections, id: \.0) { z, name in
                            Button(name) { CollapsedSections.set(z, closed: false); withAnimation { proxy.scrollTo(z, anchor: .top) } }
                        }
                        Divider()
                        let anyClosed = !CollapsedSections.ids(collapsedRaw).isEmpty
                        Button(tr(anyClosed ? "settings.expandAll" : "settings.collapseAll")) {
                            CollapsedSections.setAll(Self.sections.map(\.0), closed: !anyClosed)
                        }
                    } label: { Label(tr("settings.section"), systemImage: "list.bullet.indent").labelStyle(.titleAndIcon) }
                    .help(tr("settings.jumpToSection"))
                    .padding(.horizontal, 4)   // arrow not at the capsule edge
                }
            }
            .onChange(of: ready) {
                // Jump from another view (e.g. test with a switched-off value) or start section for checking
                // (`--args -startSection testParameters`)
                if let z = dataStore.settingsJump ?? UserDefaults.standard.string(forKey: "startSection") {
                    dataStore.settingsJump = nil
                    CollapsedSections.set(z, closed: false)
                    Task { try? await Task.sleep(for: .milliseconds(300)); withAnimation { proxy.scrollTo(z, anchor: .top) } }
                }
            }
            .onChange(of: dataStore.settingsJump) {
                guard ready, let z = dataStore.settingsJump else { return }
                dataStore.settingsJump = nil
                CollapsedSections.set(z, closed: false)
                withAnimation { proxy.scrollTo(z, anchor: .top) }
            }
        }
        .navigationTitle(tr("common.settings"))
        .navigationSubtitle(statusMessage ?? tr("settings.savedImmediately"))
        .task(id: "\(dataStore.offline)-\(dataStore.tankId ?? 0)") {
            guard !dataStore.offline else { return }
            if e == nil || loadedTank != dataStore.tankId {
                // a pending save is not cancelled: it knows its tank and still saves the last edits there (code review 17)
                ready = false; e = nil; saved = nil; statusMessage = nil
                await load()
            }
        }
        .sheet(isPresented: $newTankShown) { NewTank().environment(dataStore) }
        .sheet(isPresented: $passwordShown) { ChangePassword(user: user ?? "").environment(dataStore) }
        .sheet(item: $calendarRequest) { r in
            CalendarSheet(request: r) { message in calendarMessage = message; refreshCalendarSeries() }.environment(dataStore)
        }
        .onChange(of: loadedTank) { calendarMessage = nil; refreshCalendarSeries() }
    }

    // MARK: Loading and saving

    private func load() async {
        do {
            let full: FullSettings = try await dataStore.api.get("settings")
            targetEntries = (try await dataStore.api.get("target-ranges") as [TargetRange]).map(DataStore.shown)
            additional = try await dataStore.api.get("additional-parameters")
            tpBase = (targetEntries, additional)
            user = (try? await dataStore.api.me())?.user
            loadedTank = dataStore.tankId
            parts = full.tankParts.map { Entry(value: $0) }
            doses = full.dosings.map { Entry(value: $0) }
            e = full
            saved = total
            ready = true
        } catch {
            failure = error.localizedDescription
        }
    }

    /// State for saving: adopt lists, calculated volume rounded to whole liters (like the server).
    private var total: FullSettings? {
        guard var x = e else { return nil }
        x.tankParts = parts.map(\.value)
        x.dosings = doses.map(\.value).filter { !$0.agent.trimmingCharacters(in: .whitespaces).isEmpty }
        if x.volumeCalculated { x.volume = (x.volumeFromParts ?? 0).rounded() }
        return x
    }

    /// Saves 0,7 s after the last change. Only this pause is cancelled by the next change, never a request under way: a cancelled one
    /// used to put the app offline and lose the change (code review 2026-12-24). Requests run one after the other.
    private func schedule() {
        guard ready, let x = total else { return }
        save?.cancel()   // also when a value was put back: the save of the value in between must not run any more
        guard x != saved else { return }
        // tank and base taken now: if another tank is chosen before the save runs, the edits still go to this one (code review 17);
        // `x` is a copy, so edits made while it is sent stay different from `saved` and go with the next save (code review 18)
        let tank = loadedTank, base = saved
        save = Task {
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            enqueue { await send(x, base: base, tank: tank) }
        }
    }

    /// Runs `job` after the saves before it, independent of the task that started it.
    private func enqueue(_ job: @escaping @MainActor () async -> Void) {
        let previous = running
        running = Task { await previous?.value; await job() }
    }

    private func send(_ x: FullSettings, base: FullSettings?, tank: Int?) async {
        do {
            let httpResponse = try await dataStore.api.saveSettings(x, base: base, tank: tank)
            guard loadedTank == tank else { return }   // another tank is shown meanwhile: its state stays untouched
            saved = x
            dataStore.fullSettings = x
            dataStore.overview?.settings = httpResponse
            // Name and volume also in the list of tanks (switcher)
            if let i = dataStore.overview?.tanks?.firstIndex(where: { $0.id == dataStore.tankId }) {
                dataStore.overview?.tanks?[i].name = httpResponse.tankName
                dataStore.overview?.tanks?[i].volume = httpResponse.volume
            }
            dataStore.agent = (try? await dataStore.api.get("agents")) ?? dataStore.agent
            statusMessage = tr("settings.saved")
            if total != saved { schedule() }   // changed or put back while this was sent
        } catch {
            statusMessage = tr("settings.notSaved", ["error": error.localizedDescription])
        }
    }

    private func tpSchedule() {
        guard ready else { return }
        tpSave?.cancel()
        let changes = tpChanges   // taken now: choosing another tank loads the lists anew before the save runs
        guard !changes.fixed.isEmpty || !changes.extra.isEmpty else { return }
        tpSave = Task {
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            enqueue { await tpSend(changes.fixed, changes.extra) }
        }
    }

    /// Only what changed on this page: the whole lists would undo changes another device made meanwhile (code review 23).
    private var tpChanges: (fixed: [TargetRange], extra: [AdditionalParameter]) {
        (targetEntries.filter { e in tpBase.fixed.first { $0.parameter == e.parameter } != e },
         additional.filter { e in tpBase.extra.first { $0.key == e.key } != e })
    }

    private func tpSend(_ z: [TargetRange], _ zw: [AdditionalParameter]) async {
        do {
            if !z.isEmpty {
                let _: [TargetRange] = try await dataStore.api.send("target-ranges", method: "PUT", z.map(DataStore.stored))
                for e in z { if let i = tpBase.fixed.firstIndex(where: { $0.parameter == e.parameter }) { tpBase.fixed[i] = e } }
            }
            if !zw.isEmpty {
                let _: [AdditionalParameter] = try await dataStore.api.send("additional-parameters", method: "PUT", zw)
                for e in zw { if let i = tpBase.extra.firstIndex(where: { $0.key == e.key }) { tpBase.extra[i] = e } }
            }
            await dataStore.load()
            statusMessage = tr("settings.testParametersSaved")
            if !tpChanges.fixed.isEmpty || !tpChanges.extra.isEmpty { tpSchedule() }   // changed or put back while this was sent
        } catch {
            statusMessage = tr("settings.notSaved", ["error": error.localizedDescription])
        }
    }

    // MARK: Form

    @ViewBuilder private var entryForm: some View {
        let eb = Binding(get: { e ?? lastShown ?? e! }, set: { if e != nil { e = $0 } })
        ScrollView {
          VStack(alignment: .leading, spacing: 24) {
            tanksSection
            // a dissolved tank (since 2026-12-11): its own settings are read-only, like in the server
            if dataStore.tankDissolved {
                Label(tr("tanks.dissolvedSettings"), systemImage: "archivebox").foregroundStyle(.secondary)
            }
            Group {
                tankSection(eb)
                dosingSection
                waterChangeSection(eb)
            }
            .disabled(dataStore.tankDissolved)
            testParametersSection
            agentSection(eb)
            ownAdditivesSection(eb)
            limitsSection(eb)
            Card {
                Picker(tr("salt.dataSet"), selection: Binding(get: { dataStore.saltDataSet }, set: { new in
                    Task { try? await dataStore.setSaltDataSet(new) }
                })) {
                    Text(tr("salt.manufacturerData")).tag(SaltDataSet.manufacturer)
                    Text(tr("salt.measuredData")).tag(SaltDataSet.measured)
                }
                .pickerStyle(.segmented)
                Text(tr("settings.saltDataSetHint")).scaledFont(.caption).foregroundStyle(.secondary)
                RemovedSalts()
                Text(tr("settings.saltsEditInCalculator")).scaledFont(.caption).foregroundStyle(.secondary)
            } header: { Text(tr("settings.saltProfiles")) }
            .settingsSection("salts")
            authSection
            ExchangeSection()
            MCPSection()
            CalDAVSection()
            BackupSection()
            UsageStatsSection()
            Card(tr("settings.data")) {
                Text(tr("settings.databaseLocation"))
                    .foregroundStyle(.secondary)
                // the versions in the accent color (since 2026-12-08), so they stand out of the sentence
                let app = AppVersion.label, server = dataStore.serverVersion.map { $0.label ?? $0.version }
                Text(accented(tr("settings.versions", ["app": "\(app) (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "–"))",
                                                       "server": dataStore.serverVersion.map { "\($0.label ?? $0.version) (API \($0.apiVersion))" } ?? "–"]),
                              [app, server].compactMap { $0 }))
                    .foregroundStyle(.secondary).textSelection(.enabled)
                NewsLink()
                if dataStore.serverTooOld {
                    Text(tr("app.serverTooOldHelp")).foregroundStyle(.orange)
                }
                UpdateCheckSection()
                WebsiteLinks()
                if dataStore.appOutdated, let u = URL(string: AppVersion.releasesURL) {
                    Text(tr("app.newAppHelp", ["server": dataStore.serverVersion.map { $0.label ?? $0.version } ?? "", "app": AppVersion.label]))
                    Button(tr("app.openReleases")) { NSWorkspace.shared.open(u) }
                }
                if let u = URL(string: AppVersion.supportURL) {
                    Text(tr("settings.support")).foregroundStyle(.secondary)
                    Button { NSWorkspace.shared.open(u) } label: {
                        Label {
                            Text(tr("settings.supportButton"))
                        } icon: {
                            Image("KofiCup").resizable().scaledToFit().scaledFrame(22, nil)   // Ko-fi's cup logo (asset from Ko-fi's button)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .settingsSection("data")
          }
          .padding(20)
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .pageWidth(.table)
        .onChange(of: e) { schedule() }
        .onChange(of: parts) { schedule() }
        .onChange(of: doses) { schedule() }
    }

    // MARK: Tanks

    /// Heading of a section that belongs to the tank shown (with its name when there are several tanks).
    private func tankHeading(_ title: String) -> Text {
        dataStore.tanks.count > 1 ? Text("\(Text(title))\(Text("  ·  \(e?.tankName ?? "")").foregroundStyle(.secondary))") : Text(title)
    }

    private var tanksSection: some View {
        let current = dataStore.tanks.first { $0.id == dataStore.tankId }
        return Card {
            ForEach(dataStore.tanks) { t in
                HStack(spacing: 12) {
                    Text(t.name).fontWeight(.semibold).scaledFrame(160, nil, alignment: .leading)
                    Text([t.dissolvedOn.map { tr("tanks.dissolvedOn", ["date": isoDateText($0) ?? $0]) },
                          tr("common.litresEffective", ["v": Units.volumeText(t.volume)]), tr("tanks.measurementCount", ["n": "\(t.measurementCount)"]),
                          t.icpCount > 0 ? tr("tanks.icpCount", ["n": "\(t.icpCount)"]) : nil].compactMap { $0 }.joined(separator: " · "))
                        .scaledFont(.caption).foregroundStyle(.secondary)
                    Spacer()
                    if t.id == dataStore.tankId {
                        Text(tr("tanks.shown")).scaledFont(.caption).foregroundStyle(Color.accentColor)
                    } else {
                        Button(tr("tanks.show")) { Task { await dataStore.switchTank(t.id) } }
                    }
                }
                Divider()
            }
            HStack {
                Button(tr("tanks.newTank")) { newTankShown = true }
                if let current {
                    if current.dissolvedOn != nil {
                        Button(tr("tanks.reactivate", ["name": current.name])) {
                            Task { do { try await dataStore.setTankDissolved(nil) } catch { statusMessage = error.localizedDescription } }
                        }
                        .disabled(dataStore.offline)
                    } else {
                        Button(tr("tanks.dissolve", ["name": current.name])) { dissolveDay = Date(); dissolveShown = true }
                            .disabled(dataStore.offline)
                            .popover(isPresented: $dissolveShown, arrowEdge: .bottom) {
                                VStack(alignment: .leading, spacing: 10) {
                                    Text(tr("tanks.dissolveHint")).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                                    DatePicker(tr("tanks.dissolvedOnLabel"), selection: $dissolveDay, displayedComponents: .date)
                                    HStack {
                                        Spacer()
                                        Button(tr("common.cancel")) { dissolveShown = false }
                                        Button(tr("tanks.dissolveConfirm")) {
                                            let f = DateFormatter()
                                            f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
                                            let day = f.string(from: dissolveDay)
                                            dissolveShown = false
                                            Task { do { try await dataStore.setTankDissolved(day) } catch { statusMessage = error.localizedDescription } }
                                        }
                                        .keyboardShortcut(.defaultAction)
                                    }
                                }
                                .padding(14)
                                .scaledFrame(340, nil)
                            }
                    }
                }
                if dataStore.tanks.count > 1, let current {
                    Button(tr("tanks.deleteTank", ["name": current.name]), role: .destructive) { deleteTankAsked = true }
                        .confirmationDialog(tr("tanks.deleteTitle", ["name": current.name]), isPresented: $deleteTankAsked) {
                            Button(tr("tanks.deleteForever"), role: .destructive) {
                                Task {
                                    do { try await dataStore.deleteTank() } catch { statusMessage = error.localizedDescription }
                                }
                            }
                        } message: {
                            Text(tr("tanks.deleteConfirm", ["name": current.name, "n": "\(current.measurementCount)", "icp": "\(current.icpCount)"]))
                        }
                }
            }
        } header: {
            Text(tr("tanks.title"))
        } footer: {
            Text(tr("tanks.scopeHint"))
        }
        .settingsSection("tanks")
    }

    // MARK: Tank

    private func tankSection(_ eb: Binding<FullSettings>) -> some View {
        let x = total
        let counted = parts.map(\.value).filter { $0.counts && $0.volumeEffective != nil }
        let sum = counted.compactMap(\.volumeEffective).reduce(0, +)
        let sumGross = counted.compactMap(\.volumeGross).reduce(0, +)
        return Card {
            Row(tr("common.name")) { TextField(tr("common.name"), text: eb.tankName.limited(TextLimit.tankName)).labelsHidden().scaledFrame(260, nil); UnitGap() }
            Row(tr("settings.totalVolume")) {
                Picker(tr("settings.totalVolume"), selection: eb.volumeCalculated) {
                    Text(tr("settings.calculatedFromParts")).tag(true)
                    Text(tr("settings.enteredManually")).tag(false)
                }
                .labelsHidden().fixedSize()
                UnitGap()
            }
            if eb.wrappedValue.volumeCalculated {
                Row(tr("settings.effectiveVolume")) { Text(Units.volumeText(x?.volume)).monospacedDigit(); UnitGap() }
            } else {
                SettingField(heading: tr("settings.effectiveVolume"), value: inShownUnits(optional(eb.volume), .volume), unit: Units.Kind.volume.unit, decimals: Units.Kind.volume.decimals(1))
            }
            Row(tr("settings.tankType")) {
                Picker(tr("settings.tankType"), selection: Binding(get: { eb.wrappedValue.tankType ?? Additive.TankType.standard.rawValue }, set: { eb.wrappedValue.tankType = $0 })) {
                    ForEach(Additive.TankType.allCases, id: \.self) { Text(tr("tankType." + $0.rawValue)).tag($0.rawValue) }
                }
                .labelsHidden().fixedSize()
                .help(tr("settings.tankTypeHint"))
                UnitGap()
            }
            Row(tr("settings.setupDate")) {
                if let d = eb.wrappedValue.setupDate.flatMap({ FullSettings.isoDate.date(from: String($0.prefix(10))) }) {
                    DatePicker(tr("settings.setupDate"), selection: Binding(get: { d }, set: { eb.wrappedValue.setupDate = FullSettings.isoDate.string(from: $0) }),
                               in: ...Date(), displayedComponents: .date).labelsHidden().fixedSize()
                    Button { eb.wrappedValue.setupDate = nil } label: { Image(systemName: "xmark.circle") }
                        .buttonStyle(.borderless).help(tr("additive.clearSetupDate"))
                } else {
                    Button(tr("additive.noSetupDateButton")) { eb.wrappedValue.setupDate = FullSettings.isoDate.string(from: Date()) }
                }
            }
            if !counted.isEmpty {
                Text(counted.map { "\($0.nameShown.isEmpty ? tr("settings.part") : $0.nameShown) \(Units.volumeText($0.volumeEffective))" }.joined(separator: " + ")
                     + " = \(Units.volumeText(sum))" + (sumGross - sum > 0.5 ? " (\(tr("settings.grossVolume", ["v": Units.volumeText(sumGross)])))" : ""))
                    .scaledFont(.caption).foregroundStyle(.secondary)
            }
            ForEach($parts) { $t in
                Divider()
                TankPartRow(part: $t.value, helpTarget: $deductionHelp, id: t.id) {
                    parts.removeAll { $0.id == t.id }
                }
            }
            Button(tr("settings.addPart")) { parts.append(Entry(value: TankPart())) }
        } header: {
            tankHeading(tr("common.tank"))
        } footer: {
            Text(tr("settings.partsHelp"))
        }
        .settingsSection("tank")
    }

    // MARK: Ongoing dosing

    private var dosingSection: some View {
        Card {
            ForEach($doses) { $d in
                if d.id != doses.first?.id { Divider() }
                let i = doses.firstIndex { $0.id == d.id } ?? 0
                DosingRow(dosing: $d.value,
                          moveUp: i > 0 ? { doses.swapAt(i, i - 1) } : nil,
                          moveDown: i < doses.count - 1 ? { doses.swapAt(i, i + 1) } : nil) { doses.removeAll { $0.id == d.id } }
            }
            HStack {
                ProductMenu(products: dataStore.products, current: nil, pick: { id in
                    if let p = dataStore.product(id), let f = p.forms.first {
                        doses.append(Entry(value: CurrentDosing(agent: p.name, product: p.id, form: f.id, parts: DosingRow.parts(for: f))))
                    }
                }, placeholder: tr("settings.addFromCatalogue"))
                .fixedSize()
                Button(tr("settings.addOwnProduct")) {
                    doses.append(Entry(value: CurrentDosing(agent: "", parts: [DosingPart(name: "", amount: nil, unit: "ml", rhythm: "day")])))
                }
                // Ongoing dosing as a note with the changes since the last such note (since 2026-11-28, like #dos-note in the web app)
                Button(tr("settings.recordDosingNote")) {
                    Task {
                        do { try await dataStore.recordDosingNote(doses.map(\.value)); statusMessage = tr("settings.dosingNoteSaved") }
                        catch { failure = error.localizedDescription }
                    }
                }
                .help(tr("settings.recordDosingNoteHint"))
                .disabled(dataStore.offline)
            }
        } header: {
            tankHeading(tr("common.currentDosing"))
        } footer: {
            Text(tr("settings.dosingHelp"))
        }
        .settingsSection("dosing")
    }

    // MARK: Water change

    private func waterChangeSection(_ eb: Binding<FullSettings>) -> some View {
        let x = total
        let fraction = x.flatMap { $0.volume > 0 && $0.waterChangeLiters > 0 ? $0.waterChangeLiters / $0.volume * 100 : nil }
        let t = eb.wrappedValue.waterChangeIntervalDays
        return Card {
            SettingField(heading: tr("common.changeVolume"), value: inShownUnits(optional(eb.waterChangeLiters), .volume), unit: Units.Kind.volume.unit, decimals: Units.Kind.volume.decimals(1),
                     hint: fraction.map { tr("settings.percentOfEffectiveLitres", ["p": fmt($0, 1), "v": Units.volumeText(x?.volume)]) })
            SettingField(heading: tr("settings.interval"), value: optional(eb.waterChangeIntervalDays), unit: tr("common.days"), decimals: 0,
                     hint: fraction.flatMap { a in t > 0 ? tr("common.percentPerWeek", ["p": fmt(a * 7 / t, 1)]) : nil })
            SettingField(heading: tr("common.mixingVolume"), value: inShownUnits(optional(eb.batchLiters), .volume), unit: Units.Kind.volume.unit, decimals: Units.Kind.volume.decimals(1))
            SettingField(heading: tr("common.targetSalinity"), value: optional(eb.targetSalinity), unit: "‰", decimals: 2)
            Row(tr("common.salt")) {
                Picker(tr("common.salt"), selection: eb.defaultSalt) {
                    ForEach(dataStore.salts) { Text($0.name).tag($0.id) }
                }
                .labelsHidden().scaledFrame(max: 320)
                UnitGap()
            }
            Row(tr("calendar.title"), hint: calendarMessage ?? calendarSeries.map { tr("calendar.waterChangeIn", ["list": $0]) }) {
                if calendarSeries != nil {
                    Button(tr("calendar.remove")) { removeCalendarSeries() }
                }
                Button(tr(calendarSeries != nil ? "calendar.update" : "calendar.add")) { calendarRequest = waterChangeRequest(eb.wrappedValue) }
                    .disabled(t <= 0)
                UnitGap()
            }
            if let tank = dataStore.tankId { CalDAVWaterChangeLine(tank: tank) }
        } header: {
            tankHeading(tr("common.waterChange"))
        }
        .settingsSection("waterChange")
    }

    /// The water change as a series in the user's calendar (EventKit): every `waterChangeIntervalDays` days, replaced on update.
    private func waterChangeRequest(_ x: FullSettings) -> CalendarRequest {
        let tank = loadedTank ?? dataStore.tankId ?? 1
        let days = Int(x.waterChangeIntervalDays.rounded())
        let salt = dataStore.salts.first { $0.id == x.defaultSalt }?.name
        let title = "💦" + (dataStore.tanks.count > 1 ? tr("calendar.waterChangeTitleTank", ["tank": x.tankName]) : tr("calendar.waterChangeTitle"))
        let notes = tr("calendar.waterChangeNotes", ["volume": Units.volumeText(x.waterChangeLiters)]) + (salt.map { " · \($0)" } ?? "")
        return CalendarRequest(heading: tr("calendar.waterChangeHeading"),
                               summary: tr("calendar.waterChangeSummary", ["days": "\(days)", "volume": Units.volumeText(x.waterChangeLiters)]),
                               entry: CalDAVDraft(uid: "water-change-\(tank)", title: title, notes: notes, every: days)) { start, calendar, alarm in
            try ReefCalendar.shared.saveWaterChange(tank: tank, title: title, notes: notes, start: start, everyDays: days, list: calendar, alarm: alarm)
        }
    }

    private func refreshCalendarSeries() {
        calendarSeries = ReefCalendar.shared.waterChangeList(tank: loadedTank ?? dataStore.tankId ?? 1)
    }

    private func removeCalendarSeries() {
        do { try ReefCalendar.shared.removeWaterChange(tank: loadedTank ?? dataStore.tankId ?? 1); calendarMessage = tr("calendar.removed") }
        catch { calendarMessage = error.localizedDescription }
        refreshCalendarSeries()
    }

    // MARK: Test parameters

    /// Order of the combined list (like TP_REIHE in app.js).
    private static let tpOrder = ["calcium", "magnesium", "kh", "potassium", "nitrate", "phosphate", "nh4", "no2", "sio4", "sr", "iodine", "boron", "cu", "fe",
                                  "temperature", "density", "relativeDensity", "salinity", "ph", "o2", "orp", "conductivity"]

    private var testParametersSection: some View {
        // Lab-only ICP values after all others, in the order of the ICP elements, under their own heading
        func position(_ k: String) -> Int {
            if let z = additional.first(where: { $0.key == k }), z.labOnly == true { return 1000 + z.order }
            return Self.tpOrder.firstIndex(of: k) ?? 999
        }
        let keys = (targetEntries.map(\.parameter) + additional.map(\.key)).sorted { position($0) < position($1) }
        let firstLabOnly = keys.first { position($0) >= 1000 }
        return Card {
            // Rating of ICP values (all tanks; like #e-icpRangeSource in the web app)
            Picker(tr("settings.icpRangeSource"), selection: Binding(get: { dataStore.icpRangeSource }, set: { new in
                Task { try? await dataStore.setICPRangeSource(new) }
            })) {
                Text(tr("settings.icpRangeLab")).tag(ICPRangeSource.lab)
                Text(tr("settings.icpRangeTarget")).tag(ICPRangeSource.target)
            }
            .pickerStyle(.segmented)
            .disabled(dataStore.offline)
            Text(tr("settings.icpRangeHint")).scaledFont(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ForEach(keys, id: \.self) { k in
                if k == firstLabOnly {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tr("settings.icpValues")).scaledFont(.headline)
                        Text(tr("icp.idealDefaultsBasis")).scaledFont(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.top, 14)
                } else if k != keys.first { Divider() }
                if let i = targetEntries.firstIndex(where: { $0.parameter == k }), let w = dataStore.parameters[k] {
                    TestParameterRow(name: w.name, short: w.short, unit: w.unit, decimals: w.decimals, tests: w.tests ?? "", key: k,
                                       linked: DataStore.icpFixed[k] != nil, defaults: targetEntries[i].defaults,
                                       active: Binding(get: { targetEntries[i].active != false }, set: { targetEntries[i].active = $0 ? nil : false; tpSchedule() }),
                                       min: Binding(get: { targetEntries[i].min }, set: { targetEntries[i].min = $0; tpSchedule() }),
                                       max: Binding(get: { targetEntries[i].max }, set: { targetEntries[i].max = $0; tpSchedule() }),
                                       scaleMin: Binding(get: { targetEntries[i].scaleMin }, set: { targetEntries[i].scaleMin = $0; tpSchedule() }),
                                       scaleMax: Binding(get: { targetEntries[i].scaleMax }, set: { targetEntries[i].scaleMax = $0; tpSchedule() }))
                } else if let i = additional.firstIndex(where: { $0.key == k }) {
                    let z = additional[i]
                    TestParameterRow(name: z.name, short: z.short, unit: z.unit, decimals: z.decimals, tests: z.tests, key: k,
                                       linked: z.icp != nil, defaults: z.defaults,
                                       active: Binding(get: { additional[i].active }, set: { additional[i].active = $0; tpSchedule() }),
                                       min: Binding(get: { additional[i].min }, set: { additional[i].min = $0; tpSchedule() }),
                                       max: Binding(get: { additional[i].max }, set: { additional[i].max = $0; tpSchedule() }),
                                       scaleMin: Binding(get: { additional[i].scaleMin }, set: { additional[i].scaleMin = $0; tpSchedule() }),
                                       scaleMax: Binding(get: { additional[i].scaleMax }, set: { additional[i].scaleMax = $0; tpSchedule() }))
                }
            }
        } header: {
            Text(tr("settings.testParameters"))
        } footer: {
            Text(tr("settings.testParametersHelp"))
        }
        .settingsSection("testParameters")
    }

    // MARK: Products and limits

    /// Own additives (since 2026-11-28, like the card in the web app): acting like a catalog additive at a strength, with recipe and notes.
    private func ownAdditivesSection(_ eb: Binding<FullSettings>) -> some View {
        Card {
            ForEach(eb.agent.ownAdditives) { $a in
                OwnAdditiveEditor(additive: $a, catalog: dataStore.additives) {
                    eb.wrappedValue.agent.ownAdditives.removeAll { $0.id == a.id }
                }
                Divider()
            }
            if eb.wrappedValue.agent.ownAdditives.isEmpty { Text(tr("settings.noOwnAdditives")).foregroundStyle(.secondary) }
            Button(tr("settings.addOwnAdditive")) {
                var a = Additive(id: "own-" + UUID().uuidString.lowercased(), name: "", category: .own, unit: "ml")
                a.strength = 100
                eb.wrappedValue.agent.ownAdditives.append(a)
            }
        } header: {
            Text(tr("additive.groupOwn"))
        } footer: {
            Text(tr("settings.ownAdditivesHint"))
        }
        .settingsSection("ownAdditives")
    }

    private func agentSection(_ eb: Binding<FullSettings>) -> some View {
        Card {
            Text(tr("settings.groupAllProducts")).scaledFont(.subheadline, .semibold)
            Row(tr("settings.doseStep")) {
                Picker(tr("settings.doseStep"), selection: eb.agent.doseStepMl) {
                    ForEach(AgentSettings.doseSteps, id: \.self) { Text("\(fmt($0, $0 < 1 ? 1 : 0)) ml").tag($0) }
                }
                .labelsHidden().fixedSize()
                .help(tr("settings.doseStepHint"))
                UnitGap()
            }
            Text(tr("settings.doseStepHint")).scaledFont(.caption).foregroundStyle(.secondary)
            SettingField(heading: tr("settings.chemicalPurity"), value: optional(eb.agent.purityPercent), unit: "%", decimals: 1)
            Text(tr("settings.ballingInCalculator")).scaledFont(.caption).foregroundStyle(.secondary)
            RemovedDosingProducts()
            Text(tr("settings.productsDeleteInCalculator")).scaledFont(.caption).foregroundStyle(.secondary)
        } header: {
            Text(tr("common.product"))
        }
        .settingsSection("agents")
    }

    private func limitsSection(_ eb: Binding<FullSettings>) -> some View {
        Card {
            SettingField(heading: tr("common.calcium"), value: optional(eb.limits.calcium), unit: "mg/l", decimals: 1)
            SettingField(heading: tr("common.magnesium"), value: optional(eb.limits.magnesium), unit: "mg/l", decimals: 1)
            SettingField(heading: "KH", value: optional(eb.limits.kh), unit: "°dKH", decimals: 2)
            SettingField(heading: tr("common.salinity"), value: optional(eb.maxSalinityPerDay), unit: "‰", decimals: 2)
        } header: {
            Text(tr("settings.maxRisePerDay"))
        } footer: {
            Text(tr("settings.limitsHelp"))
        }
        .settingsSection("limits")
    }

    // MARK: Login

    private var authSection: some View {
        Card {
            Row(tr("common.connectedVia")) { Text(dataStore.api.via) }
            if let user {
                Row(tr("common.signedInAs")) { Text(user) }
                HStack {
                    Button(tr("settings.changePassword")) { passwordShown = true }
                    Button(tr("common.signOut")) {
                        Task { await dataStore.api.logout(); await dataStore.load(reconnect: true) }
                    }
                }
            } else {
                Text(tr("settings.passwordHomeNetwork"))
                    .foregroundStyle(.secondary)
            }
            SettingsLink { Text(tr("common.connectionSettings")) }
        } header: {
            Text(tr("settings.signInAndConnection"))
        } footer: {
            if user != nil {
                Text(tr("settings.passwordHelp"))
            }
        }
        .settingsSection("login")
    }
}

// MARK: - Building blocks

/// Card with heading, content and footnote (like the cards of the web app).
/// A card marked with `.settingsSection(id)` can be collapsed: a click on the heading (or its chevron) closes and opens it.
struct Card<InnerContent: View, HeaderContent: View, FooterContent: View>: View {
    let innerContent: InnerContent
    let headerContent: HeaderContent
    let footerContent: FooterContent
    @Environment(\.settingsSection) private var section
    @AppStorage(CollapsedSections.key) private var collapsedRaw = ""
    init(@ViewBuilder content: () -> InnerContent, @ViewBuilder header: () -> HeaderContent, @ViewBuilder footer: () -> FooterContent) {
        innerContent = content(); headerContent = header(); footerContent = footer()
    }
    var body: some View {
        let closed = section.map { CollapsedSections.ids(collapsedRaw).contains($0) } ?? false
        VStack(alignment: .leading, spacing: 8) {
            if let section {
                let text = tr(closed ? "settings.expandSection" : "settings.collapseSection")
                HStack(alignment: .firstTextBaseline) {
                    headerContent.scaledFont(.title3, .bold)
                    Spacer(minLength: 8)
                    Button { CollapsedSections.set(section, closed: !closed) } label: {
                        Image(systemName: "chevron.down").rotationEffect(.degrees(closed ? -90 : 0))
                    }
                    .buttonStyle(.borderless)
                    .help(text).accessibilityLabel(text)
                }
                .contentShape(Rectangle())
                .onTapGesture { CollapsedSections.set(section, closed: !closed) }
            } else {
                headerContent.scaledFont(.title3, .bold)
            }
            if !closed {
                VStack(alignment: .leading, spacing: 12) { innerContent }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.separator))
                footerContent.scaledFont(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .environment(\.settingsSection, nil)   // cards inside a section are not collapsible themselves
    }
}

/// Settings sections the user closed (since 2026-12-10, like the web app): their ids in UserDefaults, per Mac; all open at first.
enum CollapsedSections {
    static let key = "settings.collapsedSections"
    static func ids(_ raw: String) -> Set<String> { Set(raw.split(separator: ",").map(String.init)) }
    static func set(_ id: String, closed: Bool) {
        var all = ids(UserDefaults.standard.string(forKey: key) ?? "")
        if closed { all.insert(id) } else { all.remove(id) }
        UserDefaults.standard.set(all.sorted().joined(separator: ","), forKey: key)
    }
    static func setAll(_ all: [String], closed: Bool) {
        UserDefaults.standard.set(closed ? all.sorted().joined(separator: ",") : "", forKey: key)
    }
}

private struct SettingsSectionKey: EnvironmentKey { static let defaultValue: String? = nil }
extension EnvironmentValues {
    var settingsSection: String? {
        get { self[SettingsSectionKey.self] }
        set { self[SettingsSectionKey.self] = newValue }
    }
}

extension View {
    /// Section of the settings: id for the jump menu, and the card in it becomes collapsible.
    func settingsSection(_ id: String) -> some View { environment(\.settingsSection, id).id(id) }
}

extension Card where FooterContent == EmptyView {
    init(@ViewBuilder content: () -> InnerContent, @ViewBuilder header: () -> HeaderContent) {
        self.init(content: content, header: header, footer: { EmptyView() })
    }
}

extension Card where HeaderContent == Text, FooterContent == EmptyView {
    init(_ heading: String, @ViewBuilder content: () -> InnerContent) {
        self.init(content: content, header: { Text(heading) }, footer: { EmptyView() })
    }
}

/// Row: label on the left, content on the right.
struct Row<InnerContent: View>: View {
    let heading: String
    var hint: String? = nil
    let innerContent: InnerContent
    init(_ heading: String, hint: String? = nil, @ViewBuilder innerContent: () -> InnerContent) {
        self.heading = heading; self.hint = hint; self.innerContent = innerContent()
    }
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(heading)
                if let hint { Text(hint).scaledFont(.caption).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 16)
            innerContent
        }
    }
}

/// The empty unit column of a row without a unit, so its control ends where the number fields end (`SettingField`).
struct UnitGap: View {
    var body: some View { Color.clear.scaledFrame(52, 1) }
}

/// Number field as a row (label on the left, field and unit on the right).
struct SettingField: View {
    let heading: String
    @Binding var value: Double?
    var unit = ""
    var decimals = 2
    var hint: String? = nil
    var focusRequest = 0
    var body: some View {
        Row(heading, hint: hint) {
            NumberInput(heading: heading, value: $value, decimals: decimals, focusRequest: focusRequest).scaledFrame(110, nil)
            // a unit column of the same width in every row, also without a unit, so the fields line up (2026-12-06; like the empty
            // column next to the salt for Part B)
            Text(unit).foregroundStyle(.secondary).fixedSize().scaledFrame(52, nil, alignment: .leading)
        }
    }
}

// MARK: - Rows

/// One part of the tank: name, volume entered or from dimensions, counts, remark.
struct TankPartRow: View {
    @Binding var part: TankPart
    @Binding var helpTarget: UUID?
    let id: UUID
    let onRemove: () -> Void
    @State private var ask = false

    /// Name suggestions in the app language (the chosen name is stored as the user's text).
    private static var names: [String] {
        [tr("settings.displayTank"), tr("settings.mainTank"), tr("settings.sump"), tr("settings.pumpChamber"), tr("settings.filterChamber"), tr("settings.topOffChamber"),
         tr("settings.refugium"), tr("settings.algaeRefugium"), tr("settings.roReserve")]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                TextField(tr("settings.partName"), text: $part.nameShown.limited(TextLimit.tankName), prompt: Text(tr("settings.partNamePlaceholder")))
                    .scaledFrame(max: 220)
                Menu {
                    ForEach(Self.names, id: \.self) { n in Button(n) { part.nameShown = n } }
                } label: { Image(systemName: "list.bullet") }
                    .menuStyle(.borderlessButton).fixedSize()
                    .help(tr("settings.choosePartName"))
                Picker(tr("settings.volume"), selection: $part.fromDimensions) {
                    Text(tr("settings.enterVolume")).tag(false)
                    Text(tr("settings.fromDimensions")).tag(true)
                }
                .labelsHidden().fixedSize()
                if part.fromDimensions {
                    Picker(tr("settings.dimensions"), selection: $part.outerDimensions) {
                        Text(tr("settings.insideDimensions")).tag(false)
                        Text(tr("settings.outsideDimensions")).tag(true)
                    }
                    .labelsHidden().fixedSize()
                }
                Toggle(tr("settings.counts"), isOn: $part.counts).toggleStyle(.checkbox)
                Spacer()
                Button(role: .destructive) {
                    if part.name.isEmpty && part.volumeEffective == nil { onRemove() } else { ask = true }
                } label: { Image(systemName: "xmark.circle") }
                    .buttonStyle(.borderless)
                    .help(tr("settings.remove"))
            }
            if part.fromDimensions {
                HStack(alignment: .bottom, spacing: 12) {
                    SmallField(heading: tr("settings.length"), value: inShownUnits($part.partLength, .length), unit: Units.Kind.length.unit)
                    SmallField(heading: tr("settings.width"), value: inShownUnits($part.breadth, .length), unit: Units.Kind.length.unit)
                    SmallField(heading: tr("settings.waterLevel"), value: inShownUnits($part.fillHeight, .length), unit: Units.Kind.length.unit)
                    SmallField(heading: tr("settings.wall"), value: inShownUnits($part.wallThickness, .wall), unit: Units.Kind.wall.unit, decimals: Units.Kind.wall.decimals(1))
                    SmallField(heading: tr("settings.dividers"), value: intBinding($part.dividers), decimals: 0, breadth: 44)
                    SmallField(heading: tr("settings.deduction"), value: $part.deductionPercent, unit: "%")
                    Button { helpTarget = id } label: { Image(systemName: "info.circle") }
                        .buttonStyle(.borderless)
                        .help(tr("settings.deductionHelpLabel"))
                        .popover(isPresented: Binding(get: { helpTarget == id }, set: { if !$0 { helpTarget = nil } })) { DeductionHelp() }
                }
                Text(resultText).scaledFont(.caption).foregroundStyle(.secondary)
            } else {
                SmallField(heading: tr("settings.waterVolume"), value: inShownUnits($part.volume, .volume), unit: Units.Kind.volume.unit, decimals: Units.Kind.volume.decimals(1), breadth: 80)
            }
            TextField(tr("settings.note"), text: Binding(get: { part.remarkShown ?? "" }, set: { part.setRemarkShown($0) }),
                      prompt: Text(tr("settings.partNotePlaceholder")), axis: .vertical)
                .lineLimit(1...4)
        }
        .padding(.vertical, 6)
        .confirmationDialog(tr("settings.removePartConfirm", ["name": part.nameShown.isEmpty ? tr("settings.part") : part.nameShown]), isPresented: $ask) {
            Button(tr("settings.remove"), role: .destructive) { onRemove() }
        }
    }

    private var resultText: String {
        guard let r = part.calculation else { return tr("settings.enterDimensions") }
        let deduction = min(95, max(0, part.deductionPercent ?? 0))
        return tr("settings.insideSummary", ["l": fmt(Units.shown(r.lengthInner, .length), 1), "b": "\(fmt(Units.shown(r.breadthInner, .length), 1)) \(Units.Kind.length.unit)", "v": Units.volumeText(r.gross, 1)])
            + (deduction > 0 ? " · " + tr("settings.netSummary", ["v": Units.volumeText(r.net, 1), "p": fmt(deduction, 1)]) : "")
    }
}

/// One product of the ongoing dosing (since 2026-11-27): product and form of the catalog with a line per component, or a free
/// product with its own components (like the blocks in the web app).
struct DosingRow: View {
    @Environment(DataStore.self) private var dataStore
    @Binding var dosing: CurrentDosing
    /// Moving within the list (order only, no change of the dosing for the dosing note); nil at the top or bottom.
    var moveUp: (() -> Void)? = nil
    var moveDown: (() -> Void)? = nil
    let onRemove: () -> Void
    @State private var ask = false

    private var product: DosingProductInfo? { dataStore.product(dosing.product) }
    private var form: DosingFormInfo? { product.flatMap { p in p.forms.first { $0.id == dosing.form } ?? p.forms.first } }

    /// Parts for a form: one per component, amount and rhythm kept where the component was already there.
    static func parts(for f: DosingFormInfo, keeping old: [DosingPart] = []) -> [DosingPart] {
        f.components.map { c in
            let o = old.first { $0.component == c.id }
            return DosingPart(component: c.id, name: c.name, amount: o?.amount, unit: CurrentDosing.unitStored(c.unit), rhythm: o?.rhythm ?? "day")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                if let p = product {
                    ProductMenu(products: dataStore.products, current: p.id) { id in
                        guard let q = dataStore.product(id), let f = q.forms.first else { return }
                        let before = dosing
                        dosing = CurrentDosing(agent: q.name, product: q.id, form: f.id, parts: Self.parts(for: f))
                        dosing.takeRemark(of: before)
                    }
                    .fixedSize()
                    if p.combi { Text(tr("dosing.combi")).scaledFont(.caption).foregroundStyle(Color.accentColor) }
                    Spacer()
                    if p.forms.count > 1 {
                        Picker(tr("dosing.form"), selection: Binding(get: { form?.id ?? "" }, set: { id in
                            guard let f = p.forms.first(where: { $0.id == id }) else { return }
                            dosing.form = f.id
                            dosing.parts = Self.parts(for: f, keeping: dosing.parts)
                        })) { ForEach(p.forms) { Text($0.label).tag($0.id) } }
                            .labelsHidden().pickerStyle(.segmented).fixedSize()
                    } else if let f = form {
                        Text(f.label).foregroundStyle(.secondary)
                    }
                } else {
                    TextField(tr("common.product"), text: Binding(get: { dosing.agent }, set: { new in
                        let new = String(new.prefix(TextLimit.productName))
                        dosing.agent = new
                        if dosing.parts.count == 1 { dosing.parts[0].name = new }   // a free product with one part: the part is the product
                    }), prompt: Text(tr("settings.agentPlaceholder")))
                    ProductMenu(products: dataStore.products, current: nil, pick: { id in
                        guard let q = dataStore.product(id), let f = q.forms.first else { return }
                        let before = dosing
                        dosing = CurrentDosing(agent: q.name, product: q.id, form: f.id, parts: Self.parts(for: f))
                        dosing.takeRemark(of: before)
                    }, placeholder: "☰")
                    .menuStyle(.borderlessButton).fixedSize()
                    .help(tr("settings.chooseFromCatalogue"))
                    Text(tr("settings.freeProduct")).scaledFont(.caption).foregroundStyle(.secondary)
                }
                if moveUp != nil || moveDown != nil {
                    Button { moveUp?() } label: { Image(systemName: "arrow.up") }
                        .buttonStyle(.borderless).disabled(moveUp == nil)
                        .help(tr("settings.dosingMoveUp"))
                    Button { moveDown?() } label: { Image(systemName: "arrow.down") }
                        .buttonStyle(.borderless).disabled(moveDown == nil)
                        .help(tr("settings.dosingMoveDown"))
                }
                Button(role: .destructive) {
                    if dosing.agent.isEmpty && dosing.parts.allSatisfy({ $0.amount == nil }) { onRemove() } else { ask = true }
                } label: { Image(systemName: "xmark.circle") }
                    .buttonStyle(.borderless)
                    .help(tr("settings.remove"))
            }
            if let r = form?.recipe { Text(r).scaledFont(.caption).foregroundStyle(.secondary) }
            ForEach(Array(dosing.parts.indices), id: \.self) { i in partRow(i) }
            if product == nil {
                Button(tr("settings.addComponent")) {
                    if dosing.parts.count == 1 && dosing.parts[0].name == dosing.agent { dosing.parts[0].name = "" }
                    dosing.parts.append(DosingPart(name: "", amount: nil, unit: dosing.parts.last?.unit ?? "ml", rhythm: "day"))
                }
                .buttonStyle(.link)
            }
            TextField(tr("settings.note"), text: Binding(get: { dosing.remarkShown ?? "" }, set: { dosing.setRemarkShown($0) }),
                      prompt: Text(tr("settings.dosingNotePlaceholder")), axis: .vertical)
                .lineLimit(1...4)
        }
        .padding(.vertical, 6)
        .onAppear { fillMissingUnits() }
        .confirmationDialog(tr("settings.removeDosingConfirm", ["name": dosing.agent.isEmpty ? tr("common.product") : (product?.name ?? dosing.agent)]), isPresented: $ask) {
            Button(tr("settings.remove"), role: .destructive) { onRemove() }
        }
    }

    /// Entries taken over without a unit (e.g. Bio-Magnesium powder) get the unit of their catalog component (since 2026-11-27).
    private func fillMissingUnits() {
        guard let f = form else { return }
        for i in dosing.parts.indices where dosing.parts[i].unit.isEmpty {
            if let c = f.components.first(where: { $0.id == dosing.parts[i].component }) { dosing.parts[i].unit = CurrentDosing.unitStored(c.unit) }
        }
    }

    /// Rounds the amount of part `i` when its unit is dosed whole.
    private func roundIfWhole(_ i: Int) {
        if DosingUnitWord.isWhole(dosing.parts[i].unit), let a = dosing.parts[i].amount { dosing.parts[i].amount = a.rounded() }
    }

    /// One component: name (from the catalog or entered), amount, unit, rhythm.
    @ViewBuilder private func partRow(_ i: Int) -> some View {
        let free = product == nil
        HStack(spacing: 10) {
            if free {
                if dosing.parts.count > 1 {
                    TextField(tr("settings.componentName"), text: $dosing.parts[i].name.limited(TextLimit.productName))
                } else {
                    Text(tr("settings.amountAndFrequency")).foregroundStyle(.secondary)
                    Spacer()
                }
            } else {
                let c = form?.components.first { $0.id == dosing.parts[i].component }
                VStack(alignment: .leading, spacing: 1) {
                    Text(c?.name ?? dosing.parts[i].name)
                    if let ps = c?.parameter, !ps.isEmpty { Text(ps.map(\.name).joined(separator: " · ")).scaledFont(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
            }
            // whole units (scoops, capsules, drops) without decimals (since 2026-11-27)
            let whole = DosingUnitWord.isWhole(dosing.parts[i].unit)
            NumberInput(heading: tr("settings.amount"), value: Binding(get: { dosing.parts[i].amount },
                                                                     set: { v in dosing.parts[i].amount = whole ? v.map { $0.rounded() } : v }),
                        decimals: whole ? 0 : 2).scaledFrame(70, nil)
            TextField(tr("settings.unit"), text: Binding(get: { CurrentDosing.unitDisplay(dosing.parts[i].unit) },
                                                          set: { dosing.parts[i].unit = DosingUnitWord.normalized($0); roundIfWhole(i) })).scaledFrame(80, nil)
            Menu {
                ForEach(["ml", "g"] + DosingUnitWord.ids, id: \.self) { x in Button(CurrentDosing.unitDisplay(x)) { dosing.parts[i].unit = x; roundIfWhole(i) } }
            } label: { Image(systemName: "chevron.down") }
                .menuStyle(.borderlessButton).fixedSize()
                .help(tr("settings.chooseUnit"))
            Picker(tr("settings.frequency"), selection: $dosing.parts[i].rhythm) {
                Text(tr("common.perDay")).tag("day")
                Text(tr("common.perWeek")).tag("week")
            }
            .labelsHidden().fixedSize()
            if free && dosing.parts.count > 1 {
                Button(role: .destructive) { dosing.parts.remove(at: i) } label: { Image(systemName: "minus.circle") }
                    .buttonStyle(.borderless)
                    .help(tr("settings.removeComponent"))
            }
        }
        .padding(.leading, 12)
    }
}

/// One test parameter: on/off, target and scale, below it the test kits (with instructions as a link).
struct TestParameterRow: View {
    @Environment(DataStore.self) private var dataStore
    let name: String
    let short: String
    let unit: String
    let decimals: Int
    let tests: String
    let key: String
    /// Linked to an ICP element: the range stays editable when switched off (it is the ICP ideal range).
    var linked = false
    /// Defaults from the server; „Default“ resets target range and scale when they were changed by hand.
    var defaults: RangeDefaults? = nil
    @Binding var active: Bool
    @Binding var min: Double?
    @Binding var max: Double?
    @Binding var scaleMin: Double?
    @Binding var scaleMax: Double?

    /// Target range or scale differs from the default.
    private func custom(_ d: RangeDefaults) -> Bool {
        zip([min, max, scaleMin, scaleMax], [d.min, d.max, d.scaleMin, d.scaleMax]).contains { a, b in
            switch (a, b) {
            case (nil, nil): false
            case let (x?, y?): abs(x - y) > 1e-9
            default: true
            }
        }
    }

    private func rangeText(_ a: Double?, _ b: Double?) -> String {
        a == nil && b == nil ? "–" : "\(a.map { fmt($0, decimals) } ?? "")–\(b.map { fmt($0, decimals) } ?? "")"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .bottom, spacing: 12) {
                Toggle(isOn: $active) {
                    HStack(spacing: 6) {
                        Text(name)
                        Text([short != name ? short : nil, unit.isEmpty ? nil : unit].compactMap { $0 }.joined(separator: " · "))
                            .scaledFont(.caption).foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.checkbox)
                .scaledFrame(min: 200, alignment: .leading)
                if let d = defaults, custom(d) {
                    Button("↺ " + tr("settings.resetToDefault")) {
                        min = d.min; max = d.max; scaleMin = d.scaleMin; scaleMax = d.scaleMax
                    }
                    .buttonStyle(.link).scaledFont(.caption)
                    .help(tr("settings.resetToDefaultHint", ["range": rangeText(d.min, d.max), "scale": rangeText(d.scaleMin, d.scaleMax), "unit": unit]))
                }
                Spacer()
                Group {
                    SmallField(heading: tr("settings.targetFrom"), value: $min, decimals: decimals + 2, breadth: 70)
                    SmallField(heading: tr("settings.to"), value: $max, decimals: decimals + 2, breadth: 70)
                    SmallField(heading: tr("settings.scaleFrom"), value: $scaleMin, decimals: decimals + 2, breadth: 70)
                    SmallField(heading: tr("settings.to"), value: $scaleMax, decimals: decimals + 2, breadth: 70)
                }
                .disabled(!active && !linked)
            }
            if !tests.isEmpty {
                let kits = tests.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                FlowLayout(gap: 4) {
                    ForEach(Array(kits.enumerated()), id: \.offset) { i, k in
                        HStack(spacing: 4) {
                            if let t = dataStore.testForKit(parameter: key, kit: k) {
                                Button(k) { dataStore.testPath = [t.id]; dataStore.area = .tests }
                                    .buttonStyle(.link)
                                    .help(tr("settings.openTestInstructions"))
                            } else {
                                Text(k).foregroundStyle(.secondary)
                            }
                            if i < kits.count - 1 { Text("|").foregroundStyle(.tertiary) }
                        }
                        .scaledFont(.caption)
                    }
                }
            }
        }
        .opacity(active ? 1 : 0.55)
        .padding(.vertical, 4)
    }
}

// MARK: - Help on the deduction

/// Help text on the deduction (like HILFE_ABZUG in app.js). Research 2026-11-13:
/// - Density of aragonite 2.93–2.95 g/cm³ (Handbook of Mineralogy, webmineral) → solid 0.34 l/kg (derived).
/// - Displacement by reef rock 0.35–0.55 l/kg (derived: lower bound solid; upper bound forum values Reef Central).
/// - Usual amount of rock 0.75–1.5 lb/gal ≈ 9–18 kg/100 l (Bulk Reef Supply; Reef Builders 2015) → 3–10 % (derived).
/// - Aragonite sand bulk density 1.36–1.54 kg/l (Bulk Reef Supply, CaribSea) → about 50 % pores (derived).
/// - Gross/net through glass and overflow about 15 %, salt method ±2 % (Reef Builders 2020, Fish Geeks).
/// - Heater rod 300 W (Eheim, Ø 36 mm, 496 mm) ≈ 0.5 l (derived).
struct DeductionHelp: View {
    private static var guidelines: [(String, String, String)] { [
        (tr("settings.helpDisplayTank"), "5–10 %", tr("settings.helpDisplayTankText")),
        (tr("settings.helpFilterRock"), "25–35 %", tr("settings.helpFilterRockText")),
        (tr("settings.helpFilterSponge"), "0–5 %", tr("settings.helpFilterSpongeText")),
        (tr("settings.helpPumpChamber"), "5–15 %", tr("settings.helpPumpChamberText")),
        (tr("settings.helpEmptyChamber"), "0 %", tr("settings.helpEmptyChamberText")),
    ] }
    private static var sources: [(String, String)] { [
        ("Handbook of Mineralogy", "https://www.handbookofmineralogy.org/pdfs/aragonite.pdf"),
        ("webmineral", "http://webmineral.com/data/Aragonite.shtml"),
        ("Bulk Reef Supply (\(tr("settings.rock")))", "https://www.bulkreefsupply.com/marco-reef-saver-dry-aquarium-live-rock.html"),
        ("Reef Builders 2015", "https://reefbuilders.com/2015/08/21/how-much-live-rock-do-you-really-need"),
        ("Bulk Reef Supply (\(tr("settings.caribSeaSand")))", "https://www.bulkreefsupply.com/natural-reef-arag-alive-live-sand-caribsea.html"),
        ("Reef Builders 2020", "https://reefbuilders.com/2020/11/05/measuring-actual-tank-volume-using-pre-measured-salt-mix"),
        ("Fish Geeks", "https://fishgeeks.com/?p=17368"),
        ("Eheim", "https://eheim.com/ca_CA/detail/01909d3654d17116a26bb57e02d905b8"),
    ] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(tr("settings.helpDeductionTitle")).scaledFont(.headline)
                Text(markdown: tr("settings.helpDeductionIntro"))
                Text(tr("settings.helpGuideValues")).scaledFont(.subheadline, .bold)
                Grid(alignment: .topLeading, horizontalSpacing: 10, verticalSpacing: 8) {
                    ForEach(Self.guidelines, id: \.0) { b, a, g in
                        GridRow {
                            Text(b).bold().scaledFrame(150, nil, alignment: .leading)
                            Text(a).monospacedDigit().scaledFrame(62, nil, alignment: .leading)
                            Text(g).foregroundStyle(.secondary)
                        }
                        Divider().gridCellUnsizedAxes(.horizontal)
                    }
                }
                Text(tr("settings.helpWorkItOut")).scaledFont(.subheadline, .bold)
                VStack(alignment: .leading, spacing: 4) {
                    Text(markdown: tr("settings.helpRock"))
                    Text(markdown: tr("settings.helpSand"))
                    Text(markdown: tr("settings.helpEquipment"))
                    Text(markdown: tr("settings.helpPercent"))
                }
                Text(tr("settings.helpMoreImportant")).scaledFont(.subheadline, .bold)
                Text(markdown: tr("settings.helpWaterLevel"))
                Text(tr("settings.helpMeasure")).scaledFont(.subheadline, .bold)
                VStack(alignment: .leading, spacing: 4) {
                    Text(markdown: tr("settings.helpMeasureSalt"))
                    Text(markdown: tr("settings.helpMeasureMagnesium"))
                }
                Text(tr("settings.helpIfInDoubt")).scaledFont(.subheadline, .bold)
                Text(markdown: tr("settings.helpDeductMore"))
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("settings.helpSources"))
                    FlowLayout(gap: 8) {
                        ForEach(Self.sources, id: \.0) { n, u in Link(n, destination: URL(string: u)!) }
                    }
                }
                .scaledFont(.caption).foregroundStyle(.secondary)
            }
            .padding(18)
        }
        .scaledFrame(560, 520)
    }
}

// MARK: - Salt profiles

/// Editor of one salt profile as a sheet (since 2026-12-02 opened from the salt calculator; before a list in the settings):
/// an existing salt, a copy (empty ID) or a new one. Salts apply to all tanks. `saved` gets the ID after saving.
struct SaltEditor: View {
    @Environment(DataStore.self) private var dataStore
    @Environment(\.dismiss) private var close
    @State var s: SaltProfile
    let title: String
    let saved: (String) -> Void
    @State private var failure: String?
    @State private var saving = false

    /// A new salt with example values (like the web app).
    static let blank = SaltProfile(id: "", name: "", measured: SaltData(calcium: 440, magnesium: 1320, kh: 8, gramsPerLiter: 36), isCustom: true)

    /// A copy for the editor: no ID yet, name with „(copy)“, an own salt.
    static func copy(of x: SaltProfile) -> SaltProfile {
        var c = x
        c.id = ""; c.name += " (\(tr("settings.copy")))"; c.isCustom = true; c.catalog = nil
        return c
    }

    var body: some View {
        VStack(spacing: 0) {
            // a sheet shows no navigation title on macOS: the title as a heading
            Text(title).scaledFont(.title3, .bold).frame(maxWidth: .infinity, alignment: .leading).padding([.horizontal, .top], 16)
            Form {
                Section {
                    TextField(tr("common.name"), text: $s.name.limited(TextLimit.saltName))
                } footer: { Text(tr("salt.allTanksHint")) }
                dataSetEditor(\.manufacturer, title: tr("salt.manufacturerData"))
                dataSetEditor(\.measured, title: tr("salt.measuredData"))
                TextField(tr("settings.comment"), text: Binding(get: { s.comment ?? "" }, set: { s.comment = $0.isEmpty ? nil : $0 }), axis: .vertical)
                    .lineLimit(3...8)
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                if let failure { Text(failure).foregroundStyle(.red) }
                Spacer()
                Button(tr("common.cancel")) { close() }.keyboardShortcut(.cancelAction)
                Button(tr("common.save")) { Task { await persist() } }.keyboardShortcut(.defaultAction).disabled(saving)
            }
            .padding(12)
        }
        .scaledFrame(520, 640)
    }

    /// One data set (manufacturer statements or measured values): switch „available“, values with reference salinity,
    /// source, date and remark (like the web app).
    @ViewBuilder private func dataSetEditor(_ key: WritableKeyPath<SaltProfile, SaltData?>, title: String) -> some View {
        // the manufacturer statements of a catalog salt come from the catalog and cannot be changed (since 2026-12-04)
        let locked = key == \SaltProfile.manufacturer && s.catalog == true && !s.id.isEmpty
        Section {
            if locked { Text(tr("salt.manufacturerLocked")).scaledFont(.caption).foregroundStyle(.secondary) }
            Group {
                Toggle(tr("settings.dataSetPresent"), isOn: Binding(get: { s[keyPath: key] != nil }, set: { on in
                    s[keyPath: key] = on ? (s[keyPath: key] ?? SaltData(calcium: nil, magnesium: nil, kh: nil, gramsPerLiter: nil)) : nil
                }))
                if s[keyPath: key] != nil {
                    let d = Binding(get: { s[keyPath: key] ?? SaltData(calcium: nil, magnesium: nil, kh: nil, gramsPerLiter: nil) },
                                    set: { if s[keyPath: key] != nil { s[keyPath: key] = $0 } })
                    // Values the source does not state stay empty (the calculation then takes them from the other data set)
                    ValueField(heading: tr("common.calcium"), value: d.calcium, unit: "mg/l", decimals: 1)
                    ValueField(heading: tr("common.magnesium"), value: d.magnesium, unit: "mg/l", decimals: 1)
                    ValueField(heading: "KH", value: d.kh, unit: "°dKH", decimals: 2)
                    ValueField(heading: tr("settings.saltPerLitreReference"), value: d.gramsPerLiter, unit: "g", decimals: 3)
                    ValueField(heading: tr("settings.referenceSalinity"), value: optional(d.referenceSalinity), unit: "‰", decimals: 2)
                    Text(tr("settings.referenceSalinityInfo")).scaledFont(.caption).foregroundStyle(.secondary)
                    TextField(tr("settings.dataSource"), text: Binding(get: { d.wrappedValue.source ?? "" }, set: { d.wrappedValue.source = $0.isEmpty ? nil : $0 }))
                    TextField(tr("settings.dataDate"), text: Binding(get: { d.wrappedValue.date ?? "" }, set: { d.wrappedValue.date = $0.isEmpty ? nil : $0 }),
                              prompt: Text(tr("settings.dateFormatHint")))
                    TextField(tr("settings.dataRemark"), text: Binding(get: { d.wrappedValue.remark ?? "" }, set: { d.wrappedValue.remark = $0.isEmpty ? nil : $0 }))
                }
            }
            .disabled(locked)
        } header: { Text(title) }
    }

    private func persist() async {
        var x = s
        x.name = x.name.trimmingCharacters(in: .whitespaces)
        let sets = [x.manufacturer, x.measured].compactMap { $0 }
        guard !x.name.isEmpty, sets.contains(where: { ($0.gramsPerLiter ?? 0) > 0 }),
              sets.allSatisfy({ $0.missing.count < SaltData.Field.allCases.count && (20...45).contains($0.referenceSalinity) }) else {
            failure = tr("settings.fillOneDataSet"); return
        }
        saving = true
        defer { saving = false }
        do {
            let r: SaltProfile = x.id.isEmpty
                ? try await dataStore.api.send("salts", x)
                : try await dataStore.api.send("salts/\(SaltEditor.path(x.id))", method: "PUT", x)
            dataStore.salts = try await dataStore.api.get("salts")
            saved(r.id)
            close()
        } catch {
            failure = error.localizedDescription
        }
    }

    /// Salt ID as a path segment.
    static func path(_ id: String) -> String { id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id }
}

/// Deleted salts of the catalog with „Restore“ (Settings → Salts, since 2026-12-02); they come back with the manufacturer statements.
struct RemovedSalts: View {
    @Environment(DataStore.self) private var dataStore
    @State private var list: [SaltProfile]?
    @State private var failure: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(tr("settings.removedSalts")).scaledFont(.headline)
            if let failure { Text(failure).foregroundStyle(.red) }
            if let list {
                if list.isEmpty { Text(tr("settings.noRemovedSalts")).foregroundStyle(.secondary) }
                ForEach(list) { x in
                    HStack {
                        Text(x.name)
                        Spacer()
                        Button(tr("settings.restore")) { Task { await restore(x.id) } }.disabled(dataStore.offline)
                    }
                }
            }
        }
        .task(id: dataStore.salts.count) { await load() }
    }

    private func load() async {
        do { list = try await dataStore.api.get("salts/removed"); failure = nil } catch { failure = error.localizedDescription }
    }

    private func restore(_ id: String) async {
        do {
            let _: SaltProfile = try await dataStore.api.send("salts/\(SaltEditor.path(id))/restore", [String: String]())
            dataStore.salts = try await dataStore.api.get("salts")
            await load()
        } catch { failure = error.localizedDescription }
    }
}

// MARK: - Password

/// Change password (`POST /api/password`; only when signed in via the internet address).
struct ChangePassword: View {
    @Environment(DataStore.self) private var dataStore
    @Environment(\.dismiss) private var close
    let user: String
    @State private var old = ""
    @State private var new = ""
    @State private var new2 = ""
    @State private var failure: String?
    @State private var running = false

    var body: some View {
        VStack(spacing: 0) {
            Form {
                LabeledContent(tr("common.user"), value: user)
                SecureField(tr("settings.currentPassword"), text: $old).textContentType(.password)
                SecureField(tr("settings.newPassword"), text: $new).textContentType(.newPassword)
                SecureField(tr("settings.repeatPassword"), text: $new2).textContentType(.newPassword)
                Text(tr("settings.passwordRules"))
                    .scaledFont(.caption).foregroundStyle(.secondary)
                if let failure { Text(failure).foregroundStyle(.red) }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button(tr("common.cancel")) { close() }.keyboardShortcut(.cancelAction)
                Button(tr("settings.savePassword")) { Task { await save() } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(running || old.isEmpty || new.isEmpty)
            }
            .padding(16)
        }
        .scaledFrame(460, 340)
    }

    private func save() async {
        guard new.count >= 10 else { failure = tr("settings.passwordTooShort"); return }
        guard new == new2 else { failure = tr("settings.passwordsDiffer"); return }
        running = true
        defer { running = false }
        do {
            try await dataStore.api.changePassword(old: old, new: new)
            close()
        } catch {
            failure = error.localizedDescription
        }
    }
}

/// Sheet „New tank“: name and effective volume; everything else is taken from the tank shown and can be changed afterwards.
struct NewTank: View {
    @Environment(DataStore.self) private var dataStore
    @Environment(\.dismiss) private var close
    @State private var name = ""
    @State private var volume: Double?
    @State private var failure: String?
    @State private var running = false

    var body: some View {
        VStack(spacing: 0) {
            Form {
                TextField(tr("common.name"), text: $name.limited(TextLimit.tankName))
                SettingField(heading: tr("settings.effectiveVolume"), value: inShownUnits($volume, .volume), unit: Units.Kind.volume.unit, decimals: Units.Kind.volume.decimals(1))
                Text(tr("tanks.newTankHint")).scaledFont(.caption).foregroundStyle(.secondary)
                if let failure { Text(failure).foregroundStyle(.red) }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button(tr("common.cancel")) { close() }.keyboardShortcut(.cancelAction)
                Button(tr("tanks.create")) { Task { await create() } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(running || name.trimmingCharacters(in: .whitespaces).isEmpty || (volume ?? 0) <= 0)
            }
            .padding(16)
        }
        .scaledFrame(440, 260)
    }

    private func create() async {
        running = true
        defer { running = false }
        do {
            try await dataStore.createTank(name: name, volume: volume ?? 0)
            close()
        } catch {
            failure = error.localizedDescription
        }
    }
}


/// Editor of one own additive (since 2026-11-28): name, catalog additive and strength, unit, recipe (one container) and notes.
struct OwnAdditiveEditor: View {
    @Binding var additive: Additive
    let catalog: [Additive]
    let onDelete: () -> Void
    @State private var confirmDelete = false

    /// The recipe's only container, created on first use.
    private var part: Binding<MixRecipe.Part> {
        Binding(get: { additive.mix?.parts.first ?? MixRecipe.Part(component: "1", name: LocalizedText(["de": additive.name]), liters: 1, basis: .solution, items: []) },
                set: { p in
                    var p = p
                    p.name = LocalizedText(["de": additive.name])
                    var m = additive.mix ?? MixRecipe(parts: [])
                    m.parts = [p]
                    additive.mix = m   // kept also without ingredients (volume, basis); the calculator shows the card only with ingredients
                })
    }
    private var notes: Binding<String> { lines(\.notes) }
    /// Lines of a text list of the recipe (notes, warnings, notes only for the recipe's contents).
    private func lines(_ k: WritableKeyPath<MixRecipe, [LocalizedText]>) -> Binding<String> {
        Binding(get: { (additive.mix?[keyPath: k] ?? []).map(\.text).joined(separator: "\n") },
                set: { t in
                    var m = additive.mix ?? MixRecipe(parts: [part.wrappedValue])
                    // empty lines kept while typing (otherwise a new line could not be started); left out when shown
                    // unchanged lines keep their texts in all languages (e.g. the example own additive)
                    // with the same number of lines a changed line adds the current language to its texts (since 2026-12-06)
                    let before = m[keyPath: k]
                    let lines = t.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
                    m[keyPath: k] = lines.enumerated().map { i, line in
                        if let same = before.first(where: { $0.text == line }) { return same }
                        if lines.count == before.count { return before[i].edited(line) }
                        return LocalizedText([Language.current.rawValue: line])
                    }
                    additive.mix = m
                })
    }

    private func item(_ i: Int) -> MixRecipe.Item? { let items = part.wrappedValue.items; return i < items.count ? items[i] : nil }
    private func setItem(_ i: Int, _ change: (inout MixRecipe.Item) -> Void) {
        var p = part.wrappedValue
        guard i < p.items.count else { return }
        change(&p.items[i]); part.wrappedValue = p
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // heading like the web app: „Maker – Name“ as in the product lists
            Text(additive.name.isEmpty ? tr("settings.newOwnAdditive") : additive.localized().displayName).scaledFont(.headline)
            // in another app language the name and hint are added in that language (since 2026-12-06)
            Row(tr("common.name")) { TextField(tr("common.name"), text: $additive.nameInLanguage.limited(TextLimit.name)).labelsHidden().textFieldStyle(.roundedBorder); UnitGap() }
            Row(tr("settings.ownManufacturer")) {
                TextField(tr("settings.ownManufacturerHint"), text: Binding(get: { additive.manufacturer ?? "" },
                                                                           set: { additive.manufacturer = $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : String($0.prefix(TextLimit.manufacturer)) }))
                    .labelsHidden().textFieldStyle(.roundedBorder)
                UnitGap()
            }
            Row(tr("settings.ownBasedOn")) {
                Picker(tr("settings.ownBasedOn"), selection: Binding(get: { additive.basedOn ?? "" }, set: { additive.basedOn = $0.isEmpty ? nil : $0 })) {
                    Text(tr("settings.ownBasedOnNone")).tag("")
                    ForEach(catalog.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }) { Text($0.name).tag($0.id) }
                }
                .labelsHidden()
                UnitGap()
            }
            SettingField(heading: tr("settings.ownStrength"), value: Binding(get: { additive.strength ?? 100 }, set: { additive.strength = $0 }), unit: "%", decimals: 1)
            Row(tr("settings.unit")) {
                Picker(tr("settings.unit"), selection: $additive.unit) {
                    Text("ml").tag("ml"); Text("g").tag("g"); Text(CurrentDosing.unitDisplay("drops")).tag("drops")
                }
                .labelsHidden().fixedSize()
                UnitGap()
            }
            SettingField(heading: tr("settings.ownRecipeVolume"), value: Binding(get: { part.wrappedValue.liters }, set: { if let v = $0, v > 0 { part.wrappedValue.liters = v } }),
                         unit: "l", decimals: 3)
            Row(tr("settings.ownRecipeBasis")) {
                Picker(tr("settings.ownRecipeBasis"), selection: part.basis) {
                    Text(tr("settings.ownBasisSolution")).tag(MixRecipe.Basis.solution)
                    Text(tr("settings.ownBasisWater")).tag(MixRecipe.Basis.water)
                }
                .labelsHidden().fixedSize()
                UnitGap()
            }
            Text(tr("settings.ownIngredients")).scaledFont(.headline)
            // bindings check the index: after a removal SwiftUI may still read the old rows once
            ForEach(Array(part.wrappedValue.items.enumerated()), id: \.offset) { i, _ in
                HStack {
                    TextField(tr("common.name"), text: Binding(get: { item(i)?.name.text ?? "" },
                                                              set: { v in setItem(i) { $0.name = $0.name.edited(v) } }))
                        .textFieldStyle(.roundedBorder)
                    NumberInput(heading: tr("settings.amount"), value: Binding(get: { item(i)?.amount }, set: { v in setItem(i) { $0.amount = v ?? 0 } }), decimals: 3)
                        .scaledFrame(90, nil)
                    Picker(tr("settings.unit"), selection: Binding(get: { item(i)?.unit ?? "g" }, set: { v in setItem(i) { $0.unit = v } })) {
                        Text("g").tag("g"); Text("ml").tag("ml")
                    }
                    .labelsHidden().fixedSize()
                    // content in % the amount refers to (since 2026-11-29); another content can be entered in the dosing calculator
                    NumberInput(heading: tr("settings.ingredientPercent"), value: Binding(get: { item(i)?.percent }, set: { v in setItem(i) { $0.percent = v.flatMap { $0 > 0 ? $0 : nil } } }), decimals: 1)
                        .scaledFrame(60, nil)
                        .help(tr("settings.ingredientPercentHint"))
                    Text(verbatim: "%").foregroundStyle(.secondary)
                    Button { if item(i) != nil { part.wrappedValue.items.remove(at: i) } } label: { Image(systemName: "xmark") }
                        .buttonStyle(.borderless)
                        .help(tr("settings.removeIngredient"))
                }
            }
            Button(tr("settings.addIngredient")) { part.wrappedValue.items.append(MixRecipe.Item(name: LocalizedText(["de": ""]), amount: 0, unit: "ml")) }
            Text(tr("settings.ownNotes")).scaledFont(.headline)
            TextEditor(text: notes).scaledFont(.body).scaledFrame(nil, 80)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))
            Text(tr("settings.ownWarnings")).scaledFont(.headline)
            TextEditor(text: lines(\.warnings)).scaledFont(.body).scaledFrame(nil, 60)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))
            Text(tr("settings.ownWarningsHint")).scaledFont(.caption).foregroundStyle(.secondary)
            Text(tr("settings.ownRecipeNotes")).scaledFont(.headline)
            TextEditor(text: lines(\.recipeNotes)).scaledFont(.body).scaledFrame(nil, 60)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))
            Text(tr("settings.ownRecipeNotesHint")).scaledFont(.caption).foregroundStyle(.secondary)
            // several lines like the notes above (since 2026-12-11): a long hint was cut off in a one-line field
            Text(tr("settings.ownHint")).scaledFont(.headline)
            TextField(tr("settings.ownHint"), text: Binding(get: { additive.hintInLanguage ?? "" }, set: { additive.hintInLanguage = $0.isEmpty ? nil : $0 }),
                      axis: .vertical)
                .labelsHidden().textFieldStyle(.roundedBorder).lineLimit(2...8)
            Button(tr("settings.deleteOwnAdditive"), role: .destructive) { confirmDelete = true }
                .confirmationDialog(tr("settings.deleteOwnAdditiveConfirm", ["name": additive.nameInLanguage]), isPresented: $confirmDelete) {
                    Button(tr("settings.deleteOwnAdditive"), role: .destructive, action: onDelete)
                }
        }
    }
}

/// Deleted dosing systems of the catalog with „Restore“ (Settings → Product, since 2026-12-02); deleting is in the dosing calculator.
struct RemovedDosingProducts: View {
    @Environment(DataStore.self) private var dataStore
    struct Item: Decodable, Identifiable { var id: String; var name: String }
    @State private var list: [Item]?
    @State private var failure: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(tr("settings.removedProducts")).scaledFont(.headline)
            if let failure { Text(failure).foregroundStyle(.red) }
            if let list {
                if list.isEmpty { Text(tr("settings.noRemovedProducts")).foregroundStyle(.secondary) }
                ForEach(list) { x in
                    HStack {
                        Text(x.name)
                        Spacer()
                        Button(tr("settings.restore")) { Task { await restore(x.id) } }.disabled(dataStore.offline)
                    }
                }
            }
        }
        .task(id: dataStore.dosingProfiles.count + dataStore.additives.count) { await load() }
    }

    private func load() async {
        do { list = try await dataStore.api.get("dosing-products/removed"); failure = nil } catch { failure = error.localizedDescription }
    }

    private func restore(_ id: String) async {
        do {
            _ = try await dataStore.api.request("dosing-products/\(SaltEditor.path(id))/restore", method: "POST")
            try await dataStore.reloadDosingProfiles()
            await load()
        } catch { failure = error.localizedDescription }
    }
}

/// Voluntary check for new versions under Settings → Data (since 2026-12-08, like `updateSettingsHtml` in app.js): switches,
/// last result with the update steps for the server's kind of installation; in the Home Assistant add-on only a hint.
struct UpdateCheckSection: View {
    @Environment(DataStore.self) private var dataStore
    @State private var busy = false
    @State private var failure: String?
    @State private var asking = false
    private struct Switches: Encodable { var enabled: Bool?; var includeBetas: Bool? }

    var body: some View {
        if let u = dataStore.updateState {
            if !u.supported {
                Text(tr("update.addon")).foregroundStyle(.secondary)
            } else {
                Toggle(tr("update.enable"), isOn: Binding(get: { u.enabled }, set: { v in change(Switches(enabled: v)) }))
                    .disabled(busy || dataStore.offline)
                Text(tr("update.enableHint")).scaledFont(.caption).foregroundStyle(.secondary)
                Toggle(tr("update.betas"), isOn: Binding(get: { u.includeBetas }, set: { v in change(Switches(includeBetas: v)) }))
                    .disabled(busy || dataStore.offline || !u.enabled)
                if u.enabled {
                    status(u)
                    Button(tr("update.checkNow")) { check() }.disabled(busy || dataStore.offline)
                }
                if let i = u.install { installStatus(i) }
                if u.canInstall == true, u.install?.state != "running", let r = u.latest {
                    Button(tr("update.installNow")) { asking = true }
                        .buttonStyle(.borderedProminent)
                        .disabled(busy || dataStore.offline)
                        .confirmationDialog(tr("update.installConfirm", ["version": r.label]), isPresented: $asking) {
                            Button(tr("update.installNow")) { install() }
                        }
                }
                if let progress = dataStore.updateProgress { Text(progress).foregroundStyle(.secondary) }
                if let failure { Text(failure).foregroundStyle(.red) }
            }
        }
    }

    @ViewBuilder private func status(_ u: UpdateState) -> some View {
        if u.checkedAt == nil {
            Text(tr("update.notYet")).foregroundStyle(.secondary)
        } else if u.failed {
            Text(tr("update.failed", ["date": dateTimeText(u.checkedAt ?? 0)])).foregroundStyle(.secondary)
        } else if u.newer, let r = u.latest {
            Text(accented(tr("update.newer", ["version": r.label]), [r.label])).fontWeight(.semibold)
            if let link = webURL(r.url) { Button(tr("update.releasePage")) { NSWorkspace.shared.open(link) } }
            Text(u.canInstall == true ? tr("update.installHint")
                 : tr("update.steps." + (["docker", "macos", "linux"].contains(u.installation) ? u.installation : "linux"), ["tag": r.stage == nil ? "latest" : "beta"]))
                .scaledFont(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        } else {
            Text(tr("update.upToDate", ["version": u.current, "date": dateTimeText(u.checkedAt ?? 0)])).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private func installStatus(_ i: UpdateState.Install) -> some View {
        switch i.state {
        case "running": Text(tr("update.installRunning", ["version": i.label])).foregroundStyle(.secondary)
        case "installed": Text(tr("update.installed", ["version": i.label, "date": dateTimeText(i.finishedAt ?? 0)])).foregroundStyle(.secondary)
        default:
            Text(tr("update.installFailed", ["version": i.label, "date": dateTimeText(i.finishedAt ?? 0)])).fontWeight(.semibold)
            if let log = i.log { Text(tr("update.installLog", ["path": log])).scaledFont(.caption).foregroundStyle(.secondary).textSelection(.enabled) }
        }
    }

    /// Starts the update on the server (`DataStore.installUpdate`, also used by the bar at the top).
    private func install() {
        busy = true
        Task {
            defer { busy = false }
            do { try await dataStore.installUpdate(); failure = nil } catch { failure = error.localizedDescription }
        }
    }

    private func change(_ s: Switches) {
        run { try await dataStore.api.send("update", method: "PUT", s) }
    }

    private func check() {
        run { try await dataStore.api.send("update/check", method: "POST", Switches()) }
    }

    private func run(_ request: @escaping () async throws -> UpdateState) {
        busy = true
        Task {
            defer { busy = false }
            do { dataStore.updateState = try await request(); failure = nil } catch { failure = error.localizedDescription }
        }
    }
}
