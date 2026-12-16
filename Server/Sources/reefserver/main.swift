import Foundation
import Hummingbird
import ReefServerLib
import ReefCore

/// reefserver — service, backup, import and seeding.
///
///   reefserver serve [--host 0.0.0.0] [--port 8585] [--db PATH] [--web FOLDER] [--data FOLDER]
///                    [--allowed-hosts name,name] [--ingress-proxy IP] [--backup-dir FOLDER] [--backup-keep 30] [--backup-at 03:00]
///                    [--templates test-instructions.json] [--salts salts.json] [--dosing-profiles dosing-profiles.json] [--additives additives.json]
///   reefserver backup [--to FOLDER] [--keep 30] [--prefix reefvista-] [--db PATH]
///   reefserver import [--output seed.json] [--copy FOLDER] [--tank NAME]
///   reefserver load seed.json [--db PATH]
///   reefserver user NAME [--db PATH]
///   reefserver version
///   reefserver verify FILE [SIGNATURE-FILE]   (signature of a release file, see ReleaseSignature)
///
/// Every option can also be set as an environment variable REEFVISTA_<NAME> (since 2026-11-30, for containers), e.g.
/// REEFVISTA_PORT, REEFVISTA_DB, REEFVISTA_BACKUP_DIR; the command line goes first.

#if os(Linux)
/// Linux: XDG data folder (`$XDG_DATA_HOME`, default ~/.local/share).
let standardDB = (ProcessInfo.processInfo.environment["XDG_DATA_HOME"].map { URL(fileURLWithPath: $0) }
    ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: ".local/share"))
    .appending(path: "ReefVista/reefvista.sqlite").path
#else
let standardDB = FileManager.default.homeDirectoryForCurrentUser
    .appending(path: "Library/Application Support/ReefVista/reefvista.sqlite").path
#endif
let programFolder = Bundle.main.executableURL!.resolvingSymlinksInPath().deletingLastPathComponent()

let cliCommand = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "help"
let cliArguments = Array(CommandLine.arguments.dropFirst(2))

let environment = ProcessInfo.processInfo.environment

/// Value of `--name`, else of the environment variable REEFVISTA_NAME (dashes as underscores), else the default.
func option(_ name: String, _ defaults: String) -> String {
    if let i = cliArguments.firstIndex(of: "--\(name)"), i + 1 < cliArguments.count { return cliArguments[i + 1] }
    if let v = environment[environmentName(name)], !v.isEmpty { return v }
    return defaults
}
func environmentName(_ name: String) -> String { "REEFVISTA_" + name.uppercased().replacingOccurrences(of: "-", with: "_") }
/// Number option; a wrong value stops with a message instead of silently falling back.
func number(_ name: String, _ defaults: Int, range: ClosedRange<Int>) -> Int {
    let text = option(name, String(defaults))
    guard let n = Int(text), range.contains(n) else {
        output("Invalid value for --\(name) / \(environmentName(name)): \(text) (allowed \(range.lowerBound)–\(range.upperBound))"); exit(2)
    }
    return n
}

func output(_ text: String) { FileHandle.standardError.write(Data((text + "\n").utf8)) }

