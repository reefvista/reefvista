import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking  // URLSession on Linux
#endif
import Hummingbird
import ReefCore

// Voluntary anonymous usage statistics (since 2026-12-09): off by default. Switched on in the settings, at the first-time setup or
// with the one-time question of an existing installation, the server sends about once a week a short report to the project's own
// receiver: a random ID of this installation (made when switched on, dropped when switched off), the version, the kind of
// installation, the app language, the processor and which areas are in use (yes/no, read from the data). Never values, names,
// notes or addresses. The apps show the exact report before it is sent.

/// One report, exactly as it is sent.
public struct UsageReport: Codable, Sendable, Equatable {
    public var id: String
    /// „2026.12.0“ or „2026.12.0-beta.7“
    public var version: String
    /// macos, linux, docker or addon
    public var installation: String
    /// Language of the app on the device that last changed the switch: de, it or en.
    public var language: String
    /// arm64 or x86_64
    public var arch: String
    /// Areas in use, yes or no (see `Store.usageAreas`).
    public var uses: [String: Bool]
}

/// Switch and state, stored in `setting` 'usageStats'.
struct UsageSettings: Codable, Sendable {
    var enabled = false
    /// The user answered the question (setup or the one-time question): it is not asked again.
    var answered = false
    var id: String?
    var language: String?
    var sentAt: Double?
    var failed: Bool?
    /// Version of the last report sent: after an update the next look reports at once, so the statistics show the version in use
    /// (since 2026-12-17; before, the new version only appeared up to a week later).
    var sentVersion: String?
}

/// Answer of `GET /api/usage-stats`.
public struct UsageState: Codable, Sendable, ResponseEncodable {
    public var enabled: Bool
    /// The apps ask once while this is false.
    public var answered: Bool
    /// The report as it would be sent now (with „…“ as ID while switched off).
    public var report: UsageReport
    /// The receiver is set up in this version: without it nothing is sent, even when switched on.
    public var receiver: Bool
    public var sentAt: Double?
    public var failed: Bool
}

/// Where reports go and how (tests pass their own).
public struct UsageConfig: Sendable {
    public var installation: String
    public var send: (@Sendable (Data) async throws -> Void)?

    public init(installation: String, send: (@Sendable (Data) async throws -> Void)? = UsageStats.sender) {
        self.installation = installation
        self.send = send
    }
}

public enum UsageStats {
    /// The project's own receiver: a Scaleway Serverless Function in Paris (source: the folder `UsageStats/` of this repository), behind the
    /// project's domain so that the provider can change without a new version. Stores no IP address (see its README).
    public static let endpoint: URL? = URL(string: "https://stats.reefvista.com/v1/report")
    /// About once a week; the loop looks every few hours whether a week has passed.
    static let interval: Double = 7 * 86_400

    static var arch: String {
        #if arch(arm64)
        return "arm64"
        #elseif arch(x86_64)
        return "x86_64"
        #else
        return "other"
        #endif
    }

    static var version: String { AppVersion.stage.map { "\(AppVersion.version)-\($0)" } ?? AppVersion.version }

    /// Sends to `endpoint`; nil while there is none.
    public static var sender: (@Sendable (Data) async throws -> Void)? {
        guard let url = endpoint else { return nil }
        return { data in try await post(data, to: url) }
    }

    public static func post(_ data: Data, to url: URL) async throws {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.httpBody = data
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("reefserver", forHTTPHeaderField: "User-Agent")
        let (_, response) = try await URLSession.shared.data(for: request, delegate: SameHostRedirects(host: url.host ?? ""))
        guard let h = response as? HTTPURLResponse, (200..<300).contains(h.statusCode) else { throw URLError(.badServerResponse) }
    }
}

extension Store {
    func usageSettings() throws -> UsageSettings { try readSetting("usageStats", as: UsageSettings.self) ?? UsageSettings() }

