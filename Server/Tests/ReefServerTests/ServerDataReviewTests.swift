import Foundation
import Testing
@testable import ReefServerLib

/// Server data findings of the code review of 2026-11-30 (invented values).
@Suite("Server data fixes")
struct ServerDataReviewTests {
    func newStore() throws -> Store {
        try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-datafix-\(UUID().uuidString).sqlite").path)
    }

    /// Only one first user, even with two requests at once; one user per name regardless of case (44).
    @Test func oneFirstUser() async throws {
        let store = try newStore()
        async let a = store.createFirstUser(name: "Erster", passwordText: "langes-passwort-1")
        async let b = store.createFirstUser(name: "Zweiter", passwordText: "langes-passwort-2")
        let (ra, rb) = try await (a, b)
        #expect([ra, rb].filter { $0 }.count == 1)
        #expect(try await store.userCount() == 1)
        let existing = ra ? "Erster" : "Zweiter"
        try await store.setUser(name: existing.lowercased(), passwordText: "neues-passwort-3")
        #expect(try await store.userCount() == 1)
    }

    /// An unreadable stored list is an error, not an empty list that the next save would write (27).
    @Test func unreadableListsAreNotOverwritten() async throws {
        let store = try newStore()
        let raw = try SQLiteConnection(pathname: await store.pathname)
        try raw.query("INSERT OR REPLACE INTO setting (key, value) VALUES ('removedSaltIds', '{kaputt')")
        await #expect(throws: (any Error).self) { try await store.removedSaltIds() }
        #expect(try raw.query("SELECT value FROM setting WHERE key = 'removedSaltIds'").first?["value"]?.string == "{kaputt")
    }

    /// Two forms of one product are two entries in the dosing note (28).
    @Test func twoFormsOfOneProduct() {
        let part = { (a: Double) in DosingPart(name: "", amount: a, unit: "ml", rhythm: "day") }
        let old = [CurrentDosing(agent: "P Lösung", product: "p", form: "solution", parts: [part(10)]),
                   CurrentDosing(agent: "P Pulver", product: "p", form: "powder", parts: [part(5)])]
        var new = old
        new[1].parts = [part(6)]
        let lines = DosingLog.changes(from: old, to: new)
        #expect(lines.count == 1 && lines[0].contains("P Pulver"))
    }
}
