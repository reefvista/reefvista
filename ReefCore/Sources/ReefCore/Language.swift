import Foundation

/// Language of the output (messages, names, number format). Texts are looked up by short IDs (`area.name`) in
/// dictionaries with German, Italian and English (`Texts.swift`; Italian and English not checked by native speakers).
/// A missing translation falls back to English, an unknown ID shows the ID itself.
///
/// The server sets the language per request (`Language.$overridden.withValue(…)`), the Mac app sets
/// `Language.standard` for its local calculations.
public enum Language: String, CaseIterable, Codable, Sendable, Identifiable {
    case de, it, en

    public var id: String { rawValue }

    /// Name of the language in itself (for switchers).
    public var nativeName: String {
        switch self {
        case .de: "Deutsch"
        case .it: "Italiano"
        case .en: "English"
        }
    }

    /// Number and date format. English with British conventions (day.month, metric).
    public var locale: Locale {
        switch self {
        case .de: Locale(identifier: "de_DE")
        case .it: Locale(identifier: "it_IT")
        case .en: Locale(identifier: "en_GB")
        }
    }

    /// Language set for a task (server request); `nil` = `standard`.
    @TaskLocal public static var overridden: Language?
    /// Language outside a server request (Mac app: user setting).
    nonisolated(unsafe) public static var standard: Language = .de
    /// Currently valid language.
    public static var current: Language { overridden ?? standard }

    /// First matching language from a list of identifiers („it-IT“, „en“, Accept-Language „it-IT,it;q=0.9,de;q=0.8“).
    /// Unknown or empty: German.
    public static func detect(_ codes: [String]) -> Language {
        for k in codes {
            let short = k.split(separator: ";").first.map { String($0) }?.trimmingCharacters(in: .whitespaces).lowercased() ?? ""
            if let s = Language(rawValue: String(short.prefix(2))) { return s }
        }
        return .de
    }

    /// From an Accept-Language header.
    public static func detect(acceptLanguage: String?) -> Language {
        detect((acceptLanguage ?? "").split(separator: ",").map(String.init))
    }
}

/// Text with ID `id` from the ReefCore dictionary (`kernelTexts`) in the current language, placeholders `{name}`
/// replaced by `values` (already formatted, e.g. `["days": "\(days)", "max": NumberFormat.de(max, 1)]`).
public func T(_ id: String, _ values: [String: String] = [:]) -> String {
    localizedText(id, values, in: kernelTexts)
}

/// Text with ID `id` from `table` in `Language.current`. An empty translation falls back to English, an empty English
/// text or an unknown ID gives the ID. Placeholders `{name}` are replaced in one pass (values are not searched again);
/// placeholders without a value stay as they are. Used by the server for its own dictionary.
public func localizedText(_ id: String, _ values: [String: String],
                          in table: [String: (de: String, it: String, en: String)]) -> String {
    guard let entry = table[id] else { return id }
    let text = switch Language.current {
    case .de: entry.de
    case .it: entry.it
    case .en: entry.en
    }
    let chosen = !text.isEmpty ? text : !entry.en.isEmpty ? entry.en : id
    return values.isEmpty ? chosen : fillPlaceholders(chosen, values)
}

/// Replaces `{name}` by `values[name]`; unknown names and lone braces stay unchanged.
func fillPlaceholders(_ text: String, _ values: [String: String]) -> String {
    var result = ""
    var rest = text[...]
    while let open = rest.firstIndex(of: "{") {
        result += rest[..<open]
        let afterOpen = rest[rest.index(after: open)...]
        if let close = afterOpen.firstIndex(of: "}"), let value = values[String(afterOpen[..<close])] {
            result += value
            rest = afterOpen[afterOpen.index(after: close)...]
        } else {
            result += "{"
            rest = afterOpen
        }
    }
    result += rest
    return result
}
