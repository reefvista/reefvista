import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking  // URLSession on Linux
#endif
import Hummingbird
import ReefCore

// Update button (since 2026-12-09): a server installed by install.sh from a release archive (macOS LaunchAgent, Linux systemd user
// service) can install the newer release the update check found. It downloads the archive for its system from the project's
// release page, checks the Ed25519 signature (ReleaseSignature) before it unpacks anything, checks that the program in it is the
// expected version, and starts that archive's install.sh as a job of its own (launchd job or transient systemd unit), so the
// script survives the server being stopped. install.sh backs up the database, swaps the files, starts the new version and goes
// back to the previous one (with the database from before) when the new one does not start. Never in Docker or the add-on.

/// The last update started from the app, stored in `setting` 'updateInstall'.
public struct UpdateInstall: Codable, Sendable, Equatable {
    /// Target version as shown („2026.12.0 Beta 6“).
    public var label: String
    public var version: String
    public var stage: String?
    /// running, installed (this server is the target version) or failed (the previous version runs again).
    public var state: String
    public var startedAt: Double
    public var finishedAt: Double?
    /// Output of install.sh.
    public var log: String?
}

enum SelfUpdate {
    static let downloadPrefix = "https://github.com/reefvista/reefvista/releases/download/"
    /// GitHub answers a download on github.com with a redirect to its storage for release files.
    static let downloadHosts: Set<String> = ["github.com", "release-assets.githubusercontent.com", "objects.githubusercontent.com"]
    /// The archives are about 30 MB; a signature is 90 bytes.
    static let maxArchiveBytes = 300_000_000
    static let maxSignatureBytes = 1_000
    /// A running update that has not ended after this time no longer blocks a new one.
    static let staleAfter: Double = 15 * 60
    /// A finished update is shown for a week.
    static let showFor: Double = 7 * 86_400
    static let launchdLabel = "com.reefvista.server-update"

    /// Tag of a release: v2026.12.0 or v2026.12.0-beta.6.
    static func tag(_ r: UpdateRelease) -> String { "v\(r.version)" + (r.stage.map { "-\($0)" } ?? "") }

    /// Archive for this system, as Linux/package-server.sh and macOS/package-server.sh name it.
    static func archiveName(_ r: UpdateRelease, installation: String, machine: String) -> String? {
        let version = String(tag(r).dropFirst())
        switch installation {
        case "macos": return "reefvista-server-\(version)-macos.tar.gz"
        case "linux": return ["x86_64", "aarch64"].contains(machine) ? "reefvista-server-\(version)-linux-\(machine).tar.gz" : nil
        default: return nil
        }
    }

    static var machine: String {
        var u = utsname()
        uname(&u)
        return withUnsafeBytes(of: &u.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }

    /// Downloads a file of the project's release page (redirects only to GitHub's storage, over HTTPS, size limited).
    static func download(_ url: URL, maxBytes: Int) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 300)
        request.setValue("reefserver", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request, delegate: AllowedRedirects(hosts: downloadHosts))
        guard let h = response as? HTTPURLResponse, h.statusCode == 200, h.url?.scheme == "https",
              let host = h.url?.host?.lowercased(), downloadHosts.contains(host), data.count <= maxBytes
        else { throw HTTPError(.badGateway, message: T("update.downloadFailed")) }
        return data
    }

    /// Runs a program and returns its output (nil when it fails).
    @discardableResult
    static func run(_ program: String, _ arguments: [String]) -> String? {
        let p = Process()
        p.executableURL = URL(filePath: program)
        p.arguments = arguments
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        do { try p.run() } catch { return nil }
        let out = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return p.terminationStatus == 0 ? String(decoding: out, as: UTF8.self) : nil
    }

    /// Downloads, checks and unpacks the archive into `folder`; returns the path of its install.sh.
    static func prepare(_ r: UpdateRelease, installation: String, folder: URL, publicKey: String = ReleaseSignature.publicKey,
                        fetch: (URL, Int) async throws -> Data = { try await download($0, maxBytes: $1) }) async throws -> URL {
        guard let name = archiveName(r, installation: installation, machine: machine),
              let url = URL(string: downloadPrefix + tag(r) + "/" + name),
              let signatureURL = URL(string: downloadPrefix + tag(r) + "/" + name + "." + ReleaseSignature.fileExtension)
        else { throw HTTPError(.conflict, message: T("update.installNotPossible")) }
        let signature = String(decoding: try await fetch(signatureURL, maxSignatureBytes), as: UTF8.self)
        let archive = try await fetch(url, maxArchiveBytes)
        // nothing of the archive is unpacked or run before its signature fits the project's key
        guard ReleaseSignature.isValid(archive, signature: signature, publicKey: publicKey) else {
            throw HTTPError(.badGateway, message: T("update.signatureInvalid"))
        }
        let fm = FileManager.default
        try? fm.removeItem(at: folder)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let file = folder.appending(path: name)
        try archive.write(to: file)
        guard run("/usr/bin/tar", ["-xzf", file.path, "-C", folder.path]) != nil else {
            throw HTTPError(.internalServerError, message: T("update.archiveInvalid"))
        }
        try? fm.removeItem(at: file)
        let unpacked = folder.appending(path: String(name.dropLast(".tar.gz".count)))
        let script = unpacked.appending(path: "install.sh"), program = unpacked.appending(path: "reefserver")
        // the program in the archive must be the version the release list named
        guard fm.isExecutableFile(atPath: script.path), fm.isExecutableFile(atPath: program.path),
              let shown = run(program.path, ["version"]), shown.hasPrefix("reefserver \(r.label) (")
        else { throw HTTPError(.internalServerError, message: T("update.archiveInvalid")) }
        return script
    }

    /// Starts install.sh as a job of its own, writing its output to `log`.
    static func start(script: URL, log: URL, installation: String, folder: URL) throws {
        switch installation {
        case "macos":
            let session = "gui/\(getuid())"
            let plist = folder.appending(path: "\(launchdLabel).plist")
            let job: [String: Any] = ["Label": launchdLabel, "RunAtLoad": true,
                                      "ProgramArguments": ["/bin/bash", "-c", "exec \"$0\" >\"$1\" 2>&1", script.path, log.path]]
            try PropertyListSerialization.data(fromPropertyList: job, format: .xml, options: 0).write(to: plist)
            // The job of an earlier update may still be loaded. launchctl bootout returns before launchd has removed it, and a
            // bootstrap right after fails with "5: Input/output error": wait until it is gone, and try the bootstrap a few times.
            let service = "\(session)/\(launchdLabel)"
            if run("/bin/launchctl", ["bootout", service]) != nil {
                for _ in 0..<40 where run("/bin/launchctl", ["print", service]) != nil { usleep(250_000) }
            }
            var started = false
            for attempt in 0..<5 where !started {
                if attempt > 0 { usleep(1_000_000) }
                started = run("/bin/launchctl", ["bootstrap", session, plist.path]) != nil
            }
            guard started else { throw HTTPError(.internalServerError, message: T("update.startFailed")) }
        case "linux":
            let systemdRun = ["/usr/bin/systemd-run", "/bin/systemd-run"].first { FileManager.default.isExecutableFile(atPath: $0) }
            guard let systemdRun,
                  run(systemdRun, ["--user", "--collect", "--quiet", "--unit", "reefvista-update-\(Int(Date().timeIntervalSince1970))",
                                   "/bin/bash", "-c", "exec \"$0\" --no-linger >\"$1\" 2>&1", script.path, log.path]) != nil
            else { throw HTTPError(.internalServerError, message: T("update.startFailed")) }
        default:
            throw HTTPError(.conflict, message: T("update.installNotPossible"))
        }
    }
}

