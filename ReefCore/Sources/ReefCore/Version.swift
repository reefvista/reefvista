/// Version of ReefVista, the same for server, web app, Mac app, Linux client and Home Assistant add-on. Calendar versioning
/// year.month.patch (since 2026.12.0, before 0.x): 2026.12.0 is the first release of December 2026, 2026.12.1 a fix to it.
/// A release is the git tag `v<version>` (pre-releases `v<version>-beta.N`), see `.github/workflows/release.yml`.
/// The Mac app takes its version from `Config/ReefVista.xcconfig` (`MARKETING_VERSION`); the test `versionMatchesXcconfig`
/// keeps both equal. Raise both together.
public enum AppVersion {
    public static let version = "2026.12.0"
    /// Stage of a pre-release, the end of the tag `v<version>-<stage>` (`"beta.2"` for `v2026.12.0-beta.2`), `nil` for a release.
    /// The release workflow checks it against the tag. `version` stays plain digits (macOS needs that for the Mac app); the stage only
    /// shows in `label`.
    public static let stage: String? = "beta.10"
    /// Version as shown to people: „2026.12.0 Beta 2“, or just the version for a release.
    public static var label: String { label(version, stage: stage) }
    /// „beta.2“ → „2026.12.0 Beta 2“ (first letter upper case, the dot before the number a space).
    public static func label(_ version: String, stage: String?) -> String {
        guard let s = stage, !s.isEmpty else { return version }
        return "\(version) \(s.prefix(1).uppercased())\(s.dropFirst().replacingOccurrences(of: ".", with: " "))"
    }
    /// Version of the interface between server and apps. Raised when an app needs a newer server (new or changed API);
    /// the Mac app warns when its server reports a lower value.
    public static let apiVersion = 2

    /// Page with the releases (Mac app ZIP, server archives), shown when the server is newer than the Mac app (since 2026-12-02).
    public static let releasesURL = "https://github.com/reefvista/reefvista/releases"
    /// Ko-fi tip page of the project (the page itself is in .github/FUNDING.yml and the READMEs); a button under Settings → Data
    /// and a link in the Mac app's About panel. Only a link: the apps load nothing from Ko-fi.
    public static let supportURL = "https://ko-fi.com/reefvista/tip"
    /// The project's website in the app language (since 2026-12-11): German and Italian pages, English at the root. Only a link.
    public static func websiteURL(_ language: Language) -> String {
        switch language {
        case .de: "https://reefvista.com/de/"
        case .it: "https://reefvista.com/it/"
        case .en: "https://reefvista.com/"
        }
    }
    /// The source code on GitHub (since 2026-12-11), next to the website under Settings → Data.
    public static let repositoryURL = "https://github.com/reefvista/reefvista"

    /// `a` is a later version than `b`, compared number by number („2026.12.1“ > „2026.12.0“, „2027.1.0“ > „2026.12.3“).
    /// Parts that are not numbers count as 0.
    public static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }

    /// Like `isNewer(_:than:)`, with the pre-release stage when the versions are equal (since 2026-12-08): betas of one version
    /// share the number, „2026.12.0 Beta 5“ is later than „2026.12.0 Beta 4“, and the release (`stage` nil) later than every beta.
    /// Stages are ordered alpha < beta < rc, then by their number („beta.10“ > „beta.9“).
    public static func isNewer(_ a: String, stage sa: String?, than b: String, stage sb: String?) -> Bool {
        if a != b { return isNewer(a, than: b) }
        switch (sa, sb) {
        case (nil, nil), (nil, _?): return sb != nil
        case (_?, nil): return false
        case let (x?, y?):
            func parts(_ s: String) -> (Int, Int) {
                let p = s.lowercased().split(separator: ".")
                let rank = ["alpha": 0, "beta": 1, "rc": 2][String(p.first ?? "")] ?? 1
                return (rank, p.count > 1 ? Int(p[1]) ?? 0 : 0)
            }
            let (p, q) = (parts(x), parts(y))
            return p.0 != q.0 ? p.0 > q.0 : p.1 > q.1
        }
    }
}
