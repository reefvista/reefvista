import SwiftUI
import ReefCore

// First-time setup of the Mac app (since 2026-11-21): shown when no server address is known (neither from the build settings nor
// entered). Asks for the address on the home network, checks it and takes the internet address from the server (editable). If the
// server itself is still new (no user), it also creates the account (user and password) – like the web app (`/api/setup`).

/// Answer of `/api/setup`.
nonisolated struct SetupState: Codable, Sendable {
    var needsSetup: Bool
    var fromHomeNetwork: Bool?
    var homeAddress: String?
    var internetAddress: String?
}

enum FirstSetup {
    static let doneKey = "setup.done"
    /// No server address known and the setup not done yet.
    static var needed: Bool {
        let d = UserDefaults.standard
        let stored = [ConnectionSetting.home, ConnectionSetting.external].map { (d.string(forKey: $0) ?? "").trimmingCharacters(in: .whitespaces) }
        return !d.bool(forKey: doneKey) && ConnectionSetting.homeDefault.isEmpty && ConnectionSetting.externalDefault.isEmpty
            && stored.allSatisfy(\.isEmpty)
    }

    /// „192.168.1.10:8585“ → „http://192.168.1.10:8585“; empty → nil.
    static func normalized(_ text: String, scheme: String) -> String? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while t.hasSuffix("/") { t.removeLast() }
        guard !t.isEmpty else { return nil }
        return t.contains("://") ? t : "\(scheme)://\(t)"
    }
}

struct SetupView: View {
    @Environment(DataStore.self) private var dataStore
    @Environment(\.dismiss) private var close

    @State private var home = ""
    @State private var internet = ""
    @State private var user = ""
    @State private var password = ""
    @State private var password2 = ""
    @State private var updateCheck = false
    @State private var usageStats = false
    /// Answer of the server once the home address was checked.
    @State private var server: SetupState?
    @State private var busy = false
    @State private var failure: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Image(nsImage: NSApplication.shared.applicationIconImage).resizable().scaledFrame(48, 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("setup.title")).scaledFont(.title2, .bold)
                    Text(tr("setup.introMac")).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding([.horizontal, .top], 20)
            Form {
                Section(tr("setup.homeAddress")) {
                    HStack {
                        TextField(tr("setup.homeAddress"), text: $home, prompt: Text(verbatim: "192.168.1.10:8585"))
                            .labelsHidden().onSubmit { Task { await check() } }
                        Button(tr("setup.check")) { Task { await check() } }.disabled(busy || home.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    Text(tr("setup.homeAddressHintMac")).scaledFont(.caption).foregroundStyle(.secondary)
                }
                if let server {
                    Section(tr("setup.internetAddress")) {
                        TextField(tr("setup.internetAddress"), text: $internet, prompt: Text(verbatim: "reef.example.com")).labelsHidden()
                        Text(tr("setup.internetAddressHint")).scaledFont(.caption).foregroundStyle(.secondary)
                    }
                    if server.needsSetup {
                        Section(tr("setup.accountMac")) {
                            TextField(tr("common.user"), text: $user)
                            SecureField(tr("app.password"), text: $password)
                            SecureField(tr("setup.passwordRepeat"), text: $password2)
                            Text(tr("setup.accountHintMac")).scaledFont(.caption).foregroundStyle(.secondary)
                        }
                        // voluntary check for new versions, asked once (since 2026-12-08; off unless ticked)
                        Section {
                            Toggle(tr("setup.updateCheck"), isOn: $updateCheck)
                            Text(tr("setup.updateCheckHint")).scaledFont(.caption).foregroundStyle(.secondary)
                        }
                        // voluntary anonymous usage statistics, asked once (since 2026-12-09; off unless ticked)
                        Section {
                            Toggle(tr("usage.enable"), isOn: $usageStats)
                            Text(tr("usage.intro") + " " + tr("setup.usageStatsHint")).scaledFont(.caption).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                if let failure { Text(failure).foregroundStyle(.red) }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                Button(tr("setup.later")) { close() }
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                Button(tr("setup.finish")) { Task { await finish() } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(busy || server == nil)
            }
            .padding(16)
        }
        .scaledFrame(560, nil)
        .onAppear { if home.isEmpty { home = "" } }
    }

    private var homeURL: URL? { FirstSetup.normalized(home, scheme: "http").flatMap(URL.init(string:)) }

    /// Asks the server at the home address for its state (reachable? new? internet address?).
    private func check() async {
        failure = nil
        guard let url = homeURL else { failure = tr("setup.addressInvalidMac"); return }
        busy = true
        defer { busy = false }
        do {
            var r = URLRequest(url: url.appending(path: "api/setup"), timeoutInterval: 4)
            r.setValue(Language.current.rawValue, forHTTPHeaderField: "X-Language")
            let (data, response) = try await URLSession.shared.data(for: r)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let s = try JSONDecoder().decode(SetupState.self, from: data)
            server = s
            if internet.isEmpty, let i = s.internetAddress { internet = i }
        } catch {
            server = nil
            failure = tr("setup.notReachable", ["address": url.absoluteString])
        }
    }

    private func finish() async {
        guard let url = homeURL, let server else { return }
        failure = nil
        let internetAddress = FirstSetup.normalized(internet, scheme: "https")
        if server.needsSetup {
            guard !user.trimmingCharacters(in: .whitespaces).isEmpty else { failure = tr("setup.userMissing"); return }
            guard password == password2 else { failure = tr("setup.mismatch"); return }
        }
        busy = true
        defer { busy = false }
        do {
            // New server: create the account and store the addresses; otherwise only the internet address if it changed
            if server.needsSetup {
                try await send(url, "api/setup", method: "POST", ["user": user.trimmingCharacters(in: .whitespaces), "password": password,
                                                                    "homeAddress": url.absoluteString, "internetAddress": internetAddress ?? "",
                                                                    "updateCheck": updateCheck, "usageStats": usageStats])
            } else if internetAddress != server.internetAddress {
                // only with a session, which a new Mac does not have yet: the address then stays on this Mac (code review 2026-12-24)
                do {
                    try await send(url, "api/server-addresses", method: "PUT", ["homeAddress": server.homeAddress ?? url.absoluteString,
                                                                                  "internetAddress": internetAddress ?? ""])
                } catch APIError.server(401, _) {}
            }
            let d = UserDefaults.standard
            d.set(url.absoluteString, forKey: ConnectionSetting.home)
            d.set(internetAddress ?? "", forKey: ConnectionSetting.external)
            if server.needsSetup { d.set(user.trimmingCharacters(in: .whitespaces), forKey: ConnectionSetting.user) }
            d.set(true, forKey: FirstSetup.doneKey)
            close()
            await dataStore.load(reconnect: true)
        } catch {
            failure = error.localizedDescription
        }
    }

    /// JSON request to the server at the home address; throws the server's message on an error status.
    private func send(_ base: URL, _ path: String, method: String, _ body: [String: Any]) async throws {
        var r = URLRequest(url: base.appending(path: path), timeoutInterval: 10)
        r.httpMethod = method
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue(Language.current.rawValue, forHTTPHeaderField: "X-Language")
        r.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: r)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            struct ServerError: Decodable { struct E: Decodable { var message: String }; var error: E }
            throw APIError.server(status, (try? JSONDecoder().decode(ServerError.self, from: data))?.error.message ?? "HTTP \(status)")
        }
    }
}
