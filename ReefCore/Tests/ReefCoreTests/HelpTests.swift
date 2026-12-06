import Foundation
import Testing
@testable import ReefCore

@Suite struct HelpTests {
    let sample = """
    <!-- comment
    over two lines -->
    # First steps {#start}
    Intro line one
    continues here.

    ## Tank
    - first item
      goes on
    - second **bold**
    1. one
    2. two
    > A note
    > in two lines

    # Dosing {#dosing}
    Text with [a link](#help/start).
    """

    @Test func pagesAndBlocks() throws {
        let d = HelpDocument(markdown: sample)
        #expect(d.pages.map(\.id) == ["start", "dosing"] && d.pages.map(\.title) == ["First steps", "Dosing"])
        let start = try #require(d.page("start"))
        #expect(start.blocks == [
            .paragraph("Intro line one continues here."),
            .heading(level: 2, text: "Tank"),
            .bullets(["first item goes on", "second **bold**"]),
            .numbered(["one", "two"]),
            .note("A note in two lines"),
        ])
        #expect(d.page("dosing")?.blocks == [.paragraph("Text with [a link](#help/start).")])
    }

    /// A page as Markdown reads back as the same page (MCP get_help).
    @Test func pageAsMarkdown() throws {
        let start = try #require(HelpDocument(markdown: sample).page("start"))
        #expect(start.markdown.hasPrefix("# First steps\n\nIntro line one continues here.\n\n## Tank\n\n- first item goes on\n- second **bold**\n\n1. one\n2. two\n\n> A note in two lines"))
        let again = try #require(HelpDocument(markdown: start.markdown).pages.first)
        #expect(again.title == start.title && again.blocks == start.blocks)
    }

    /// A code block keeps its lines and indentation, Markdown inside stays as written; it reads back the same as Markdown.
    @Test func codeBlock() throws {
        let d = HelpDocument(markdown: "# MCP {#mcp}\nRun:\n```bash\nclaude mcp add **x**\n{\n  \"a\": 1\n}\n```\n- after\n")
        let page = try #require(d.page("mcp"))
        #expect(page.blocks == [.paragraph("Run:"), .code("claude mcp add **x**\n{\n  \"a\": 1\n}"), .bullets(["after"])])
        #expect(HelpDocument(markdown: page.markdown).pages.first?.blocks == page.blocks)
        #expect(d.search("claude mcp").count == 1)
    }

    /// A forgotten closing ``` keeps the following pages: the block ends at the next page heading (with id) or the end of the file;
    /// a shell comment inside the block stays code.
    @Test func unclosedCodeBlock() throws {
        let d = HelpDocument(markdown: "# A {#a}\n```\n# a comment\nrun\n# B {#b}\nText\n# C {#c}\n```\nlast")
        #expect(d.pages.map(\.id) == ["a", "b", "c"])
        #expect(d.page("a")?.blocks == [.code("# a comment\nrun")])
        #expect(d.page("b")?.blocks == [.paragraph("Text")])
        #expect(d.page("c")?.blocks == [.code("last")])
    }

    @Test func search() {
        let d = HelpDocument(markdown: sample)
        #expect(d.search("").count == 2)
        #expect(d.search("NOTE two").map(\.id) == ["start"])
        #expect(d.search("link").map(\.id) == ["dosing"])
        #expect(d.search("nothing here").isEmpty)
    }

    /// The help files shipped with the web app: every language has the same pages in the same order.
    @Test func shippedHelpFiles() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../../Server/Public/help").standardized
        let ids = try ["de", "it", "en"].map { lang in
            HelpDocument(markdown: try String(contentsOf: folder.appending(path: "help-\(lang).md"), encoding: .utf8)).pages.map(\.id)
        }
        #expect(!ids[0].isEmpty && ids[0].contains("start"))
        #expect(ids[1] == ids[0] && ids[2] == ids[0])
    }
}
