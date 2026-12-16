import ReefCore
import SwiftUI

// Calendar over CalDAV (since 2026-12-16, like the web app's card): connect an account of the server (address, user, app password)
// and choose or make a calendar; the server then writes the water change and the days of a correction there and keeps them up to
// date. The password goes to the server once and never comes back.

nonisolated struct CalDAVCalendar: Codable, Sendable, Hashable {
    var href: String
    var name: String
}

nonisolated struct CalDAVState: Decodable, Sendable {
    struct Entry: Decodable, Sendable, Identifiable {
        var uid, title, start: String
        var days, every: Int?
        var next: String?
        var day: Int?
        var id: String { uid }
    }
    var connected: Bool
    var url: String?
    var user: String?
    var calendar: String?
    var entries: [Entry]
    var pending: Int
    var error: String?
    var syncedAt: Double?
}

private nonisolated struct CalDAVAccount: Encodable {
    var url: String
    var user: String
    var password: String
    var calendar: CalDAVCalendar?
    var newCalendar: String?
}

struct CalDAVSection: View {
    @Environment(DataStore.self) private var dataStore
    @State private var state: CalDAVState?
    @State private var editing = false
    @State private var service = "icloud"
    @State private var url = ""
    @State private var user = ""
    @State private var password = ""
    @State private var calendars: [CalDAVCalendar]?
    @State private var chosen = ""          // href, or „new“
    @State private var newName = "ReefVista"
    @State private var busy = false
    @State private var failure: String?
    @State private var askDisconnect = false

    static let services = [("icloud", "https://caldav.icloud.com"), ("nextcloud", ""), ("fastmail", "https://caldav.fastmail.com"), ("other", "")]