/// Follows redirects only to the given hosts over HTTPS.
final class AllowedRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    let hosts: Set<String>
    init(hosts: Set<String>) { self.hosts = hosts }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        guard let u = request.url, u.scheme == "https", let h = u.host?.lowercased(), hosts.contains(h) else { return completionHandler(nil) }
        completionHandler(request)
    }
}

extension Store {
    func updateInstall() throws -> UpdateInstall? {
        guard var i = try readSetting("updateInstall", as: UpdateInstall.self) else { return nil }
        let now = Date().timeIntervalSince1970
        if let f = i.finishedAt, now - f > SelfUpdate.showFor { return nil }
        // install.sh ended without stopping this server (e.g. it failed before the swap): the update did not happen
        if i.state == "running", now - i.startedAt > SelfUpdate.staleAfter { i.state = "failed"; i.finishedAt = i.startedAt + SelfUpdate.staleAfter }
        return i
    }

    func saveUpdateInstall(_ i: UpdateInstall) throws { try saveSetting("updateInstall", i) }

    /// At the start of the server: an update that was running has ended – this server is either the target version (installed)
    /// or the previous one that install.sh brought back (failed).
    public func settleUpdateInstall() throws {
        guard var i = try readSetting("updateInstall", as: UpdateInstall.self), i.state == "running" else { return }
        i.state = (i.version == AppVersion.version && i.stage == AppVersion.stage) ? "installed" : "failed"
        i.finishedAt = Date().timeIntervalSince1970
        try saveUpdateInstall(i)
    }
}

/// One update at a time.
actor UpdateInstaller {
    private var busy = false
    func begin() -> Bool { if busy { return false }; busy = true; return true }
    func end() { busy = false }
}

extension UpdateAPI {
    static func addInstall(to api: RouterGroup<ReefRequestContext>, store: Store, config: UpdateConfig) {
        let installer = UpdateInstaller()
        api.post("update/install") { _, _ -> UpdateState in
            let state = try await store.updateState(config)
            guard state.canInstall, let release = state.latest, let folder = config.folder else {
                throw HTTPError(.conflict, message: T("update.installNotPossible"))
            }
            if let i = state.install, i.state == "running", Date().timeIntervalSince1970 - i.startedAt < SelfUpdate.staleAfter {
                throw HTTPError(.conflict, message: T("update.installRunning"))
            }
            guard await installer.begin() else { throw HTTPError(.conflict, message: T("update.installRunning")) }
            defer { Task { await installer.end() } }
            let work = URL(filePath: folder).appending(path: "update")
            let log = URL(filePath: folder).appending(path: "update.log")
            let script = try await SelfUpdate.prepare(release, installation: config.installation, folder: work)
            try await store.saveUpdateInstall(UpdateInstall(label: release.label, version: release.version, stage: release.stage,
                                                            state: "running", startedAt: Date().timeIntervalSince1970, log: log.path))
            do {
                try SelfUpdate.start(script: script, log: log, installation: config.installation, folder: work)
            } catch {
                try? await store.saveUpdateInstall(UpdateInstall(label: release.label, version: release.version, stage: release.stage,
                                                                 state: "failed", startedAt: Date().timeIntervalSince1970,
                                                                 finishedAt: Date().timeIntervalSince1970, log: nil))
                throw error
            }
            return try await store.updateState(config)
        }
    }
}
