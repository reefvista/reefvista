import Foundation
@testable import ReefCore

/// The dosing catalog shipped with the server (`Server/Data/dosing-profiles.json`). All-For-Reef and Bio-Magnesium live there since
/// 2026-12-02; the calculator tests take them through the same path as the apps (`AgentSelection`), with the manufacturer's values.
enum TestCatalog {
    static let profiles: [DosingProfile] = {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Server/Data/dosing-profiles.json")
        return (try? JSONDecoder().decode([DosingProfile].self, from: Data(contentsOf: file))) ?? []
    }()

    static func profile(_ id: String) -> DosingProfile? { profiles.first { $0.id == id } }

    static func product(_ id: String, _ p: Parameter, settings: AgentSettings = AgentSettings()) -> Product {
        AgentSelection.dosingProduct(id: id, parameter: p, settings: settings, profile: profile(id))?.dosingProduct
            ?? Product(id: id, name: "missing", unit: .ml, effect: Effect())
    }
}

extension Products {
    static var allForReefSolution: Product { TestCatalog.product("afrSolution", .kh) }
    static var allForReefPowder: Product { TestCatalog.product("afrPowder", .kh) }
    static var bioMagnesiumSolution: Product { TestCatalog.product("bioMgSolution", .magnesium) }
    static func bioMagnesiumPowder() -> Product { TestCatalog.product("bioMgPowder", .magnesium) }
}
