import SwiftUI
import AppKit
import ReefCore

/// Page the help window shows; set before the window opens („?“ buttons, menu Help).
@MainActor @Observable final class HelpNavigator {
    static let shared = HelpNavigator()
    var page: String? = nil
}

/// The help (since 2026-12-03): the same Markdown files as the web app (`help/help-<lang>.md` on the server, parsed by ReefCore's
/// `HelpDocument`), kept as a copy in Application Support for use without a connection.
enum HelpSource {
    private static func file(_ lang: String) -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appending(path: "ReefVista/help-\(lang).md")
    }

    /// From the server (second value true), else the copy of an earlier load; nil if neither exists.
    static func load(_ api: ReefAPI) async -> (HelpDocument, Bool)? {
        let lang = Language.current.rawValue
        if let data = try? await api.webFile("help/help-\(lang).md"), let text = String(data: data, encoding: .utf8) {
            try? FileManager.default.createDirectory(at: file(lang).deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: file(lang), options: .atomic)
            return (HelpDocument(markdown: text), true)
        }
        return (try? String(contentsOf: file(lang), encoding: .utf8)).map { (HelpDocument(markdown: $0), false) }
    }
}

struct HelpView: View {
    @Environment(DataStore.self) private var dataStore
    @State private var document: HelpDocument?
    @State private var loaded = false
    @State private var fromServer = false   // the copy of an earlier load is replaced once the server answers
    @State private var query = ""
    @State private var columns = NavigationSplitViewVisibility.all
    @Bindable private var navigator = HelpNavigator.shared

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            List(selection: $navigator.page) {
                ForEach(document?.search(query) ?? []) { p in Text(p.title).tag(Optional(p.id)) }
            }
            .overlay { if loaded, document?.search(query).isEmpty ?? false { Text(tr("help.notFound")).foregroundStyle(.secondary).padding() } }
            .searchable(text: $query, placement: .sidebar, prompt: tr("help.search"))
            .navigationSplitViewColumnWidth(min: 180, ideal: 220)
            .toolbar(removing: .sidebarToggle)
            .toolbar { ToolbarElement { SidebarButton(columns: $columns) } }
        } detail: {
            if let page = document?.page(navigator.page) ?? document?.pages.first {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(page.title).scaledFont(.title2, .bold)
                        ForEach(Array(page.blocks.enumerated()), id: \.offset) { _, b in block(b) }
                    }
                    .textSelection(.enabled)
                    .scaledFrame(max: 720, alignment: .leading)
                    .padding(24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else if loaded {
                Text(tr("help.unavailable")).foregroundStyle(.secondary)
            } else {
                ProgressView()
            }
        }
        .navigationTitle(tr("help.title"))
        // links between pages („#help/dosing“) stay in the window; web links open in the browser
        .environment(\.openURL, OpenURLAction { url in
            let s = url.absoluteString
            if let r = s.range(of: "#help/") { navigator.page = String(s[r.upperBound...]); return .handled }
            // only http(s): the help text comes from the server
            return webURL(s) != nil ? .systemAction : .discarded
        })
        // loads again when the connection changes (the window may open before the app is connected)
        .task(id: String(describing: dataStore.loadState)) {
            guard !fromServer else { return }
            if let (d, server) = await HelpSource.load(dataStore.api) { document = d; fromServer = server }
            loaded = document != nil || dataStore.loadState != .loading
            // the page asked for stays until the server's version can be checked (an older copy may lack it); the detail
            // shows the first page meanwhile
            if fromServer, let document, document.page(navigator.page) == nil { navigator.page = document.pages.first?.id }
        }
    }

    @ViewBuilder private func block(_ b: HelpDocument.Block) -> some View {
        switch b {
        case .heading(let level, let text):
            // in the accent color, sections with a line above (like the web app), so a long page reads as a list of parts
            VStack(alignment: .leading, spacing: 12) {
                if level == 2 { Divider() }
                Text(inline(text)).scaledFont(level == 2 ? .title3 : .headline, .semibold).foregroundStyle(Color.accentColor)
            }
            .padding(.top, level == 2 ? 14 : 6)
        case .paragraph(let text):
            Text(inline(text)).fixedSize(horizontal: false, vertical: true)
        case .bullets(let items):
            list(items.map { ("•", $0) })
        case .numbered(let items):
            list(items.enumerated().map { ("\($0.offset + 1).", $0.element) })
        case .note(let text):
            Label { Text(inline(text)).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: "info.circle") }
                .foregroundStyle(.secondary)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        case .code(let text):
            // commands and configuration as written; long lines scroll inside the box
            ScrollView(.horizontal) {
                Text(text).scaledFont(pointSize: 12, design: .monospaced).fixedSize().padding(10)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.25)))
        }
    }

    private func list(_ items: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(item.0).foregroundStyle(.secondary).scaledFrame(18, nil, alignment: .trailing)
                    Text(inline(item.1)).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// **bold**, *italic*, `code` and links of a line.
    private func inline(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
    }
}

