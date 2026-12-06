#if canImport(CommonCrypto)
import CommonCrypto
import CryptoKit
#else
// Linux: swift-crypto (same API as CryptoKit) and its PBKDF2 (BoringSSL).
import Crypto
import _CryptoExtras
#endif
import Foundation
import Hummingbird
import HTTPTypes
import NIOCore
import ReefCore

/// Login to the app: users with a password (PBKDF2-HMAC-SHA256) and persistent sessions via cookie.
///
/// Why not HTTP basic auth in Apache: a web app on the iOS/iPadOS home screen does not remember
/// basic-auth credentials and asks again on every start. A persistent cookie, in contrast, is kept.
///
/// Every request to the data needs a session (since 2026-12-06, decision of the maintainer: also in the home network; until then the
/// home network was open without login). Programs without a browser use the MCP server with a read key. Only the Home Assistant
/// ingress (whose users are signed in to Home Assistant) and the first-time setup from a private network need no session.
public enum Authentication {
    public static let cookieName = "reefvista_session"
    /// Cookie name until 2026-11-16 (app name Riffaquarium). Still accepted; `AuthMiddleware` moves the session to
    /// `cookieName`, so logged-in devices stay logged in after the rename.
    static let legacyCookieName = "riff_session"

    /// Session token of the request: new cookie, otherwise the old one.
    public static func sessionToken(_ r: Request) -> String? {
        r.cookies[cookieName]?.value ?? r.cookies[legacyCookieName]?.value
    }

    /// Session cookie with `token` (empty and `maxAge` 0 deletes it).
    static func sessionCookie(_ token: String, _ r: Request, name: String = cookieName, maxAge: Int = sessionSeconds) -> Cookie {
        Cookie(name: name, value: token, maxAge: maxAge, path: "/", secure: secureCookie(r), httpOnly: true, sameSite: .lax)
    }
    /// Session lifetime: 400 days (upper limit browsers accept for cookies).
    public static let sessionSeconds = 400 * 86_400
    /// PBKDF2 rounds, recommendation of the OWASP Password Storage Cheat Sheet (2023) for PBKDF2-HMAC-SHA256: 600,000.
    public static let rounds: UInt32 = 600_000
    public static let minimumLength = 10

