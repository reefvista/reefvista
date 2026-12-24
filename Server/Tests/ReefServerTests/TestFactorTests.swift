import Foundation
import Hummingbird
import HummingbirdTesting
import NIOCore
import Testing
@testable import ReefServerLib

/// Conversion factors of test instructions (code review 2026-12-24): editing or verifying one must keep them.
@Suite("Conversion factor of test instructions")
struct TestFactorTests {
    private func store() throws -> Store {
        try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-factor-\(UUID().uuidString).sqlite").path)
    }
    private func catalog() throws -> [TestInstruction] {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Data/test-instructions.json")
        return try JSONDecoder().decode([TestInstruction].self, from: Data(contentsOf: file))
    }

    @Test func everyCatalogFactorSurvivesCleanUp() throws {
        for t in try catalog() where t.inputFactor != nil {
            var x = t
            x.cleanUp()
            #expect(x.inputFactor == t.inputFactor && x.inputUnit == t.inputUnit, "\(t.id)")
        }
    }

    @Test func savingAsVerifiedKeepsTheFactor() async throws {
        let store = try store(), copper = try #require(try catalog().first { $0.id == "jbl-cu" })
        try await store.supplementTestInstructions([copper])
        try await Application(router: API.router(store: store, publicDir: nil, access: .noLogin)).test(.router) { client in
            var x = copper
            x.verified = true
            try await client.execute(uri: "/api/test-instructions/jbl-cu", method: .put, body: ByteBuffer(data: try JSONEncoder().encode(x))) { r in
                #expect(r.status == .ok)
                let t = try JSONDecoder().decode(TestInstruction.self, from: Data(buffer: r.body))
                #expect(t.inputFactor == 1000 && t.inputUnit == "mg/l")
            }
        }
    }

    @Test func lostFactorComesBackOnce() async throws {
        let store = try store(), copper = try #require(try catalog().first { $0.id == "jbl-cu" })
        var broken = copper
        broken.verified = true; broken.inputFactor = nil; broken.inputUnit = nil
        try await store.saveTestInstruction(broken)
        try await store.supplementTestInstructions([copper])
        var t = try #require(try await store.testInstruction(id: "jbl-cu"))
        #expect(t.inputFactor == 1000 && t.inputUnit == "mg/l" && t.verified == true)
        // removed on purpose later: stays removed
        t.inputFactor = nil; t.inputUnit = nil
        try await store.saveTestInstruction(t)
        try await store.supplementTestInstructions([copper])
        #expect(try await store.testInstruction(id: "jbl-cu")?.inputFactor == nil)
    }

    @Test func salinityLimitMustBePositive() async throws {
        let store = try store()
        try await Application(router: API.router(store: store, publicDir: nil, access: .noLogin)).test(.router) { client in
            var e = try await store.settings(tank: 1)
            e.maxSalinityPerDay = 0
            try await client.execute(uri: "/api/settings", method: .put, body: ByteBuffer(data: try JSONEncoder().encode(e))) { r in #expect(r.status == .badRequest) }
        }
    }
}