switch cliCommand {
case "serve":
    let host = option("host", "0.0.0.0")
    let port = number("port", 8585, range: 1...65535)
    let dbPath = option("db", standardDB)
    let web = option("web", programFolder.appending(path: "Public").path)
    let dataFolder = URL(fileURLWithPath: option("data", programFolder.appending(path: "Data").path))
    let backupDir = option("backup-dir", "")
    let store = try Store(pathname: dbPath, backupFolder: backupDir.isEmpty ? nil : backupDir)
    // Supplement the test instruction templates (edited or verified instructions stay untouched)
    let templates = option("templates", dataFolder.appending(path: "test-instructions.json").path)
    if let data = FileManager.default.contents(atPath: templates) {
        let list = try JSONDecoder().decode([TestInstruction].self, from: data)
        let r = try await store.supplementTestInstructions(list)
        output("Test instructions: \(list.count) templates, \(r.new) new, \(r.updated) updated")
    }
    // Supplement the salt catalog (manufacturer statements only; deleted or edited salts stay as they are)
    let saltCatalog = option("salts", dataFolder.appending(path: "salts.json").path)
    if let data = FileManager.default.contents(atPath: saltCatalog) {
        let list = try JSONDecoder().decode([SaltProfile].self, from: data)
        let r = try await store.supplementSalts(list)
        output("Salt catalog: \(list.count) salts, \(r.new) new, \(r.updated) updated, \(r.orphaned) no longer in the catalog (kept as own salts)")
    }
    // Supplement the own catalog of dosing profiles (manufacturer statements; imported profiles stay as they are)
    let profileCatalog = option("dosing-profiles", dataFolder.appending(path: "dosing-profiles.json").path)
    if let data = FileManager.default.contents(atPath: profileCatalog) {
        let list = try JSONDecoder().decode([DosingProfile].self, from: data)
        let r = try await store.supplementDosingProfiles(list)
        output("Dosing profile catalog: \(list.count) profiles, \(r.new) new, \(r.updated) updated, \(r.skipped) skipped")
    }
    // Additives catalog (nitrate/phosphate, carbon sources, trace elements, adsorbers; since 2026-11-28): read at every start
    let additiveCatalog = option("additives", dataFolder.appending(path: "additives.json").path)
    if let data = FileManager.default.contents(atPath: additiveCatalog) {
        let list = try JSONDecoder().decode([Additive].self, from: data)
        try await store.setAdditives(list)
        output("Additives catalog: \(list.count) additives")
    }
    // Own additives copied from the example before it had all languages get its translations (since 2026-12-06)
    if try await store.translateOwnAdditivesLikeTheExample() > 0 { output("Own additives: translations of the example added") }
    ImportSessions.startCleanup()   // uploaded AquaCalculator copies of abandoned imports
    output("ReefVista \(AppVersion.label): database \(dbPath), web app \(web), http://\(host):\(port)")
    // Further host names (every request needs a session since 2026-12-06; the former option --require-login is ignored)
    let allowedHosts = option("allowed-hosts", "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    let ingressProxy = option("ingress-proxy", "")
    if !ingressProxy.isEmpty { output("Home Assistant ingress: requests from \(ingressProxy) need no login") }
    // Daily backup by the server itself (since 2026-11-30; Docker/Linux need no script): at --backup-at local time (TZ)
    // checked only with a backup folder: without one the options were always ignored
    let keep = backupDir.isEmpty ? Backup.keepDaily : number("backup-keep", Backup.keepDaily, range: 1...3650)
    let at = backupDir.isEmpty ? [3, 0] : option("backup-at", "03:00").split(separator: ":").compactMap { Int($0) }
    guard at.count == 2, (0...23).contains(at[0]), (0...59).contains(at[1]) else {
        output("Invalid value for --backup-at / REEFVISTA_BACKUP_AT (HH:MM)"); exit(2)
    }
    let backups = BackupSettings(folder: backupDir.isEmpty ? Backup.defaultFolder(database: dbPath) : backupDir, daily: !backupDir.isEmpty,
                                 at: String(format: "%02d:%02d", at[0], at[1]), keep: keep)
    if !backupDir.isEmpty {
        output("Daily backup at \(String(format: "%02d:%02d", at[0], at[1])) into \(backupDir), keeping \(keep)")
        Task.detached {
            while true {
                let now = Date()
                var next = Calendar.current.date(bySettingHour: at[0], minute: at[1], second: 0, of: now) ?? now.addingTimeInterval(86_400)
                if next <= now { next = Calendar.current.date(byAdding: .day, value: 1, to: next) ?? now.addingTimeInterval(86_400) }
                try? await Task.sleep(for: .seconds(next.timeIntervalSince(now)))
                // the count chosen in the app wins over --backup-keep (since 2026-12-10)
                let kept = (try? await store.backupKeep())?.daily ?? keep
                do { output("Backup: \(try await store.backup(to: backupDir, keep: kept))") }
                catch { output("Backup failed: \(error)") }
            }
        }
    }
    // Voluntary check for new versions (off until switched on in the settings; not in the Home Assistant add-on)
    var updates = UpdateConfig.detect(ingressProxy: ingressProxy)
    updates.folder = URL(filePath: dbPath).deletingLastPathComponent().path
    // an update started from the app ends with this start: installed, or the previous version came back
    try await store.settleUpdateInstall()
    UpdateAPI.startDaily(store: store, config: updates)
    // Voluntary anonymous usage statistics (off until switched on; nothing is sent while no receiver is set up)
    let usage = UsageConfig(installation: updates.installation)
    UsageAPI.startWeekly(store: store, config: usage)
    // Calendar over CalDAV (only when the user connected an account): what is left to write, every hour
    let calDAV = CalDAVSync()
    await calDAV.startHourly(store: store)
    let app = Application(router: API.router(store: store, publicDir: web, access: AccessPolicy(allowedHosts: allowedHosts,
                                                                                         ingressProxy: ingressProxy),
                                      backups: backups, updates: updates, usage: usage, calDAV: calDAV),
                          configuration: .init(address: .hostname(host, port: port), serverName: "reefserver"))
    try await app.runService()

case "backup":
    // Consistent copy, also while the server runs (SQLite online backup); for cron/systemd timers or by hand before an update
    let dbPath = option("db", standardDB)
    let folder = option("to", option("backup-dir", Backup.defaultFolder(database: dbPath)))
    do {
        let file = try Backup.save(database: dbPath, to: folder, prefix: option("prefix", Backup.dailyPrefix),
                                   keep: number("keep", Backup.keepDaily, range: 1...3650))
        output("Backup: \(file)")
    } catch { output("Backup failed: \(error)"); exit(1) }

case "import":
    let copyFolder = URL(filePath: option("copy", FileManager.default.temporaryDirectory.appending(path: "reefvista-aquacalculator-copy").path))
    let target = option("output", "seed.json")
    let duplicate = try AquaCalculator.copyFiles(to: copyFolder)
    output("Copy created: \(duplicate.path)")
    let seed = try AquaCalculator.read(duplicate: duplicate.path, tankName: option("tank", ""))
    let enc = JSONEncoder()
    enc.userInfo[.withAquaCalculatorIds] = true   // the seed keeps the AquaCalculator numbers for matching on `load`
    enc.outputFormatting = [.prettyPrinted, .sortedKeys]
    try enc.encode(seed).write(to: URL(filePath: target))
    output("\(seed.measurements.count) measurements (“\(seed.tankName)”), \(seed.salts.count) salt profiles, \(seed.dosingProfiles?.count ?? 0) dosing profiles and \(seed.icp?.count ?? 0) ICP analyses → \(target)")

case "load":
    guard let file = cliArguments.first, !file.hasPrefix("--") else {
        output("Usage: reefserver load seed.json [--db PATH]"); exit(2)
    }
    let seed = try JSONDecoder().decode(Seed.self, from: Data(contentsOf: URL(filePath: file)))
    let store = try Store(pathname: option("db", standardDB))
    let r = try await store.applySeed(seed)
    output("Loaded: \(r.newMeasurements) new measurements, \(r.measurementsUpdated) updated, \(r.salts) salt profiles, \(r.dosingProfiles) dosing profiles, \(r.icp) ICP analyses.")

case "version", "--version":
    print("reefserver \(AppVersion.label) (API \(AppVersion.apiVersion))")

case "verify":
    // Checks a downloaded release file against its signature (<file>.sig next to it, or given as second argument)
    guard let file = cliArguments.first, !file.hasPrefix("--") else {
        output("Usage: reefserver verify FILE [SIGNATURE-FILE]"); exit(2)
    }
    let signatureFile = cliArguments.dropFirst().first.flatMap { $0.hasPrefix("--") ? nil : $0 }
    do {
        guard try ReleaseSignature.verify(file: file, signatureFile: signatureFile) else {
            output("The signature does NOT match: do not install this file."); exit(1)
        }
        output("Signature valid: \(file) is an unchanged ReefVista release.")
    } catch { output("Could not check: \(error.localizedDescription)"); exit(1) }

case "user":
    // Set the password for login via the reverse proxy (hidden input, twice)
    guard let name = cliArguments.first, !name.hasPrefix("--") else {
        output("Usage: reefserver user NAME [--db PATH]"); exit(2)
    }
    func hiddenInput(_ question: String) -> String {
        #if canImport(Darwin)
        var passBuffer = [CChar](repeating: 0, count: 256)
        guard let p = readpassphrase(question, &passBuffer, passBuffer.count, 0) else { return "" }
        return String(cString: p)
        #else
        // Linux (glibc): getpass reads from the terminal without echo (readpassphrase is BSD only).
        guard let p = getpass(question) else { return "" }
        return String(cString: p)
        #endif
    }
    let pw1 = hiddenInput("New password for \(name): ")
    let pw2 = hiddenInput("Repeat password: ")
    guard pw1 == pw2 else { output("The passwords do not match."); exit(1) }
    guard pw1.count >= Authentication.minimumLength else { output("At least \(Authentication.minimumLength) characters."); exit(1) }
    let store = try Store(pathname: option("db", standardDB))
    try await store.setUser(name: name, passwordText: pw1)
    output("Password for \(name) set; existing sessions of this user have been ended.")

default:
    output("""
        reefserver serve [--host 0.0.0.0] [--port 8585] [--db PATH] [--web FOLDER] [--data FOLDER]
                         [--allowed-hosts name,name] [--ingress-proxy IP] [--backup-dir FOLDER] [--backup-keep 30] [--backup-at 03:00]
        reefserver backup [--to FOLDER] [--keep 30] [--prefix reefvista-] [--db PATH]
        reefserver import [--output seed.json] [--copy FOLDER] [--tank NAME]
        reefserver load seed.json [--db PATH]
        reefserver user NAME [--db PATH]
        reefserver version
        reefserver verify FILE [SIGNATURE-FILE]
        Every option also as environment variable REEFVISTA_<NAME>, e.g. REEFVISTA_PORT, REEFVISTA_BACKUP_DIR.
        """)
}