    static func random(_ n: Int) -> Data {
        #if canImport(CommonCrypto)
        var d = Data(count: n)
        let ok = d.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, n, $0.baseAddress!) }
        precondition(ok == errSecSuccess, "Random numbers not available")
        return d
        #else
        // SystemRandomNumberGenerator is cryptographically secure (getrandom on Linux).
        var g = SystemRandomNumberGenerator()
        return Data((0..<n).map { _ in UInt8.random(in: .min ... .max, using: &g) })
        #endif
    }

    static func derive(_ passwordText: String, salt: Data, rounds: UInt32) -> Data {
        #if !canImport(CommonCrypto)
        let key = try? KDF.Insecure.PBKDF2.deriveKey(from: Data(passwordText.utf8), salt: salt, using: .sha256,
                                                      outputByteCount: 32, unsafeUncheckedRounds: Int(rounds))
        return key.map { k in k.withUnsafeBytes { Data($0) } } ?? Data(count: 32)
        #else
        var key = Data(count: 32)
        let pw = Array(passwordText.utf8)
        _ = key.withUnsafeMutableBytes { s in
            salt.withUnsafeBytes { sa in
                CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), pw.map { Int8(bitPattern: $0) }, pw.count,
                                     sa.bindMemory(to: UInt8.self).baseAddress, salt.count,
                                     CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), rounds,
                                     s.bindMemory(to: UInt8.self).baseAddress, 32)
            }
        }
        return key
        #endif
    }

    /// Constant-time comparison.
    static func constantTimeEqual(_ a: Data, _ b: Data) -> Bool {
        guard a.count == b.count else { return false }
        return zip(a, b).reduce(0) { $0 | ($1.0 ^ $1.1) } == 0
    }

    static func tokenHash(_ token: String) -> String {
        SHA256.hash(data: Data(token.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// Headers a reverse proxy or tunnel adds (Apache, nginx, Caddy, Traefik, Cloudflare Tunnel …). Any of them marks a request
    /// as coming through the proxy, so a proxy that does not set `X-Forwarded-For` (e.g. nginx without `proxy_set_header`) does not
    /// open the API without login.
    static let proxyHeaders = ["X-Forwarded-For", "Forwarded", "X-Real-IP", "X-Forwarded-Host", "X-Forwarded-Proto",
                               "CF-Connecting-IP", "True-Client-IP"].map { HTTPField.Name($0)! }

    /// Request arrives through a reverse proxy or tunnel (see `proxyHeaders`).
    public static func external(_ r: Request) -> Bool {
        proxyHeaders.contains { r.headers[$0] != nil }
    }

    /// Host of the request as the browser addressed it (`X-Forwarded-Host` through a proxy, otherwise `Host`), without port.
    static func requestHost(_ r: Request) -> String {
        let h = (r.headers[.init("X-Forwarded-Host")!] ?? r.head.authority ?? "").split(separator: ",").first.map(String.init) ?? ""
        return hostOnly(h.trimmingCharacters(in: .whitespaces))
    }
    static func hostOnly(_ authority: String) -> String {
        if authority.hasPrefix("["), let end = authority.firstIndex(of: "]") {   // [::1]:8585
            return String(authority[authority.index(after: authority.startIndex)..<end]).lowercased()
        }
        return (authority.split(separator: ":").count > 2 ? authority : String(authority.split(separator: ":").first ?? "")).lowercased()
    }

    /// A browser page of another site sends this request (`Origin` with another host). Such requests may not change anything:
    /// protection against cross-site requests in the home network, where no login is needed (JSON sent as text/plain needs no preflight).
    /// Host and port are compared (since 2026-12-06): another service on the same machine (e.g. Home Assistant on :8123) is another
    /// site for the browser's cookies only by its port, and must not change anything here either.
    /// `port: false` for the Home Assistant ingress, whose forwarded headers were only tested with the host.
    static func foreignOrigin(_ r: Request, port: Bool = true) -> Bool {
        guard let origin = r.headers[.origin] else { return false }
        guard let url = URL(string: origin), let host = url.host?.lowercased() else { return true }   // „null“ (sandboxed page, file) counts as foreign
        guard host == requestHost(r) else { return true }
        guard port else { return false }
        let originPort = url.port ?? (url.scheme?.lowercased() == "https" ? 443 : 80)
        // a proxy that names neither port nor scheme (Apache's mod_proxy sends no X-Forwarded-Proto): either default port is the
        // browser's own, over https or plain http (code review 2026-12-06: plain http behind such a proxy refused every change)
        guard let port = requestPort(r) else { return ![80, 443].contains(originPort) }
        return originPort != port
    }

    /// Port of the request as the browser addressed it: from `X-Forwarded-Host`/`Host`, otherwise the default of the scheme
    /// (`X-Forwarded-Proto` through a proxy; directly http). `nil`: a proxy without port and without `X-Forwarded-Proto`.
    static func requestPort(_ r: Request) -> Int? {
        let authority = (r.headers[.init("X-Forwarded-Host")!] ?? r.head.authority ?? "").split(separator: ",").first
            .map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        let afterHost = authority.hasPrefix("[") ? authority.split(separator: "]", maxSplits: 1).dropFirst().first.map(String.init) ?? ""
            : (authority.split(separator: ":").count == 2 ? ":" + authority.split(separator: ":")[1] : "")
        if afterHost.hasPrefix(":"), let port = Int(afterHost.dropFirst()) { return port }
        guard external(r) else { return 80 }
        guard let proto = r.headers[.init("X-Forwarded-Proto")!]?.lowercased() else { return nil }
        return proto == "http" ? 80 : 443
    }

    /// Host names that cannot belong to someone else's website: IP addresses, names without a dot and names of the local network.
    /// A page that rebinds its own domain to the server's address (DNS rebinding) arrives with its domain in `Host` and is refused.
    static func localHost(_ h: String) -> Bool {
        if h.isEmpty { return true }   // HTTP/1.0 without Host: no browser
        if !h.contains(".") || h.contains(":") { return true }   // „localhost“, „macmini“, IPv6
        if h.split(separator: ".").allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isASCIIDigit) }) { return true }   // IPv4
        // not „.box“: a public top-level domain (since 2023) whose names anyone can register; only the router's own „fritz.box“
        return [".local", ".lan", ".home", ".home.arpa", ".internal", ".localdomain", ".fritz.box"].contains { h.hasSuffix($0) } || h == "fritz.box"
    }

    /// The session cookie is `Secure` through a proxy, unless the proxy says the browser used plain http (`X-Forwarded-Proto: http`):
    /// a proxy that does not send the header (Apache's mod_proxy by default) no longer leads to a cookie that also travels over http.
    /// Directly in the home network the server speaks plain http, where a `Secure` cookie would not be kept.
    static func secureCookie(_ r: Request) -> Bool {
        guard external(r) else { return false }
        return r.headers[.init("X-Forwarded-Proto")!]?.lowercased() != "http"
    }

    /// The TCP peer is in a private network (RFC 1918, loopback, link-local, carrier-grade NAT 100.64/10 as used by Tailscale, IPv6
    /// unique local and link-local). Only from there, and not through a proxy, a new server can be set up: an installation that is
    /// reachable from the internet (a rented server, a port forwarding) cannot be taken over before its owner sets it up.
    static func fromPrivateNetwork(_ r: Request, peer: SocketAddress?) -> Bool {
        guard !external(r), let ip = peer?.ipAddress?.lowercased() else { return false }
        let v4 = ip.hasPrefix("::ffff:") ? String(ip.dropFirst(7)) : ip
        let parts = v4.split(separator: ".").compactMap { Int($0) }
        if parts.count == 4 {
            let (a, b) = (parts[0], parts[1])
            return a == 10 || a == 127 || (a == 172 && (16...31).contains(b)) || (a == 192 && b == 168) || (a == 169 && b == 254)
                || (a == 100 && (64...127).contains(b))
        }
        guard v4.contains(":") else { return false }
        return ip == "::1" || ip.hasPrefix("fc") || ip.hasPrefix("fd") || ip.hasPrefix("fe8") || ip.hasPrefix("fe9")
            || ip.hasPrefix("fea") || ip.hasPrefix("feb")
    }
}

