import Foundation

/// Units shown to the user (since 2026-12-04): metric or US imperial, chosen per device. Calculations, stored data, the API
/// and the MCP server always stay metric; only texts that name a volume of water use the chosen unit (`volumeText`).
/// The server sets it per request from the header `X-Units` (`LanguageMiddleware`), the Mac app sets `standard`.
public enum UnitSystem: String, CaseIterable, Sendable {
    case metric, imperial

    /// Units set for a task (server request); `nil` = `standard`.
    @TaskLocal public static var overridden: UnitSystem?
    /// Units outside a server request (Mac app: setting of this Mac).
    nonisolated(unsafe) public static var standard: UnitSystem = .metric
    /// Currently valid units.
    public static var current: UnitSystem { overridden ?? standard }

    /// Litres per US gallon: 231 cubic inches, exact by definition (NIST Handbook 44, Appendix C).
    public static let litersPerGallon = 3.785411784

    /// A volume of water given in litres, as text in the current units: „80 l“ or „21,1 gal“ (gallons with at least one
    /// decimal, since a gallon is almost four litres).
    public static func volumeText(_ liters: Double, decimals: Int = 0) -> String {
        switch current {
        case .metric: "\(NumberFormat.de(liters, decimals)) l"
        case .imperial: "\(NumberFormat.de(liters / litersPerGallon, max(decimals, 1))) gal"
        }
    }
}
