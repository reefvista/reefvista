import Foundation
import ReefCore

/// Ongoing dosing recorded as a note-only measurement on request (since 2026-11-28, button „Als Notiz festhalten“ in the settings):
/// the current dosing and the changes since the last note recorded this way. The state of that note is kept per tank
/// (`setting` 'dosingSnapshots'). Remarks and the order of the entries do not count as a change.
/// Layout (since 2026-11-28): a heading line, then one line „• …“ per product and per change; components of a product indented below it.
enum DosingLog {
    /// Dosing recorded last for one tank.
    struct Snapshot: Codable, Sendable {
        var time: Double
        var dosings: [CurrentDosing]
    }

    /// Dosing notes within this time of the last dosing note of the tank go into that note (3 hours, like test results into a
    /// measurement): one-off doses and the ongoing dosing recorded one after the other make one note (since 2026-12-04).
    static let mergeSeconds: Double = 3 * 3600

    /// Note text: „Laufende Dosierung:“ with one line per product, then the changes since `previous` (or that there are none).
    /// With `adjustedFrom` (dosing changed by the calculator) first „Laufende Dosierung angepasst (Dosierrechner):“ with the changes against that state.
    static func note(current: [CurrentDosing], previous: Snapshot?, adjustedFrom: [CurrentDosing]? = nil) -> String {
        let list = current.isEmpty ? T("dosingLog.current") + " " + T("dosingLog.none")
            : ([T("dosingLog.current")] + current.flatMap(lines)).joined(separator: "\n")
        if let before = adjustedFrom {
            let changed = changes(from: before, to: current)
            let head = changed.isEmpty ? T("dosingLog.adjusted") + " " + T("dosingLog.none") : ([T("dosingLog.adjusted")] + changed).joined(separator: "\n")
            return head + "\n\n" + list
        }
        guard let previous else { return list }
        let since = dateText(previous.time)
        let changed = changes(from: previous.dosings, to: current)
        return list + "\n\n" + (changed.isEmpty ? T("dosingLog.noChangesSince", ["date": since])
                                : ([T("dosingLog.changesSince", ["date": since])] + changed).joined(separator: "\n"))
    }

    /// „• A: 60 ml pro Tag“, with several components „• A:“ and one indented line per component.
    static func lines(_ d: CurrentDosing) -> [String] {
        if d.parts.count <= 1 { return ["• \(d.agent): \(d.parts.first.map(part) ?? "–")"] }
        return ["• \(d.agent):"] + d.parts.map { "    \($0.name.isEmpty ? d.agent : $0.name): \(part($0))" }
    }

    /// Changes from `old` to `new`, one line „• …“ per change (per component for products with several); empty if nothing relevant changed.
    static func changes(from old: [CurrentDosing], to new: [CurrentDosing]) -> [String] {
        // product and form: two forms of one product (e.g. solution and powder) are two entries (code review 28)
        func key(_ d: CurrentDosing) -> String { d.product.map { $0 + "|" + (d.form ?? "") } ?? "free:" + d.agent.trimmingCharacters(in: .whitespaces).lowercased() }
        let before = Dictionary(old.map { (key($0), $0) }, uniquingKeysWith: { a, _ in a })
        let after = Dictionary(new.map { (key($0), $0) }, uniquingKeysWith: { a, _ in a })
        var items: [String] = []
        for d in new {
            guard let o = before[key(d)] else {
                if d.parts.count <= 1 { items.append("• " + T("dosingLog.added", ["name": d.agent, "new": d.parts.first.map(part) ?? "–"])) }
                else { items.append("• " + T("dosingLog.addedProduct", ["name": d.agent]))
                       items += d.parts.map { "    \($0.name): \(part($0))" } }
                continue
            }
            if o.parts.count <= 1 && d.parts.count <= 1 {
                let (a, b) = (o.parts.first, d.parts.first)
                if let a, let b, part(a) != part(b) { items.append("• " + T("dosingLog.changedEntry", ["name": d.agent, "change": change(a, b)])) }
                else if (a == nil) != (b == nil) {
                    items.append("• " + T("dosingLog.changedEntry", ["name": d.agent, "change": "\(a.map(part) ?? "–") → \(b.map(part) ?? "–")"]))
                }
                continue
            }
            // several components: one line per changed, new or removed component
            func pkey(_ p: DosingPart) -> String { p.component ?? p.name.trimmingCharacters(in: .whitespaces).lowercased() }
            let oldParts = Dictionary(o.parts.map { (pkey($0), $0) }, uniquingKeysWith: { a, _ in a })
            let newKeys = Set(d.parts.map(pkey))
            for p in d.parts {
                let name = "\(d.agent), \(p.name)"
                if let q = oldParts[pkey(p)] {
                    if part(q) != part(p) { items.append("• " + T("dosingLog.changedEntry", ["name": name, "change": change(q, p)])) }
                } else {
                    items.append("• " + T("dosingLog.added", ["name": name, "new": part(p)]))
                }
            }
            for q in o.parts where !newKeys.contains(pkey(q)) { items.append("• " + T("dosingLog.removed", ["name": "\(d.agent), \(q.name)"])) }
        }
        for o in old where after[key(o)] == nil { items.append("• " + T("dosingLog.removed", ["name": o.agent])) }
        return items
    }

