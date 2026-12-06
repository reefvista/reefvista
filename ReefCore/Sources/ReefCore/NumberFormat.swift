import Foundation

/// Number formatting in the region format of the device (since 2026-12-05), otherwise of the current language
/// (`Language.current`; German: comma as decimal separator, period as thousands separator).
public enum NumberFormat {
    /// Region format of a server request: the client's own (header `X-Locale`, e.g. „de-CH“, „en-US“).
    @TaskLocal public static var overriddenLocale: Locale?
    /// Region format outside a server request (Mac app: the system settings, `Locale.autoupdatingCurrent`).
    nonisolated(unsafe) public static var standardLocale: Locale?
    /// Format for numbers and numeric dates: the device's region, else the language's (German/Italian: 1.234,5; English: 1,234.5).
    /// Always with Latin digits (code review 2026-12-06): an Arabic, Persian or Bengali region would otherwise give „١٢٫٥“, which neither
    /// `read` nor the apps can parse back.
    public static var locale: Locale { latinDigits(overriddenLocale ?? standardLocale ?? Language.current.locale) }
    static func latinDigits(_ l: Locale) -> Locale {
        guard l.numberingSystem.identifier != "latn" else { return l }
        var c = Locale.Components(locale: l)
        c.numberingSystem = "latn"
        return Locale(components: c)
    }
    /// The decimal separator of `locale` is a comma (German, Italian, French …); otherwise a point (English, Swiss German …).
    public static var decimalComma: Bool { (locale.decimalSeparator ?? ",") == "," }

    /// Locale from a client's header („de-CH“, „en_US“); `nil` for anything that is not a plain identifier.
    public static func locale(header: String?) -> Locale? {
        // language, subtags (also extension singletons such as „-u-nu-latn“) and ICU keywords such as „@rg=chzzzz“ or
        // „@numbers=latn“, which macOS adds for a region with other settings than its language (code review 2026-12-06)
        guard let h = header?.trimmingCharacters(in: .whitespaces), (2...80).contains(h.count),
              h.range(of: #"^[A-Za-z]{2,3}([_-][A-Za-z0-9]{1,8})*(@[A-Za-z]+=[A-Za-z0-9-]+(;[A-Za-z]+=[A-Za-z0-9-]+)*)?$"#,
                      options: .regularExpression) != nil else { return nil }
        return Locale(identifier: h)
    }

    /// `x` with exactly `decimals` decimal places, e.g. `de(1234.5, 1)` → "1.234,5".
    public static func de(_ x: Double, _ decimals: Int) -> String {
        guard x.isFinite else { return "–" }
        return x.formatted(.number.precision(.fractionLength(decimals)).locale(locale))
    }

    /// Value with unit, e.g. "9,3 °dKH".
    public static func de(_ x: Double, _ decimals: Int, _ unit: String) -> String {
        "\(de(x, decimals)) \(unit)"
    }

    /// Reads a number written in German or English ("1.234,5", "1234.5", "9,3").
    public static func read(_ text: String) -> Double? {
        var t = text.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return nil }
        if t.contains(",") {
            t = t.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
        }
        return Double(t)
    }
}
