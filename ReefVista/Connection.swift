import Foundation
import ReefCore

/// Error while talking to reefserver.
nonisolated enum APIError: LocalizedError, Equatable {
    /// The server requires a login (only via the internet address).
    case notLoggedIn
    case server(Int, String)
    case noConnection(String)

    var errorDescription: String? {
        switch self {
        case .notLoggedIn: tr("connection.pleaseSignIn")
        case .server(_, let text): text
        case .noConnection(let text): text
        }
    }
}

/// Where reefserver is looked for (Settings → Connection).
nonisolated enum ConnectionMode: String, CaseIterable, Identifiable {
    case auto, homeNetwork, external
    var id: String { rawValue }
    var name: String {
        switch self {
        case .auto: tr("common.automatic")
        case .homeNetwork: tr("connection.homeNetworkOnly")
        case .external: tr("connection.internetOnly")
        }
    }
}

/// Keys and defaults of the connection (UserDefaults).
enum ConnectionSetting {
    static let mode = "connection.mode"
    static let home = "connection.home"
    static let external = "connection.external"
    static let user = "connection.user"
    /// Identity of the server under each home address (`/api/version` → `instance`), remembered at the first connection.
    static let homeInstances = "connection.homeInstances"
    /// Server on the local network (plain HTTP) and on the internet (HTTPS with login): defaults from the build settings
    /// (`Config/ReefVista.xcconfig`, personal values in `Config/Local.xcconfig`); empty = none.
    static let homeDefault = address("ReefVistaHomeServer", scheme: "http")
    static let externalDefault = address("ReefVistaInternetServer", scheme: "https")

    private static func address(_ key: String, scheme: String) -> String {
        let host = (Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "").trimmingCharacters(in: .whitespaces)
        return host.isEmpty || host.hasPrefix("$(") ? "" : "\(scheme)://\(host)"
    }
}

/// Access to the JSON API of reefserver. Directly and without login on the home network, otherwise via the reverse proxy
/// with session cookie (`reefvista_session`, 400 days; the app's cookie store keeps it across restarts).
@Observable
final class ReefAPI {
    /// Base address of the server once `connect()` has found it.
    private(set) var base: URL?
    /// Tank shown on this Mac (UserDefaults `tank`), sent as header `X-Tank`; `nil` = the server's first tank.
    var tankId: Int? = UserDefaults.standard.object(forKey: "tank") != nil ? UserDefaults.standard.integer(forKey: "tank") : nil {
        didSet { UserDefaults.standard.set(tankId, forKey: "tank") }
    }
    /// For display: “Home network” or the hostname.
    var via: String {
        guard let base else { return tr("connection.notConnected") }
        return base.absoluteString == homeAddress?.absoluteString ? tr("common.homeNetwork") : (base.host() ?? base.absoluteString)
    }

    @ObservationIgnored private let session: URLSession
    /// Without cookies: the check of the home address must not hand the session to whatever answers there (security report 2026-12-06).
    @ObservationIgnored private let probe: URLSession
    /// Another ReefVista server than before answers under the home address (e.g. the same address in a foreign network).
    private(set) var homeMismatch = false
    @ObservationIgnored private let decoder = JSONDecoder()
    @ObservationIgnored private let encoder = JSONEncoder()

