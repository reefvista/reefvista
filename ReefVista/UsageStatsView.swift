import SwiftUI

// Voluntary anonymous usage statistics (since 2026-12-09): the switch under Settings, the one-time question in the overview and the
// report as the server would send it. The server builds and sends the report (UsageStats.swift); the app only switches and shows it.

/// Answer of `/api/usage-stats`.
nonisolated struct UsageStatsState: Codable, Sendable {
    struct Report: Codable, Sendable {
        var id: String
        var version: String
        var installation: String
        var language: String
        var arch: String
        var uses: [String: Bool]
    }
    var enabled: Bool
    /// The user answered the question (setup or the one-time question)
    var answered: Bool
    var report: Report
    /// The receiver exists in the server's version: without it nothing is sent
    var receiver: Bool
    var sentAt: Double?
    var failed: Bool

    /// The report as JSON, as it is sent (keys sorted).
    var reportText: String {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return (try? e.encode(report)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }
}

private struct UsageSwitch: Encodable { var enabled: Bool }

extension DataStore {
    /// Switches the statistics on or off (also the answer to the question).
    func setUsageStats(_ enabled: Bool) async throws {
        usageState = try await api.send("usage-stats", method: "PUT", UsageSwitch(enabled: enabled))
    }
}

/// The report, folded away until asked for.
struct UsagePreview: View {
    let state: UsageStatsState
    var body: some View {
        DisclosureGroup(tr("usage.preview")) {
            Text(state.reportText).monospaced().scaledFont(.caption).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Card under Settings.
struct UsageStatsSection: View {
    @Environment(DataStore.self) private var dataStore
    @State private var busy = false
    @State private var failure: String?

    var body: some View {
        if let u = dataStore.usageState {
            Card {
                Toggle(tr("usage.enable"), isOn: Binding(get: { u.enabled }, set: { v in change(v) }))
                    .disabled(busy || dataStore.offline)
                Text(tr("usage.intro")).scaledFont(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                UsagePreview(state: u)
                if u.enabled, let state = stateText(u) { Text(state).foregroundStyle(.secondary) }
                if let failure { Text(failure).foregroundStyle(.red) }
            } header: {
                Text(tr("usage.title"))
            }
            .settingsSection("usage")
        }
    }

    private func stateText(_ u: UsageStatsState) -> String? {
        if !u.receiver { return tr("usage.noReceiver") }
        if u.failed { return tr("usage.failed") }
        return u.sentAt.map { tr("usage.sent", ["date": dateTimeText($0)]) }
    }

    private func change(_ enabled: Bool) {
        busy = true
        Task {
            defer { busy = false }
            do { try await dataStore.setUsageStats(enabled); failure = nil } catch { failure = error.localizedDescription }
        }
    }
}

/// One-time question in the overview while the user has not answered.
struct UsageQuestion: View {
    @Environment(DataStore.self) private var dataStore
    @State private var busy = false
    @State private var failure: String?

    var body: some View {
        if let u = dataStore.usageState, !u.answered {
            GroupBox(tr("usage.question")) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(tr("usage.intro")).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    UsagePreview(state: u)
                    HStack {
                        Button(tr("usage.yes")) { answer(true) }.buttonStyle(.borderedProminent)
                        Button(tr("usage.no")) { answer(false) }
                    }
                    .disabled(busy || dataStore.offline)
                    Text(tr("usage.questionHint")).scaledFont(.caption).foregroundStyle(.secondary)
                    if let failure { Text(failure).foregroundStyle(.red) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func answer(_ yes: Bool) {
        busy = true
        Task {
            defer { busy = false }
            do { try await dataStore.setUsageStats(yes); failure = nil } catch { failure = error.localizedDescription }
        }
    }
}
