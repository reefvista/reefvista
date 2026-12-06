import SwiftUI
import AppKit
import ReefCore

// Import from AquaCalculator (Settings): the user picks the AquaCalculator folder, the app uploads a copy of the database
// files to the server, shows the selection dialog and applies the choices (`/api/import/aquacalculator`, like the web app).

nonisolated struct ImportPreview: Decodable, Sendable {
    struct TankEntry: Decodable, Sendable, Identifiable {
        var acalcId: Int
        var name: String
        var volume: Double?
        var measurementCount: Int
        var icpCount: Int
        var first: Double?
        var last: Double?
        var suggestedTankId: Int?
        var id: Int { acalcId }
    }
    var tanks: [TankEntry]
    var salts: Int
    var dosingProfiles: Int
    /// Of these, marked as outdated in AquaCalculator (older servers do not send it).
    var outdatedDosingProfiles: Int?
    var reefTanks: [TankInfo]
}

nonisolated struct ImportResult: Decodable, Sendable {
    struct TankEntry: Decodable, Sendable {
        var acalcId: Int
        var tankId: Int
        var tankName: String
        var newMeasurements: Int
        var skippedMeasurements: Int
        var icp: Int
    }
    var tanks: [TankEntry]
    var salts: Int
    var dosingProfiles: Int
}

/// An uploaded copy waiting for the user's choice.
struct ImportSession: Identifiable {
    let id: String
    let preview: ImportPreview
}

/// Card in the settings: explanation, folder of AquaCalculator, „Choose folder …“.
struct ImportSection: View {
    @Environment(DataStore.self) private var dataStore
    @State private var session: ImportSession?
    @State private var failure: String?
    @State private var busy = false

    /// Folder of the AquaCalculator database on the Mac (container of the app; only read, never changed).
    static let folderPath = "~/Library/Containers/com.thallos.de.aCalcAbo/Data/Library/Application Support/AquaCalculator"
    static let fileNames = ["aCalc.sqlite", "aCalc.sqlite-wal", "aCalc.sqlite-shm"]

    /// Part of the card „Export and import“ (`ExchangeSection`), below the file import.
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("import.title")).scaledFont(.subheadline, .semibold)
            Text(tr("import.introMac")).scaledFont(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Text(Self.folderPath).scaledFont(.caption).monospaced().textSelection(.enabled).foregroundStyle(.secondary)
            Text(tr("import.finderName")).scaledFont(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(tr("import.chooseFolder")) { Task { await choose() } }
                    .disabled(busy || dataStore.offline)
                if busy { ProgressView().controlSize(.small); Text(tr("import.uploading")).foregroundStyle(.secondary) }
            }
            if let failure { Text(failure).foregroundStyle(.red) }
        }
        .sheet(item: $session) { s in ImportSheet(session: s).environment(dataStore) }
    }

    /// The folder with aCalc.sqlite: the chosen one, or below it when the user picked the container of AquaCalculator
    /// (the Finder shows it as „AquaCalculator“) or a folder in between.
    static func databaseFolder(in folder: URL) -> URL {
        let tail = ["Data", "Library", "Application Support", "AquaCalculator"]
        for start in 0...tail.count {
            let candidate = tail[start...].reduce(folder) { $0.appending(path: $1) }
            if FileManager.default.fileExists(atPath: candidate.appending(path: "aCalc.sqlite").path) { return candidate }
        }
        return folder
    }

    private func choose() async {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = tr("import.useFolder")
        panel.message = tr("import.panelMessage")
        panel.directoryURL = URL(filePath: (Self.folderPath as NSString).expandingTildeInPath)
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        failure = nil
        busy = true
        defer { busy = false }
        do {
            let access = folder.startAccessingSecurityScopedResource()
            defer { if access { folder.stopAccessingSecurityScopedResource() } }
            // Read all three files first (a copy in memory); AquaCalculator's files are only read
            let base = Self.databaseFolder(in: folder)
            var files: [(String, Data)] = []
            for name in Self.fileNames {
                let url = base.appending(path: name)
                guard FileManager.default.fileExists(atPath: url.path) else { continue }
                files.append((name, try Data(contentsOf: url)))
            }
            guard files.contains(where: { $0.0 == "aCalc.sqlite" }) else { failure = tr("import.needMainFile"); return }
            struct Created: Decodable { var id: String }
            let created: Created = try await dataStore.api.send("import/aquacalculator", [String: String]())
            for (name, data) in files {
                _ = try await dataStore.api.request("import/aquacalculator/\(created.id)/\(name)", method: "PUT", body: data,
                                                    contentType: "application/octet-stream")
            }
            let preview: ImportPreview = try await dataStore.api.get("import/aquacalculator/\(created.id)")
            session = ImportSession(id: created.id, preview: preview)
        } catch {
            failure = error.localizedDescription
        }
    }
}

/// Selection dialog and result.
struct ImportSheet: View {
    @Environment(DataStore.self) private var dataStore
    @Environment(\.dismiss) private var close
    let session: ImportSession

    @State private var included: Set<Int> = []
    /// Target per AquaCalculator tank: ReefVista tank ID, 0 = new tank.
    @State private var targets: [Int: Int] = [:]
    @State private var measurements = true
    @State private var icp = true
    @State private var convertCaMg = false
    @State private var salts = true
    @State private var dosingProfiles = true
    @State private var outdatedDosingProfiles = false
    @State private var running = false
    @State private var failure: String?
    @State private var result: ImportResult?

