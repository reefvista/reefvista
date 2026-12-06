import Foundation
import Hummingbird
import ReefCore

// Read-only MCP server (Model Context Protocol, transport "Streamable HTTP", since 2026-11-21): AI agents read tanks,
// measurements, targets, ICP analyses, salts and dosing products and use the dosing and salt calculators. Nothing is
// written. Endpoint `POST /mcp` with JSON-RPC 2.0; answers are plain JSON (no event stream, no server-initiated messages).
// Access: on the home network free like the API; through the reverse proxy with a read key (`Authorization: Bearer …`,
// created and revoked in the settings) or a signed-in session (see `AuthMiddleware`). A read key opens only `/mcp`.

/// Read key for the MCP server (only the hash is stored, setting `mcpTokens`).
public struct MCPToken: Codable, Sendable, Equatable {
    enum CodingKeys: String, CodingKey { case id, name, tokenHash, createdAt, lastUsed }
    public var id: String
    public var name: String
    var tokenHash: String
    public var createdAt: Double
    public var lastUsed: Double?
}

/// Key as shown in the settings (without hash).
struct MCPTokenInfo: Codable, ResponseEncodable {
    enum CodingKeys: String, CodingKey { case id, name, createdAt, lastUsed, token }
    var id: String
    var name: String
    var createdAt: Double
    var lastUsed: Double?
    /// Only in the answer to creating it: the key itself, shown once.
    var token: String?
    init(_ t: MCPToken, token: String? = nil) { id = t.id; name = t.name; createdAt = t.createdAt; lastUsed = t.lastUsed; self.token = token }
}

extension Store {
    func mcpTokenList() throws -> [MCPToken] {
        guard let t = try db.query("SELECT value FROM setting WHERE key = 'mcpTokens'").first?["value"]?.string else { return [] }
        return try JSONDecoder().decode([MCPToken].self, from: Data(t.utf8))   // unreadable: an error instead of an empty list that the next save would write over it (code review 27)
    }

    private func saveMCPTokens(_ list: [MCPToken]) throws {
        try db.query("INSERT OR REPLACE INTO setting (key, value) VALUES ('mcpTokens', ?)",
                     [.text(String(decoding: try JSONEncoder().encode(list), as: UTF8.self))])
    }

    /// New read key; the key itself is returned only here.
    func createMCPToken(name: String) throws -> (MCPToken, String) {
        let token = "rv_" + Authentication.random(32).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        let t = MCPToken(id: UUID().uuidString.lowercased(), name: name, tokenHash: Authentication.tokenHash(token),
                         createdAt: Date().timeIntervalSince1970)
        try saveMCPTokens(try mcpTokenList() + [t])
        return (t, token)
    }

    func revokeMCPToken(id: String) throws -> Bool {
        let list = try mcpTokenList()
        guard list.contains(where: { $0.id == id }) else { return false }
        try saveMCPTokens(list.filter { $0.id != id })
        return true
    }

    /// Valid read key? Records the last use (at most hourly).
    func checkMCPToken(_ token: String) throws -> Bool {
        var list = try mcpTokenList()
        let h = Authentication.tokenHash(token)
        guard let i = list.firstIndex(where: { Authentication.constantTimeEqual(Data($0.tokenHash.utf8), Data(h.utf8)) }) else { return false }
        let now = Date().timeIntervalSince1970
        if now - (list[i].lastUsed ?? 0) > 3600 { list[i].lastUsed = now; try saveMCPTokens(list) }
        return true
    }
}

enum MCP {
    static let protocolVersions = ["2025-06-18", "2025-03-26", "2024-11-05"]
    static let instructions = """
        ReefVista: data of a marine reef aquarium (read only). Tanks have measurements (calcium, magnesium and KH, \
        nitrate, phosphate, potassium, temperature, density/salinity, pH and more), target ranges, ICP lab analyses, \
        an ongoing dosing and water-change settings. Units: Ca/Mg/NO3/PO4/K in mg/l, KH in °dKH, salinity in ‰, \
        temperature in °C. Times are Unix seconds (with an ISO date added). Tools take an optional `tank` (ID from \
        list_tanks); without it the first tank is used. Calculators compute only and store nothing. get_help returns \
        the app's own help (how the calculators and settings work), which is a better source than guessing.
        """

