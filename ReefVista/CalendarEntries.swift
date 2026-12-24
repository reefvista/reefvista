import AppKit
import EventKit
import SwiftUI

/// Water change and the days of a spread correction in the user's own Reminders (default) or Calendar (since 2026-12-16).
/// Written with EventKit into any list or calendar macOS knows (iCloud, Exchange, Google calendars …), no file and no password.
/// Full access, so the app finds its own water-change series again (identifier per tank in UserDefaults) and replaces it.
@MainActor final class ReefCalendar {
    enum Kind: String, CaseIterable, Identifiable {
        case reminders, calendar
        var id: String { rawValue }
        var entity: EKEntityType { self == .reminders ? .reminder : .event }
        var label: String { tr(self == .reminders ? "calendar.kindReminders" : "calendar.kindCalendar") }
    }

    static let shared = ReefCalendar()
    private let store = EKEventStore()

    /// Asks macOS once per kind; false when the user declined (or declined earlier).
    func requestAccess(_ kind: Kind) async -> Bool {
        switch EKEventStore.authorizationStatus(for: kind.entity) {
        case .fullAccess: return true
        case .notDetermined:
            return (try? await (kind == .reminders ? store.requestFullAccessToReminders() : store.requestFullAccessToEvents())) ?? false
        default: return false
        }
    }

    /// Lists or calendars that take new entries, by account.
    func lists(_ kind: Kind) -> [EKCalendar] {
        store.calendars(for: kind.entity).filter(\.allowsContentModifications)
            .sorted { ($0.source.title, $0.title) < ($1.source.title, $1.title) }
    }
    func defaultList(_ kind: Kind) -> EKCalendar? {
        kind == .reminders ? store.defaultCalendarForNewReminders() : store.defaultCalendarForNewEvents
    }
    func list(_ id: String) -> EKCalendar? { store.calendar(withIdentifier: id) }

    // MARK: Water change

    private func waterChangeKey(_ tank: Int) -> String { "calendar.waterChange.\(tank)" }

    /// The water-change series of a tank, if it is still in a list or calendar.
    func waterChange(tank: Int) -> EKCalendarItem? {
        guard let id = UserDefaults.standard.string(forKey: waterChangeKey(tank)) else { return nil }
        return store.calendarItem(withIdentifier: id)
    }

    /// Name of the list or calendar that holds the series of a tank.
    func waterChangeList(tank: Int) -> String? { waterChange(tank: tank)?.calendar?.title }

    /// Enters the series (replaces an earlier one of the same tank, also of the other kind).
    func saveWaterChange(tank: Int, title: String, notes: String, start: Date, everyDays: Int, list: EKCalendar, alarm: Bool) throws {
        let old = waterChange(tank: tank)
        let rule = EKRecurrenceRule(recurrenceWith: .daily, interval: max(1, everyDays), end: nil)
        let item = try save(title: title, notes: notes, start: start, list: list, alarm: alarm, rule: rule, commit: true)
        UserDefaults.standard.set(item.calendarItemIdentifier, forKey: waterChangeKey(tank))
        try remove(old)   // only now: a failure above keeps the earlier series (code review 2026-12-24)
    }

    func removeWaterChange(tank: Int) throws {
        try remove(waterChange(tank: tank))
        UserDefaults.standard.removeObject(forKey: waterChangeKey(tank))
    }

    private func remove(_ item: EKCalendarItem?, commit: Bool = true) throws {
        switch item {
        case let e as EKEvent: try store.remove(e, span: .futureEvents, commit: commit)
        case let r as EKReminder: try store.remove(r, commit: commit)
        default: break
        }
    }

    // MARK: Dosing days

    /// One entry per day from `start` on, at its time of day. `key` names the correction (tank, form, value): entered again, it replaces
    /// its days from today on, earlier days stay as they are (code review 2026-12-24: every entry used to double them).
    func saveDays(_ days: [(title: String, notes: String)], key: String, start: Date, list: EKCalendar, alarm: Bool) throws {
        let stored = "calendar.dosing.\(key)", today = Calendar.current.startOfDay(for: Date())
        let old = (UserDefaults.standard.stringArray(forKey: stored) ?? []).compactMap { store.calendarItem(withIdentifier: $0) }
            .filter { (($0 as? EKEvent)?.startDate ?? ($0 as? EKReminder)?.dueDateComponents.flatMap(Calendar.current.date(from:)) ?? .distantPast) >= today }
        do {
            var items: [EKCalendarItem] = []
            for (i, d) in days.enumerated() {
                let day = Calendar.current.date(byAdding: .day, value: i, to: start) ?? start
                items.append(try save(title: d.title, notes: d.notes, start: day, list: list, alarm: alarm, rule: nil, commit: false))
            }
            for x in old { try remove(x, commit: false) }
            try store.commit()
            UserDefaults.standard.set(items.map(\.calendarItemIdentifier), forKey: stored)
        } catch {
            store.reset()   // days not committed must not go in with the next entry
            throw error
        }
    }

