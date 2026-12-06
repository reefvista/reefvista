import Foundation
import Testing

/// Where the shipped catalogs come from (`Server/Data`): every entry names a manufacturer source and its date, and no
/// catalog carries traces of another app's data. Contributions must come from the manufacturer, never from the database
/// or export of another program.
@Suite("Catalog origin")
struct CatalogOriginTests {
    /// Names, keys and database columns of other programs. A catalog that contains one of them was most likely copied from
    /// that program. Compared case-insensitively against the whole file, translations included. Extend the list when another
    /// program comes up.
    static let foreignMarkers = [
        "aquacalculator", "acalc", "thallos",   // AquaCalculator (thallos): name, transfer keys „acalc-…“, maker
        "z_pk", "zgprol", "zsalz", "zballing",  // Core Data columns of the AquaCalculator database
    ]

    static func file(_ name: String) throws -> (text: String, entries: [[String: Any]]) {
        let url = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Data/\(name)")
        let data = try Data(contentsOf: url)
        let entries = try #require(try JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        return (String(decoding: data, as: UTF8.self), entries)
    }

    /// A source is a web link, or the printed label or leaflet of the package.
    static func isSource(_ value: Any?) -> Bool {
        guard let s = (value as? String)?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return false }
        return s.contains("https://") || s.contains("http://") || s.hasPrefix("Etikett") || s.hasPrefix("Beipackzettel")
    }

    /// A date as ISO yyyy-MM-dd, not in the future.
    static func isDate(_ value: Any?) -> Bool {
        guard let s = value as? String, s.wholeMatch(of: /\d{4}-\d{2}-\d{2}/) != nil else { return false }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        guard let date = f.date(from: s) else { return false }
        return date <= Date()
    }

    @Test(arguments: ["salts.json", "dosing-profiles.json", "additives.json", "test-instructions.json"])
    func noTracesOfOtherPrograms(_ name: String) throws {
        let text = try Self.file(name).text.lowercased()
        for marker in Self.foreignMarkers { #expect(!text.contains(marker), "\(name) contains „\(marker)“") }
    }

    @Test func saltsNameSourceAndDate() throws {
        for e in try Self.file("salts.json").entries {
            let id = e["id"] as? String ?? "?"
            let m = e["manufacturer"] as? [String: Any]
            #expect(Self.isSource(m?["source"]), "salt \(id): manufacturer source missing")
            #expect(Self.isDate(m?["date"]), "salt \(id): manufacturer date missing or invalid")
        }
    }

    @Test func dosingSystemsNameSourceAndDate() throws {
        for e in try Self.file("dosing-profiles.json").entries {
            let id = e["id"] as? String ?? "?"
            #expect(Self.isSource(e["source"]), "dosing system \(id): source missing")
            #expect(Self.isDate(e["sourceDate"]), "dosing system \(id): sourceDate missing or invalid")
        }
    }

    /// Values measured by users instead of stated by the manufacturer (rule of 2026-12-06): only fields the apps can mark, present in the
    /// solution, and the entry's source links the GitHub issue with the measurements – or the solution's statement names a measurement
    /// of the maintainer with its date (the repository owner needs no three confirming users).
    @Test func userMeasuredValuesAreMarkedAndLinked() throws {
        let markable: Set<String> = ["powderGramsPerUnit"]   // shown as measured by users (`DosingComponentInfo.scoopGramsByUsers`)
        for e in try Self.file("dosing-profiles.json").entries {
            let id = e["id"] as? String ?? "?"
            for sol in e["solutions"] as? [[String: Any]] ?? [] {
                guard let fields = sol["userMeasured"] as? [String] else { continue }
                for f in fields {
                    #expect(markable.contains(f), "dosing system \(id): „\(f)“ measured by users cannot be marked in the apps")
                    #expect(sol[f] != nil, "dosing system \(id): „\(f)“ listed as measured by users but missing")
                }
                let source = e["source"] as? String ?? "", statement = sol["statement"] as? String ?? ""
                let issue = source.contains("github.com/") && source.contains("/issues/")
                let maintainer = statement.range(of: #"measured by the maintainer \(\d{4}-\d{2}-\d{2}\)"#, options: .regularExpression) != nil
                #expect(issue || maintainer,
                        "dosing system \(id): values measured by users need the GitHub issue with the measurements as source, or a dated measurement of the maintainer")
            }
        }
    }

    /// Pure chemicals have no manufacturer: their effect is derived from the formula (`composition`) and says so.
    @Test func additivesNameSourceAndDate() throws {
        for e in try Self.file("additives.json").entries {
            let id = e["id"] as? String ?? "?"
            #expect(Self.isDate(e["sourceDate"]), "additive \(id): sourceDate missing or invalid")
            if e["manufacturer"] as? String == "Chemikalie" {
                #expect((e["composition"] as? String)?.isEmpty == false, "chemical \(id): composition missing")
                #expect((e["remark"] as? String)?.hasPrefix("Abgeleitet") == true, "chemical \(id): derivation missing")
            } else {
                #expect(Self.isSource(e["source"]), "additive \(id): source missing")
            }
        }
    }

    @Test func testInstructionsNameSource() throws {
        for e in try Self.file("test-instructions.json").entries {
            #expect(Self.isSource(e["source"]), "test \(e["id"] as? String ?? "?"): source missing")
        }
    }
}
