import SwiftUI
import AppKit

// Read keys for the MCP server of reefserver (AI agents, read only; `/api/mcp-tokens`, like the web app):
// list, create (the key is shown once), revoke.

nonisolated struct MCPKey: Decodable, Sendable, Identifiable {
    var id: String
    var name: String
    var createdAt: Double
    var lastUsed: Double?
    /// Only in the answer to creating it.
    var token: String?
}

struct MCPSection: View {
    @Environment(DataStore.self) private var dataStore
    @State private var keys: [MCPKey] = []
    @State private var failure: String?
    @State private var askName = false
    @State private var newName = "Claude"
    @State private var created: MCPKey?
    @State private var revoke: MCPKey?
    @State private var copied = ""

    private var address: String { dataStore.api.base.map { URL(string: "mcp", relativeTo: $0)?.absoluteString ?? "" } ?? "–" }

    var body: some View {
        Card {
            Text(tr("mcp.intro")).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                Text(tr("mcp.address"))
                Text(address).monospaced().textSelection(.enabled)
            }
            if keys.isEmpty {
                Text(tr("mcp.noKeys")).foregroundStyle(.secondary)
            } else {
                ForEach(keys) { k in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(k.name).fontWeight(.semibold)
                            Text(tr("mcp.created", ["date": dateText(k.createdAt)]) + " · "
                                 + (k.lastUsed.map { tr("mcp.lastUsed", ["date": dateText($0)]) } ?? tr("mcp.neverUsed")))
                                .scaledFont(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(tr("mcp.revoke"), role: .destructive) { revoke = k }
                    }
                }
            }
            Button(tr("mcp.newKey")) { newName = "Claude"; askName = true }
                .disabled(dataStore.offline)
            if let k = created, let token = k.token {
                VStack(alignment: .leading, spacing: 6) {
                    Text(tr("mcp.keyOnce")).fontWeight(.semibold)
                    copyRow(token)
                    Text(tr("mcp.example")).scaledFont(.caption).foregroundStyle(.secondary)
                    copyRow("claude mcp add --transport http reefvista \(address) --header \"Authorization: Bearer \(token)\"")
                }
                .padding(10)
                .background(.background, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
            }
            if let failure { Text(failure).foregroundStyle(.red) }
        } header: {
            Text(tr("mcp.title"))
        }
        .settingsSection("mcp")
        .task { await reload() }
        .alert(tr("mcp.newKey"), isPresented: $askName) {
            TextField(tr("mcp.keyName"), text: $newName)
            Button(tr("common.cancel"), role: .cancel) {}
            Button(tr("common.save")) { Task { await create() } }
        } message: {
            Text(tr("mcp.keyName"))
        }
        .confirmationDialog(tr("mcp.revokeConfirm", ["name": revoke?.name ?? ""]), isPresented: Binding(get: { revoke != nil }, set: { if !$0 { revoke = nil } })) {
            Button(tr("mcp.revoke"), role: .destructive) { if let k = revoke { Task { await remove(k) } } }
        }
    }

    private func copyRow(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(text).monospaced().scaledFont(.caption).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button(copied == text ? tr("mcp.copied") : tr("mcp.copy")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                copied = text
            }
        }
    }

    private func reload() async {
        do { keys = try await dataStore.api.get("mcp-tokens"); failure = nil } catch { failure = error.localizedDescription }
    }

    private func create() async {
        let name = newName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        do {
            created = try await dataStore.api.send("mcp-tokens", ["name": name], as: MCPKey.self)
            await reload()
        } catch { failure = error.localizedDescription }
    }

    private func remove(_ k: MCPKey) async {
        do {
            try await dataStore.api.performDelete("mcp-tokens/\(k.id)")
            if created?.id == k.id { created = nil }
            await reload()
        } catch { failure = error.localizedDescription }
    }
}
