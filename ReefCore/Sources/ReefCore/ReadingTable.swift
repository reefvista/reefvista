import Foundation

/// Conversion table of a water test (since 2026-11-27): the value read off (e.g. ml left in the syringe, counted drops) → result in
/// the unit of the instructions. The manufacturer's table is entered row by row; between two rows the apps interpolate linearly.
/// Example Salifert KH: 0.40 ml → 9.3 °dKH, 0.42 ml → 8.9 °dKH, so 0.41 ml → 9.1 °dKH (interpolated).
public struct ReadingTable: Codable, Sendable, Hashable {
    enum CodingKeys: String, CodingKey { case unit, rows }
    /// Unit of the value read off („ml“, „Tropfen“ …), shown next to the reading field.
    public var unit: String
    /// Rows [reading, result], sorted by reading after `cleanedUp()`.
    public var rows: [[Double]]

    public init(unit: String, rows: [[Double]]) {
        self.unit = unit
        self.rows = rows
    }

    /// Result for a reading: exact at a row, linear between two neighbouring rows, `nil` outside the table.
    public func value(for reading: Double) -> Double? {
        let r = rows.filter { $0.count == 2 }.sorted { $0[0] < $1[0] }
        guard let first = r.first, let last = r.last, reading >= first[0] - 1e-9, reading <= last[0] + 1e-9 else { return nil }
        for i in r.indices.dropLast() {
            let (a, b) = (r[i], r[i + 1])
            guard reading <= b[0] + 1e-9 else { continue }
            if b[0] - a[0] < 1e-12 { return a[1] }
            return a[1] + (reading - a[0]) / (b[0] - a[0]) * (b[1] - a[1])
        }
        return last[1]
    }

    /// Row nearest to a reading (to mark it in the table).
    public func nearestRow(to reading: Double) -> Int? {
        // rows without a reading are skipped (an empty row would crash; code review 38)
        rows.indices.filter { !rows[$0].isEmpty }.min { abs(rows[$0][0] - reading) < abs(rows[$1][0] - reading) }
    }

    /// Valid table from editor input: only pairs of finite numbers, sorted by reading, one row per reading, at most 500 rows,
    /// unit trimmed (at most 12 characters); `nil` with fewer than two rows or without a unit.
    public func cleanedUp() -> ReadingTable? {
        var seen = Set<Double>()
        let r = rows.filter { $0.count == 2 && $0.allSatisfy(\.isFinite) }.sorted { $0[0] < $1[0] }.filter { seen.insert($0[0]).inserted }
        let u = String(unit.trimmingCharacters(in: .whitespacesAndNewlines).prefix(12))
        guard r.count >= 2, !u.isEmpty else { return nil }
        return ReadingTable(unit: u, rows: Array(r.prefix(500)))
    }
}
