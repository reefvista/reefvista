import Foundation
import Hummingbird
import HummingbirdTesting
import NIOCore
import Testing
@testable import ReefServerLib

/// Source of a test instruction in words (package leaflet) in all three languages.
@Suite("Source of test instructions")
struct TestSourceTests {
    private func store() throws -> Store {
        try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-source-\(UUID().uuidString).sqlite").path)
    }
    private var template: TestInstruction {
        var t = TestInstruction(id: "maker-kh", manufacturer: "Maker", name: "KH-Test", parameter: "kh", source: "Beipackzettel „KH“", steps: [.init(text: "Schütteln")])
        t.translations = ["it": .init(name: "Test KH", steps: ["Agitare"]), "en": .init(name: "KH test", steps: ["Shake"])]
        t.translations?["it"]?.source = "Foglietto illustrativo «KH»"
        t.translations?["en"]?.source = "Instruction leaflet “KH”"
        return t
    }
    /// As stored by a server before the source had translations.
    private var older: TestInstruction {
        var t = template
        t.translations = t.translations?.mapValues { var x = $0; x.source = nil; return x }
        return t
    }

    @Test func catalogSourcesInWordsAreTranslated() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../Data/test-instructions.json")
        for t in try JSONDecoder().decode([TestInstruction].self, from: Data(contentsOf: file)) where t.source?.contains("://") == false {
            for language in ["it", "en"] {
                let s = t.translations?[language]?.source
                #expect(s?.isEmpty == false && s != t.source, "\(t.id): source missing in \(language)")
            }
        }
    }

    @Test func editedInstructionGetsTheTranslatedSource() async throws {
        let store = try store()
        var edited = older
        edited.own = true
        edited.steps[0].durationSeconds = 90
        edited.templateBase = Store.templateHash(older)
        try await store.saveTestInstruction(edited)
        try await store.supplementTestInstructions([template])
        let t = try #require(try await store.testInstructions().first)
        #expect(t.translations?["it"]?.source == "Foglietto illustrativo «KH»" && t.translations?["en"]?.source == "Instruction leaflet “KH”")
        #expect(t.steps[0].durationSeconds == 90)
        // a translation alone is no reason for the note „the template changed“
        #expect(t.templateChanged == true && t.templateUpdated == nil)
    }

    @Test func ownSourceStaysWithoutTranslation() async throws {
        let store = try store()
        var edited = older
        edited.own = true
        edited.source = "https://example.com/kh.pdf"
        try await store.saveTestInstruction(edited)
        try await store.supplementTestInstructions([template])
        let t = try #require(try await store.testInstructions().first)
        #expect(t.source == "https://example.com/kh.pdf" && t.translations?["it"]?.source == nil)
    }

    @Test func newSourceDropsTheOldTranslation() async throws {
        let store = try store()
        try await store.supplementTestInstructions([template])
        try await Application(router: API.router(store: store, publicDir: nil, access: .noLogin)).test(.router) { client in
            var x = template
            x.source = "https://example.com/kh.pdf"
            try await client.execute(uri: "/api/test-instructions/maker-kh", method: .put, body: ByteBuffer(data: try JSONEncoder().encode(x))) { r in
                let t = try JSONDecoder().decode(TestInstruction.self, from: Data(buffer: r.body))
                #expect(t.source == "https://example.com/kh.pdf")
                #expect(t.translations?["it"]?.source == nil && t.translations?["it"]?.name == "Test KH")
            }
        }
    }
}
