import SwiftUI
import AppKit
import UniformTypeIdentifiers
import ReefCore

// Export and import of measurements and ICP analyses (Settings, since 2026-11-21): Excel (.xlsx), CSV, XML, JSON – like the web app
// (`/api/export`, `/api/import/file/preview`, `/api/import/file`). The server builds and reads the files; the app only saves the
// download (NSSavePanel) and uploads the chosen file (NSOpenPanel). Only with a connection.

nonisolated struct FileImportPreview: Decodable, Sendable {
    struct Part: Decodable, Sendable {
        var count: Int
        var duplicates: Int
        var first: Double?
        var last: Double?
    }
    struct TankEntry: Decodable, Sendable, Identifiable {
        var name: String
        var measurementCount: Int
        var icpCount: Int
        var suggestedTankId: Int?
        var id: String { name }
    }
    struct Column: Decodable, Sendable {
        var table: String
        var header: String
        var target: String?
        var conversion: String?
    }
    var format: String
    var measurements: Part
    var icp: Part
    var tanks: [TankEntry]
    var columns: [Column]
    var warnings: [String]
    var warningCount: Int
}

nonisolated struct FileImportResult: Decodable, Sendable {
    var measurementsCreated: Int
    var measurementsSkipped: Int
    var icpCreated: Int
    var icpSkipped: Int
    var tanksCreated: [String]
}

/// A chosen file waiting for the user's choice.
struct PendingFileImport: Identifiable {
    let id = UUID()
    let name: String
    let data: Data
    let preview: FileImportPreview
}

/// File import from every place that offers it (settings, measurements, ICP import dialog): choose the file, read it and ask the
/// server for the preview; the caller then shows `ExchangeImportSheet`.
enum FileImport {
    static let types: [UTType] = [.commaSeparatedText, .tabSeparatedText, .plainText, .xml, .json] + [UTType(filenameExtension: "xlsx")].compactMap { $0 }

    /// nil when the user cancels the open panel.
    @MainActor static func choose(_ dataStore: DataStore) async throws -> PendingFileImport? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = types
        panel.prompt = tr("exchange.importButtonMac")
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        let name = url.lastPathComponent
        let preview = try JSONDecoder().decode(FileImportPreview.self, from: try await dataStore.api.request(
            "import/file/preview?name=\(query(name))", method: "POST", body: data, contentType: "application/octet-stream"))
        return PendingFileImport(name: name, data: data, preview: preview)
    }

    static func query(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(["-", ".", "_"])) ?? s }
}

/// „Import from file …“ for a toolbar or a dialog: the button plus preview sheet and error message.
struct FileImportButton: View {
    @Environment(DataStore.self) private var dataStore
    var title = tr("exchange.importFromFile")
    /// Show only this SF Symbol (toolbar); the title becomes tooltip and accessibility label.
    var systemImage: String? = nil
    /// Called after „Done“ in the result (e.g. to close the dialog the button sits in).
    var onFinish: (() -> Void)? = nil
    @State private var pending: PendingFileImport?
    @State private var failure: String?
    @State private var busy = false

    var body: some View {
        Button {
            Task {
                busy = true
                defer { busy = false }
                do { pending = try await FileImport.choose(dataStore) } catch { failure = error.localizedDescription }
            }
        } label: {
            if let systemImage { Label(title, systemImage: systemImage).labelStyle(.iconOnly) } else { Text(title) }
        }
        .help(systemImage != nil ? title : "")
        .disabled(busy || dataStore.offline)
        .sheet(item: $pending) { p in ExchangeImportSheet(file: p, onFinish: onFinish).environment(dataStore) }
        .alert(tr("exchange.importTitle"), isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button(tr("common.ok")) {}
        } message: { Text(failure ?? "") }
    }
}

struct ExchangeSection: View {
    @Environment(DataStore.self) private var dataStore
    @AppStorage("exchange.format") private var format = "xlsx"
    @AppStorage("exchange.content") private var content = "measurements"
    @State private var scope = "tank"
    @State private var busy = false
    @State private var message: String?
    @State private var failure: String?
    @State private var pending: PendingFileImport?