    var body: some View {
        Card {
            Text(tr("caldav.intro")).fixedSize(horizontal: false, vertical: true).foregroundStyle(.secondary)
            if let s = state, s.connected, !editing { connected(s) } else { form }
            if let failure { Text(failure).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
        } header: {
            Text(tr("caldav.title"))
        }
        .settingsSection("caldav")
        .task { await reload() }
        .confirmationDialog(tr("caldav.disconnectConfirm"), isPresented: $askDisconnect) {
            Button(tr("caldav.disconnectRemove"), role: .destructive) { Task { await disconnect(keep: false) } }
            Button(tr("caldav.disconnectKeep")) { Task { await disconnect(keep: true) } }
        }
    }

    @ViewBuilder private func connected(_ s: CalDAVState) -> some View {
        Text(tr("caldav.connectedTo", ["calendar": s.calendar ?? "", "user": s.user ?? ""]))
        if let e = s.error {
            Text(tr("caldav.error." + e)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
        } else if s.pending > 0 {
            Text(tr("caldav.pending", ["n": "\(s.pending)"])).foregroundStyle(.secondary)
        } else if let t = s.syncedAt {
            Text(tr("caldav.syncedAt", ["date": dateText(t)])).foregroundStyle(.secondary)
        }
        if s.entries.isEmpty {
            Text(tr("caldav.noEntries")).scaledFont(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        ForEach(s.entries) { e in CalDAVEntryRow(entry: e) { Task { await removeEntry(e.uid) } } }
        HStack {
            Button(tr("caldav.change")) { startEditing(s) }
            Button(tr("caldav.disconnect"), role: .destructive) { askDisconnect = true }
        }
        .disabled(dataStore.offline || busy)
    }

    @ViewBuilder private var form: some View {
        // the preset address only when the user picks a service (not when editing loads the stored one)
        Picker(tr("caldav.service"), selection: Binding(get: { service }, set: { new in
            service = new; url = Self.services.first { $0.0 == new }?.1 ?? ""; calendars = nil
        })) {
            ForEach(Self.services, id: \.0) { Text(tr("caldav.service." + $0.0)).tag($0.0) }
        }
        TextField(tr("caldav.address"), text: $url, prompt: Text(verbatim: "https://cloud.example.com/remote.php/dav"))
            .autocorrectionDisabled()
        HStack {   // user and password in one row (the web app on the phone: one per row)
            TextField(tr("caldav.user"), text: $user).autocorrectionDisabled()
            SecureField(tr("caldav.password"), text: $password,
                        prompt: state?.connected == true ? Text(tr("caldav.passwordKept")) : nil)
        }
        Text(tr("caldav.appPasswordHint")).scaledFont(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        HStack {
            if state?.connected == true { Button(tr("common.cancel")) { editing = false; failure = nil } }
            Button(busy && calendars == nil ? tr("caldav.searching") : tr("caldav.findCalendars")) { Task { await find() } }
                .disabled(dataStore.offline || busy || url.isEmpty || user.isEmpty)
        }
        if let list = calendars {
            Picker(tr("caldav.calendar"), selection: $chosen) {
                Text(tr("caldav.chooseCalendar")).tag("")
                ForEach(list, id: \.href) { Text($0.name).tag($0.href) }
                Text(tr("caldav.newCalendar")).tag("new")
            }
            if chosen == "new" { TextField(tr("caldav.newCalendarName"), text: $newName.limited(TextLimit.name)) }
            Button(tr("caldav.connect")) { Task { await connect() } }
                .buttonStyle(.borderedProminent)
                .disabled(dataStore.offline || busy || chosen.isEmpty || (chosen == "new" && newName.trimmingCharacters(in: .whitespaces).isEmpty))
        }
    }

    private func startEditing(_ s: CalDAVState) {
        url = s.url ?? ""; user = s.user ?? ""; password = ""; calendars = nil; chosen = ""
        service = Self.services.first { !$0.1.isEmpty && $0.1 == url }?.0 ?? (url.contains("/remote.php/dav") ? "nextcloud" : "other")
        failure = nil; editing = true
    }

    private var account: CalDAVAccount { CalDAVAccount(url: url.trimmingCharacters(in: .whitespaces), user: user.trimmingCharacters(in: .whitespaces), password: password) }

    private func reload() async {
        do {
            state = try await dataStore.api.get("caldav")
            if state?.connected != true, url.isEmpty { url = Self.services[0].1 }
        } catch { failure = error.localizedDescription }
    }

    private func find() async {
        busy = true; defer { busy = false }
        do { calendars = try await dataStore.api.send("caldav/calendars", account, as: [CalDAVCalendar].self); chosen = ""; failure = nil }
        catch { calendars = nil; failure = error.localizedDescription }
    }

    private func connect() async {
        var a = account
        if chosen == "new" { a.newCalendar = newName.trimmingCharacters(in: .whitespaces) } else { a.calendar = calendars?.first { $0.href == chosen } }
        busy = true; defer { busy = false }
        do {
            state = try await dataStore.api.send("caldav", method: "PUT", a, as: CalDAVState.self)
            editing = false; password = ""; calendars = nil; failure = nil
        } catch { failure = error.localizedDescription }
    }

    private func removeEntry(_ uid: String) async {
        do {
            let id = uid.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? uid
            try await dataStore.api.performDelete("caldav/entries/\(id)")
            await reload()
        } catch { failure = error.localizedDescription }
    }

    private func disconnect(keep: Bool) async {
        do {
            try await dataStore.api.performDelete(keep ? "caldav?events=keep" : "caldav")
            editing = false
            await reload()
        } catch { failure = error.localizedDescription }
    }
}

/// An entry of the connected CalDAV calendar by its UID (water change series, correction in the dosing calculator), with „In the
/// calendar …“ above it and ✕ to remove it; nothing while there is none.
struct CalDAVEntryLine: View {
    @Environment(DataStore.self) private var dataStore
    let uid: String
    @State private var calendar: String?
    @State private var entry: CalDAVState.Entry?
    @State private var error: String?

    var body: some View {
        Group {
            if let e = entry, let calendar {
                VStack(alignment: .leading, spacing: 4) {
                    if let error { Text(tr("caldav.error." + error)).scaledFont(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
                    Text(tr("caldav.inCalendar", ["calendar": calendar])).scaledFont(.caption).foregroundStyle(.secondary)
                    CalDAVEntryRow(entry: e) { Task { await remove() } }.disabled(dataStore.offline)
                }
            }
        }
        .task(id: uid) { await load() }
        .onReceive(NotificationCenter.default.publisher(for: .calDAVChanged)) { _ in Task { await load() } }
    }

    private func load() async {
        guard let s = try? await dataStore.api.get("caldav", as: CalDAVState.self), s.connected else { entry = nil; return }
        calendar = s.calendar
        error = s.error
        entry = s.entries.first { $0.uid == uid }
    }

    private func remove() async {
        try? await dataStore.api.performDelete("caldav/entries/\(uid)")
        await load()
    }

    /// The UID the web app gives a correction: tank, form and value (dosingView `doseUid`).
    static func doseUid(tank: Int?, form: String, parameter: String) -> String {
        let raw = "dose-\(tank ?? 1)-\(form)-\(parameter)"
        var safe = "", inRun = false   // like the web app's replace(/[^A-Za-z0-9-]+/g, '-'): a run of other characters → one „-“
        for c in raw {
            if c.isASCII && (c.isLetter || c.isNumber || c == "-") { safe.append(c); inRun = false }
            else if !inRun { safe.append("-"); inRun = true }
        }
        return String(safe.prefix(80))
    }
}

/// The water change series of a tank in the connected CalDAV calendar, under Settings → Water change (like the web app), with a
/// button to remove it; nothing while there is none.
struct CalDAVWaterChangeLine: View {
    let tank: Int
    var body: some View { CalDAVEntryLine(uid: "water-change-\(tank)") }
}

/// One entry of the CalDAV calendar: title, first day in the region format, repetition or days, ✕ to remove it.
struct CalDAVEntryRow: View {
    let entry: CalDAVState.Entry
    let remove: () -> Void

    private func local(_ s: String) -> String {
        let p = s.split(whereSeparator: { "-T:".contains($0) }).compactMap { Int($0) }
        guard p.count == 5, let d = Calendar.current.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: p[3], minute: p[4]))
        else { return s }
        return dateTimeText(d.timeIntervalSince1970)
    }

    /// Series: the next appointment; correction: the day that is today or ahead („day 2 of 3“), else the first day (like the web app).
    private var when: String {
        if let every = entry.every {
            return tr("caldav.next", ["date": local(entry.next ?? entry.start)]) + " · " + tr("caldav.every", ["days": "\(every)"])
        }
        if let next = entry.next {
            let day = entry.title.contains("{day}") ? nil : entry.day   // the title already names the day
            return local(next) + (day.map { " · " + tr("caldav.dayOf", ["day": "\($0)", "days": "\(entry.days ?? 1)"]) } ?? "")
        }
        return local(entry.start) + ((entry.days ?? 1) > 1 ? " · " + tr("caldav.days", ["days": "\(entry.days ?? 1)"]) : "")
    }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title.replacingOccurrences(of: "{day}", with: "\(entry.day ?? 1)"))
                Text(when).scaledFont(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button(action: remove) { Image(systemName: "xmark") }
                .help(tr("caldav.removeEntry"))
                .accessibilityLabel(tr("caldav.removeEntry"))
        }
    }
}