/// „?“ in the toolbar of a section: opens the help at its page.
struct HelpButton: View {
    let page: String
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button {
            HelpNavigator.shared.page = page
            openWindow(id: "help")
        } label: { Label(tr("help.forSection"), systemImage: "questionmark.circle") }
            .help(tr("help.forSection"))
    }
}

/// Bar at the top of the window after the server was updated (since 2026-12-11, at the top since 2026-12-12 – in the sidebar it was
/// easy to miss), like the card of the web app: „What's new“ opens the help page, ✕ closes it; both mark the version as seen.
struct NewsBar: View {
    @Environment(DataStore.self) private var dataStore
    @Environment(\.openWindow) private var openWindow
    @State private var asking = false
    @State private var failure: String?
    var body: some View {
        // a later version found by the update check (since 2026-12-12): with „Install now“ where the server can install it itself,
        // otherwise the way to Settings → Data; ✕ hides it until the next version
        if let r = dataStore.laterVersion, let u = dataStore.updateState {
            HStack(spacing: 10) {
                Image(systemName: "arrow.down.circle").foregroundStyle(Color.accentColor)
                if u.install?.state == "running" || dataStore.updateProgress != nil {
                    Text(dataStore.updateProgress ?? tr("update.installRunning", ["version": u.install?.label ?? r.label]))
                } else {
                    Text(accented(tr("update.overview", ["version": r.label]), [r.label]))
                    if u.canInstall == true {
                        Button(tr("update.installNow")) { asking = true }
                            .buttonStyle(.borderedProminent).controlSize(.small)
                            .disabled(dataStore.offline)
                            .confirmationDialog(tr("update.installConfirm", ["version": r.label]), isPresented: $asking) {
                                Button(tr("update.installNow")) {
                                    Task { do { try await dataStore.installUpdate(); failure = nil } catch { failure = error.localizedDescription } }
                                }
                            }
                    } else {
                        Button(tr("update.howTo")) { dataStore.settingsJump = "data"; dataStore.area = .settings }.buttonStyle(.link)
                    }
                    if let link = webURL(r.url) { Button(tr("update.releasePage")) { NSWorkspace.shared.open(link) }.buttonStyle(.link) }
                }
                if let failure { Text(failure).foregroundStyle(.red).lineLimit(1) }
                Spacer()
                Button { dataStore.dismissLaterVersion() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
                    .help(tr("news.dismiss"))
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(Color.accentColor.opacity(0.10))
            .overlay(alignment: .bottom) { Divider() }
        } else if let version = dataStore.updatedTo {
            HStack(spacing: 10) {
                Image(systemName: "sparkles").foregroundStyle(Color.accentColor)
                Text(accented(tr("news.updated", ["version": version]), [version]))
                Button(tr("news.show")) {
                    dataStore.markVersionSeen()
                    HelpNavigator.shared.page = "news"
                    openWindow(id: "help")
                }
                .buttonStyle(.link)
                Spacer()
                Button { dataStore.markVersionSeen() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
                    .help(tr("news.dismiss"))
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(Color.accentColor.opacity(0.10))
            .overlay(alignment: .bottom) { Divider() }
        }
    }
}

/// Website and source code (Settings → Data, since 2026-12-11) as buttons with the app icon and the GitHub mark, like the Ko-fi button.
struct WebsiteLinks: View {
    var body: some View {
        HStack(spacing: 10) {
            if let u = URL(string: AppVersion.websiteURL(Language.current)) {
                Button { NSWorkspace.shared.open(u) } label: {
                    Label { Text(tr("app.website")) } icon: { Image(nsImage: NSApp.applicationIconImage).resizable().scaledToFit().scaledFrame(20, 20) }
                }
            }
            if let u = URL(string: AppVersion.repositoryURL) {
                Button { NSWorkspace.shared.open(u) } label: {
                    Label { Text(tr("app.sourceCode")) } icon: { Image("GitHubMark").resizable().scaledToFit().scaledFrame(16, 16) }
                }
            }
        }
    }
}

/// „What's new“ next to the version (Settings → Data, since 2026-12-11): the help page of the changes.
struct NewsLink: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button(tr("news.show")) {
            HelpNavigator.shared.page = "news"
            openWindow(id: "help")
        }
    }
}

/// Menu Help → ReefVista Help (⌘?).
struct HelpMenuButton: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button(tr("help.menu")) { openWindow(id: "help") }
            .keyboardShortcut("?", modifiers: .command)
    }
}
