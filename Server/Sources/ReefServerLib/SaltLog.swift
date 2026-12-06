import Foundation
import ReefCore

/// What the salt calculator records as a note (since 2026-11-29): the water change (box „Mix fresh salt water“) or the salinity
/// adjustment (box „Adjust salinity in the tank“).
enum SaltNoteKind: String, Codable, Sendable {
    case waterChange, salinity

    /// Limits of a salt note (`POST /api/salt-note`).
    static let maxLines = 20
    static let maxLineLength = 300
}

extension Store {
    /// Water change or salinity adjustment from the salt calculator as a note without values (`source = "salt"`): a heading in the
    /// language of the request, then one line „• …“ per entry (written by the app in its language, like the one-off doses).
    func recordSaltNote(tank: Int, kind: SaltNoteKind, lines: [String], now: Double = Date().timeIntervalSince1970) throws -> MeasurementRecord {
        let entries = lines.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        var m = MeasurementRecord(time: now)
        m.tankId = tank
        m.source = "salt"
        m.note = ([T(kind == .waterChange ? "saltLog.waterChange" : "saltLog.salinity")] + entries.map { "• " + $0 }).joined(separator: "\n")
        return try createMeasurement(m)
    }
}