/// Protection against password guessing: after 5 failed attempts within 15 minutes, a 15-minute lockout for that client
/// (address from the proxy, otherwise of the connection), and at most 30 attempts per minute from all clients together (guessing from many
/// addresses). The overall limit holds only for a minute (until 2026-12-06 for 15 minutes): anyone could otherwise lock the owner out for
/// good with 30 wrong passwords every quarter of an hour; with 600,000 PBKDF2 rounds and at least 10 characters, 30 guesses a minute
/// get nowhere. An attempt counts as soon as it starts (`begin`), so parallel attempts cannot slip past the limit; a success clears the client.
actor LoginThrottle {
    static let window: TimeInterval = 900, perClient = 5, overall = 30, overallWindow: TimeInterval = 60
    private var attempts: [String: [Date]] = [:]
    private func prune(_ now: Date) {
        attempts = attempts.compactMapValues { d in let k = d.filter { $0 > now.addingTimeInterval(-Self.window) }; return k.isEmpty ? nil : k }
    }
    /// Zone of a client key (`Authentication.client`): „home“ for direct clients in the private network, „ext“ for everyone else.
    /// The overall limit counts each zone on its own, so guessing from the internet never locks out the home network (2026-12-06).
    static func zone(_ client: String) -> Substring { client.split(separator: " ", maxSplits: 1).count == 2 ? client.prefix { $0 != " " } : "" }

    /// Reserves an attempt for `client`; `false` = locked, do not check the password.
    func begin(_ client: String, now: Date = Date()) -> Bool {
        prune(now)
        let recent = now.addingTimeInterval(-Self.overallWindow), zone = Self.zone(client)
        let inZone = attempts.filter { Self.zone($0.key) == zone }.values.reduce(0) { $0 + $1.filter { $0 > recent }.count }
        guard attempts[client, default: []].count < Self.perClient, inZone < Self.overall else { return false }
        attempts[client, default: []].append(now)
        return true
    }
    func success(_ client: String) { attempts[client] = nil }
}

