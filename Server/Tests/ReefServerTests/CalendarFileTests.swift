import Foundation
import Hummingbird
import HummingbirdTesting
import Testing
@testable import ReefServerLib

private func temporaryDB() -> String {
    FileManager.default.temporaryDirectory.appending(path: "reefvista-test-\(UUID().uuidString).sqlite").path
}

@Suite("Calendar file")
struct CalendarFileTests {
    /// The water change as a series every 14 days, with a reminder at its time; the same UID, so importing again replaces it.
    @Test func waterChangeSeries() throws {
        let r = try #require(CalendarFile.entries(["title": "💦Wasserwechsel", "notes": "80 l wechseln", "start": "2026-12-18T16:00",
                                                   "every": "14", "alarm": "1", "uid": "water-change-1"]))
        let ics = CalendarFile.ics(r.entries, alarm: r.alarm, now: Date(timeIntervalSince1970: 0))
        #expect(ics.contains("UID:water-change-1@reefvista\r\n"))
        #expect(ics.contains("DTSTART:20261218T160000\r\n"))
        #expect(ics.contains("RRULE:FREQ=DAILY;INTERVAL=14\r\n"))
        #expect(ics.contains("SUMMARY:💦Wasserwechsel\r\n"))
        #expect(ics.contains("TRIGGER:PT0M"))
        #expect(ics.contains("DTSTAMP:19700101T000000Z"))
        #expect(ics.hasPrefix("BEGIN:VCALENDAR\r\n") && ics.hasSuffix("END:VCALENDAR\r\n"))
    }

    /// Days of a correction: one entry per day, the day number in the title, the last day with its own title (the rest).
    @Test func dosingDays() throws {
        let r = try #require(CalendarFile.entries(["title": "💧10 Messlöffel (Tag {day} von 3)", "lastTitle": "💧4 Messlöffel (Tag {day} von 3)",
                                                   "start": "2026-12-31T09:30", "days": "3", "uid": "dose-123"]))
        #expect(r.entries.map(\.title) == ["💧10 Messlöffel (Tag 1 von 3)", "💧10 Messlöffel (Tag 2 von 3)", "💧4 Messlöffel (Tag 3 von 3)"])
        #expect(r.entries.map(\.start.day) == [31, 1, 2])          // over the turn of the year
        #expect(r.entries.map(\.uid) == ["dose-123-1@reefvista", "dose-123-2@reefvista", "dose-123-3@reefvista"])
        #expect(!CalendarFile.ics(r.entries, alarm: r.alarm).contains("VALARM"))
    }

    /// Text from the request cannot add properties: line breaks are dropped, separators escaped, long lines folded.
    @Test func textIsSafe() throws {
        let r = try #require(CalendarFile.entries(["title": "A\r\nATTENDEE:x;y,z", "start": "2026-01-01T08:00", "uid": "u"]))
        let ics = CalendarFile.ics(r.entries, alarm: false)
        #expect(ics.contains("SUMMARY:AATTENDEE:x\\;y\\,z\r\n"))
        #expect(!ics.contains("\r\nATTENDEE"))
        let long = CalendarFile.fold("DESCRIPTION:" + String(repeating: "ü", count: 80))
        #expect(long.components(separatedBy: "\r\n").allSatisfy { $0.utf8.count <= 75 })
    }

    @Test func badRequestsAreRefused() {
        #expect(CalendarFile.entries(["title": "x", "start": "2026-13-01T08:00", "uid": "u"]) == nil)
        #expect(CalendarFile.entries(["title": "x", "start": "2026-01-01T08:00", "uid": "u/../x"]) == nil)
        #expect(CalendarFile.entries(["title": "x", "start": "2026-01-01T08:00", "uid": "u", "days": "61"]) == nil)
        #expect(CalendarFile.entries(["title": "x", "start": "2026-01-01T08:00", "uid": "u", "days": "2", "every": "7"]) == nil)
        #expect(CalendarFile.entries(["title": "", "start": "2026-01-01T08:00", "uid": "u"]) == nil)
    }

    /// Served as text/calendar so the phone opens it with its calendar; behind the login like every /api route.
    @Test func route() async throws {
        let store = try Store(pathname: temporaryDB())
        let open = Application(router: API.router(store: store, publicDir: nil, access: .noLogin))
        try await open.test(.router) { client in
            try await client.execute(uri: "/api/calendar.ics?title=%F0%9F%92%A6Wasserwechsel&start=2026-12-18T16:00&every=14&uid=water-change-1",
                                     method: .get) { r in
                #expect(r.status == .ok)
                #expect(r.headers[.contentType] == "text/calendar; charset=utf-8")
                #expect(String(buffer: r.body).contains("SUMMARY:💦Wasserwechsel"))
            }
            try await client.execute(uri: "/api/calendar.ics?title=x", method: .get) { #expect($0.status == .badRequest) }
        }
        try await store.setUser(name: "Tester", passwordText: "korrektes-pferd")
        let closed = Application(router: API.router(store: store, publicDir: nil))
        try await closed.test(.router) { client in
            try await client.execute(uri: "/api/calendar.ics?title=x&start=2026-12-18T16:00&uid=u", method: .get) { #expect($0.status == .unauthorized) }
        }
    }
}