    /// „40 → 66,1 ml pro Tag“ when unit and rhythm stay, otherwise both texts in full.
    static func change(_ a: DosingPart, _ b: DosingPart) -> String {
        if let x = a.amount, let y = b.amount, DosingUnitWord.normalized(a.unit) == DosingUnitWord.normalized(b.unit), a.rhythm == b.rhythm {
            let u = unitName(b.unit)
            return "\(number(x)) → \(number(y))" + (u.isEmpty ? "" : " " + u) + " " + rhythm(b.rhythm)
        }
        return "\(part(a)) → \(part(b))"
    }

    /// „60 ml pro Tag“, „bei Bedarf“.
    static func part(_ p: DosingPart) -> String {
        let amount = p.amount.map { a in
            let u = unitName(p.unit)
            return number(a) + (u.isEmpty ? "" : " " + u)
        }
        return [amount, rhythm(p.rhythm)].compactMap { $0 }.joined(separator: " ")
    }

    static func rhythm(_ r: String) -> String {
        T(r == "week" ? "dosingLog.rhythmWeek" : "dosingLog.rhythmDay")
    }

    /// 0, 1 or 2 decimals as needed.
    static func number(_ a: Double) -> String {
        NumberFormat.de(a, a.rounded() == a ? 0 : (a * 10).rounded() == a * 10 ? 1 : 2)
    }

    /// Units stored as an ID in the language of the request; ml, g and free text unchanged.
    static func unitName(_ u: String) -> String {
        ["drops": "dosingLog.unitDrops", "scoops": "dosingLog.unitScoops", "capsules": "dosingLog.unitCapsules"][DosingUnitWord.normalized(u)].map { T($0) } ?? u
    }

    /// Date in the region format of the request (e.g. 27.11.2026, 11/27/2026).
    static func dateText(_ t: Double) -> String {
        Date(timeIntervalSince1970: t).formatted(.dateTime.day(.twoDigits).month(.twoDigits).year().locale(NumberFormat.locale))
    }

    /// Whether a block of a note is the list of one-off doses (heading „Einmaldosierung:“ in any language).
    static func isOnceBlock(_ block: Substring) -> Bool {
        guard let t = serverTexts["dosingLog.once"] else { return false }
        return [t.de, t.it, t.en].contains { block.hasPrefix($0) }
    }

    /// `note` with a one-off dose: the line goes under the heading „Einmaldosierung:“ of the note, otherwise a new block of
    /// that kind is added at the end. Blocks are separated by an empty line.
    static func adding(onceLine line: String, to note: String) -> String {
        var blocks = note.split(separator: "\n\n", omittingEmptySubsequences: false).map(String.init)
        if let i = blocks.lastIndex(where: { isOnceBlock(Substring($0)) }) {
            blocks[i] += "\n" + line
        } else {
            blocks.append(T("dosingLog.once") + "\n" + line)
        }
        return blocks.filter { !$0.isEmpty }.joined(separator: "\n\n")
    }
}

extension Store {
    /// Records the ongoing dosing of `tank` as a note (`source = "dosing"`) with the changes since the last such note.
    func recordDosingNote(tank: Int, dosings: [CurrentDosing], adjustedFrom: [CurrentDosing]? = nil,
                          now: Double = Date().timeIntervalSince1970) throws -> MeasurementRecord {
        // a snapshot of an older form only loses the comparison of one note, so it may be read as empty
        var snapshots = ((try? readSetting("dosingSnapshots", as: [String: DosingLog.Snapshot].self)) ?? nil) ?? [:]
        let text = DosingLog.note(current: dosings, previous: snapshots[String(tank)], adjustedFrom: adjustedFrom)
        let saved: MeasurementRecord
        if var last = try recentDosingNote(tank: tank, now: now), let id = last.id,
           let updated = try updateMeasurement(id: id, { last.note = [last.note ?? "", text].filter { !$0.isEmpty }.joined(separator: "\n\n"); return last }()) {
            saved = updated   // after one-off doses or another dosing note shortly before: one note (since 2026-12-04)
        } else {
            var m = MeasurementRecord(time: now)
            m.tankId = tank
            m.source = "dosing"
            m.note = text
            saved = try createMeasurement(m)
        }
        snapshots[String(tank)] = DosingLog.Snapshot(time: now, dosings: dosings)
        try saveSetting("dosingSnapshots", snapshots)
        return saved
    }

    /// The newest dosing note of `tank` (one-off doses or ongoing dosing) within `DosingLog.mergeSeconds` before `now`.
    private func recentDosingNote(tank: Int, now: Double) throws -> MeasurementRecord? {
        try measurements(tank: tank, since: now - DosingLog.mergeSeconds)
            .filter { $0.source == "dosing" && !$0.hasValues && $0.time <= now }
            .max { $0.time < $1.time }
    }

    /// One-off dose from the dosing calculator (since 2026-11-28): a line „• …“ under „Einmaldosierung:“. Within
    /// `DosingLog.mergeSeconds` of the last dosing note of the tank the line goes into that note instead of a new one.
    func recordOnceDose(tank: Int, entry: String, now: Double = Date().timeIntervalSince1970) throws -> MeasurementRecord {
        let line = "• " + entry.trimmingCharacters(in: .whitespacesAndNewlines)
        if var last = try recentDosingNote(tank: tank, now: now), let id = last.id {
            last.note = DosingLog.adding(onceLine: line, to: last.note ?? "")
            if let updated = try updateMeasurement(id: id, last) { return updated }
        }
        var m = MeasurementRecord(time: now)
        m.tankId = tank
        m.source = "dosing"
        m.note = T("dosingLog.once") + "\n" + line
        return try createMeasurement(m)
    }
}