/// Stored password data of a user (read inside the store, checked outside of it, see `Authentication.verify`).
struct StoredCredentials: Sendable { let name: String; let hash: Data; let salt: Data; let rounds: UInt32 }

extension Authentication {
    /// Client for the login lockout: the address the reverse proxy added last to `X-Forwarded-For` (earlier entries come from the
    /// client and can be forged); directly the address of the connection, so one device in the home network cannot lock out the others.
    /// The key starts with the zone („home “ or „ext “, see `LoginThrottle.zone`). A proxy that does not send `X-Forwarded-For` (nginx
    /// with only `X-Real-IP`, Cloudflare) is read from its own header, so its visitors are not all one client.
    static func client(_ r: Request, peer: SocketAddress?) -> String {
        if external(r) {
            let forwarded = r.headers[values: .init("X-Forwarded-For")!].joined(separator: ",")
            let other = ["X-Real-IP", "CF-Connecting-IP", "True-Client-IP"].lazy.compactMap { r.headers[.init($0)!] }.first
                ?? r.headers[.init("Forwarded")!].flatMap { f in
                    f.split(separator: ",").last?.split(separator: ";").first { $0.trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("for=") }
                        .map { String($0.trimmingCharacters(in: .whitespaces).dropFirst(4)).trimmingCharacters(in: CharacterSet(charactersIn: "\"[]")) }
                }
            let address = forwarded.split(separator: ",").last.map { $0.trimmingCharacters(in: .whitespaces) } ?? other ?? "proxy"
            return "ext " + address
        }
        return (fromPrivateNetwork(r, peer: peer) ? "home " : "ext ") + (peer?.ipAddress ?? "direct")
    }

    /// Checks a password against stored credentials; returns the stored user name or `nil`. Runs outside the store actor:
    /// PBKDF2 with 600,000 rounds takes a moment and must not hold up other requests.
    static func verify(_ c: StoredCredentials?, passwordText: String) -> String? {
        guard let c else {
            // Compute for the same duration as for a real user so the response time reveals nothing
            _ = derive(passwordText, salt: random(16), rounds: rounds)
            return nil
        }
        return constantTimeEqual(derive(passwordText, salt: c.salt, rounds: c.rounds), c.hash) ? c.name : nil
    }
}

extension Store {
    /// Creates a user or resets their password; existing sessions of this user end.
    public func setUser(name: String, passwordText: String) throws {
        // the existing spelling of the name: „anna“ and „Anna“ are one user (login is case-insensitive; code review 44)
        let name = try db.query("SELECT name FROM user WHERE name = ? COLLATE NOCASE", [.text(name)]).first?["name"]?.string ?? name
        let salt = Authentication.random(16)
        let hash = Authentication.derive(passwordText, salt: salt, rounds: Authentication.rounds)
        try db.query("INSERT OR REPLACE INTO user (name, hash, salt, rounds, changedAt) VALUES (?, ?, ?, ?, ?)",
                       [.text(name), .text(hash.base64EncodedString()), .text(salt.base64EncodedString()),
                        .integer(Int64(Authentication.rounds)), .real(Date().timeIntervalSince1970)])
        try db.query("DELETE FROM session WHERE user = ?", [.text(name)])
    }

