import Foundation
import Hummingbird
import ReefCore

// First-time setup of a new installation (since 2026-11-21): a new server has no user and no addresses. The web app and the
// Mac app ask for them on first use: user name and password (for signing in through the internet address), the address on the
// home network and, optionally, the internet address. Allowed only once (as long as there is no user) and only on the home
// network, never through the reverse proxy. The addresses can be changed later in the settings.

/// Addresses of the server as the apps should use them (setting `serverAddresses`); full URLs, `nil` = not set.
public struct ServerAddresses: Codable, Sendable, Equatable {
    enum CodingKeys: String, CodingKey { case homeAddress, internetAddress }
    public var homeAddress: String?
    public var internetAddress: String?

    /// „192.168.1.10:8585“ → „http://192.168.1.10:8585“, „reef.example.com“ → „https://reef.example.com“; empty → `nil`.
    static func normalized(_ text: String?, scheme: String) -> String? {
        var t = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        while t.hasSuffix("/") { t.removeLast() }
        guard !t.isEmpty else { return nil }
        if !t.contains("://") { t = "\(scheme)://\(t)" }
        return t
    }

    /// Valid as http(s) address with a host, or empty.
    var valid: Bool {
        [homeAddress, internetAddress].allSatisfy { a in
            a.map { URL(string: $0).map { ($0.scheme == "http" || $0.scheme == "https") && $0.host() != nil } ?? false } ?? true
        }
    }
}

struct SetupState: Codable, ResponseEncodable {
    enum CodingKeys: String, CodingKey { case needsSetup, fromHomeNetwork, homeAddress, internetAddress, version }
    /// No user yet: the apps show the first-time setup.
    var needsSetup: Bool
    /// The request comes directly from a private network, not through the proxy: the setup is possible, the addresses are shown.
    var fromHomeNetwork: Bool = true
    var homeAddress: String?
    var internetAddress: String?
    var version: String
}

struct SetupRequest: Decodable {
    enum CodingKeys: String, CodingKey { case user, passwordText = "password", homeAddress, internetAddress, updateCheck, usageStats }
    var user: String
    var passwordText: String
    var homeAddress: String?
    var internetAddress: String?
    /// The voluntary check for new versions, asked once at the setup (since 2026-12-08; off if missing)
    var updateCheck: Bool?
    /// The voluntary anonymous usage statistics, asked once at the setup (since 2026-12-09; nil = not asked, stays off)
    var usageStats: Bool?
}

struct AddressesRequest: Decodable {
    enum CodingKeys: String, CodingKey { case homeAddress, internetAddress }
    var homeAddress: String?
    var internetAddress: String?
}

extension Store {
    /// `host` is the host of a stored server address (home or internet address).
    func isServerHost(_ host: String) throws -> Bool {
        let a = try serverAddresses()
        return [a.homeAddress, a.internetAddress].compactMap { $0.flatMap { URL(string: $0)?.host?.lowercased() } }.contains(host)
    }

    public func serverAddresses() throws -> ServerAddresses {
        guard let t = try db.query("SELECT value FROM setting WHERE key = 'serverAddresses'").first?["value"]?.string else { return ServerAddresses() }
        return (try? JSONDecoder().decode(ServerAddresses.self, from: Data(t.utf8))) ?? ServerAddresses()
    }

    public func setServerAddresses(_ a: ServerAddresses) throws {
        try db.query("INSERT OR REPLACE INTO setting (key, value) VALUES ('serverAddresses', ?)",
                     [.text(String(decoding: try JSONEncoder().encode(a), as: UTF8.self))])
    }
}

enum SetupAPI {
    static func add(to api: RouterGroup<ReefRequestContext>, store: Store) {
        // Without login: whether the server still needs to be set up; the addresses only for a client in the private network
        api.get("setup") { req, ctx -> SetupState in
            let home = Authentication.fromPrivateNetwork(req, peer: ctx.remoteAddress)
            let a = home ? try await store.serverAddresses() : ServerAddresses()
            return SetupState(needsSetup: try await store.userCount() == 0, fromHomeNetwork: home,
                              homeAddress: a.homeAddress, internetAddress: a.internetAddress, version: AppVersion.version)
        }
        api.post("setup") { req, ctx -> Response in
            guard Authentication.fromPrivateNetwork(req, peer: ctx.remoteAddress) else {
                throw HTTPError(.forbidden, message: T("setup.homeNetworkOnly"))
            }
            guard try await store.userCount() == 0 else { throw HTTPError(.conflict, message: T("setup.alreadyDone")) }
            let r = try await req.decode(as: SetupRequest.self, context: ctx)
            let name = r.user.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { throw HTTPError(.badRequest, message: T("setup.userMissing")) }
            guard r.passwordText.count >= Authentication.minimumLength else {
                throw HTTPError(.badRequest, message: T("setup.passwordTooShort", ["n": "\(Authentication.minimumLength)"]))
            }
            let a = ServerAddresses(homeAddress: ServerAddresses.normalized(r.homeAddress, scheme: "http"),
                                    internetAddress: ServerAddresses.normalized(r.internetAddress, scheme: "https"))
            guard a.valid else { throw HTTPError(.badRequest, message: T("setup.addressInvalid")) }
            guard try await store.createFirstUser(name: name, passwordText: r.passwordText) else {
                throw HTTPError(.conflict, message: T("setup.alreadyDone"))
            }
            try await store.setServerAddresses(a)
            if r.updateCheck == true { try await store.setUpdateCheck(enabled: true, includeBetas: nil) }
            if let usage = r.usageStats { try await store.setUsageStats(enabled: usage, language: Language.current.rawValue) }
            // a new installation brings the example own additive along (in the language of this request)
            try await store.addOwnAdditiveExample(language: Language.current)
            // signed in right away: every request needs a session
            let state = SetupState(needsSetup: false, fromHomeNetwork: true, homeAddress: a.homeAddress, internetAddress: a.internetAddress,
                                   version: AppVersion.version)
            var response = Response(status: .ok, headers: [.contentType: "application/json"],
                                    body: .init(byteBuffer: ByteBuffer(bytes: try JSONEncoder().encode(state))))
            let device = req.headers[.userAgent].map { String($0.prefix(200)) }
            if let token = try await store.login(name: name, passwordText: r.passwordText, device: device) {
                response.setCookie(Authentication.sessionCookie(token, req))
            }
            return response
        }
        // Change the addresses later (settings; through the proxy only with a session like the rest of the API)
        api.put("server-addresses") { req, ctx -> SetupState in
            let r = try await req.decode(as: AddressesRequest.self, context: ctx)
            let a = ServerAddresses(homeAddress: ServerAddresses.normalized(r.homeAddress, scheme: "http"),
                                    internetAddress: ServerAddresses.normalized(r.internetAddress, scheme: "https"))
            guard a.valid else { throw HTTPError(.badRequest, message: T("setup.addressInvalid")) }
            try await store.setServerAddresses(a)
            return SetupState(needsSetup: try await store.userCount() == 0, homeAddress: a.homeAddress, internetAddress: a.internetAddress,
                              version: AppVersion.version)
        }
    }
}