    init() {
        let c = URLSessionConfiguration.default
        c.httpCookieStorage = .shared
        c.httpShouldSetCookies = true
        c.httpCookieAcceptPolicy = .always
        c.timeoutIntervalForRequest = 20
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: c)
        let p = URLSessionConfiguration.ephemeral
        p.httpCookieStorage = nil
        p.httpShouldSetCookies = false
        p.requestCachePolicy = .reloadIgnoringLocalCacheData
        probe = URLSession(configuration: p)
    }

    private var mode: ConnectionMode {
        ConnectionMode(rawValue: UserDefaults.standard.string(forKey: ConnectionSetting.mode) ?? "") ?? .auto
    }
    /// Address from the settings window, otherwise the default from the build settings; `nil` if neither is set.
    private static func address(_ key: String, _ fallback: String) -> URL? {
        let stored = UserDefaults.standard.string(forKey: key)?.trimmingCharacters(in: .whitespaces) ?? ""
        return URL(string: stored.isEmpty ? fallback : stored).flatMap { $0.host() == nil ? nil : $0 }
    }
    private var homeAddress: URL? { Self.address(ConnectionSetting.home, ConnectionSetting.homeDefault) }
    private var externalAddress: URL? { Self.address(ConnectionSetting.external, ConnectionSetting.externalDefault) }

    /// Chooses the address: in “Automatic” mode the home network if it answers within 2 s, otherwise the internet.
    func connect() async throws {
        base = nil
        if mode != .external, let home = homeAddress, await reachable(home) { base = home; return }
        if mode == .homeNetwork || externalAddress == nil {
            guard let home = homeAddress else { throw APIError.noConnection(tr("connection.noServerConfigured")) }
            if homeMismatch { throw APIError.noConnection(tr("connection.otherServerAtHome")) }
            throw APIError.noConnection(tr("connection.homeServerNotResponding", ["address": home.absoluteString]))
        }
        base = externalAddress
    }

    /// The home address answers within 2 s, and it is the server this Mac knows there: the first answer with an identity is
    /// remembered; another identity later means another device under the same address, which gets no session.
    private func reachable(_ url: URL) async -> Bool {
        homeMismatch = false
        let r = URLRequest(url: url.appending(path: "api/version"), timeoutInterval: 2)
        guard let (data, httpResponse) = try? await probe.data(for: r), (httpResponse as? HTTPURLResponse)?.statusCode == 200 else { return false }
        let d = UserDefaults.standard, key = url.absoluteString
        var known = d.dictionary(forKey: ConnectionSetting.homeInstances) as? [String: String] ?? [:]
        guard let instance = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["instance"] as? String else {
            // an older server, but only where none with an identity was known: any device can answer without one (code review 2026-12-24)
            // (over https the certificate has shown that it is the right one; behind a proxy the server gives no identity)
            homeMismatch = known[key] != nil && url.scheme?.lowercased() != "https"
            return !homeMismatch
        }
        if let stored = known[key] {
            guard stored == instance else { homeMismatch = true; return false }
        } else {
            known[key] = instance
            d.set(known, forKey: ConnectionSetting.homeInstances)
        }
        return true
    }

    /// The server at home was set up anew: forget the identity remembered for the home address (it is learned again).
    func trustNewHomeServer() {
        guard let home = homeAddress else { return }
        var known = UserDefaults.standard.dictionary(forKey: ConnectionSetting.homeInstances) as? [String: String] ?? [:]
        known[home.absoluteString] = nil
        UserDefaults.standard.set(known, forKey: ConnectionSetting.homeInstances)
        homeMismatch = false
    }

    // MARK: Requests

    private func hostAddress(_ pathname: String) throws -> URL {
        guard let base else { throw APIError.noConnection(tr("connection.noServerConnection")) }
        guard let u = URL(string: "api/" + pathname, relativeTo: base) else { throw APIError.noConnection(tr("connection.invalidAddress")) }
        return u.absoluteURL
    }

    /// Raw response; throws the server's message on an error status (`{"error":{"message":…}}`).
    /// `tank`: tank of the request instead of the current one (a save that belongs to the tank it was edited in).
    func request(_ pathname: String, method: String = "GET", body: Data? = nil, contentType: String = "application/json",
                 tank: Int? = nil) async throws -> Data {
        try await requestWithResponse(pathname, method: method, body: body, contentType: contentType, tank: tank).0
    }

    /// A file of the web app outside /api (since 2026-12-03: the help), no login needed.
    func webFile(_ pathname: String) async throws -> Data {
        guard let base, let u = URL(string: pathname, relativeTo: base) else { throw APIError.noConnection(tr("connection.noServerConnection")) }
        var r = URLRequest(url: u.absoluteURL)
        r.cachePolicy = .reloadIgnoringLocalCacheData
        let (d, response) = try await session.data(for: r)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw APIError.server(status, tr("connection.errorStatus", ["status": "\(status)"])) }
        return d
    }

    /// Download (export): data and the file name the server suggests (Content-Disposition).
    func download(_ pathname: String) async throws -> (Data, String?) {
        let (d, r) = try await requestWithResponse(pathname)
        return (d, r?.suggestedFilename)
    }

    private func requestWithResponse(_ pathname: String, method: String = "GET", body: Data? = nil,
                                     contentType: String = "application/json", tank: Int? = nil) async throws -> (Data, HTTPURLResponse?) {
        var r = URLRequest(url: try hostAddress(pathname))
        r.httpMethod = method
        r.setValue(Language.current.rawValue, forHTTPHeaderField: "X-Language")   // messages and names in the app language
        r.setValue(NumberFormat.locale.identifier, forHTTPHeaderField: "X-Locale")   // numbers and dates in notes in the region format
        r.setValue(Units.imperial ? "imperial" : "metric", forHTTPHeaderField: "X-Units")   // volumes in messages
        if let id = tank ?? tankId { r.setValue(String(id), forHTTPHeaderField: "X-Tank") }   // measurements, ICP and tank settings of this tank
        if let body {
            r.httpBody = body
            r.setValue(contentType, forHTTPHeaderField: "Content-Type")
            if body.count > 1_000_000 { r.timeoutInterval = 300 }   // uploads (import from AquaCalculator)
        }
        let (d, httpResponse): (Data, URLResponse)
        do { (d, httpResponse) = try await session.data(for: r) }
        catch let e as URLError where e.code == .cancelled { throw CancellationError() }   // no lost connection (code review 2026-12-24)
        catch { throw APIError.noConnection(tr("connection.serverUnreachable", ["error": error.localizedDescription])) }
        let status = (httpResponse as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 { throw APIError.notLoggedIn }
        guard (200..<300).contains(status) else {
            struct ErrorBody: Decodable { struct E: Decodable { var message: String? }; var error: E? }
            let text = (try? decoder.decode(ErrorBody.self, from: d))?.error?.message ?? tr("connection.errorStatus", ["status": "\(status)"])
            throw APIError.server(status, text)
        }
        return (d, httpResponse as? HTTPURLResponse)
    }

    func get<T: Decodable>(_ pathname: String, as: T.Type = T.self) async throws -> T {
        try decoder.decode(T.self, from: try await request(pathname))
    }

    func send<T: Decodable, B: Encodable>(_ pathname: String, method: String = "POST", _ body: B, as: T.Type = T.self) async throws -> T {
        try decoder.decode(T.self, from: try await request(pathname, method: method, body: try encoder.encode(body)))
    }

    func performDelete(_ pathname: String) async throws {
        _ = try await request(pathname, method: "DELETE")
    }

    /// Changes individual settings fields without touching the others: reads the JSON document raw,
    /// changes only the named keys and writes it back (the Mac app does not know all fields).
    func changeSettings(tank: Int? = nil, _ modify: (inout [String: Any]) -> Void) async throws -> BasicSettings {
        let tank = tank ?? tankId   // reading and writing the same tank, even if another one is chosen in between (code review 2026-12-24)
        guard var json = try JSONSerialization.jsonObject(with: try await request("settings", tank: tank)) as? [String: Any] else {
            throw APIError.server(0, tr("connection.settingsUnreadable"))
        }
        modify(&json)
        let httpResponse = try await request("settings", method: "PUT", body: try JSONSerialization.data(withJSONObject: json), tank: tank)
        return try decoder.decode(BasicSettings.self, from: httpResponse)
    }

    /// Writes the fields of `e` that differ from `base` (the state the view started from; in `agent` field by field) onto the current
    /// settings of the server; everything else stays as the server has it (since 2026-11-29: before, all fields of `e` were written, so
    /// a view with an older state undid changes made elsewhere in the meantime). Without `base` all fields of `e`.
    func saveSettings(_ e: FullSettings, base: FullSettings?, tank: Int? = nil) async throws -> BasicSettings {
        guard let fields = try JSONSerialization.jsonObject(with: try encoder.encode(e)) as? [String: Any] else {
            throw APIError.server(0, tr("connection.settingsUnreadable"))
        }
        guard let base, let old = try JSONSerialization.jsonObject(with: try encoder.encode(base)) as? [String: Any] else {
            return try await changeSettings(tank: tank) { json in
                for (k, v) in fields { json[k] = v }
                // optional fields of the tank: nil removes them (the encoder leaves nil out)
                for k in ["tankType", "setupDate"] where fields[k] == nil { json.removeValue(forKey: k) }
            }
        }
        return try await changeSettings(tank: tank) { json in Self.applyChanges(new: fields, old: old, to: &json) }
    }

    /// Writes the agent settings that differ from `base` field by field onto the server's agent settings.
    func saveAgentSettings(_ agent: AgentSettings, base: AgentSettings) async throws {
        guard let new = try JSONSerialization.jsonObject(with: try JSONEncoder().encode(agent)) as? [String: Any],
              let old = try JSONSerialization.jsonObject(with: try JSONEncoder().encode(base)) as? [String: Any] else { return }
        _ = try await changeSettings { json in
            var current = json["agent"] as? [String: Any] ?? [:]
            Self.applyChanges(new: new, old: old, to: &current, agent: true)
            json["agent"] = current
        }
    }

    /// Agent settings kept per form: maps and lists merged entry by entry, so another device's entries stay (code review 2026-12-06).
    nonisolated static let agentMaps: Set<String> = ["scoopWeights", "batchLiters", "chemicalSolutions"]
    nonisolated static let agentSets: Set<String> = ["weighedForms"]

    /// Changed keys from `old` to `new` onto `json` (removed keys are removed); `agent` merged field by field, its per-form maps
    /// (`agentMaps`) entry by entry and its lists (`agentSets`) by what was added or removed.
    nonisolated static func applyChanges(new: [String: Any], old: [String: Any], to json: inout [String: Any], agent: Bool = false) {
        func same(_ a: Any?, _ b: Any?) -> Bool {
            switch (a, b) { case (nil, nil): true; case let (x?, y?): (x as AnyObject).isEqual(y); default: false }
        }
        for (k, v) in new where !same(v, old[k]) {
            if k == "agent", !agent, let nv = v as? [String: Any], let ov = old[k] as? [String: Any] {
                var current = json["agent"] as? [String: Any] ?? [:]
                applyChanges(new: nv, old: ov, to: &current, agent: true)
                json["agent"] = current
            } else if agent, agentMaps.contains(k), let nv = v as? [String: Any] {
                var current = json[k] as? [String: Any] ?? [:]
                applyChanges(new: nv, old: old[k] as? [String: Any] ?? [:], to: &current, agent: false)
                json[k] = current
            } else if agent, agentSets.contains(k), let nv = v as? [String] {
                let ov = old[k] as? [String] ?? [], now = json[k] as? [String] ?? []
                let gone = Set(ov).subtracting(nv)
                json[k] = now.filter { !gone.contains($0) } + nv.filter { !ov.contains($0) && !now.contains($0) }
            } else {
                json[k] = v
            }
        }
        for k in old.keys where new[k] == nil { json.removeValue(forKey: k) }
    }

    func changePassword(old: String, new: String) async throws {
        struct P: Encodable {
    enum CodingKeys: String, CodingKey { case old, new }; var old: String; var new: String }
        _ = try await request("password", method: "POST", body: try encoder.encode(P(old: old, new: new)))
    }

    // MARK: Login

    func login(user: String, passwordText: String) async throws {
        struct A: Encodable {
    enum CodingKeys: String, CodingKey { case user, passwordText = "password" }; var user: String; var passwordText: String }
        _ = try await request("login", method: "POST", body: try encoder.encode(A(user: user, passwordText: passwordText)))
    }

    func logout() async {
        _ = try? await request("logout", method: "POST")
    }

    struct Me: Decodable {
    enum CodingKeys: String, CodingKey { case user, authRequired }; var user: String?; var authRequired: Bool }
    func me() async throws -> Me { try await get("me") }
}
