import Foundation
import ReefCore

/// Last complete state from the server so that the app shows and calculates something even without a connection.
/// Only a cache: the database on the server remains authoritative.
nonisolated struct Snapshot: Codable, Sendable {
    // `additives` was missing here, so the offline cache had no additives (code review 22)
    enum CodingKeys: String, CodingKey { case time, overview, measurements, agent, salts, testInstructions, icp, icpElements, settings, dosingProfiles, additionalParameters, additives }
    /// Time of loading (Unix time).
    var time: Double
    var overview: Overview
    var measurements: [MeasurementRecord]
    var agent: [AgentInfo]
    var salts: [SaltProfile]
    var testInstructions: [TestInstruction]
    var icp: [ICPAnalysis]
    var icpElements: [ICPElement]
    var settings: FullSettings
    var dosingProfiles: [DosingProfile]
    /// Catalog of further values (including switched-off ones), for names in the water tests; missing in older states.
    var additionalParameters: [AdditionalParameter]? = nil
    /// Additives catalog (since 2026-11-28); missing in older states and from older servers.
    var additives: [Additive]? = nil
}

/// Files in the app's container (`~/Library/Containers/…/Application Support/ReefVista`).
enum Cache {
    private static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appending(path: "ReefVista")
    }
    /// One state per tank (`state-<id>.json`); `state.json` is the state from before there were several tanks.
    private static func snapshotFile(_ tank: Int?) -> URL { folder.appending(path: tank.map { "state-\($0).json" } ?? "state.json") }
    private static var queueFile: URL { folder.appending(path: "queue.json") }

    private static func writeFile<T: Encodable>(_ value: T, to url: URL) {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try JSONEncoder().encode(value).write(to: url, options: .atomic)
        } catch {
            print("Cache not written: \(error)")
        }
    }

    static func persist(_ s: Snapshot) { writeFile(s, to: snapshotFile(s.overview.tankId)) }
    static func load(tank: Int?) -> Snapshot? {
        for url in [snapshotFile(tank), snapshotFile(nil)] {
            if let d = try? Data(contentsOf: url), let s = try? JSONDecoder().decode(Snapshot.self, from: d),
               tank == nil || s.overview.tankId == nil || s.overview.tankId == tank { return s }
        }
        return nil
    }

    /// New measurements taken offline that still have to go to the server.
    static func persistQueue(_ list: [MeasurementRecord]) { writeFile(list, to: queueFile) }
    static func loadQueue() -> [MeasurementRecord] {
        guard let d = try? Data(contentsOf: queueFile) else { return [] }
        if let q = try? JSONDecoder().decode([MeasurementRecord].self, from: d) { return q }
        // unreadable: kept next to it instead of being overwritten by the next queued measurement (code review 27)
        let aside = queueFile.deletingLastPathComponent().appending(path: "queue-unreadable-\(Int(Date().timeIntervalSince1970)).json")
        try? FileManager.default.moveItem(at: queueFile, to: aside)
        return []
    }
}
