import Foundation
import Hummingbird
import HummingbirdTesting
import HTTPTypes
import Testing
import ReefCore
@testable import ReefServerLib

/// Ongoing dosing recorded as a note on request (since 2026-11-28). Invented products and amounts.
@Suite("Dosing note")
struct DosingLogTests {
    func freshStore() throws -> Store {
        try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-dosinglog-\(UUID().uuidString).sqlite").path)
    }
    static func dosing(_ name: String, _ amount: Double?, unit: String = "ml", remark: String? = nil) -> CurrentDosing {
        CurrentDosing(agent: name, parts: [DosingPart(name: name, amount: amount, unit: unit, rhythm: "day")], remark: remark)
    }

    /// Numbers in the note follow the client's region format (`X-Locale`, since 2026-12-05), words its language.
    @Test func regionFormatFromTheClient() async throws {
        let app = Application(router: API.router(store: try freshStore(), publicDir: nil, access: .noLogin))
        let body = ByteBuffer(string: #"{"dosings":[{"agent":"Testmittel A","parts":[{"name":"Testmittel A","amount":2.5,"unit":"ml","rhythm":"day"}]}]}"#)
        try await app.test(.router) { client in
            try await client.execute(uri: "/api/dosing-note", method: .post,
                                     headers: [HTTPField.Name("X-Language")!: "de", HTTPField.Name("X-Locale")!: "en-US"], body: body) { r in
                #expect(r.status == .created)
                #expect(String(buffer: r.body).contains("2.5 ml pro Tag"))
            }
            try await client.execute(uri: "/api/dosing-note", method: .post, headers: [HTTPField.Name("X-Language")!: "de"], body: body) { r in
                #expect(String(buffer: r.body).contains("2,5 ml pro Tag"))
            }
            try await client.execute(uri: "/api/dosing-note", method: .post,
                                     headers: [HTTPField.Name("X-Language")!: "en", HTTPField.Name("X-Locale")!: "bad value!"], body: body) { r in
                #expect(String(buffer: r.body).contains("2.5 ml per day"))
            }
        }
    }

    @Test func changesNameOnlyRealChanges() {
        let old = [Self.dosing("Testmittel A", 10), Self.dosing("Testmittel B", 2, unit: "scoops")]
        let new = [Self.dosing("Testmittel A", 12, remark: "neu"), Self.dosing("Testmittel C", 5)]
        let lines = Language.$overridden.withValue(.de) { DosingLog.changes(from: old, to: new) }
        #expect(lines == ["• Testmittel A: 10 → 12 ml pro Tag", "• Testmittel C: neu, 5 ml pro Tag", "• Testmittel B: entfernt"])
        // a remark alone is no change
        #expect(DosingLog.changes(from: old, to: [Self.dosing("Testmittel A", 10, remark: "x"), old[1]]).isEmpty)
    }

    /// Moving entries in the settings (order only) is no change of the dosing.
    @Test func orderIsNoChange() {
        let a = Self.dosing("Testmittel A", 10), b = Self.dosing("Testmittel B", 2, unit: "scoops")
        var c = Self.dosing("Testsystem", 4); c.product = "test-system"
        #expect(DosingLog.changes(from: [a, b, c], to: [c, a, b]).isEmpty)
        let note = Language.$overridden.withValue(.de) {
            DosingLog.note(current: [b, a], previous: DosingLog.Snapshot(time: 0, dosings: [a, b]))
        }
        #expect(note.contains("Keine Änderungen"))
    }

    @Test func componentsGetOwnLines() {
        func two(_ a: Double, _ b: Double?) -> CurrentDosing {
            CurrentDosing(agent: "Testsystem", product: "test-system", parts: [DosingPart(component: "a", name: "Teil A", amount: a, unit: "ml", rhythm: "day")]
                          + (b.map { [DosingPart(component: "b", name: "Teil B", amount: $0, unit: "ml", rhythm: "week")] } ?? []))
        }
        Language.$overridden.withValue(.de) {
            #expect(DosingLog.lines(two(20, 5)) == ["• Testsystem:", "    Teil A: 20 ml pro Tag", "    Teil B: 5 ml pro Woche"])
            #expect(DosingLog.changes(from: [two(20, 5)], to: [two(25, nil)]) == ["• Testsystem, Teil A: 20 → 25 ml pro Tag", "• Testsystem, Teil B: entfernt"])
            #expect(DosingLog.changes(from: [two(20, nil)], to: [two(20, 5)]) == ["• Testsystem, Teil B: neu, 5 ml pro Woche"])
        }
    }

    @Test func notesListTheDosingAndTheChangesSinceTheLastNote() async throws {
        try await Language.$overridden.withValue(.de) { try await check() }
    }
    func check() async throws {
        let s = try freshStore()
        let tank = try await s.tankId(nil)
        let a = [Self.dosing("Testmittel A", 10)], b = [Self.dosing("Testmittel A", 12), Self.dosing("Testmittel B", 3, unit: "scoops")]
        let first = try await s.recordDosingNote(tank: tank, dosings: a, now: 1_000_000)
        #expect(first.note == "Laufende Dosierung:\n• Testmittel A: 10 ml pro Tag" && first.source == "dosing" && !first.hasValues)
        let second = try await s.recordDosingNote(tank: tank, dosings: b, now: 1_100_000)
        #expect(second.note?.hasPrefix("Laufende Dosierung:\n• Testmittel A: 12 ml pro Tag\n• Testmittel B: 3 Messlöffel pro Tag\n\nÄnderungen seit ") == true)
        #expect(second.note?.hasSuffix(":\n• Testmittel A: 10 → 12 ml pro Tag\n• Testmittel B: neu, 3 Messlöffel pro Tag") == true)
        let third = try await s.recordDosingNote(tank: tank, dosings: b, now: 1_200_000)
        #expect(third.note?.contains("\n\nKeine Änderungen seit ") == true)
        #expect(try await s.measurements(tank: tank).filter { $0.source == "dosing" }.count == 3)
        // adjusted by the dosing calculator: the change against the state before, then the dosing
        let adjusted = try await s.recordDosingNote(tank: tank, dosings: a, adjustedFrom: b, now: 1_300_000)
        #expect(adjusted.note == "Laufende Dosierung angepasst (Dosierrechner):\n• Testmittel A: 12 → 10 ml pro Tag\n• Testmittel B: entfernt\n\nLaufende Dosierung:\n• Testmittel A: 10 ml pro Tag")
    }

    @Test func oneOffDosesCloseTogetherShareANote() async throws {
        try await Language.$overridden.withValue(.de) {
            let s = try freshStore()
            let tank = try await s.tankId(nil)
            let first = try await s.recordOnceDose(tank: tank, entry: "Testmittel A: 4 Messlöffel", now: 2_000_000)
            #expect(first.note == "Einmaldosierung:\n• Testmittel A: 4 Messlöffel")
            let second = try await s.recordOnceDose(tank: tank, entry: "Testmittel B: 10 ml", now: 2_000_000 + 3600)
            #expect(second.id == first.id && second.note == "Einmaldosierung:\n• Testmittel A: 4 Messlöffel\n• Testmittel B: 10 ml")
            // after more than 3 hours a new note starts
            let third = try await s.recordOnceDose(tank: tank, entry: "Testmittel C: 2 ml", now: 2_000_000 + 4 * 3600)
            #expect(third.id != first.id && third.note == "Einmaldosierung:\n• Testmittel C: 2 ml")
        }
    }

    /// A one-off dose and the ongoing dosing recorded shortly after each other make one note (since 2026-12-04), in either order.
    @Test func oneOffDoseAndOngoingDosingShareANote() async throws {
        try await Language.$overridden.withValue(.de) {
            let s = try freshStore()
            let tank = try await s.tankId(nil)
            let once = try await s.recordOnceDose(tank: tank, entry: "Testmittel A: 4 Messlöffel", now: 3_000_000)
            let ongoing = try await s.recordDosingNote(tank: tank, dosings: [Self.dosing("Testmittel B", 10)], now: 3_000_000 + 60)
            #expect(ongoing.id == once.id && ongoing.time == once.time)
            #expect(ongoing.note == "Einmaldosierung:\n• Testmittel A: 4 Messlöffel\n\nLaufende Dosierung:\n• Testmittel B: 10 ml pro Tag")
            // another one-off dose goes under the heading „Einmaldosierung:“, not below the ongoing dosing
            let more = try await s.recordOnceDose(tank: tank, entry: "Testmittel C: 2 ml", now: 3_000_000 + 120)
            #expect(more.id == once.id)
            #expect(more.note == "Einmaldosierung:\n• Testmittel A: 4 Messlöffel\n• Testmittel C: 2 ml\n\nLaufende Dosierung:\n• Testmittel B: 10 ml pro Tag")
            #expect(try await s.measurements(tank: tank).filter { $0.source == "dosing" }.count == 1)

            // the other way round: ongoing dosing first, then a one-off dose as a block of its own below it
            let later = 3_000_000 + 4 * 3600.0
            let first = try await s.recordDosingNote(tank: tank, dosings: [Self.dosing("Testmittel B", 12)], now: later)
            #expect(first.id != once.id)
            let then = try await s.recordOnceDose(tank: tank, entry: "Testmittel A: 1 Messlöffel", now: later + 60)
            #expect(then.id == first.id && then.note?.hasSuffix("\n\nEinmaldosierung:\n• Testmittel A: 1 Messlöffel") == true)
            #expect(try await s.measurements(tank: tank).filter { $0.source == "dosing" }.count == 2)
        }
    }
}

@Suite struct SaltNoteTests {
    @Test func saltCalculatorNotes() async throws {
        try await Language.$overridden.withValue(.de) {
            let s = try DosingLogTests().freshStore()
            let tank = try await s.tankId(nil)
            let change = try await s.recordSaltNote(tank: tank, kind: .waterChange, lines: ["50 l Frischwasser mit 1.900 g Testsalz (35,0 ‰)", " ", "Calcium im Becken 420 → 421 mg/l"], now: 3_000_000)
            #expect(change.source == "salt" && change.tankId == tank && !change.hasValues)
            #expect(change.note == "Wasserwechsel (Salzrechner):\n• 50 l Frischwasser mit 1.900 g Testsalz (35,0 ‰)\n• Calcium im Becken 420 → 421 mg/l")
            let adjust = try await s.recordSaltNote(tank: tank, kind: .salinity, lines: ["300 g Testsalz zugeben"], now: 3_000_100)
            #expect(adjust.id != change.id && adjust.note == "Salinität angepasst (Salzrechner):\n• 300 g Testsalz zugeben")
        }
    }

    /// The route takes at least one line and at most `SaltNoteKind.maxLines` lines of `maxLineLength` characters.
    @Test func saltNoteRouteLimits() async throws {
        let store = try DosingLogTests().freshStore()
        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin))
        @Sendable func body(_ lines: [String]) throws -> ByteBuffer {
            ByteBuffer(data: try JSONSerialization.data(withJSONObject: ["kind": "waterChange", "lines": lines]))
        }
        try await app.test(.router) { client in
            try await client.execute(uri: "/api/salt-note", method: .post, body: body(["50 l Frischwasser"])) { #expect($0.status == .created) }
            try await client.execute(uri: "/api/salt-note", method: .post, body: body([" "])) { #expect($0.status == .badRequest) }
            try await client.execute(uri: "/api/salt-note", method: .post, body: body(Array(repeating: "x", count: SaltNoteKind.maxLines + 1))) { #expect($0.status == .badRequest) }
            try await client.execute(uri: "/api/salt-note", method: .post, body: body([String(repeating: "x", count: SaltNoteKind.maxLineLength + 1)])) { #expect($0.status == .badRequest) }
        }
    }
}