    /// Change the password in the app: the old password must match. All other sessions of the user end,
    /// the session `keep` (the device the change was made on) stays logged in. `false` = old password wrong.
    /// The key derivation runs outside the actor (see `Authentication.verify`).
    public nonisolated func changePassword(name: String, old: String, new: String, keep token: String) async throws -> Bool {
        guard Authentication.verify(try await credentials(name: name), passwordText: old) == name else { return false }
        let salt = Authentication.random(16)
        let hash = Authentication.derive(new, salt: salt, rounds: Authentication.rounds)
        try await storePassword(name: name, hash: hash, salt: salt, keep: token)
        return true
    }

    func storePassword(name: String, hash: Data, salt: Data, keep token: String) throws {
        try db.query("UPDATE user SET hash = ?, salt = ?, rounds = ?, changedAt = ? WHERE name = ?",
                       [.text(hash.base64EncodedString()), .text(salt.base64EncodedString()), .integer(Int64(Authentication.rounds)),
                        .real(Date().timeIntervalSince1970), .text(name)])
        try db.query("DELETE FROM session WHERE user = ? AND tokenHash <> ?", [.text(name), .text(Authentication.tokenHash(token))])
    }

    /// First user of a new installation: checked and created in one step of the actor, so two setup requests at the same time
    /// cannot both create one (code review 44). `false` if a user exists already.
    public func createFirstUser(name: String, passwordText: String) throws -> Bool {
        guard try userCount() == 0 else { return false }
        try setUser(name: name, passwordText: passwordText)
        return true
    }

    public func userCount() throws -> Int {
        try db.query("SELECT count(*) AS n FROM user").first?["n"]?.int ?? 0
    }

    /// Stored password data of the user (name without regard to case), or `nil`.
    func credentials(name: String) throws -> StoredCredentials? {
        guard let z = try db.query("SELECT * FROM user WHERE name = ? COLLATE NOCASE", [.text(name)]).first,
              let h = z["hash"]?.string.flatMap({ Data(base64Encoded: $0) }),
              let s = z["salt"]?.string.flatMap({ Data(base64Encoded: $0) }),
              let rounds = z["rounds"]?.int, let realName = z["name"]?.string else { return nil }
        return StoredCredentials(name: realName, hash: h, salt: s, rounds: UInt32(rounds))
    }

    /// Checks user and password; on success a new session and its token. The key derivation runs outside the actor.
    public nonisolated func login(name: String, passwordText: String, device: String?) async throws -> String? {
        guard let realName = Authentication.verify(try await credentials(name: name), passwordText: passwordText) else { return nil }
        return try await createSession(user: realName, device: device)
    }

    func createSession(user: String, device: String?) throws -> String {
        let token = Authentication.random(32).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        let now = Date().timeIntervalSince1970
        try db.query("DELETE FROM session WHERE lastSeen < ?", [.real(now - Double(Authentication.sessionSeconds))])
        try db.query("INSERT INTO session (tokenHash, user, createdAt, lastSeen, device) VALUES (?, ?, ?, ?, ?)",
                       [.text(Authentication.tokenHash(token)), .text(user), .real(now), .real(now), device.sql])
        return token
    }

    /// User for the session, or `nil`; refreshes the last-use timestamp (at most hourly).
    public func loginSession(_ token: String) throws -> String? {
        let h = Authentication.tokenHash(token), now = Date().timeIntervalSince1970
        guard let z = try db.query("SELECT user, lastSeen FROM session WHERE tokenHash = ?", [.text(h)]).first,
              let name = z["user"]?.string, let lastUsed = z["lastSeen"]?.double,
              lastUsed > now - Double(Authentication.sessionSeconds) else { return nil }
        if now - lastUsed > 3600 { try db.query("UPDATE session SET lastSeen = ? WHERE tokenHash = ?", [.real(now), .text(h)]) }
        return name
    }

    public func logout(_ token: String) throws {
        try db.query("DELETE FROM session WHERE tokenHash = ?", [.text(Authentication.tokenHash(token))])
    }
}