    var body: some View {
        Card {
            Text(tr("exchange.intro")).fixedSize(horizontal: false, vertical: true)
            Text(tr("exchange.export")).scaledFont(.headline)
            Picker(tr("exchange.content"), selection: $content) {
                Text(tr("exchange.measurements")).tag("measurements")
                Text(tr("exchange.icp")).tag("icp")
                if format != "csv" { Text(tr("exchange.contentAll")).tag("all") }
            }
            Picker(tr("exchange.format"), selection: $format) {
                Text(verbatim: "Excel (.xlsx)").tag("xlsx")
                Text(verbatim: "CSV").tag("csv")
                Text(verbatim: "XML").tag("xml")
                Text(verbatim: "JSON").tag("json")
            }
            .onChange(of: format) { if format == "csv" && content == "all" { content = "measurements" } }
            if dataStore.tanks.count > 1 {
                Picker(tr("exchange.scope"), selection: $scope) {
                    Text(tr("exchange.scopeTank", ["name": dataStore.tanks.first { $0.id == dataStore.tankId }?.name ?? "–"])).tag("tank")
                    Text(tr("exchange.scopeAll")).tag("all")
                }
            }
            HStack {
                Button(tr("exchange.exportButtonMac")) { Task { await export() } }
                    .disabled(busy || dataStore.offline)
                if busy { ProgressView().controlSize(.small) }
                if let message { Text(message).foregroundStyle(.secondary) }
            }
            Divider()
            Text(tr("exchange.import")).scaledFont(.headline)
            Text(tr("exchange.importIntro")).scaledFont(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button(tr("exchange.chooseFile")) { Task { await choose() } }
                .disabled(busy || dataStore.offline)
            if let failure { Text(failure).foregroundStyle(.red) }
            ImportSection().padding(.top, 4)
        } header: {
            Text(tr("exchange.title"))
        }
        .settingsSection("exchange")
        .sheet(item: $pending) { p in ExchangeImportSheet(file: p).environment(dataStore) }
    }

    private func export() async {
        failure = nil; message = nil
        busy = true
        defer { busy = false }
        do {
            let chosenContent = format == "csv" && content == "all" ? "measurements" : content
            let (data, suggested) = try await dataStore.api.download("export?format=\(format)&content=\(chosenContent)&scope=\(scope)")
            let panel = NSSavePanel()
            panel.nameFieldStringValue = suggested ?? "ReefVista.\(format)"
            panel.canCreateDirectories = true
            guard panel.runModal() == .OK, let url = panel.url else { return }
            try data.write(to: url, options: .atomic)
            message = tr("exchange.saved", ["name": url.lastPathComponent])
        } catch {
            failure = error.localizedDescription
        }
    }

    private func choose() async {
        failure = nil; message = nil
        busy = true
        defer { busy = false }
        do { pending = try await FileImport.choose(dataStore) } catch { failure = error.localizedDescription }
    }
}

/// Preview with choices (kinds, tank per tank name of the file), recognised columns and notes; then the result.
struct ExchangeImportSheet: View {
    @Environment(DataStore.self) private var dataStore
    @Environment(\.dismiss) private var close
    let file: PendingFileImport
    /// Called after „Done“ (e.g. closes the ICP import dialog the file was chosen in).
    var onFinish: (() -> Void)? = nil

    @State private var measurements = true
    @State private var icp = true
    /// Target per tank name of the file: ReefVista tank ID, 0 = new tank.
    @State private var targets: [String: Int] = [:]
    @State private var running = false
    @State private var failure: String?
    @State private var result: FileImportResult?

    private var p: FileImportPreview { file.preview }

    var body: some View {
        VStack(spacing: 0) {
            Text(tr("exchange.importTitle")).scaledFont(.title3, .bold).frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20).padding(.top, 16)
            if let result { resultView(result) } else { choices }
            Divider()
            HStack {
                if let failure { Text(failure).foregroundStyle(.red) }
                Spacer()
                if result != nil {
                    Button(tr("import.finish")) { close(); onFinish?(); Task { await dataStore.load() } }.keyboardShortcut(.defaultAction)
                } else {
                    Button(tr("common.cancel")) { close() }.keyboardShortcut(.cancelAction).disabled(running)
                    if running { ProgressView().controlSize(.small) }
                    Button(tr("import.apply")) { Task { await apply() } }.keyboardShortcut(.defaultAction)
                        .disabled(running || !(measurements && p.measurements.count > 0 || icp && p.icp.count > 0))
                }
            }
            .padding(16)
        }
        .scaledFrame(700, 620)
        .interactiveDismissDisabled(running)
        .onAppear { for t in p.tanks { targets[t.name] = t.suggestedTankId ?? 0 } }
    }

