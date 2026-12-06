import Foundation
import Hummingbird
import ReefCore

// Import from AquaCalculator inside the apps (since 2026-11-20). The client uploads a copy of the database files
// (aCalc.sqlite with -wal and -shm), gets a preview for the dialog and then applies the chosen parts. AquaCalculator
// keys only exist from here on (internal columns `acalcId`); a new installation has none.

extension AquaCalculatorPreview: ResponseEncodable {}

/// Uploaded copies, one folder per import; removed after the import, on cancel, or after an hour.
public actor ImportSessions {
    static let shared = ImportSessions()
    static let fileNames = ["aCalc.sqlite", "aCalc.sqlite-wal", "aCalc.sqlite-shm"]
    private var started: [String: Date] = [:]
    /// Folder only for the server's user (security review 2026-12-06): on Linux the temporary folder is the shared /tmp, where other
    /// users could otherwise read an uploaded database or put their own folder in its place.
    private let root = FileManager.default.temporaryDirectory.appending(path: "reefvista-import-\(getuid())")
    /// At most this many imports at the same time (each may hold 3 × 200 MB).
    static let maxSessions = 3

    /// Removes sessions older than an hour and folders left over from before a restart; also every 15 minutes while the server
    /// runs (`startCleanup`), not only when the next import starts (code review 46).
    func cleanup() {
        for (id, date) in started where date.timeIntervalSinceNow < -3600 { remove(id) }
        // Folders left over from before a restart of the server
        let fm = FileManager.default
        for url in (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        where started[url.lastPathComponent] == nil
            && ((try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast).timeIntervalSinceNow < -3600 {
            try? fm.removeItem(at: url)
        }
    }

    /// Cleanup now and every 15 minutes (called once by `reefserver serve`).
    public static func startCleanup() {
        Task.detached { while true { await shared.cleanup(); try? await Task.sleep(for: .seconds(900)) } }
    }

    func create() throws -> String {
        cleanup()
        guard started.count < Self.maxSessions else { throw ImportError.busy }
        let fm = FileManager.default
        try fm.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // a folder of the same name that belongs to someone else is not used
        let a = try fm.attributesOfItem(atPath: root.path)
        guard (a[.ownerAccountID] as? NSNumber)?.uint32Value == getuid() else { throw ImportError.busy }
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
        let id = UUID().uuidString.lowercased()
        try fm.createDirectory(at: folder(id), withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        started[id] = Date()
        return id
    }

    func folder(_ id: String) -> URL { root.appending(path: id) }

    /// Path of the uploaded database; the session must exist and the main file must be there.
    func database(_ id: String) throws -> String {
        guard started[id] != nil else { throw ImportError.sessionExpired }
        let path = folder(id).appending(path: "aCalc.sqlite").path
        guard FileManager.default.fileExists(atPath: path) else { throw ImportError.filesMissing }
        return path
    }

    func store(_ id: String, file: String, data: Data) throws {
        guard started[id] != nil else { throw ImportError.sessionExpired }
        try data.write(to: folder(id).appending(path: file), options: .atomic)
    }

    func remove(_ id: String) {
        // Only folders of real sessions (an ID such as „..“ must never reach `removeItem`)
        guard started.removeValue(forKey: id) != nil, UUID(uuidString: id) != nil else { return }
        try? FileManager.default.removeItem(at: folder(id))
    }
}

/// Preview for the import dialog: the AquaCalculator tanks with the suggested ReefVista tank, plus the ReefVista tanks.
struct ImportPreview: Codable, ResponseEncodable {
    enum CodingKeys: String, CodingKey { case tanks, salts, dosingProfiles, outdatedDosingProfiles, reefTanks }
    struct TankEntry: Codable {
        enum CodingKeys: String, CodingKey { case acalcId, name, volume, measurementCount, icpCount, first, last, suggestedTankId }
        var acalcId: Int
        var name: String
        var volume: Double?
        var measurementCount: Int
        var icpCount: Int
        var first: Double?
        var last: Double?
        /// ReefVista tank the measurements would go to (linked earlier, same name, or the unused tank of a new
        /// installation); `nil` = new tank.
        var suggestedTankId: Int?
    }
    var tanks: [TankEntry]
    var salts: Int
    var dosingProfiles: Int
    var outdatedDosingProfiles: Int
    var reefTanks: [Tank]
}

/// What the user chose in the dialog.
struct ImportOptions: Decodable {
    enum CodingKeys: String, CodingKey { case tanks, measurements, icp, convertCaMg, salts, dosingProfiles, outdatedDosingProfiles }
    struct TankChoice: Decodable {
        enum CodingKeys: String, CodingKey { case acalcId, tankId }
        var acalcId: Int
        /// ReefVista tank; `nil` = create a new tank with the AquaCalculator name and volume.
        var tankId: Int?
    }
    var tanks: [TankChoice]
    var measurements: Bool
    var icp: Bool
    /// Calcium and magnesium of the measurements from Salifert ppm to mg/l (× 1,023); ICP values stay.
    var convertCaMg: Bool
    var salts: Bool
    var dosingProfiles: Bool
    /// Also the profiles AquaCalculator marks as outdated; missing = no (they describe products with an old formula).
    var outdatedDosingProfiles: Bool?
}

struct ImportResult: Codable, ResponseEncodable {
    enum CodingKeys: String, CodingKey { case tanks, salts, dosingProfiles }
    struct TankEntry: Codable {
        enum CodingKeys: String, CodingKey { case acalcId, tankId, tankName, newMeasurements, skippedMeasurements, icp }
        var acalcId: Int
        var tankId: Int
        var tankName: String
        var newMeasurements: Int
        var skippedMeasurements: Int
        var icp: Int
    }
    var tanks: [TankEntry]
    var salts: Int
    var dosingProfiles: Int
}

enum ImportAPI {
    static func add(to api: RouterGroup<ReefRequestContext>, store: Store) {
        let sessions = ImportSessions.shared

        api.post("import/aquacalculator") { _, _ -> Response in
            let id = try await sessions.create()
            return Response(status: .created, headers: [.contentType: "application/json"],
                            body: .init(byteBuffer: ByteBuffer(string: #"{"id":"\#(id)"}"#)))
        }
        // One file per request, raw body (up to 200 MB; the database of an AquaCalculator user is usually a few MB)
        api.put("import/aquacalculator/:id/:file") { req, ctx -> HTTPResponse.Status in
            let id = try ctx.parameters.require("id"), file = try ctx.parameters.require("file")
            guard ImportSessions.fileNames.contains(file) else { throw HTTPError(.badRequest, message: T("import.wrongFile")) }
            do {
                let body = try await req.body.collect(upTo: 200 * 1024 * 1024)
                try await sessions.store(id, file: file, data: Data(buffer: body))
            } catch {
                // a failed upload ends the import: the apps start a new one, and abandoned sessions would block it (`maxSessions`)
                await sessions.remove(id)
                if let e = error as? ImportError { throw httpError(e) }
                throw error
            }
            return .noContent
        }
        api.get("import/aquacalculator/:id") { _, ctx -> ImportPreview in
            let id = try ctx.parameters.require("id")
            do {
                let p = try AquaCalculator.preview(duplicate: try await sessions.database(id))
                var entries: [ImportPreview.TankEntry] = []
                var used = Set<Int>()
                for t in p.tanks {
                    // Each ReefVista tank is suggested only once (the unused tank of a new installation goes to the first one)
                    var suggestion = try await store.suggestedImportTank(acalcId: t.acalcId, name: t.name)
                    if let x = suggestion, used.contains(x) { suggestion = nil }
                    if let x = suggestion { used.insert(x) }
                    entries.append(.init(acalcId: t.acalcId, name: t.name, volume: t.volume, measurementCount: t.measurementCount,
                                         icpCount: t.icpCount, first: t.first, last: t.last, suggestedTankId: suggestion))
                }
                return ImportPreview(tanks: entries, salts: p.salts, dosingProfiles: p.dosingProfiles,
                                     outdatedDosingProfiles: p.outdatedDosingProfiles, reefTanks: try await store.tanks())
            } catch {
                await sessions.remove(id)   // not an AquaCalculator database (or unreadable): nothing more to do with these files
                if let e = error as? ImportError { throw httpError(e) }
                throw error
            }
        }
        api.post("import/aquacalculator/:id") { req, ctx -> ImportResult in
            let id = try ctx.parameters.require("id")
            let o = try await req.decode(as: ImportOptions.self, context: ctx)
            do {
                let path = try await sessions.database(id)
                var result = ImportResult(tanks: [], salts: 0, dosingProfiles: 0)
                var catalogsDone = !(o.salts || o.dosingProfiles)
                var seen = Set<Int>()   // each AquaCalculator tank once: a repeated entry would read the file again and add a tank
                for choice in o.tanks where (o.measurements || o.icp) && seen.insert(choice.acalcId).inserted {
                    var seed = try AquaCalculator.read(duplicate: path, tank: choice.acalcId)
                    prepare(&seed, o, withCatalogs: !catalogsDone)
                    let tank: Int
                    if let chosen = choice.tankId {
                        // a tank deleted meanwhile would hold measurements nobody sees (code review 26)
                        guard try await store.tankExists(chosen) else { throw HTTPError(.conflict, message: T("tank.gone")) }
                        tank = chosen
                    }
                    else { tank = try await store.createImportTank(name: seed.tankName, volume: seed.tankVolume, acalcId: choice.acalcId) }
                    let r = try await store.applySeed(seed, intoTank: tank, updateExisting: false)
                    catalogsDone = true
                    result.salts += r.salts
                    result.dosingProfiles += r.dosingProfiles
                    let name = try await store.tanks().first { $0.id == tank }?.name ?? seed.tankName
                    result.tanks.append(.init(acalcId: choice.acalcId, tankId: tank, tankName: name, newMeasurements: r.newMeasurements,
                                              skippedMeasurements: r.measurementsSkipped, icp: r.icp))
                }
                if !catalogsDone {
                    var seed = try AquaCalculator.read(duplicate: path, tank: nil)
                    prepare(&seed, o, withCatalogs: true)
                    let r = try await store.applySeed(seed, updateExisting: false)
                    result.salts += r.salts
                    result.dosingProfiles += r.dosingProfiles
                }
                await sessions.remove(id)
                return result
            } catch let e as ImportError { throw httpError(e) }
        }
        api.delete("import/aquacalculator/:id") { _, ctx -> HTTPResponse.Status in
            await sessions.remove(try ctx.parameters.require("id"))
            return .noContent
        }
    }

    /// Applies the dialog's choices to a seed read from AquaCalculator.
    static func prepare(_ seed: inout Seed, _ o: ImportOptions, withCatalogs: Bool) {
        // Rows that are ICP analyses in AquaCalculator keep the lab values (determined before `icp` may be emptied)
        let icpRows = Set((seed.icp ?? []).compactMap { Store.acalcNumber($0.id, prefix: "acalc-") })
        if !o.measurements { seed.measurements = [] }
        if !o.icp { seed.icp = [] }
        if o.convertCaMg {
            let f = AquaCalculator.salifertPpmToMgPerLiter
            for i in seed.measurements.indices where !icpRows.contains(seed.measurements[i].acalcId ?? -1) {
                seed.measurements[i].calcium = seed.measurements[i].calcium.map { ($0 * f).rounded() }
                seed.measurements[i].magnesium = seed.measurements[i].magnesium.map { ($0 * f).rounded() }
            }
        }
        if !(withCatalogs && o.salts) { seed.salts = [] }
        if !(withCatalogs && o.dosingProfiles) { seed.dosingProfiles = nil }
        else if o.outdatedDosingProfiles != true { seed.dosingProfiles?.removeAll(where: \.deprecated) }
    }

    static func httpError(_ e: ImportError) -> HTTPError {
        switch e {
        case .notAquaCalculator: HTTPError(.badRequest, message: T("import.notAquaCalculator"))
        case .tankNotFound: HTTPError(.badRequest, message: T("import.tankNotFound"))
        case .filesMissing: HTTPError(.badRequest, message: T("import.filesMissing"))
        case .sessionExpired: HTTPError(.notFound, message: T("import.sessionExpired"))
        case .busy: HTTPError(.serviceUnavailable, message: T("import.busy"))
        }
    }
}

extension Store {
    /// ReefVista tank for an AquaCalculator tank: linked earlier, same name, or the unused tank of a new installation;
    /// `nil` = a new tank would be created.
    public func suggestedImportTank(acalcId: Int, name: String) throws -> Int? {
        if let id = try db.query("SELECT id FROM tank WHERE acalcTankId = ?", [.integer(Int64(acalcId))]).first?["id"]?.int { return id }
        if let id = try db.query("SELECT id FROM tank WHERE name = ? COLLATE NOCASE", [.text(name)]).first?["id"]?.int { return id }
        let all = try tanks()
        if all.count == 1, let only = all.first, only.measurementCount == 0, only.icpCount == 0,
           try db.query("SELECT acalcTankId FROM tank WHERE id = ?", [.integer(Int64(only.id))]).first?["acalcTankId"]?.int == nil {
            return only.id
        }
        return nil
    }

    /// New tank for an imported AquaCalculator tank (name and volume from there, the rest like the current tank).
    public func createImportTank(name: String, volume: Double?, acalcId: Int) throws -> Int {
        var e = AppSettings.newTank(name: name.isEmpty ? T("tank.defaultName") : name, volume: volume ?? 100, template: try settings())
        e.tankName = name.isEmpty ? T("tank.defaultName") : name
        let free = try db.query("SELECT id FROM tank WHERE acalcTankId = ?", [.integer(Int64(acalcId))]).first == nil
        return try createTank(e, acalcTankId: free ? acalcId : nil)
    }
}
