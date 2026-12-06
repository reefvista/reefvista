import Foundation

/// Longest names a user can type (since 2026-12-05). The web app and the Mac app limit their fields to these lengths; the server
/// cuts anything longer (imports, other clients), so a long name never takes over a page, a button or a picker. Each limit lies
/// above the longest name in the shipped catalogs (2026-12-05: salt 48, test instruction 63, additive 62, dosing system 81,
/// solution 46, manufacturer 19 characters). The web app repeats the numbers as `maxlength` (`app.js`, search for `TextLimit`).
public enum TextLimit {
    /// Tank and tank part.
    public static let tankName = 40
    /// Manufacturer of a test instruction or an own additive.
    public static let manufacturer = 40
    /// Salt profile.
    public static let saltName = 60
    /// Test instruction, own additive.
    public static let name = 80
    /// Product of an ongoing dosing and its components (catalog names up to 81 characters, plus the form; a free product with one
    /// component gives it its own name).
    public static let productName = 100

    /// `text` without surrounding white space, cut to `limit` characters.
    public static func cut(_ text: String, _ limit: Int) -> String {
        String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(limit))
    }
}