    /// Tools: name, description, JSON schema of the arguments.
    nonisolated(unsafe) static let tools: [(name: String, title: String, description: String, schema: [String: Any])] = {   // constant after creation
        let tank: [String: Any] = ["type": "integer", "description": "Tank ID from list_tanks; default: the first tank"]
        let parameter: [String: Any] = ["type": "string", "enum": ["calcium", "magnesium", "kh"], "description": "Value to dose for"]
        let waterChange: [String: Any] = ["type": "object", "description": "Water change before the dosing",
                                          "properties": ["liters": ["type": "number"], "freshWater": ["type": "number", "description": "Value of the parameter in the fresh salt water"]],
                                          "required": ["liters", "freshWater"]]
        let dataSet: [String: Any] = ["type": "string", "enum": ["manufacturer", "measured"], "description": "Salt values: manufacturer statements or measured values; default from the settings"]
        func object(_ p: [String: Any], _ required: [String] = []) -> [String: Any] {
            var o: [String: Any] = ["type": "object", "properties": p, "additionalProperties": false]
            if !required.isEmpty { o["required"] = required }
            return o
        }
        return [
            ("list_tanks", "Tanks", "All tanks with ID, name, effective volume (l) and number of measurements and ICP analyses.", object([:])),
            ("get_overview", "Overview of a tank",
             "Latest value per parameter (with time), the latest measurement, target ranges and units of all parameters, and the tank settings (volume, ongoing dosing, water change, salt).",
             object(["tank": tank])),
            ("list_measurements", "Measurements",
             "Measurements of a tank, newest first. Values that were not measured are missing (never 0). `additional` holds further home-test values (e.g. no2, nh4).",
             object(["tank": tank,
                     "since": ["type": "string", "description": "Only measurements from this time: ISO date (2026-01-31) or Unix seconds"],
                     "until": ["type": "string", "description": "Only measurements up to this time: ISO date or Unix seconds"],
                     "limit": ["type": "integer", "minimum": 1, "maximum": 1000, "description": "At most this many (default 50)"]])),
            ("get_parameters", "Parameters and target ranges",
             "All water parameters with name, unit, target range, scale, whether they are switched on, and suitable home test kits.", object([:])),
            ("list_icp_analyses", "ICP analyses", "ICP lab analyses of a tank (Fauna Marin, Tropic Marin) with all element values and ideal ranges (idealSource \"lab\" = from the lab, \"app\" = target range from the app settings where the lab gives none), newest first.",
             object(["tank": tank, "limit": ["type": "integer", "minimum": 1, "maximum": 200, "description": "At most this many (default 20)"]])),
            ("list_salts", "Salts", "Salt profiles with manufacturer statements and measured values (Ca, Mg, KH, grams per litre, reference salinity, source).", object([:])),
            ("list_dosing_products", "Dosing products",
             "Products of the dosing calculator in groups (pure chemicals, Balling solutions, manufacturers, AquaCalculator profiles) with ID, unit, affected values and manufacturer limit. The ID is the `agent` of the dosing calculators.",
             object([:])),
            ("calculate_dosing_correction", "Dosing correction",
             "Amount of a product to raise a value from the measured value to the target, spread over days within the manufacturer's daily limit. Uses the tank volume from the settings.",
             object(["tank": tank, "agent": ["type": "string", "description": "Product ID from list_dosing_products"], "parameter": parameter,
                     "actual": ["type": "number", "description": "Measured value (mg/l or °dKH)"], "target": ["type": "number", "description": "Target value"],
                     "currentDailyAmount": ["type": "number", "description": "Amount of this product already dosed per day (counts towards the limit) – in the unit list_dosing_products gives for the product (grams for powders the user weighs)"],
                     "waterChange": waterChange], ["agent", "parameter", "actual", "target"])),
            ("calculate_dosing_consumption", "Daily dose from consumption",
             "Maintenance dose per day from two measurements, the days between them and the daily amount dosed so far; optionally brought to a target.",
             object(["tank": tank, "agent": ["type": "string", "description": "Product ID from list_dosing_products"], "parameter": parameter,
                     "firstMeasurement": ["type": "number"], "lastMeasurement": ["type": "number"], "days": ["type": "number", "description": "Days between the two measurements"],
                     "previousDailyAmount": ["type": "number", "description": "Daily amount dosed during that time – in the unit list_dosing_products gives for the product (grams for powders the user weighs)"],
                     "target": ["type": "number"], "adjustmentDays": ["type": "number", "description": "Days to reach the target (default 7)"],
                     "waterChange": waterChange], ["agent", "parameter", "firstMeasurement", "lastMeasurement", "days", "previousDailyAmount"])),
            ("calculate_fresh_salt_water", "Mix salt water",
             "Grams of salt for fresh salt water (volume, target salinity) and the Ca, Mg and KH it brings. With adjustTank and a reading of the tank the fresh water is mixed so that the water change also brings the tank to the target salinity.",
             object(["tank": tank, "salt": ["type": "string", "description": "Salt ID from list_salts; default: the water-change salt of the tank"], "dataSet": dataSet,
                     "liters": ["type": "number"], "targetSalinity": ["type": "number", "description": "‰, e.g. 35"],
                     "batchLiters": ["type": "number", "description": "Mixed in a smaller container: litres of the batch"],
                     "adjustTank": ["type": "boolean", "description": "Also adjust the tank's salinity with the water change (needs a reading)"],
                     "salinity": ["type": "number", "description": "Tank reading in ‰"], "density": ["type": "number", "description": "Tank reading in kg/l at the temperature"],
                     "relativeDensity": ["type": "number"], "temperature": ["type": "number", "description": "°C (default 25)"],
                     "tankValues": ["type": "object", "description": "Ca and Mg (mg/l), KH (°dKH) of the tank before the change, keys calcium, magnesium, kh; with them the result gives how the change moves each value"]], ["liters", "targetSalinity"])),
            ("calculate_salinity_correction", "Correct salinity",
             "Grams of salt to raise the salinity of the tank from a reading (salinity, density or relative density with temperature) to the target, spread over days.",
             object(["tank": tank, "salt": ["type": "string"], "dataSet": dataSet, "salinity": ["type": "number", "description": "‰"],
                     "density": ["type": "number", "description": "kg/l at the temperature"], "relativeDensity": ["type": "number"],
                     "temperature": ["type": "number", "description": "°C (default 25)"], "targetSalinity": ["type": "number", "description": "‰"]], ["targetSalinity"])),
            ("get_help", "Help",
             "The help of the ReefVista apps: how the dosing calculator, the Balling recipe, the settings and the other areas work. Without `page` the list of pages (id and title, filtered by `query`); with `page` that page as Markdown. Links `#help/<id>` point to other pages.",
             object(["page": ["type": "string", "description": "Page ID from the list, e.g. dosing"],
                     "query": ["type": "string", "description": "Only pages that contain all these words"],
                     "language": ["type": "string", "enum": ["de", "it", "en"], "description": "Language of the help; default: the language of the request"]])),
        ]
    }()