/// Access rules set when starting the server (`reefserver serve --allowed-hosts … --ingress-proxy …`).
public struct AccessPolicy: Sendable {
    /// Further host names under which the server is reached directly (besides IP addresses, local names and the stored server addresses).
    public var allowedHosts: [String]
    /// Address of the Home Assistant ingress proxy (`--ingress-proxy 172.30.32.2` in the add-on). Requests from exactly this address
    /// come from a user logged in to Home Assistant: no login of their own, treated like the home network. Nil: no ingress.
    public var ingressProxy: String?
    /// Only tests set this (`@testable`): requests need no session. Not reachable from the command line or the environment.
    var loginExempt = false
    public init(allowedHosts: [String] = [], ingressProxy: String? = nil) {
        self.allowedHosts = allowedHosts.map { Authentication.hostOnly($0.trimmingCharacters(in: .whitespaces)) }.filter { !$0.isEmpty }
        self.ingressProxy = ingressProxy.map { $0.trimmingCharacters(in: .whitespaces) }.flatMap { $0.isEmpty ? nil : $0 }
    }
}

/// Request context of the server: Hummingbird's basics plus the address of the client (for `AccessPolicy.ingressProxy`).
public struct ReefRequestContext: RequestContext, RemoteAddressRequestContext {
    public var coreContext: CoreRequestContextStorage
    public let remoteAddress: SocketAddress?
    public init(source: ApplicationRequestContextSource) {
        coreContext = .init(source: source)
        remoteAddress = source.channel.remoteAddress
    }
}

/// Lets requests reach the API only with a valid session (MCP also with a read key). Static files (page, script, icons) stay open so
/// the login page and “Add to Home Screen” work; data is only available via /api and /mcp.
public struct AuthMiddleware: RouterMiddleware {
    public typealias Context = ReefRequestContext
    let store: Store
    var policy = AccessPolicy()
    static let free: Set<String> = ["/api/login", "/api/me", "/api/health", "/api/version", "/api/setup"]

    /// Path as the router matches it: empty segments dropped, „/mcp/“ → „/mcp“, „//api//x“ → „/api/x“.
    static func normalized(_ path: String) -> String {
        "/" + path.split(separator: "/", omittingEmptySubsequences: true).joined(separator: "/")
    }

    /// Host under which a request may reach the API directly: local names and addresses, `--allowed-hosts`, stored server addresses.
    static func hostAllowed(_ host: String, policy: AccessPolicy, store: Store) async throws -> Bool {
        if Authentication.localHost(host) || policy.allowedHosts.contains(host) { return true }
        return try await store.isServerHost(host)
    }

    /// The Host the connection names (not `X-Forwarded-Host`, which a page may add) is one of the server's own names.
    static func connectionHostAllowed(_ request: Request, policy: AccessPolicy, store: Store) async throws -> Bool {
        let host = Authentication.hostOnly(request.head.authority ?? "")
        guard try await hostAllowed(host, policy: policy, store: store) else {
            if await RefusedHosts.shared.firstTime(host) {
                print("Refused a request for the host name \"\(host)\": add it under Settings → Server addresses or with --allowed-hosts.")
            }
            return false
        }
        return true
    }

    /// Request from the Home Assistant ingress proxy: the TCP peer is exactly `policy.ingressProxy`. Headers alone never count (other
    /// add-ons on the same network could send them).
    static func fromIngress(_ context: Context, policy: AccessPolicy) -> Bool {
        guard let proxy = policy.ingressProxy, let peer = context.remoteAddress?.ipAddress else { return false }
        return peer == proxy || peer == "::ffff:" + proxy
    }

    /// The request as if it came directly from the home network: without the forwarding headers of the proxy and without `Origin`
    /// (checked before), under a local host name.
    static func asHomeNetwork(_ request: Request) -> Request {
        var head = request.head
        for name in Authentication.proxyHeaders + [.origin] { head.headerFields[name] = nil }
        head.authority = "ingress"
        return Request(head: head, body: request.body)
    }

