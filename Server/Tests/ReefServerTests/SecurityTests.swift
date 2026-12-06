import Foundation
import Hummingbird
import HummingbirdTesting
import NIOCore
import HTTPTypes
import Testing
import ReefCore
@testable import ReefServerLib

/// Security findings of the code review of 2026-11-30 (invented hosts and addresses from the documentation ranges).
@Suite("Security")
struct SecurityTests {
    func freshStore() throws -> Store {
        try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-security-\(UUID().uuidString).sqlite").path)
    }

    /// Lockout per client, attempts count when they start (parallel attempts cannot slip through), overall limit for everyone.
    @Test func loginThrottlePerClient() async {
        let t = LoginThrottle(), now = Date()
        for _ in 0..<LoginThrottle.perClient { #expect(await t.begin("198.51.100.1", now: now)) }
        #expect(await !t.begin("198.51.100.1", now: now))
        #expect(await t.begin("198.51.100.2", now: now))   // another client is not locked out
        await t.success("198.51.100.2")
        #expect(await t.begin("198.51.100.1", now: now.addingTimeInterval(LoginThrottle.window + 1)))   // after the window
        let all = LoginThrottle()
        for i in 0..<LoginThrottle.overall { #expect(await all.begin("c\(i % 20)", now: now)) }
        #expect(await !all.begin("fresh", now: now))
        // the overall limit holds only for a minute: wrong passwords from others cannot lock the owner out for long
        #expect(await all.begin("fresh", now: now.addingTimeInterval(LoginThrottle.overallWindow + 1)))
    }

    @Test func parallelLoginAttemptsAreLimited() async throws {
        let store = try freshStore()
        try await store.setUser(name: "Tester", passwordText: "korrektes-pferd")
        let app = Application(router: API.router(store: store, publicDir: nil))
        let proxy: HTTPFields = [.init("X-Forwarded-For")!: "203.0.113.5"]
        let body = ByteBuffer(string: #"{"user":"Tester","password":"falsch-falsch"}"#)
        try await app.test(.router) { client in
            let statuses = try await withThrowingTaskGroup(of: HTTPResponse.Status.self) { g in
                for _ in 0..<8 { g.addTask { try await client.execute(uri: "/api/login", method: .post, headers: proxy, body: body) { $0.status } } }
                return try await g.reduce(into: [HTTPResponse.Status]()) { $0.append($1) }
            }
            #expect(statuses.filter { $0 == .unauthorized }.count == LoginThrottle.perClient)
            #expect(statuses.filter { $0 == .tooManyRequests }.count == 8 - LoginThrottle.perClient)
            // the right password from another address still works
            try await client.execute(uri: "/api/login", method: .post, headers: [.init("X-Forwarded-For")!: "203.0.113.9"],
                                     body: ByteBuffer(string: #"{"user":"Tester","password":"korrektes-pferd"}"#)) { #expect($0.status == .ok) }
        }
    }

    /// Every request to the data needs a session (since 2026-12-06), through any proxy or tunnel header and directly in the home network.
    @Test func everyRequestNeedsASession() async throws {
        let store = try freshStore()
        try await store.setUser(name: "Tester", passwordText: "korrektes-pferd")
        let app = Application(router: API.router(store: store, publicDir: nil))
        try await app.test(.router) { client in
            for h in ["Forwarded", "X-Real-IP", "X-Forwarded-Proto", "CF-Connecting-IP"] {
                try await client.execute(uri: "/api/measurements", method: .get, headers: [.init(h)!: "for=203.0.113.5"]) {
                    #expect($0.status == .unauthorized, "\(h)")
                }
            }
            try await client.execute(uri: "/api/measurements", method: .get) { #expect($0.status == .unauthorized) }
            try await client.execute(uri: "/mcp", method: .post, body: ByteBuffer(string: "{}")) { #expect($0.status == .unauthorized) }
            try await client.execute(uri: "/api/version", method: .get) { #expect($0.status == .ok) }
            let cookie = try await client.execute(uri: "/api/login", method: .post,
                                                  body: ByteBuffer(string: #"{"user":"Tester","password":"korrektes-pferd"}"#)) { r in
                #expect(r.status == .ok && !(r.headers[.setCookie] ?? "").contains("Secure"))   // plain http in the home network
                return String(try #require(r.headers[.setCookie]).split(separator: ";")[0])
            }
            try await client.execute(uri: "/api/measurements", method: .get, headers: [.cookie: cookie]) { #expect($0.status == .ok) }
        }
    }

    /// Only clients in a private network may set up a new server (invented addresses from the documentation ranges).
    @Test func privateNetworkAddresses() throws {
        let home = Request(head: .init(method: .post, scheme: "http", authority: "server", path: "/api/setup"), body: .init(buffer: .init()))
        for ip in ["192.168.1.10", "10.1.2.3", "172.16.0.1", "172.31.255.1", "127.0.0.1", "169.254.1.1", "100.100.1.1", "::1", "fd12::1",
                   "fe80::1", "::ffff:192.168.1.10"] {
            #expect(Authentication.fromPrivateNetwork(home, peer: try SocketAddress(ipAddress: ip, port: 1)), "\(ip)")
        }
        for ip in ["203.0.113.5", "172.32.0.1", "100.128.0.1", "8.8.8.8", "2001:db8::1", "::ffff:203.0.113.5"] {
            #expect(!Authentication.fromPrivateNetwork(home, peer: try SocketAddress(ipAddress: ip, port: 1)), "\(ip)")
        }
        #expect(!Authentication.fromPrivateNetwork(home, peer: nil))
        var proxied = home.head; proxied.headerFields[.init("X-Forwarded-For")!] = "192.168.1.20"
        #expect(!Authentication.fromPrivateNetwork(Request(head: proxied, body: .init(buffer: .init())), peer: try SocketAddress(ipAddress: "127.0.0.1", port: 1)))
    }

    /// The session cookie is `Secure` through a proxy unless it says plain http; directly (plain http in the home network) never.
    @Test func secureCookie() {
        func request(_ headers: HTTPFields) -> Request {
            Request(head: .init(method: .post, scheme: "http", authority: "server", path: "/api/login", headerFields: headers), body: .init(buffer: .init()))
        }
        let xff = HTTPField.Name("X-Forwarded-For")!, proto = HTTPField.Name("X-Forwarded-Proto")!
        #expect(Authentication.secureCookie(request([xff: "203.0.113.5"])))                       // proxy without X-Forwarded-Proto
        #expect(Authentication.secureCookie(request([xff: "203.0.113.5", proto: "https"])))
        #expect(!Authentication.secureCookie(request([xff: "203.0.113.5", proto: "http"])))
        #expect(!Authentication.secureCookie(request([:])))
    }

    /// Headers against embedding by other sites and wrong content types, on pages and API answers.
    @Test func securityHeaders() async throws {
        let store = try freshStore()
        let app = Application(router: API.router(store: store, publicDir: nil))
        try await app.test(.router) { client in
            for uri in ["/api/version", "/api/measurements"] {
                try await client.execute(uri: uri, method: .get) { r in
                    #expect(r.headers[.contentSecurityPolicy] == "frame-ancestors 'self'" && r.headers[.xContentTypeOptions] == "nosniff", "\(uri)")
                }
            }
        }
    }

    /// DNS rebinding: in the home network only the server's own names; cross-site pages may not change anything.
    @Test func hostAndOriginChecks() async throws {
        let store = try freshStore()
        let policy = AccessPolicy(allowedHosts: ["Reef.Example.org:443"])
        for authority in ["192.0.2.10:8585", "localhost:8585", "reefserver:8585", "mini.local", "[::1]:8585", "reef.example.org"] {
            #expect(try await AuthMiddleware.hostAllowed(Authentication.hostOnly(authority), policy: policy, store: store), "\(authority)")
        }
        #expect(try await !AuthMiddleware.hostAllowed(Authentication.hostOnly("rebind.example.com:8585"), policy: policy, store: store))
        // „.box“ is a public top-level domain: only the router's own name counts as local
        #expect(Authentication.localHost("fritz.box") && Authentication.localHost("nas.fritz.box"))
        #expect(!Authentication.localHost("evil.box") && !Authentication.localHost("fritz.box.evil.example"))
        try await store.setServerAddresses(ServerAddresses(homeAddress: "http://aquarium.example.net:8585"))
        #expect(try await AuthMiddleware.hostAllowed("aquarium.example.net", policy: policy, store: store))

        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin))
        let note = ByteBuffer(string: #"{"kind":"waterChange","lines":["x"]}"#)
        try await app.test(.router) { client in   // the test client addresses „localhost“
            try await client.execute(uri: "/api/salt-note", method: .post, headers: [.origin: "http://evil.example"], body: note) { #expect($0.status == .forbidden) }
            try await client.execute(uri: "/api/salt-note", method: .post, headers: [.origin: "null"], body: note) { #expect($0.status == .forbidden) }
            // the test client sends Host „localhost“ without a port; a browser on :8585 sends both with the port
            try await client.execute(uri: "/api/salt-note", method: .post, headers: [.origin: "http://localhost"], body: note) { #expect($0.status == .created) }
            try await client.execute(uri: "/api/salt-note", method: .post, headers: [.origin: "http://localhost:8123"], body: note) { #expect($0.status == .forbidden) }
            try await client.execute(uri: "/api/salt-note", method: .post, body: note) { #expect($0.status == .created) }   // apps without Origin
            try await client.execute(uri: "/api/measurements", method: .get, headers: [.origin: "http://evil.example"]) { #expect($0.status == .ok) }
        }
    }

    /// Review of 2026-12-06: guessing from the internet never locks out the home network; proxies without X-Forwarded-For keep
    /// their visitors apart; proxy headers do not skip the host check; another port on the same host is another site.
    @Test func reviewOfDecember6() async throws {
        let t = LoginThrottle(), now = Date()
        for i in 0..<LoginThrottle.overall { #expect(await t.begin("ext 198.51.100.\(i)", now: now)) }
        #expect(await !t.begin("ext 203.0.113.9", now: now))     // the internet is at its limit …
        #expect(await t.begin("home 192.168.1.20", now: now))    // … the home network is not

        func request(_ headers: HTTPFields, authority: String = "server:8585") -> Request {
            Request(head: .init(method: .post, scheme: "http", authority: authority, path: "/api/login", headerFields: headers), body: .init(buffer: .init()))
        }
        let a = Authentication.client(request([.init("X-Real-IP")!: "198.51.100.1"]), peer: nil)
        let b = Authentication.client(request([.init("X-Real-IP")!: "198.51.100.2"]), peer: nil)
        #expect(a == "ext 198.51.100.1" && a != b)
        #expect(Authentication.client(request([.init("Forwarded")!: #"for="[2001:db8::1]";proto=https"#]), peer: nil) == "ext 2001:db8::1")
        #expect(Authentication.client(request([.init("X-Forwarded-For")!: "203.0.113.5, 198.51.100.3"]), peer: nil) == "ext 198.51.100.3")

        // Origin: same host, other port → foreign; the browser's own port (also the default one through an https proxy) → own
        #expect(Authentication.foreignOrigin(request([.origin: "http://server:8123"])))
        #expect(!Authentication.foreignOrigin(request([.origin: "http://server:8585"])))
        let proxied: HTTPFields = [.origin: "https://reef.example.org", .init("X-Forwarded-For")!: "198.51.100.4",
                                   .init("X-Forwarded-Host")!: "reef.example.org", .init("X-Forwarded-Proto")!: "https"]
        #expect(!Authentication.foreignOrigin(request(proxied, authority: "127.0.0.1:8585")))
        var otherPort = proxied; otherPort[.origin] = "https://reef.example.org:8443"
        #expect(Authentication.foreignOrigin(request(otherPort, authority: "127.0.0.1:8585")))
        // a proxy without X-Forwarded-Proto (Apache): the browser's default port over https or plain http is its own
        let noProto: HTTPFields = [.init("X-Forwarded-For")!: "198.51.100.4", .init("X-Forwarded-Host")!: "reef.example.org"]
        for origin in ["https://reef.example.org", "http://reef.example.org"] {
            var h = noProto; h[.origin] = origin
            #expect(!Authentication.foreignOrigin(request(h, authority: "127.0.0.1:8585")))
        }
        var noProtoOtherPort = noProto; noProtoOtherPort[.origin] = "http://reef.example.org:8080"
        #expect(Authentication.foreignOrigin(request(noProtoOtherPort, authority: "127.0.0.1:8585")))

        // A rebound page with a proxy header is refused by its Host; a proxy that sends its own Host (Apache) is let through
        let store = try freshStore(), policy = AccessPolicy()
        let rebound = request([.init("X-Forwarded-For")!: "198.51.100.8"], authority: "rebind.example.com:8585")
        #expect(try await !AuthMiddleware.connectionHostAllowed(rebound, policy: policy, store: store))
        let apache = request([.init("X-Forwarded-For")!: "198.51.100.8", .init("X-Forwarded-Host")!: "reef.example.org"], authority: "127.0.0.1:8585")
        #expect(try await AuthMiddleware.connectionHostAllowed(apache, policy: policy, store: store))
        let caddy = request([.init("X-Forwarded-For")!: "198.51.100.8"], authority: "reef.example.org")   // keeps the public name
        #expect(try await !AuthMiddleware.connectionHostAllowed(caddy, policy: policy, store: store))
        #expect(try await AuthMiddleware.connectionHostAllowed(caddy, policy: AccessPolicy(allowedHosts: ["reef.example.org"]), store: store))
    }

    /// A3: the installation's identity goes only to devices directly in the private network and stays the same.
    @Test func instanceOnlyAtHome() async throws {
        let store = try freshStore()
        let app = Application(router: API.router(store: store, publicDir: nil, access: .noLogin))
        try await app.test(.live) { client in   // the live test client connects from loopback
            var first: String?
            try await client.execute(uri: "/api/version", method: .get) { r in
                first = (try? JSONSerialization.jsonObject(with: Data(buffer: r.body)) as? [String: Any])?["instance"] as? String
            }
            #expect(first?.count == 32)
            try await client.execute(uri: "/api/version", method: .get) { #expect(String(buffer: $0.body).contains(first ?? "-")) }
            try await client.execute(uri: "/api/version", method: .get, headers: [.init("X-Forwarded-For")!: "198.51.100.9"]) {
                #expect(!String(buffer: $0.body).contains("instance"))
            }
        }
    }

    /// Home Assistant ingress: only requests from the proxy address skip the login, headers alone never do (here the test client plays
    /// the proxy; it connects as ::1 or 127.0.0.1 depending on the system, e.g. IPv4 only in a container; invented host names).
    @Test func ingressProxyIsTrustedByAddressOnly() async throws {
        let store = try freshStore()
        try await store.setUser(name: "Tester", passwordText: "korrektes-pferd")
        let ingress: HTTPFields = [.init("X-Forwarded-For")!: "198.51.100.7", .init("X-Forwarded-Host")!: "ha.example.com",
                                   .init("X-Forwarded-Proto")!: "https", .init("X-Ingress-Path")!: "/api/hassio_ingress/abc"]
        let note = ByteBuffer(string: #"{"kind":"waterChange","lines":["x"]}"#)
        func app(_ proxy: String) -> some ApplicationProtocol {
            Application(router: API.router(store: store, publicDir: nil, access: AccessPolicy(ingressProxy: proxy)))
        }
        var trusted = false
        for loopback in ["::1", "127.0.0.1"] where !trusted {
            trusted = try await app(loopback).test(.live) { client -> Bool in
                guard try await client.execute(uri: "/api/measurements", method: .get, headers: ingress, testCallback: { $0.status == .ok }) else { return false }
                try await client.execute(uri: "/mcp", method: .post, headers: ingress, body: ByteBuffer(string: "{}")) { #expect($0.status != .unauthorized) }
                try await client.execute(uri: "/api/setup", method: .get, headers: ingress) {
                    #expect(String(buffer: $0.body).contains(#""fromHomeNetwork":true"#))
                }
                var same = ingress; same[.origin] = "https://ha.example.com"
                try await client.execute(uri: "/api/salt-note", method: .post, headers: same, body: note) { #expect($0.status == .created) }
                var foreign = ingress; foreign[.origin] = "https://evil.example"
                try await client.execute(uri: "/api/salt-note", method: .post, headers: foreign, body: note) { #expect($0.status == .forbidden) }
                return true
            }
        }
        #expect(trusted, "the test client's loopback address was not trusted as the proxy")
        try await app("192.0.2.1").test(.live) { client in   // another proxy address: the same headers need a login
            try await client.execute(uri: "/api/measurements", method: .get, headers: ingress) { #expect($0.status == .unauthorized) }
            try await client.execute(uri: "/api/measurements", method: .get) { #expect($0.status == .unauthorized) }
        }
    }

    @Test func linksOnlyHTTP() {
        #expect(ICPImport.webLink("javascript:alert(1)") == nil)
        #expect(ICPImport.webLink(" https://lab.example.com/share/analysis/1 ") == "https://lab.example.com/share/analysis/1")
        #expect(ICPImport.webLink("file:///etc/passwd") == nil)
        #expect(throws: (any Error).self) { try ICPImport.link(lab: .faunaMarin, analysisNumber: "١٢٣") }
    }

    @Test func excelReferencesAndCSVFormulas() {
        #expect(XLSX.columnIndex("A1") == 0 && XLSX.columnIndex("XFD7") == 16_383)
        #expect(XLSX.columnIndex("XFE1") == nil && XLSX.columnIndex("ZZZZZZZZZZZZZZ1") == nil)
        let csv = CSV.write(headers: ["Notiz"], rows: [[.text("=HYPERLINK(\"x\")")], [.text("-5 ml")], [.number(-5)]], separator: ";", decimalComma: true)
        let text = String(decoding: csv, as: UTF8.self)
        #expect(text.contains("'=HYPERLINK") && text.contains("'-5 ml") && text.contains("\r\n-5\r\n"))
        let back = try? CSV.read(csv, name: "x.csv")
        #expect(back?.rows.first?.first?.text == "=HYPERLINK(\"x\")")
    }

    @Test func testInstructionColoursAreChecked() async throws {
        let store = try freshStore()
        var t = TestInstruction(id: "own-x", manufacturer: "Test", name: "Test", parameter: "kh", steps: [.init(text: "a"), .init(text: "b")])
        t.colorFrom = "red;background:url(x)"; t.colorTo = "#1a2b3c"
        t.steps[0].sample = "end"; t.steps[1].sample = "#fff\" onload=\"x"
        try await store.saveTestInstruction(t)
        let saved = try #require(try await store.testInstructions().first { $0.id == "own-x" })
        #expect(saved.colorFrom == nil && saved.colorTo == "#1a2b3c" && saved.steps[0].sample == "end" && saved.steps[1].sample == nil)
    }
}