    /// A reminder due at `start` or a 30-minute appointment, depending on the kind of the list.
    private func save(title: String, notes: String, start: Date, list: EKCalendar, alarm: Bool, rule: EKRecurrenceRule?, commit: Bool) throws -> EKCalendarItem {
        let item: EKCalendarItem
        if list.allowedEntityTypes.contains(.reminder) {
            let r = EKReminder(eventStore: store)
            r.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: start)
            item = r
        } else {
            let e = EKEvent(eventStore: store)
            e.startDate = start; e.endDate = start.addingTimeInterval(30 * 60)
            item = e
        }
        item.title = title; item.notes = notes; item.calendar = list
        if alarm { item.addAlarm(EKAlarm(relativeOffset: 0)) }
        if let rule { item.addRecurrenceRule(rule) }
        switch item {
        case let e as EKEvent: try store.save(e, span: rule == nil ? .thisEvent : .futureEvents, commit: commit)
        case let r as EKReminder: try store.save(r, commit: commit)
        default: break
        }
        return item
    }

    static func openPrivacySettings(_ kind: Kind) {
        let pane = kind == .reminders ? "Privacy_Reminders" : "Privacy_Calendars"
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") { NSWorkspace.shared.open(url) }
    }
}

/// What the sheet enters: a heading, a summary and the action itself.
struct CalendarRequest: Identifiable {
    let id = UUID()
    var heading: String
    var summary: String
    /// The same as an entry for the server's CalDAV calendar (since 2026-12-16), when one is connected.
    var entry: CalDAVDraft?
    /// Enter with the chosen start (date and time), list or calendar and alarm; throws on failure.
    var enter: (Date, EKCalendar, Bool) throws -> Void
}

/// An entry for `POST /api/caldav/entries` (like the web app's calendar dialog); start and alarm come from the sheet.
nonisolated struct CalDAVDraft: Encodable, Sendable {
    var uid: String
    var title: String
    var lastTitle: String?
    var notes: String?
    var days: Int?
    var every: Int?
    var start = ""
    var alarm = true
}

extension Notification.Name {
    /// An entry was written to the CalDAV calendar: the lines that show entries load again.
    static let calDAVChanged = Notification.Name("calDAVChanged")
}

/// Sheet: Reminders or Calendar, the list, first day, time and alarm (last choices remembered per Mac).
struct CalendarSheet: View {
    let request: CalendarRequest
    var onDone: (String?) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(DataStore.self) private var dataStore
    /// The connected CalDAV calendar of the server (nil: none, or this request has no entry for it).
    @State private var davCalendar: String?
    @AppStorage("calendar.useCalDAV") private var useCalDAV = true
    private var viaCalDAV: Bool { davCalendar != nil && useCalDAV }
    @AppStorage("calendar.kind") private var kind = ReefCalendar.Kind.reminders
    @AppStorage("calendar.reminderList") private var reminderListId = ""
    @AppStorage("calendar.id") private var calendarId = ""
    @AppStorage("calendar.minutes") private var minutes = 10 * 60
    @AppStorage("calendar.alarm") private var alarm = true
    @State private var day = Date()
    @State private var time = Date()
    @State private var lists: [EKCalendar] = []
    @State private var denied = false
    @State private var failure: String?