    public func handle(_ request: Request, context: Context, next: (Request, Context) async throws -> Response) async throws -> Response {
        // The router ignores empty path segments („/mcp/“, „//api/…“ reach the same handlers), so the check must too; otherwise
        // such spellings skipped the login through the proxy.
        let pathname = Self.normalized(request.uri.path)
        let isAPI = pathname == "/mcp" || pathname.hasPrefix("/api/")
        var request = request
        let ingress = Self.fromIngress(context, policy: policy)
        if ingress {
            // Home Assistant ingress: no changes from pages of other sites (checked against the host the browser used), then
            // the request counts as coming directly from the home network, so the routes treat it like that (setup, MCP address)
            if isAPI, ![.get, .head, .options].contains(request.method), Authentication.foreignOrigin(request, port: false) {
                return Response(status: .forbidden)
            }
            request = Self.asHomeNetwork(request)
        }
        if isAPI {
            // Only under the server's own names (DNS rebinding): checked on the Host the connection names, which a page cannot set,
            // also with proxy headers (a rebound page could add them; until 2026-12-06 they skipped the check). A proxy that keeps the
            // public name in Host (Caddy) needs it in the server addresses or --allowed-hosts; one that sends its own (Apache, nginx
            // default) arrives as 127.0.0.1.
            if try await !Self.connectionHostAllowed(request, policy: policy, store: store) { return Response(status: .forbidden) }
        }
        // … and no changes from pages of other sites (cross-site requests); apps without a browser send no Origin
        if isAPI, ![.get, .head, .options].contains(request.method), Authentication.foreignOrigin(request) {
            return Response(status: .forbidden)
        }
        // MCP server (read only): with a read key (Bearer) or a session; a read key opens nothing else
        if pathname == "/mcp" {
            if !ingress, !policy.loginExempt {
                let auth = request.headers[.authorization] ?? ""
                let key = auth.lowercased().hasPrefix("bearer ") ? String(auth.dropFirst(7)).trimmingCharacters(in: .whitespaces) : nil
                var allowed = false
                if let key { allowed = try await store.checkMCPToken(key) }
                if !allowed, let session = Authentication.sessionToken(request) { allowed = try await store.loginSession(session) != nil }
                guard allowed else {
                    return Response(status: .unauthorized, headers: [.wwwAuthenticate: #"Bearer realm="ReefVista""#])
                }
            }
            return try await next(request, context)
        }
        guard pathname.hasPrefix("/api/") else { return try await next(request, context) }
        if !ingress, !Self.free.contains(pathname), !policy.loginExempt {
            guard let token = Authentication.sessionToken(request), try await store.loginSession(token) != nil else {
                throw HTTPError(.unauthorized, message: T("login.signInRequired"))
            }
        }
        var response = try await next(request, context)
        // Session still under the old cookie name: set the new cookie and delete the old one (once per device)
        if pathname != "/api/logout", request.cookies[Authentication.cookieName] == nil,
           let old = request.cookies[Authentication.legacyCookieName]?.value, try await store.loginSession(old) != nil {
            response.setCookie(Authentication.sessionCookie(old, request))
            response.setCookie(Authentication.sessionCookie("", request, name: Authentication.legacyCookieName, maxAge: 0))
        }
        return response
    }
}

extension Optional {
    func asyncFlatMap<U>(_ f: (Wrapped) async throws -> U?) async rethrows -> U? {
        guard let w = self else { return nil }
        return try await f(w)
    }
}

/// Host names refused by the host check, so each is logged once and not with every request (code review 2026-12-06: a page polling
/// under a foreign name filled the log). At most 100 names are kept; after that nothing more is logged until the server restarts.
actor RefusedHosts {
    static let shared = RefusedHosts()
    private var seen = Set<String>()
    func firstTime(_ host: String) -> Bool {
        guard seen.count < 100 else { return false }
        return seen.insert(host).inserted
    }
}