    /// Areas in use, read from the data (nothing is counted while the app is used).
    func usageAreas() throws -> [String: Bool] {
        let tanks = try tanks()
        let app = try settings()
        let tests = try testInstructions()
        let ownAdditives = app.agent.ownAdditives.contains { $0.id != OwnAdditiveExample.id }
        func any(_ sql: String) throws -> Bool { try db.query(sql).first != nil }
        return [
            "icp": tanks.contains { $0.icpCount > 0 },
            "dosing": try tanks.contains { !(try settings(tank: $0.id).dosings.isEmpty) },
            "ownAdditives": ownAdditives,
            "saltNotes": try any("SELECT 1 FROM measurement WHERE source = 'salt' LIMIT 1"),
            "tests": !app.favoriteTests.isEmpty || tests.contains { $0.own == true || $0.verified == true },
            "mcp": !(try mcpTokenList().isEmpty),
            "multipleTanks": tanks.count > 1,
        ]
    }

    func usageReport(_ config: UsageConfig, id: String) throws -> UsageReport {
        let s = try usageSettings()
        return UsageReport(id: id, version: UsageStats.version, installation: config.installation,
                           language: s.language ?? Language.current.rawValue, arch: UsageStats.arch, uses: try usageAreas())
    }

    public func usageState(_ config: UsageConfig) throws -> UsageState {
        let s = try usageSettings()
        return UsageState(enabled: s.enabled, answered: s.answered, report: try usageReport(config, id: s.id ?? "…"),
                          receiver: config.send != nil, sentAt: s.sentAt, failed: s.failed == true)
    }

    /// Switches on or off (also an answer to the question). On makes a new random ID; off drops it with the last state.
    public func setUsageStats(enabled: Bool, language: String) throws {
        var s = try usageSettings()
        s.answered = true
        s.language = Language(rawValue: language)?.rawValue ?? s.language
        if enabled, !s.enabled { s.id = UUID().uuidString.lowercased() }
        if !enabled { s.id = nil; s.sentAt = nil; s.failed = nil; s.sentVersion = nil }
        s.enabled = enabled
        try saveSetting("usageStats", s)
    }

    /// Sends the report when switched on and a receiver exists.
    public func sendUsageReport(_ config: UsageConfig) async throws {
        let s = try usageSettings()
        guard s.enabled, let id = s.id, let send = config.send else { return }
        let data = try JSONEncoder().encode(try usageReport(config, id: id))
        var sent = true
        do { try await send(data) } catch { sent = false }
        var done = try usageSettings()
        guard done.id == id else { return }   // switched off or on again while sending
        done.failed = sent ? nil : true
        if sent { done.sentAt = Date().timeIntervalSince1970; done.sentVersion = UsageStats.version }   // a failed report is tried again at the next look (6 hours)
        try saveSetting("usageStats", done)
    }

    public func usageReportDue() throws -> Bool {
        let s = try usageSettings()
        guard s.enabled else { return false }
        guard let sentAt = s.sentAt, s.sentVersion == UsageStats.version else { return true }   // never sent, or another version
        return Date().timeIntervalSince1970 - sentAt >= UsageStats.interval
    }
}

public enum UsageAPI {
    struct Switch: Decodable { var enabled: Bool }

    static func add(to api: RouterGroup<ReefRequestContext>, store: Store, config: UsageConfig) {
        api.get("usage-stats") { _, _ in try await store.usageState(config) }
        api.put("usage-stats") { req, ctx -> UsageState in
            let r = try await req.decode(as: Switch.self, context: ctx)
            let wasOn = try await store.usageSettings().enabled
            try await store.setUsageStats(enabled: r.enabled, language: Language.current.rawValue)
            // switched on: the first report goes out right away (since 2026-12-11) instead of at the next look up to 6 hours later;
            // in the background, so a slow receiver does not hold up the answer
            if r.enabled, !wasOn, config.send != nil { Task.detached { try? await store.sendUsageReport(config) } }
            return try await store.usageState(config)
        }
    }

    /// Sends when due, looking every 6 hours (first ten minutes after the start).
    public static func startWeekly(store: Store, config: UsageConfig) {
        guard config.send != nil else { return }
        Task.detached {
            try? await Task.sleep(for: .seconds(600))
            while true {
                if (try? await store.usageReportDue()) == true { try? await store.sendUsageReport(config) }
                try? await Task.sleep(for: .seconds(6 * 3600))
            }
        }
    }
}
