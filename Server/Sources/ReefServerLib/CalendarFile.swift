import Foundation
import Hummingbird

/// An iCalendar file (RFC 5545) for the web app's „Add to calendar“ (since 2026-12-16): the water change as a series or the days
/// of a spread correction. The texts come from the app (already in its language); the server only builds the file, so a phone
/// opens it with its calendar (iOS shows „Add all“). Times are floating (local time of the device that imports the file).
struct CalendarFile {
    struct Entry: Equatable {
        var title: String
        var notes: String
        /// Local date and time „2026-12-18T16:00“.
        var start: DateComponents
        /// Days between repetitions (series) or nil.
        var everyDays: Int?
        var uid: String
    }

    static let maxDays = 60
    static let maxText = 300

    /// Request: title (with „{day}“ for the day number), lastTitle (last day), notes, start, days (1…60), every (series), alarm, uid.
    static func entries(_ q: [String: String]) -> (entries: [Entry], alarm: Bool)? {
        guard let title = q["title"].map(clean), !title.isEmpty, title.count <= maxText,
              let start = q["start"].flatMap(localTime),
              let uid = q["uid"], uid.count <= 100, uid.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) else { return nil }
        let notes = clean(q["notes"] ?? "")
        let last = q["lastTitle"].map(clean)
        guard notes.count <= maxText, (last?.count ?? 0) <= maxText else { return nil }
        let days = q["days"].flatMap(Int.init) ?? 1
        let every = q["every"].flatMap(Int.init)
        guard (1...maxDays).contains(days), every.map({ (1...365).contains($0) && days == 1 }) ?? true else { return nil }
        let calendar = Calendar(identifier: .gregorian)
        guard let first = calendar.date(from: start) else { return nil }
        let entries = (1...days).map { i -> Entry in
            let day = calendar.date(byAdding: .day, value: i - 1, to: first) ?? first
            let t = (i == days && days > 1 ? last ?? title : title).replacingOccurrences(of: "{day}", with: "\(i)")
            return Entry(title: t, notes: notes,
                         start: calendar.dateComponents([.year, .month, .day, .hour, .minute], from: day),
                         everyDays: every, uid: days == 1 ? "\(uid)@reefvista" : "\(uid)-\(i)@reefvista")
        }
        return (entries, q["alarm"] == "1")
    }

    /// „2026-12-18T16:00“ → date components (only plausible values).
    static func localTime(_ s: String) -> DateComponents? {
        let parts = s.split(separator: "T")
        guard parts.count == 2 else { return nil }
        let d = parts[0].split(separator: "-").compactMap { Int($0) }, t = parts[1].split(separator: ":").compactMap { Int($0) }
        guard d.count == 3, t.count == 2, (2000...2100).contains(d[0]), (1...12).contains(d[1]), (1...31).contains(d[2]),
              (0...23).contains(t[0]), (0...59).contains(t[1]) else { return nil }
        return DateComponents(year: d[0], month: d[1], day: d[2], hour: t[0], minute: t[1])
    }

    /// No control characters (a line break would start a new property).
    static func clean(_ s: String) -> String {
        String(s.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }).trimmingCharacters(in: .whitespaces)
    }

    /// - Parameter publish: false for one event on a CalDAV server, which must not carry METHOD (RFC 4791 §4.1).
    static func ics(_ entries: [Entry], alarm: Bool, now: Date = Date(), publish: Bool = true) -> String {
        let stamp = utcStamp(now)
        var lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//ReefVista//ReefVista//EN", "CALSCALE:GREGORIAN"]
        if publish { lines.append("METHOD:PUBLISH") }
        for e in entries {
            lines += ["BEGIN:VEVENT", "UID:\(e.uid)", "DTSTAMP:\(stamp)", "DTSTART:\(local(e.start))", "DURATION:PT30M",
                      "SUMMARY:\(escape(e.title))"]
            if !e.notes.isEmpty { lines.append("DESCRIPTION:\(escape(e.notes))") }
            if let n = e.everyDays { lines.append("RRULE:FREQ=DAILY;INTERVAL=\(n)") }
            if alarm { lines += ["BEGIN:VALARM", "ACTION:DISPLAY", "DESCRIPTION:\(escape(e.title))", "TRIGGER:PT0M", "END:VALARM"] }
            lines.append("END:VEVENT")
        }
        lines.append("END:VCALENDAR")
        return lines.map(fold).joined(separator: "\r\n") + "\r\n"
    }

    static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: ";", with: "\\;").replacingOccurrences(of: ",", with: "\\,")
    }

    /// Lines longer than 75 octets continue on the next line after a space, never inside a UTF-8 character.
    static func fold(_ line: String) -> String {
        var out = "", count = 0
        for ch in line {
            let n = String(ch).utf8.count
            if count + n > 75 { out += "\r\n "; count = 1 }
            out.append(ch); count += n
        }
        return out
    }

    private static func local(_ c: DateComponents) -> String {
        String(format: "%04d%02d%02dT%02d%02d00", c.year ?? 2000, c.month ?? 1, c.day ?? 1, c.hour ?? 0, c.minute ?? 0)
    }

    private static func utcStamp(_ d: Date) -> String {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!
        let x = c.dateComponents([.year, .month, .day, .hour, .minute, .second], from: d)
        return String(format: "%04d%02d%02dT%02d%02d%02dZ", x.year ?? 2000, x.month ?? 1, x.day ?? 1, x.hour ?? 0, x.minute ?? 0, x.second ?? 0)
    }
}

enum CalendarAPI {
    static func add(to api: RouterGroup<ReefRequestContext>) {
        // GET so the browser opens the file itself (iOS: „Add all“ to the calendar); behind the login like every /api route
        api.get("calendar.ics") { req, _ -> Response in
            var q: [String: String] = [:]
            for (k, v) in req.uri.queryParameters { q[String(k)] = String(v) }
            guard let r = CalendarFile.entries(q) else { throw HTTPError(.badRequest) }
            return Response(status: .ok, headers: [.contentType: "text/calendar; charset=utf-8",
                                                   .contentDisposition: "inline; filename=\"reefvista.ics\"", .cacheControl: "no-store"],
                            body: .init(byteBuffer: ByteBuffer(string: CalendarFile.ics(r.entries, alarm: r.alarm))))
        }
    }
}