    var body: some View {
        VStack(spacing: 0) {
            Text(tr("import.title")).scaledFont(.title3, .bold).frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20).padding(.top, 16)
            if let result { resultView(result) } else { choices }
            Divider()
            HStack {
                if let failure { Text(failure).foregroundStyle(.red) }
                Spacer()
                if result != nil {
                    Button(tr("import.finish")) { close(); Task { await dataStore.load() } }.keyboardShortcut(.defaultAction)
                } else {
                    Button(tr("common.cancel")) { cancel() }.keyboardShortcut(.cancelAction)
                        .disabled(running)   // the server is still reading the uploaded files
                    Button(tr("import.apply")) { Task { await apply() } }.keyboardShortcut(.defaultAction)
                        .disabled(running || (included.isEmpty && !salts && !dosingProfiles))
                }
            }
            .padding(16)
        }
        .scaledFrame(700, 600)
        .interactiveDismissDisabled(running)
        .onAppear {
            included = Set(session.preview.tanks.filter { $0.measurementCount > 0 }.map(\.acalcId))
            for t in session.preview.tanks { targets[t.acalcId] = t.suggestedTankId ?? 0 }
            salts = session.preview.salts > 0
            dosingProfiles = session.preview.dosingProfiles > 0
        }
    }

    private var choices: some View {
        Form {
            Section(tr("import.tanks")) {
                ForEach(session.preview.tanks) { t in
                    HStack(alignment: .top) {
                        Toggle(isOn: Binding(get: { included.contains(t.acalcId) },
                                             set: { if $0 { included.insert(t.acalcId) } else { included.remove(t.acalcId) } })) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(t.name.isEmpty ? "–" : t.name).fontWeight(.semibold)
                                Text(tankInfo(t)).scaledFont(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .toggleStyle(.checkbox)
                        Spacer()
                        Picker(tr("import.target"), selection: Binding(get: { targets[t.acalcId] ?? 0 }, set: { targets[t.acalcId] = $0 })) {
                            Text(tr("import.newTank", ["name": t.name])).tag(0)
                            ForEach(session.preview.reefTanks) { r in Text(tr("import.intoTank", ["name": r.name])).tag(r.id) }
                        }
                        .labelsHidden().scaledFrame(280, nil)
                        .disabled(!included.contains(t.acalcId))
                    }
                }
            }
            Section(tr("import.what")) {
                Toggle(tr("import.measurements"), isOn: $measurements)
                Toggle(tr("import.icp"), isOn: $icp)
                Toggle(isOn: $convertCaMg) {
                    Text(tr("import.convertCaMg"))
                    Text(tr("import.convertCaMgHint"))
                }
                Toggle(isOn: $salts) {
                    Text(tr("import.salts", ["n": "\(session.preview.salts)"]))
                    Text(tr("import.saltsHint"))
                }
                .disabled(session.preview.salts == 0)
                Toggle(tr("import.dosingProfiles", ["n": "\(session.preview.dosingProfiles)"]), isOn: $dosingProfiles)
                    .disabled(session.preview.dosingProfiles == 0)
                if let n = session.preview.outdatedDosingProfiles, n > 0 {
                    Toggle(isOn: $outdatedDosingProfiles) {
                        Text(tr("import.outdatedProfiles", ["n": "\(n)"]))
                        Text(tr("import.outdatedProfilesHint"))
                    }
                    .disabled(!dosingProfiles)
                }
                Text(tr("import.existingStay")).scaledFont(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func resultView(_ r: ImportResult) -> some View {
        Form {
            Section(tr("import.done")) {
                ForEach(r.tanks, id: \.acalcId) { t in
                    Text(tr("import.resultTank", ["name": t.tankName, "n": "\(t.newMeasurements)", "icp": "\(t.icp)"])
                         + (t.skippedMeasurements > 0 ? " " + tr("import.resultSkipped", ["n": "\(t.skippedMeasurements)"]) : ""))
                }
                if salts { Text(tr("import.resultSalts", ["n": "\(r.salts)"])) }
                if dosingProfiles { Text(tr("import.resultProfiles", ["n": "\(r.dosingProfiles)"])) }
            }
        }
        .formStyle(.grouped)
    }

    private func tankInfo(_ t: ImportPreview.TankEntry) -> String {
        var parts = [tr("import.tankInfo", ["n": "\(t.measurementCount)", "icp": "\(t.icpCount)"])]
        if let a = t.first, let b = t.last { parts.append("\(dateText(a)) – \(dateText(b))") }
        if let v = t.volume { parts.append(Units.volumeText(v)) }
        return parts.joined(separator: " · ")
    }

    private func cancel() {
        let id = session.id
        Task { try? await dataStore.api.performDelete("import/aquacalculator/\(id)") }
        close()
    }

    private func apply() async {
        struct Choice: Encodable { var acalcId: Int; var tankId: Int? }
        struct Options: Encodable { var tanks: [Choice]; var measurements, icp, convertCaMg, salts, dosingProfiles, outdatedDosingProfiles: Bool }
        let tanks = session.preview.tanks.filter { included.contains($0.acalcId) }
            .map { Choice(acalcId: $0.acalcId, tankId: (targets[$0.acalcId] ?? 0) == 0 ? nil : targets[$0.acalcId]) }
        running = true
        defer { running = false }
        do {
            result = try await dataStore.api.send("import/aquacalculator/\(session.id)",
                                                  Options(tanks: tanks, measurements: measurements, icp: icp, convertCaMg: convertCaMg,
                                                          salts: salts, dosingProfiles: dosingProfiles,
                                                          outdatedDosingProfiles: outdatedDosingProfiles))
            failure = nil
        } catch {
            failure = error.localizedDescription
        }
    }
}
