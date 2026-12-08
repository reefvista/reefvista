import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking  // URLSession on Linux
#endif
import Hummingbird
import ReefCore

// Voluntary check for new versions (since 2026-12-08): off by default; switched on in the settings or at the first-time setup, the
// server asks the release list of the project on GitHub about once a day. Nothing is sent but the request itself (no installation
// ID, no data). Not in the Home Assistant add-on: Home Assistant offers add-on updates itself.

/// A published version from the release list.
public struct UpdateRelease: Codable, Sendable, Equatable {
    public var version: String
    /// Pre-release stage („beta.5“), nil for a release.
    public var stage: String?
    /// „2026.12.0 Beta 5“
    public var label: String
    /// Release page on GitHub (only links of the project's release pages are taken).
    public var url: String
    public var published: Double?
}

/// Switches and the result of the last check, stored in `setting` 'updateCheck'.
struct UpdateSettings: Codable, Sendable {
    var enabled = false
    var includeBetas = false
    var checkedAt: Double?
    var failed: Bool?
    var latest: UpdateRelease?
}

/// Answer of `GET /api/update`.
public struct UpdateState: Codable, Sendable, ResponseEncodable {
    /// The check exists in this installation (not in the Home Assistant add-on).
    public var supported: Bool
    /// How this server was installed: macos, linux, docker or addon – the apps show the update steps for it.
    public var installation: String
    public var enabled: Bool
    public var includeBetas: Bool
    public var checkedAt: Double?
    /// The last check could not reach GitHub or read its answer.
    public var failed: Bool
    /// Newest version found that fits the switches (also when it is not newer than this server).
    public var latest: UpdateRelease?
    /// `latest` is later than this server.
    public var newer: Bool
    public var current: String
    /// The server can install `latest` itself (an archive installation set up by install.sh, see SelfUpdate).
    public var canInstall: Bool = false
    /// The last update started from the app, if any.
    public var install: UpdateInstall?
}

/// Where the check runs and how it fetches the release list (tests pass their own).
public struct UpdateConfig: Sendable {
    public var supported: Bool
    public var installation: String
    /// Set up by install.sh from a release archive (`REEFVISTA_INSTALLED_BY=install.sh` from its service template): only then
    /// does the server install an update itself. Not for Docker, the add-on, or servers set up another way (e.g. Ops/deploy.sh).
    public var selfUpdate: Bool
    /// Folder of the database: the update unpacks into `update/` there and writes `update.log`.
    public var folder: String?
    public var fetch: @Sendable () async throws -> Data

    public init(supported: Bool, installation: String, selfUpdate: Bool = false,
                fetch: @escaping @Sendable () async throws -> Data = UpdateCheck.fetch) {
        self.supported = supported
        self.installation = installation
        self.selfUpdate = selfUpdate
        self.fetch = fetch
    }

    /// Kind of installation from the environment: the ingress proxy only exists in the Home Assistant add-on, `/.dockerenv` in
    /// every Docker container (also OrbStack, Docker Desktop, Colima), `/run/.containerenv` in every Podman container.
    public static func detect(ingressProxy: String,
                              environment: [String: String] = ProcessInfo.processInfo.environment,
                              fileExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) -> UpdateConfig {
        if !ingressProxy.isEmpty { return UpdateConfig(supported: false, installation: "addon") }
        if fileExists("/.dockerenv") || fileExists("/run/.containerenv") { return UpdateConfig(supported: true, installation: "docker") }
        let byScript = environment["REEFVISTA_INSTALLED_BY"] == "install.sh"
        #if os(macOS)
        return UpdateConfig(supported: true, installation: "macos", selfUpdate: byScript)
        #else
        return UpdateConfig(supported: true, installation: "linux", selfUpdate: byScript)
        #endif
    }
}

public enum UpdateCheck {
    /// The project's release list; the server fetches nothing else for the check.
    static let host = "api.github.com"
    static let releasesURL = URL(string: "https://api.github.com/repos/reefvista/reefvista/releases?per_page=30")!
    static let releasePagePrefix = "https://github.com/reefvista/reefvista/releases/"
    /// 30 releases are about 100 KB; more is no release list.
    static let maxBytes = 2_000_000
    /// Checked about once a day; the loop looks every few hours whether a day has passed.
    static let interval: Double = 86_400

