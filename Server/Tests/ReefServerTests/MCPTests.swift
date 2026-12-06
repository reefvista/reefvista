import Foundation
import Hummingbird
import HummingbirdTesting
import HTTPTypes
import ReefCore
import Testing
@testable import ReefServerLib

@Suite("MCP server (read only)")
struct MCPTests {
    func store() throws -> Store {
        try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-mcp-\(UUID().uuidString).sqlite").path)
    }
    func rpc(_ method: String, _ params: [String: Any] = [:], id: Int = 1) -> ByteBuffer {
        ByteBuffer(bytes: try! JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": id, "method": method, "params": params]))
    }
    func object(_ b: ByteBuffer) throws -> [String: Any] { try #require(try JSONSerialization.jsonObject(with: Data(buffer: b)) as? [String: Any]) }
    /// Text of a tool result, decoded as JSON.
    func toolJSON(_ b: ByteBuffer) throws -> (Any, Bool) {
        let r = try #require(try object(b)["result"] as? [String: Any])
        let text = try #require((r["content"] as? [[String: Any]])?.first?["text"] as? String)
        return ((try? JSONSerialization.jsonObject(with: Data(text.utf8))) ?? text, r["isError"] as? Bool ?? false)
    }

    @Test func protocolAndTools() async throws {
        let s = try store()
        try await s.addShippedCatalog()
        // Invented measurement
        var m = MeasurementRecord(time: 1_790_000_000); m.calcium = 430; m.kh = 8.1
        _ = try await s.createMeasurement(m)
        let app = Application(router: API.router(store: s, publicDir: nil, access: .noLogin))
        try await app.test(.router) { client in
            try await client.execute(uri: "/mcp", method: .post, body: rpc("initialize", ["protocolVersion": "2025-06-18", "capabilities": [:],
                                                                                         "clientInfo": ["name": "test", "version": "1"]])) { r in
                let res = try #require(try object(r.body)["result"] as? [String: Any])
                #expect(res["protocolVersion"] as? String == "2025-06-18")
                #expect((res["capabilities"] as? [String: Any])?["tools"] != nil)
            }
            // Notification: accepted without an answer
            try await client.execute(uri: "/mcp", method: .post,
                                     body: ByteBuffer(string: #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#)) { r in
                #expect(r.status == .accepted)
            }
            try await client.execute(uri: "/mcp", method: .post, body: rpc("tools/list")) { r in
                let tools = try #require((try object(r.body)["result"] as? [String: Any])?["tools"] as? [[String: Any]])
                #expect(tools.count == MCP.tools.count && tools.count >= 10)
                // Everything is marked read-only
                #expect(tools.allSatisfy { ($0["annotations"] as? [String: Any])?["readOnlyHint"] as? Bool == true })
            }
            try await client.execute(uri: "/mcp", method: .post, body: rpc("tools/call", ["name": "list_measurements", "arguments": ["limit": 5]])) { r in
                let (json, isError) = try toolJSON(r.body)
                let list = try #require(json as? [[String: Any]])
                #expect(!isError && list.count == 1 && list[0]["calcium"] as? Double == 430 && list[0]["timeISO"] is String)
            }
            try await client.execute(uri: "/mcp", method: .post, body: rpc("tools/call", ["name": "calculate_dosing_correction",
                "arguments": ["agent": "afrSolution", "parameter": "kh", "actual": 7.5, "target": 8.0]])) { r in
                let (json, isError) = try toolJSON(r.body)
                let result = try #require((json as? [String: Any])?["result"] as? [String: Any])
                #expect(!isError && (result["totalAmount"] as? Double ?? 0) > 0)
            }
            // Missing argument → tool error, not a crash
            try await client.execute(uri: "/mcp", method: .post, body: rpc("tools/call", ["name": "calculate_dosing_correction", "arguments": ["agent": "afrSolution"]])) { r in
                let failed = try toolJSON(r.body).1
                #expect(failed)
            }
            try await client.execute(uri: "/mcp", method: .post, body: rpc("tools/call", ["name": "write_something"])) { r in
                let o = try object(r.body)
                #expect((o["error"] as? [String: Any])?["code"] as? Int == -32602)
            }
            try await client.execute(uri: "/mcp", method: .post, body: rpc("nope")) { r in
                let o = try object(r.body)
                #expect((o["error"] as? [String: Any])?["code"] as? Int == -32601)
            }
            try await client.execute(uri: "/mcp", method: .get) { r in #expect(r.status == .methodNotAllowed) }
            // A foreign web page must not call it (DNS rebinding)
            try await client.execute(uri: "/mcp", method: .post, headers: [.origin: "http://evil.example"], body: rpc("ping")) { r in
                #expect(r.status == .forbidden)
            }
        }
    }

    /// With „Genau rechnen“ the calculators take grams; list_dosing_products says so, so an agent passes grams (code review 2026-12-06).
    @Test func weighedPowderIsListedInGrams() async throws {
        let s = try store()
        try await s.addShippedCatalog()
        var e = try await s.settings()
        e.agent.weighedForms = ["bioMgPowder"]
        try await s.setSettings(e)
        let app = Application(router: API.router(store: s, publicDir: nil, access: .noLogin))
        try await app.test(.router) { client in
            try await client.execute(uri: "/mcp", method: .post, body: rpc("tools/call", ["name": "list_dosing_products"])) { r in
                let list = try #require(try toolJSON(r.body).0 as? [[String: Any]])
                let mg = try #require(list.first { $0["id"] as? String == "bioMgPowder" })
                #expect(mg["unit"] as? String == "g" && (mg["units"] as? [String: String])?["magnesium"] == "g")
                // 2 scoops per 100 l and day at 9 g (catalog weight) = 18 g
                #expect(abs(((mg["limits"] as? [String: Double])?["magnesium"] ?? 0) - 18) < 0.11)
                let other = try #require(list.first { $0["id"] as? String == "bioMgSolution" })
                #expect(other["unit"] as? String == "ml")
            }
            // the apps keep reading scoops from /api/agents and convert themselves
            try await client.execute(uri: "/api/agents", method: .get) { r in
                let list = try #require(try JSONSerialization.jsonObject(with: Data(buffer: r.body)) as? [[String: Any]])
                #expect(list.first { $0["id"] as? String == "bioMgPowder" }?["unit"] as? String != "g")
            }
        }
    }

    @Test func readKeysOnlyOpenMCP() async throws {
        let s = try store()
        try await s.setUser(name: "Tester", passwordText: "korrektes-pferd")
        let app = Application(router: API.router(store: s, publicDir: nil))
        let proxy: HTTPFields = [HTTPField.Name("X-Forwarded-For")!: "203.0.113.5"]
        try await app.test(.router) { client in
            // Without a key: refused, through the proxy and directly in the home network (since 2026-12-06)
            try await client.execute(uri: "/mcp", method: .post, headers: proxy, body: rpc("ping")) { r in #expect(r.status == .unauthorized) }
            try await client.execute(uri: "/mcp", method: .post, body: rpc("ping")) { r in #expect(r.status == .unauthorized) }
            // Other spellings of the same paths (the router drops empty segments) are refused as well
            for uri in ["/mcp/", "//mcp", "/mcp//"] {
                try await client.execute(uri: uri, method: .post, headers: proxy, body: rpc("ping")) { r in #expect(r.status == .unauthorized, "\(uri)") }
            }
            for uri in ["//api/measurements", "/api//measurements", "/api/measurements/", "//api//tanks"] {
                try await client.execute(uri: uri, method: .get, headers: proxy) { r in #expect(r.status == .unauthorized, "\(uri)") }
            }
            // Create a key (signed in) and use it
            let session: HTTPFields = [.cookie: try await client.execute(uri: "/api/login", method: .post,
                                                                          body: ByteBuffer(string: #"{"user":"Tester","password":"korrektes-pferd"}"#)) { r in
                String(try #require(r.headers[.setCookie]).split(separator: ";")[0])
            }]
            let token = try await client.execute(uri: "/api/mcp-tokens", method: .post, headers: session, body: ByteBuffer(string: #"{"name":"Test-Agent"}"#)) { r in
                #expect(r.status == .created)
                return try #require(try object(r.body)["token"] as? String)
            }
            var withKey = proxy; withKey[.authorization] = "Bearer \(token)"
            try await client.execute(uri: "/mcp", method: .post, headers: withKey, body: rpc("ping")) { r in #expect(r.status == .ok) }
            try await client.execute(uri: "/mcp", method: .post, headers: withKey.merging([.authorization: "Bearer falsch"]), body: rpc("ping")) { r in
                #expect(r.status == .unauthorized)
            }
            // The key does not open the API
            try await client.execute(uri: "/api/measurements", method: .get, headers: withKey) { r in #expect(r.status == .unauthorized) }
            // The list never contains the key; revoked keys stop working
            let id = try await client.execute(uri: "/api/mcp-tokens", method: .get, headers: session) { r in
                let list = try #require(try JSONSerialization.jsonObject(with: Data(buffer: r.body)) as? [[String: Any]])
                #expect(list.count == 1 && list[0]["token"] == nil && list[0]["name"] as? String == "Test-Agent")
                return try #require(list[0]["id"] as? String)
            }
            try await client.execute(uri: "/api/mcp-tokens/\(id)", method: .delete, headers: session) { r in #expect(r.status == .noContent) }
            try await client.execute(uri: "/mcp", method: .post, headers: withKey, body: rpc("ping")) { r in #expect(r.status == .unauthorized) }
        }
    }
    /// get_help reads the help files of the web folder: list, search, a page in the asked language, unknown page, no web folder.
    @Test func help() async throws {
        let s = try store()
        let web = FileManager.default.temporaryDirectory.appending(path: "reefvista-mcp-web-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: web.appending(path: "help"), withIntermediateDirectories: true)
        try "# Erste Schritte {#start}\nHallo.\n\n# Dosierrechner {#dosing}\n## Korrektur\n- **Ist** und Ziel\n".write(to: web.appending(path: "help/help-de.md"), atomically: true, encoding: .utf8)
        try "# Getting started {#start}\nHello.\n\n# Dosing calculator {#dosing}\nBalling text.\n".write(to: web.appending(path: "help/help-en.md"), atomically: true, encoding: .utf8)
        let app = Application(router: API.router(store: s, publicDir: web.path, access: .noLogin))
        try await app.test(.router) { client in
            func call(_ arguments: [String: Any], language: String = "de") async throws -> (Any, Bool) {
                try await client.execute(uri: "/mcp", method: .post, headers: [.acceptLanguage: language],
                                         body: rpc("tools/call", ["name": "get_help", "arguments": arguments])) { r in try toolJSON(r.body) }
            }
            var (json, isError) = try await call([:])
            var o = try #require(json as? [String: Any])
            #expect(!isError && o["language"] as? String == "de")
            #expect((o["pages"] as? [[String: Any]])?.compactMap { $0["id"] as? String } == ["start", "dosing"])
            (json, _) = try await call(["query": "balling"], language: "en")
            o = try #require(json as? [String: Any])
            #expect((o["pages"] as? [[String: Any]])?.compactMap { $0["title"] as? String } == ["Dosing calculator"])
            (json, isError) = try await call(["page": "dosing"])
            o = try #require(json as? [String: Any])
            #expect(!isError && o["markdown"] as? String == "# Dosierrechner\n\n## Korrektur\n\n- **Ist** und Ziel")
            (json, _) = try await call(["page": "start", "language": "en"])
            #expect((json as? [String: Any])?["title"] as? String == "Getting started")
            (json, isError) = try await call(["page": "nothing"])
            #expect(isError && (json as? String)?.contains("start, dosing") == true)
        }
        // Without a web folder: a message instead of an error of the server
        let bare = Application(router: API.router(store: s, publicDir: nil, access: .noLogin))
        try await bare.test(.router) { client in
            try await client.execute(uri: "/mcp", method: .post, body: rpc("tools/call", ["name": "get_help", "arguments": [:]])) { r in
                let (_, isError) = try toolJSON(r.body)
                #expect(isError)
            }
        }
    }
}

private extension HTTPFields {
    func merging(_ other: HTTPFields) -> HTTPFields {
        var f = self
        for field in other { f[field.name] = field.value }
        return f
    }
}