    struct ToolError: Error { var message: String }

    static func add(to router: Router<ReefRequestContext>, store: Store, publicDir: String?) {
        router.post("mcp") { req, _ -> Response in
            if let bad = originMismatch(req) { return bad }
            let body = try await req.body.collect(upTo: 1024 * 1024)
            guard let message = try? JSONSerialization.jsonObject(with: Data(buffer: body)) as? [String: Any] else {
                return json(rpcError(nil, -32700, "Parse error"))
            }
            let id = message["id"]
            guard let method = message["method"] as? String else { return json(rpcError(id, -32600, "Invalid request")) }
            // Notifications (no id, e.g. notifications/initialized) and answers get no reply
            if id == nil || id is NSNull { return Response(status: .accepted) }
            let params = message["params"] as? [String: Any] ?? [:]
            switch method {
            case "initialize":
                let asked = params["protocolVersion"] as? String
                return json(rpcResult(id, [
                    "protocolVersion": asked.flatMap { protocolVersions.contains($0) ? $0 : nil } ?? protocolVersions[0],
                    "capabilities": ["tools": ["listChanged": false]],
                    "serverInfo": ["name": "reefvista", "title": "ReefVista (read only)", "version": AppVersion.version],
                    "instructions": instructions,
                ]))
            case "ping":
                return json(rpcResult(id, [:]))
            case "tools/list":
                return json(rpcResult(id, ["tools": tools.map { t in
                    ["name": t.name, "title": t.title, "description": t.description, "inputSchema": t.schema,
                     "annotations": ["readOnlyHint": true, "destructiveHint": false, "idempotentHint": true, "openWorldHint": false]] as [String: Any]
                }]))
            case "tools/call":
                guard let name = params["name"] as? String, tools.contains(where: { $0.name == name }) else {
                    return json(rpcError(id, -32602, "Unknown tool"))
                }
                let arguments = params["arguments"] as? [String: Any] ?? [:]
                do {
                    let text = try await call(name, arguments, store, publicDir: publicDir)
                    return json(rpcResult(id, ["content": [["type": "text", "text": text]], "isError": false]))
                } catch let e as ToolError {
                    return json(rpcResult(id, ["content": [["type": "text", "text": e.message]], "isError": true]))
                } catch let e as DecodingError {
                    return json(rpcResult(id, ["content": [["type": "text", "text": "Invalid arguments: \(describe(e))"]], "isError": true]))
                }
            default:
                return json(rpcError(id, -32601, "Method not found"))
            }
        }
        // No event stream for server-initiated messages
        router.get("mcp") { _, _ in Response(status: .methodNotAllowed, headers: [.allow: "POST"]) }
        router.delete("mcp") { _, _ in Response(status: .methodNotAllowed, headers: [.allow: "POST"]) }
    }

