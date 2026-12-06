import Foundation
import ReefCore
@testable import ReefServerLib

/// The dosing catalog shipped with the server (`Data/dosing-profiles.json`), loaded as at server start. All-For-Reef and
/// Bio-Magnesium live there since 2026-12-02.
enum ShippedCatalog {
    static let profiles: [DosingProfile] = {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Data/dosing-profiles.json")
        return (try? JSONDecoder().decode([DosingProfile].self, from: Data(contentsOf: file))) ?? []
    }()
}

extension Store {
    /// Adds the shipped dosing catalog, like `reefserver serve` does.
    func addShippedCatalog() throws { _ = try supplementDosingProfiles(ShippedCatalog.profiles) }
}
