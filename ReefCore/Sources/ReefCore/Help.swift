import Foundation

/// The help of the apps (since 2026-12-03): one Markdown file per language (`Server/Public/help/help-<de|it|en>.md`), read by the
/// web app itself and by the Mac app through this parser. A small subset of Markdown, the same as the web app's `parseHelp`:
/// `# Title {#id}` starts a page (the id is the same in every language and is linked as `#help/<id>`), `## `/`### ` headings,
/// `- ` and `1. ` list items, `> ` a note, other lines a paragraph (lines joined until an empty line); inline `**bold**`, `*italic*`,
/// `` `code` `` and `[text](#help/id)` stay in the text for the renderer. `<!-- … -->` comments are skipped. Lines between two
/// ```` ``` ```` lines are a code block (commands, configuration), kept as written.
public struct HelpDocument: Sendable, Equatable {
    public enum Block: Sendable, Hashable {
        case heading(level: Int, text: String)
        case paragraph(String)
        case bullets([String])
        case numbered([String])
        case note(String)
        case code(String)
    }

    public struct Page: Sendable, Equatable, Identifiable {
        public var id: String
        public var title: String
        public var blocks: [Block]

        /// Everything on the page as plain text, for the search.
        public var plainText: String {
            ([title] + blocks.flatMap { b -> [String] in
                switch b {
                case .heading(_, let t), .paragraph(let t), .note(let t), .code(let t): [t]
                case .bullets(let items), .numbered(let items): items
                }
            }).joined(separator: "\n")
        }

        /// The page as Markdown again (title as `# `), e.g. for AI agents over MCP.
        public var markdown: String {
            ([["# " + title]] + blocks.map { b -> [String] in
                switch b {
                case .heading(let level, let t): [String(repeating: "#", count: level) + " " + t]
                case .paragraph(let t): [t]
                case .note(let t): ["> " + t]
                case .code(let t): ["```", t, "```"]
                case .bullets(let items): items.map { "- " + $0 }
                case .numbered(let items): items.enumerated().map { "\($0.offset + 1). " + $0.element }
                }
            }).map { $0.joined(separator: "\n") }.joined(separator: "\n\n")
        }
    }

    public var pages: [Page]

    public init(markdown: String) {
        var pages: [Page] = []
        var block: [String] = [], kind = ""   // lines of the block being read and its kind: p, ul, ol, note
        var inComment = false
        var code: [String]? = nil   // lines of a code block being read

        func flush() {
            guard !block.isEmpty, !pages.isEmpty else { block = []; return }
            let b: Block = switch kind {
            case "ul": .bullets(block)
            case "ol": .numbered(block)
            case "note": .note(block.joined(separator: " "))
            default: .paragraph(block.joined(separator: " "))
            }
            pages[pages.count - 1].blocks.append(b)
            block = []
        }
        func add(_ k: String, _ text: String) {
            if k != kind || k == "p" && block.isEmpty { flush() }
            kind = k
            block.append(text)
        }

        func endCode() {
            if let lines = code, !pages.isEmpty { pages[pages.count - 1].blocks.append(.code(lines.joined(separator: "\n"))) }
            code = nil
        }

        for raw in markdown.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            // a forgotten closing ``` ends the block at the next page („# Title {#id}“; a shell comment has no id) or the end of the file
            if code != nil, line.range(of: #"^# .*\{#[a-z0-9-]+\}$"#, options: .regularExpression) != nil { endCode() }
            if let lines = code {
                if line.hasPrefix("```") {
                    endCode()
                } else {
                    code = lines + [String(raw.reversed().drop(while: \.isWhitespace).reversed())]
                }
                continue
            }
            if line.hasPrefix("```") { flush(); kind = ""; code = []; continue }
            if inComment { if line.contains("-->") { inComment = false }; continue }
            if line.hasPrefix("<!--") { if !line.contains("-->") { inComment = true }; continue }
            if line.isEmpty { flush(); kind = ""; continue }
            if line.hasPrefix("# ") {
                flush(); kind = ""
                var title = String(line.dropFirst(2)), id = ""
                if let r = title.range(of: #"\s*\{#([a-z0-9-]+)\}$"#, options: .regularExpression) {
                    id = String(title[r]).trimmingCharacters(in: CharacterSet(charactersIn: " {#}"))
                    title.removeSubrange(r)
                }
                pages.append(Page(id: id.isEmpty ? "page\(pages.count + 1)" : id, title: title, blocks: []))
            } else if line.hasPrefix("### ") || line.hasPrefix("## ") {
                flush(); kind = ""
                let level = line.hasPrefix("### ") ? 3 : 2
                if !pages.isEmpty { pages[pages.count - 1].blocks.append(.heading(level: level, text: String(line.dropFirst(level + 1)))) }
            } else if line.hasPrefix("- ") {
                add("ul", String(line.dropFirst(2)))
            } else if let r = line.range(of: #"^\d+\.\s+"#, options: .regularExpression) {
                add("ol", String(line[r.upperBound...]))
            } else if line.hasPrefix(">") {
                add("note", line.dropFirst().trimmingCharacters(in: .whitespaces))
            } else if kind == "ul" || kind == "ol" {
                block[block.count - 1] += " " + line   // continuation of a list item
            } else {
                add("p", line)
            }
        }
        endCode()
        flush()
        self.pages = pages
    }

    public func page(_ id: String?) -> Page? { pages.first { $0.id == id } }

    /// Pages that contain every word of `query` (case and accents ignored), in their order; all pages for an empty query.
    public func search(_ query: String) -> [Page] {
        let words = query.split(whereSeparator: \.isWhitespace).map { String($0).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        guard !words.isEmpty else { return pages }
        return pages.filter { p in
            let text = p.plainText.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            return words.allSatisfy(text.contains)
        }
    }
}