    // MARK: Tools

    static func call(_ name: String, _ a: [String: Any], _ store: Store, publicDir: String? = nil) async throws -> String {
        if name == "get_help" { return try help(a, publicDir: publicDir) }
        let tank = try await store.tankId(a["tank"] as? Int)
        switch name {
        case "list_tanks": return try encode(try await store.tanks())
        case "get_overview": return try encode(try await API.overview(store, tank: tank), dates: ["time"])
        case "list_measurements":
            let since = try time(a["since"]), until = try time(a["until"])
            let limit = min(max(a["limit"] as? Int ?? 50, 1), 1000)
            var list = try await store.measurements(tank: tank, since: since)
            if let until { list = list.filter { $0.time <= until } }
            return try encode(Array(list.prefix(limit)), dates: ["time"])
        case "get_parameters": return try encode(try await API.parameterInfos(store))
        case "list_icp_analyses":
            let limit = min(max(a["limit"] as? Int ?? 20, 1), 200)
            let list = try await store.icpAnalysesWithIdealRanges(tank: tank).sorted { $0.date > $1.date }
            return try encode(Array(list.prefix(limit)), dates: ["date", "analysisDate"])
        case "list_salts": return try encode(try await store.salts())
        case "list_dosing_products":
            let settings = try await store.settings().agent, profiles = try await store.dosingProfiles()
            var list = API.agentInfos(settings: settings, profiles: profiles)
            // „Genau rechnen“: the calculators then take grams (code review 2026-12-06), so the unit and limit an agent passes amounts in
            // are grams here (the apps convert themselves and keep reading scoops from /api/agents)
            for i in list.indices where settings.weighedForms.contains(list[i].id) {
                let profile = profiles.first { $0.id == list[i].id }
                for p in list[i].parameter {
                    guard let product = AgentSelection.dosingProduct(id: list[i].id, parameter: p, settings: settings, profile: profile)?.dosingProduct,
                          product.unit == .g else { continue }
                    list[i].units?[p.rawValue] = product.unit.symbol
                    if let l = product.maxPer100lPerDay { list[i].limits?[p.rawValue] = l }
                    if p == list[i].parameter.first { list[i].unit = product.unit.symbol }
                }
            }
            return try encode(list)
        case "calculate_dosing_correction":
            return try encode(try await API.correction(store, tank: tank, try decode(CorrectionRequest.self, a)))
        case "calculate_dosing_consumption":
            return try encode(try await API.consumption(store, tank: tank, try decode(ConsumptionRequest.self, a)))
        case "calculate_fresh_salt_water":
            return try encode(try await saltCall { try await API.freshWater(store, tank: tank, try decode(FreshWaterRequest.self, a)) })
        case "calculate_salinity_correction":
            return try encode(try await saltCall { try await API.saltCorrection(store, tank: tank, try decode(SaltCorrectionRequest.self, a)) })
        default: throw ToolError(message: "Unknown tool")
        }
    }

