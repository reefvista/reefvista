import Foundation
import Testing
@testable import ReefServerLib

/// Own XML reader (since 2026-11-30, replaces XMLParser so that Linux needs no libxml2).
@Suite("XML reader")
struct XMLReaderTests {
    func parse(_ s: String) throws -> ReefServerLib.XMLNode { try XMLReader.parse(Data(s.utf8)) }

    @Test func elementsAttributesAndText() throws {
        let root = try parse("""
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <!-- comment -->
            <x:worksheet xmlns:x="urn:x" a='1' r:id="rId7"><row r="2"><c t="s"><v>3</v></c><c><is><t>A &amp; B</t><t xml:space="preserve"> &lt;5&gt;</t></is></c></row><empty/></x:worksheet>
            """)
        #expect(root.name == "worksheet" && root.attributes["a"] == "1" && root.attributes["id"] == "rId7")
        let cells = root.child("row")?.all("c") ?? []
        #expect(cells.count == 2 && cells[0].attributes["t"] == "s" && cells[0].child("v")?.text == "3")
        #expect(cells[1].deepText == "A & B <5>")
        #expect(root.child("empty") != nil && root.children.count == 2)
    }

    @Test func referencesCdataAndLineEnds() throws {
        let root = try parse("<n a=\"x&#10;y&quot;\">&#x41;&#66;&apos;<![CDATA[<raw> & ]]>\r\nz &unknown; & 5</n>")
        #expect(root.text == "AB'<raw> & \nz &unknown; & 5")
        #expect(root.attributes["a"] == "x y\"")
    }

    @Test func doctypeIsSkippedAndEntitiesAreNotLoaded() throws {
        let root = try parse("""
            <?xml version="1.0"?>
            <!DOCTYPE d [ <!ENTITY e SYSTEM "file:///etc/passwd"> <!ELEMENT d (#PCDATA)> <!ATTLIST d v CDATA "]>"> ]>
            <d>&e;</d>
            """)
        #expect(root.name == "d" && root.text == "&e;")
    }

    @Test func encodings() throws {
        var utf16 = Data([0xFF, 0xFE]); utf16.append("<a>Grün</a>".data(using: .utf16LittleEndian)!)
        #expect(try XMLReader.parse(utf16).text == "Grün")
        let latin = "<?xml version=\"1.0\" encoding=\"ISO-8859-1\"?><a>Grün</a>".data(using: .isoLatin1)!
        #expect(try XMLReader.parse(latin).text == "Grün")
        var bom = Data([0xEF, 0xBB, 0xBF]); bom.append(Data("<a>ü</a>".utf8))
        #expect(try XMLReader.parse(bom).text == "ü")
    }

    @Test func brokenDocumentsAreRejected() {
        for bad in ["", "text", "<a><b></a>", "<a>", "<a></a><b/>", "<a></a>rest", "<a x=1/>", "<a x=\"1/>", "<a><!-- open</a>",
                    "<a><![CDATA[x</a>", String(repeating: "<a>", count: XMLReader.maxDepth + 1)] {
            #expect(throws: (any Error).self, "\(bad.prefix(20))") { try parse(bad) }
        }
        #expect((try? parse("<a/>  <!-- end -->\n"))?.name == "a")
    }
}
