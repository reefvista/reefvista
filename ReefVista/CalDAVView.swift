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
        ForEach(s.entries) { e in
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(e.title.replacingOccurrences(of: "{day}", with: "1"))
                    Text(e.start.replacingOccurrences(of: "T", with: " ")
                         + (e.every.map { " · " + tr("caldav.every", ["days": "\($0)"]) }
                            ?? ((e.days ?? 1) > 1 ? " · " + tr("caldav.days", ["days": "\(e.days ?? 1)"]) : "")))
                        .scaledFont(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button { Task { await removeEntry(e.uid) } } label: { Image(systemName: "xmark") }
                    .help(tr("caldav.removeEntry"))
                    .accessibilityLabel(tr("caldav.removeEntry"))
            }
        }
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
        TextField(tr("caldav.user"), text: $user).autocorrectionDisabled()
        SecureField(tr("caldav.password"), text: $password,
                    prompt: state?.connected == true ? Text(tr("caldav.passwordKept")) : nil)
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
        service = Self.services.first { !$0.1.isEmpty && $0.1 == url }?.0 ?? "other"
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