    /// The help files of the web app (`help/help-<language>.md` in the web folder); the path is built only from the fixed languages.
    static func help(_ a: [String: Any], publicDir: String?) throws -> String {
        let language = (a["language"] as? String).flatMap(Language.init(rawValue:)) ?? Language.current
        guard let publicDir,
              let text = try? String(contentsOf: URL(fileURLWithPath: publicDir).appending(path: "help/help-\(language.rawValue).md"), encoding: .utf8)
        else { throw ToolError(message: "The help is not available on this server") }
        let document = HelpDocument(markdown: text)
        if let id = a["page"] as? String, !id.isEmpty {
            guard let page = document.page(id) else {
                throw ToolError(message: "Unknown page „\(id)“; pages: " + document.pages.map(\.id).joined(separator: ", "))
            }
            return try encode(["id": page.id, "title": page.title, "language": language.rawValue, "markdown": page.markdown])
        }
        struct Entry: Encodable { var id: String; var title: String }
        struct List: Encodable { var language: String; var pages: [Entry] }
        return try encode(List(language: language.rawValue, pages: document.search(a["query"] as? String ?? "").map { Entry(id: $0.id, title: $0.title) }))
    }

    /// Unknown salt or product: message for the agent instead of an HTTP error.
    static func saltCall<T>(_ f: () async throws -> T) async throws -> T {
        do { return try await f() } catch let e as HTTPError { throw ToolError(message: e.body ?? "\(e.status)") }
    }

    /// Unix seconds or ISO date (2026-01-31 or with time) → Unix seconds.
    static func time(_ v: Any?) throws -> Double? {
        guard let v else { return nil }
        if let n = v as? Double { return n }
        if let n = v as? Int { return Double(n) }
        guard let s = v as? String else { throw ToolError(message: "Invalid time") }
        if let n = Double(s) { return n }
        let f = ISO8601DateFormatter()
        if let d = f.date(from: s) { return d.timeIntervalSince1970 }
        f.formatOptions = [.withFullDate]
        if let d = f.date(from: s) { return d.timeIntervalSince1970 }
        throw ToolError(message: "Invalid time „\(s)“: use an ISO date (2026-01-31) or Unix seconds")
    }

    static func decode<T: Decodable>(_ type: T.Type, _ a: [String: Any]) throws -> T {
        var b = a
        b.removeValue(forKey: "tank")
        return try JSONDecoder().decode(T.self, from: try JSONSerialization.data(withJSONObject: b))
    }

    /// JSON text of the answer; for each Unix time in `dates` an ISO date is added next to it (`time` → `timeISO`).
    static func encode<T: Encodable>(_ value: T, dates: Set<String> = []) throws -> String {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        var data = try enc.encode(value)
        if !dates.isEmpty {
            func add(_ o: Any) -> Any {
                if var d = o as? [String: Any] {
                    for (k, v) in d { d[k] = add(v) }
                    for k in dates { if let t = d[k] as? Double { d[k + "ISO"] = ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: t)) } }
                    return d
                }
                if let a = o as? [Any] { return a.map(add) }
                return o
            }
            data = try JSONSerialization.data(withJSONObject: add(try JSONSerialization.jsonObject(with: data)), options: [.sortedKeys])
        }
        return String(decoding: data, as: UTF8.self)
    }

    static func describe(_ e: DecodingError) -> String {
        switch e {
        case .keyNotFound(let k, _): "missing “\(k.stringValue)”"
        case .typeMismatch(_, let c), .valueNotFound(_, let c), .dataCorrupted(let c):
            (c.codingPath.map(\.stringValue).joined(separator: ".")).isEmpty ? c.debugDescription : "“\(c.codingPath.map(\.stringValue).joined(separator: "."))”: \(c.debugDescription)"
        @unknown default: "\(e)"
        }
    }

    // MARK: JSON-RPC

    static func rpcResult(_ id: Any?, _ result: [String: Any]) -> [String: Any] { ["jsonrpc": "2.0", "id": id ?? NSNull(), "result": result] }
    static func rpcError(_ id: Any?, _ code: Int, _ message: String) -> [String: Any] {
        ["jsonrpc": "2.0", "id": id ?? NSNull(), "error": ["code": code, "message": message]]
    }
    static func json(_ o: [String: Any]) -> Response {
        let data = (try? JSONSerialization.data(withJSONObject: o)) ?? Data("{}".utf8)
        return Response(status: .ok, headers: [.contentType: "application/json"], body: .init(byteBuffer: ByteBuffer(bytes: data)))
    }

    /// Browsers send `Origin`: only the server's own pages may call /mcp (protection against DNS rebinding, MCP spec).
    static func originMismatch(_ req: Request) -> Response? {
        Authentication.foreignOrigin(req) ? Response(status: .forbidden) : nil
    }
}