    private var listId: Binding<String> { kind == .reminders ? $reminderListId : $calendarId }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(request.heading).scaledFont(.headline)
            Text(request.summary).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Picker(tr("calendar.kind"), selection: Binding(get: { viaCalDAV ? "caldav" : kind.rawValue }, set: { v in
                useCalDAV = v == "caldav"
                if let k = ReefCalendar.Kind(rawValue: v) { kind = k }
            })) {
                ForEach(ReefCalendar.Kind.allCases) { Text($0.label).tag($0.rawValue) }
                if let davCalendar { Text(tr("caldav.kind", ["calendar": davCalendar])).tag("caldav") }
            }
            .pickerStyle(.segmented).labelsHidden()
            if viaCalDAV {
                Form {
                    DatePicker(tr("calendar.firstDay"), selection: $day, displayedComponents: .date)
                    DatePicker(tr("calendar.time"), selection: $time, displayedComponents: .hourAndMinute)
                    Toggle(tr("calendar.alarm"), isOn: $alarm)
                }
                .formStyle(.grouped)
                Text(tr("caldav.dialogHint", ["calendar": davCalendar ?? ""])).scaledFont(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if denied {
                Text(tr(kind == .reminders ? "calendar.deniedReminders" : "calendar.denied"))
                    .foregroundStyle(Color.bordeaux).fixedSize(horizontal: false, vertical: true)
                Button(tr("calendar.openPrivacy")) { ReefCalendar.openPrivacySettings(kind) }
            } else {
                Form {
                    Picker(tr(kind == .reminders ? "calendar.list" : "calendar.calendar"), selection: listId) {
                        ForEach(lists, id: \.calendarIdentifier) { c in
                            Text("\(c.title)  ·  \(c.source.title)").tag(c.calendarIdentifier)
                        }
                    }
                    DatePicker(tr("calendar.firstDay"), selection: $day, displayedComponents: .date)
                    DatePicker(tr("calendar.time"), selection: $time, displayedComponents: .hourAndMinute)
                    Toggle(tr("calendar.alarm"), isOn: $alarm)
                }
                .formStyle(.grouped)
            }
            if let failure { Text(failure).foregroundStyle(Color.bordeaux) }
            HStack {
                Spacer()
                Button(tr("common.cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(tr("calendar.enter")) { if viaCalDAV { Task { await enterCalDAV() } } else { enter() } }
                    .keyboardShortcut(.defaultAction).disabled(!viaCalDAV && (denied || lists.isEmpty))
            }
        }
        .padding(20)
        .scaledFrame(460, nil)
        .task(id: kind) { await loadLists() }
        .task {
            guard request.entry != nil, !dataStore.offline,
                  let s = try? await dataStore.api.get("caldav", as: CalDAVState.self), s.connected else { return }
            davCalendar = s.calendar
        }
        .onAppear { time = Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date() }
    }

    private func loadLists() async {
        failure = nil
        guard await ReefCalendar.shared.requestAccess(kind) else { denied = true; lists = []; return }
        denied = false
        lists = ReefCalendar.shared.lists(kind)
        if !lists.contains(where: { $0.calendarIdentifier == listId.wrappedValue }) {
            listId.wrappedValue = ReefCalendar.shared.defaultList(kind)?.calendarIdentifier ?? lists.first?.calendarIdentifier ?? ""
        }
    }

    /// Start of the first day with the chosen time; remembers the time.
    private var chosenStart: Date {
        let t = Calendar.current.dateComponents([.hour, .minute], from: time)
        minutes = (t.hour ?? 10) * 60 + (t.minute ?? 0)
        return Calendar.current.date(bySettingHour: t.hour ?? 10, minute: t.minute ?? 0, second: 0, of: day) ?? day
    }

    /// Into the server's CalDAV calendar: the server writes it and keeps it up to date.
    private func enterCalDAV() async {
        guard var e = request.entry else { return }
        let c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: chosenStart)
        e.start = String(format: "%04d-%02d-%02dT%02d:%02d", c.year ?? 2000, c.month ?? 1, c.day ?? 1, c.hour ?? 0, c.minute ?? 0)
        e.alarm = alarm
        do {
            let s = try await dataStore.api.send("caldav/entries", e, as: CalDAVState.self)
            NotificationCenter.default.post(name: .calDAVChanged, object: nil)
            onDone(s.error == nil ? tr("caldav.written", ["calendar": davCalendar ?? ""]) : tr("caldav.notSent"))
            dismiss()
        } catch { failure = error.localizedDescription }
    }

    private func enter() {
        guard let list = ReefCalendar.shared.list(listId.wrappedValue) else { return }
        do {
            try request.enter(chosenStart, list, alarm)
            onDone(tr("calendar.entered", ["list": list.title]))
            dismiss()
        } catch { failure = error.localizedDescription }
    }
}