    public static func fetch() async throws -> Data {
        var request = URLRequest(url: releasesURL, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("reefserver", forHTTPHeaderField: "User-Agent")   // GitHub needs one; no version, no installation
        let (data, response) = try await URLSession.shared.data(for: request, delegate: SameHostRedirects(host: host))
        guard let h = response as? HTTPURLResponse, h.statusCode == 200, h.url?.scheme == "https", h.url?.host?.lowercased() == host,
              data.count <= maxBytes else { throw URLError(.badServerResponse) }
        return data
    }

    /// Releases from GitHub's answer: tags `v<year.month.patch>[-<stage>]`, no drafts, only links to the project's release pages.
    static func releases(_ data: Data) -> [UpdateRelease] {
        guard data.count <= maxBytes, let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        let iso = ISO8601DateFormatter()
        return list.compactMap { r in
            guard r["draft"] as? Bool != true, let tag = r["tag_name"] as? String, tag.hasPrefix("v"), tag.count <= 40,
                  let url = r["html_url"] as? String, url.hasPrefix(releasePagePrefix), !url.contains("..") else { return nil }
            let parts = tag.dropFirst().split(separator: "-", maxSplits: 1).map(String.init)
            let version = parts[0]
            let numbers = version.split(separator: ".")
            guard numbers.count == 3, numbers.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isASCIIDigit) }) else { return nil }
            let stage = parts.count > 1 ? parts[1] : nil
            if let stage, !stage.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == ".") }) { return nil }
            // a pre-release tag needs GitHub's pre-release mark, a release must not have it
            guard (stage != nil) == (r["prerelease"] as? Bool ?? false) else { return nil }
            return UpdateRelease(version: version, stage: stage, label: AppVersion.label(version, stage: stage), url: url,
                                 published: (r["published_at"] as? String).flatMap { iso.date(from: $0)?.timeIntervalSince1970 })
        }
    }

    /// Newest release that fits: betas only with `includeBetas`.
    static func newest(_ list: [UpdateRelease], includeBetas: Bool) -> UpdateRelease? {
        list.filter { includeBetas || $0.stage == nil }.reduce(nil) { best, r in
            guard let b = best else { return r }
            return AppVersion.isNewer(r.version, stage: r.stage, than: b.version, stage: b.stage) ? r : b
        }
    }

    static func isNewer(_ r: UpdateRelease) -> Bool {
        AppVersion.isNewer(r.version, stage: r.stage, than: AppVersion.version, stage: AppVersion.stage)
    }
}

extension Store {
    func updateSettings() throws -> UpdateSettings { try readSetting("updateCheck", as: UpdateSettings.self) ?? UpdateSettings() }

    public func updateState(_ config: UpdateConfig) throws -> UpdateState {
        let s = try updateSettings()
        let newer = config.supported && s.enabled && s.latest.map(UpdateCheck.isNewer) == true
        return UpdateState(supported: config.supported, installation: config.installation, enabled: config.supported && s.enabled,
                           includeBetas: s.includeBetas, checkedAt: s.checkedAt, failed: s.failed == true, latest: s.latest,
                           newer: newer, current: AppVersion.label, canInstall: newer && config.selfUpdate,
                           install: try updateInstall())
    }

    /// Changes the switches; switching betas on or off drops the last result (it was chosen by the other rule).
    public func setUpdateCheck(enabled: Bool?, includeBetas: Bool?) throws {
        var s = try updateSettings()
        if let enabled { s.enabled = enabled }
        if let includeBetas, includeBetas != s.includeBetas { s.includeBetas = includeBetas; s.latest = nil; s.checkedAt = nil }
        try saveSetting("updateCheck", s)
    }

    /// Asks the release list (unless switched off or not supported) and keeps the newest fitting release.
    public func checkForUpdate(_ config: UpdateConfig) async throws {
        guard config.supported, try updateSettings().enabled else { return }
        let data = try? await config.fetch()
        var s = try updateSettings()
        s.checkedAt = Date().timeIntervalSince1970
        if let data {
            s.failed = nil
            s.latest = UpdateCheck.newest(UpdateCheck.releases(data), includeBetas: s.includeBetas)
        } else {
            s.failed = true
        }
        try saveSetting("updateCheck", s)
    }

    /// For the daily loop: due when switched on and the last check is a day old.
    public func updateCheckDue() throws -> Bool {
        let s = try updateSettings()
        return s.enabled && (s.checkedAt.map { Date().timeIntervalSince1970 - $0 >= UpdateCheck.interval } ?? true)
    }
}

/// At most one check per minute by hand: the button must not make the server a client that hammers GitHub.
actor UpdateThrottle {
    private var last: Date?
    func allowed() -> Bool {
        if let last, Date().timeIntervalSince(last) < 60 { return false }
        last = Date()
        return true
    }
}

public enum UpdateAPI {
    struct Switches: Decodable { var enabled: Bool?; var includeBetas: Bool? }

    static func add(to api: RouterGroup<ReefRequestContext>, store: Store, config: UpdateConfig) {
        let throttle = UpdateThrottle()
        api.get("update") { _, _ in try await store.updateState(config) }
        api.put("update") { req, ctx -> UpdateState in
            guard config.supported else { throw HTTPError(.conflict, message: T("update.notSupported")) }
            let r = try await req.decode(as: Switches.self, context: ctx)
            let wasEnabled = try await store.updateState(config).enabled
            try await store.setUpdateCheck(enabled: r.enabled, includeBetas: r.includeBetas)
            // switched on, or betas changed: check right away instead of waiting a day
            if (r.enabled == true && !wasEnabled) || r.includeBetas != nil, await throttle.allowed() {
                try await store.checkForUpdate(config)
            }
            return try await store.updateState(config)
        }
        addInstall(to: api, store: store, config: config)
        api.post("update/check") { _, _ -> UpdateState in
            guard await throttle.allowed() else { throw HTTPError(.tooManyRequests, message: T("update.tooOften")) }
            try await store.checkForUpdate(config)
            return try await store.updateState(config)
        }
    }

    /// Checks when due, looking every 3 hours (first a minute after the start, so a restart does not delay it a whole day).
    public static func startDaily(store: Store, config: UpdateConfig) {
        guard config.supported else { return }
        Task.detached {
            try? await Task.sleep(for: .seconds(60))
            while true {
                if (try? await store.updateCheckDue()) == true { try? await store.checkForUpdate(config) }
                try? await Task.sleep(for: .seconds(3 * 3600))
            }
        }
    }
}