    private func partInfo(_ part: FileImportPreview.Part) -> String {
        var s = tr("exchange.partInfo", ["n": "\(part.count)", "dup": "\(part.duplicates)"])
        if let a = part.first, let b = part.last { s += " · \(dateText(a)) – \(dateText(b))" }
        return s
    }

    private var choices: some View {
        Form {
            Section {
                Text(verbatim: "\(file.name) (\(p.format.uppercased()))").fontWeight(.semibold)
            }
            Section(tr("import.what")) {
                if p.measurements.count > 0 {
                    Toggle(isOn: $measurements) { Text(tr("exchange.measurements")); Text(partInfo(p.measurements)) }
                }
                if p.icp.count > 0 {
                    Toggle(isOn: $icp) { Text(tr("exchange.icp")); Text(partInfo(p.icp)) }
                }
            }
            Section(tr("import.tanks")) {
                ForEach(p.tanks) { t in
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t.name.isEmpty ? tr("exchange.noTankInFile") : t.name).fontWeight(.semibold)
                            Text(tr("exchange.tankCounts", ["n": "\(t.measurementCount)", "icp": "\(t.icpCount)"]))
                                .scaledFont(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Picker(tr("import.target"), selection: Binding(get: { targets[t.name] ?? 0 }, set: { targets[t.name] = $0 })) {
                            Text(tr("import.newTank", ["name": t.name.isEmpty ? tr("exchange.newTankDefault") : t.name])).tag(0)
                            ForEach(dataStore.tanks) { r in Text(tr("import.intoTank", ["name": r.name])).tag(r.id) }
                        }
                        .labelsHidden().scaledFrame(280, nil)
                    }
                }
            }
            Section {
                DisclosureGroup(tr("exchange.columns")) {
                    let several = Set(p.columns.map(\.table)).count > 1
                    ForEach(Array(p.columns.enumerated()), id: \.offset) { _, c in
                        HStack {
                            Text(several ? "\(c.header) (\(c.table))" : c.header)
                            Spacer()
                            if let target = c.target {
                                Text(target + (c.conversion.map { " (\($0))" } ?? ""))
                            } else {
                                Text(tr("exchange.ignored")).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            if p.warningCount > 0 {
                Section(tr("exchange.warnings")) {
                    ForEach(Array(p.warnings.enumerated()), id: \.offset) { _, w in Text(w).scaledFont(.callout) }
                    if p.warningCount > p.warnings.count {
                        Text(tr("exchange.moreWarnings", ["n": "\(p.warningCount - p.warnings.count)"])).foregroundStyle(.secondary)
                    }
                }
            }
            Text(tr("exchange.existingStay")).scaledFont(.caption).foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
    }

    private func resultView(_ r: FileImportResult) -> some View {
        Form {
            Section(tr("import.done")) {
                if measurements && p.measurements.count > 0 {
                    Text(tr("exchange.resultMeasurements", ["n": "\(r.measurementsCreated)", "skipped": "\(r.measurementsSkipped)"]))
                }
                if icp && p.icp.count > 0 {
                    Text(tr("exchange.resultICP", ["n": "\(r.icpCreated)", "skipped": "\(r.icpSkipped)"]))
                }
                if !r.tanksCreated.isEmpty { Text(tr("exchange.resultTanks", ["names": r.tanksCreated.joined(separator: ", ")])) }
            }
        }
        .formStyle(.grouped)
    }

    private func apply() async {
        struct Choice: Encodable { var name: String; var tankId: Int? }
        struct Options: Encodable { var measurements: Bool; var icp: Bool; var tanks: [Choice] }
        let options = Options(measurements: measurements && p.measurements.count > 0, icp: icp && p.icp.count > 0,
                              tanks: p.tanks.map { Choice(name: $0.name, tankId: (targets[$0.name] ?? 0) == 0 ? nil : targets[$0.name]) })
        running = true
        defer { running = false }
        do {
            let json = String(decoding: try JSONEncoder().encode(options), as: UTF8.self)
            let data = try await dataStore.api.request("import/file?name=\(FileImport.query(file.name))&options=\(FileImport.query(json))",
                                                       method: "POST", body: file.data, contentType: "application/octet-stream")
            result = try JSONDecoder().decode(FileImportResult.self, from: data)
            failure = nil
        } catch {
            failure = error.localizedDescription
        }
    }
}
