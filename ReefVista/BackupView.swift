import SwiftUI
import AppKit

// Backup card in the settings (since 2026-12-04, like the web app; `/api/backups`): state of the daily backup, back up now,
// download without login data. Deleting and restoring stay on the server on purpose.

nonisolated struct BackupFile: Decodable, Sendable, Identifiable {
    var name: String
    var time: Double
    var size: Int
    var kind: String
    var id: String { name }
}

nonisolated struct BackupOverview: Decodable, Sendable {
    var folder: String
    var daily: Bool
    var at: String?
    var keep: Int?
    var keepManual: Int
    // limits of the counts that can be set here (since 2026-12-10; an older server sends none, then no fields)
    var keepMinimum: Int?
    var keepMaximum: Int?
    var keepManualMaximum: Int?
    var backups: [BackupFile]
}

struct BackupSection: View {
    @Environment(DataStore.self) private var dataStore
    @State private var overview: BackupOverview?
    @State private var all = false
    @State private var busy = false
    @State private var message: String?
    @State private var failure: String?

    var body: some View {
        Card {
            if let o = overview {
                Text(o.daily ? tr("backup.daily", ["time": o.at ?? "", "keep": "\(o.keep ?? 0)"]) : tr("backup.noDaily"))
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Text(tr("backup.manualKeep", ["keep": "\(o.keepManual)"])).foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    Text(tr("backup.folder")).foregroundStyle(.secondary)
                    Text(o.folder).monospaced().textSelection(.enabled)
                }
                if let minimum = o.keepMinimum {
                    if o.daily, let keep = o.keep {
                        keepRow(tr("backup.keepDailyField"), keep, minimum...(o.keepMaximum ?? 3650)) { await saveKeep(["daily": $0]) }
                    }
                    keepRow(tr("backup.keepManualField"), o.keepManual, minimum...(o.keepManualMaximum ?? 100)) { await saveKeep(["manual": $0]) }
                    Text(tr("backup.keepHint", ["min": "\(minimum)"])).scaledFont(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack {
                Button(tr("backup.now")) { Task { await backUpNow() } }
                    .disabled(busy || dataStore.offline)
                if let message { Text(message).foregroundStyle(.secondary) }
            }
            if let o = overview {
                if o.backups.isEmpty {
                    Text(tr("backup.none")).foregroundStyle(.secondary)
                } else {
                    ForEach(all ? o.backups : Array(o.backups.prefix(5))) { b in
                        HStack {
                            Text(dateTimeText(b.time)).monospacedDigit().scaledFrame(150, nil, alignment: .leading)
                            Text(kindText(b.kind)).foregroundStyle(.secondary)
                            Spacer()
                            Text("\(fmt(Double(b.size) / 1_048_576, 1)) MB").foregroundStyle(.secondary).monospacedDigit()
                            Button { Task { await download(b) } } label: { Image(systemName: "square.and.arrow.down") }
                                .help(tr("backup.download"))
                                .accessibilityLabel(tr("backup.download"))
                                .disabled(dataStore.offline)
                        }
                        Divider()
                    }
                    if !all, o.backups.count > 5 {
                        Button(tr("backup.showAll", ["n": "\(o.backups.count)"])) { all = true }
                    }
                }
            }
            Text(tr("backup.downloadHint")).scaledFont(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Text(tr("backup.restoreHint")).scaledFont(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let failure { Text(failure).foregroundStyle(.red) }
        } header: {
            Text(tr("backup.title"))
        }
        .settingsSection("backup")
        .task { await reload() }
    }

    private func kindText(_ kind: String) -> String {
        switch kind {
        case "manual": tr("backup.kindManual")
        case "update": tr("backup.kindUpdate")
        default: tr("backup.kindDaily")
        }
    }

    /// Count kept (since 2026-12-10): field and stepper, saved at once; outside the limits the server is not asked.
    private func keepRow(_ label: String, _ value: Int, _ range: ClosedRange<Int>, save: @escaping (Int) async -> Void) -> some View {
        let binding = Binding<Int>(get: { value }, set: { new in
            guard new != value else { return }
            guard range.contains(new) else {
                failure = tr("backup.keepRangeHint", ["min": "\(range.lowerBound)", "max": "\(range.upperBound)"]); return
            }
            Task { await save(new) }
        })
        return Row(label) {
            HStack(spacing: 6) {
                TextField("", value: binding, format: .number.grouping(.never))
                    .multilineTextAlignment(.trailing).scaledFrame(64, nil).labelsHidden()
                Stepper("", value: binding, in: range).labelsHidden()
            }
            .disabled(dataStore.offline)
        }
    }

    private func saveKeep(_ body: [String: Int]) async {
        message = nil; failure = nil
        do {
            overview = try await dataStore.api.send("backups", method: "PUT", body, as: BackupOverview.self)
            message = tr("backup.keepSaved")
        } catch { failure = error.localizedDescription }
    }

    private func reload() async {
        do { overview = try await dataStore.api.get("backups"); failure = nil } catch { failure = error.localizedDescription }
    }

    private func backUpNow() async {
        busy = true; message = nil; failure = nil
        defer { busy = false }
        do {
            _ = try await dataStore.api.request("backups", method: "POST")
            message = tr("backup.saved")
            await reload()
        } catch { failure = error.localizedDescription }
    }

    private func download(_ b: BackupFile) async {
        message = nil; failure = nil
        do {
            let (data, suggested) = try await dataStore.api.download("backups/\(b.name)")
            let panel = NSSavePanel()
            panel.nameFieldStringValue = suggested ?? b.name
            panel.canCreateDirectories = true
            guard panel.runModal() == .OK, let url = panel.url else { return }
            try data.write(to: url, options: .atomic)
            message = tr("exchange.saved", ["name": url.lastPathComponent])
        } catch { failure = error.localizedDescription }
    }
}
