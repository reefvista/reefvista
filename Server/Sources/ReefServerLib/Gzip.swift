import Foundation
import Hummingbird
import Synchronization

/// Compresses responses with gzip when the client accepts it (since 2026-12-06): the web app and the API are text and shrink to about a
/// quarter (app.js 400 → 120 KB, test instructions 500 → 120 KB), which matters most on a phone away from home. Deflate and CRC-32 are the
/// ones of the XLSX export (`Zip`), so no dependency is added. Only complete answers with status 200 and a known length of at least 1 KB;
/// downloads (exports, backups), streams and answers that carry a secret (setup, password, MCP keys) stay as they are. Static files
/// (with an ETag) are compressed once and kept.
public struct GzipMiddleware: RouterMiddleware {
    public typealias Context = ReefRequestContext
    public init() {}

    static let minimumSize = 1024
    static let types = ["text/", "application/json", "application/javascript", "application/manifest+json", "image/svg+xml"]
    /// Answers that may contain a secret next to text sent by the client are not compressed (BREACH)
    static let excludedPaths = ["/api/setup", "/api/password", "/api/mcp-tokens", "/api/login"]
    /// Compressed static files by path, with the ETag they belong to
    static let cache = Mutex<[String: (etag: String, data: Data)]>([:])
    static let cacheLimit = 64

    public func handle(_ request: Request, context: Context, next: (Request, Context) async throws -> Response) async throws -> Response {
        var response = try await next(request, context)
        guard request.method == .get, Self.acceptsGzip(request.headers[.acceptEncoding]),
              response.status == .ok, response.headers[.contentEncoding] == nil,
              let length = response.body.contentLength, length >= Self.minimumSize,
              let type = response.headers[.contentType]?.lowercased(), Self.types.contains(where: { type.hasPrefix($0) }),
              !Self.excludedPaths.contains(where: { request.uri.path.hasPrefix($0) }) else { return response }
        let path = request.uri.path, etag = response.headers[.eTag]
        let gz: Data
        if let etag, let hit = Self.cache.withLock({ $0[path] }), hit.etag == etag {
            gz = hit.data
        } else {
            let collector = Collector()
            try await response.body.write(collector)
            guard let packed = Self.gzip(Data(buffer: collector.buffer.withLock { $0 })), packed.count < length else {
                response.body = ResponseBody(byteBuffer: collector.buffer.withLock { $0 })
                return response
            }
            gz = packed
            // kept per spelling of the path („/app.js“, „//app.js“, „/APP.JS“ … reach the same file): at most `cacheLimit` entries,
            // so endless spellings cannot fill the memory (security review 2026-12-06)
            if let etag {
                Self.cache.withLock { c in
                    if c.count >= Self.cacheLimit { c.removeAll() }
                    c[path] = (etag, packed)
                }
            }
        }
        response.body = ResponseBody(byteBuffer: ByteBuffer(bytes: gz))
        response.headers[.contentEncoding] = "gzip"
        response.headers[.contentLength] = String(gz.count)
        response.headers[.vary] = "Accept-Encoding"
        // the compressed file is another representation: a strong ETag becomes weak (RFC 9110)
        if let etag, !etag.hasPrefix("W/") { response.headers[.eTag] = "W/" + etag }
        return response
    }

    /// `Accept-Encoding` names gzip without `q=0`.
    static func acceptsGzip(_ header: String?) -> Bool {
        guard let header else { return false }
        return header.lowercased().split(separator: ",").contains { part in
            let p = part.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
            guard p.first == "gzip" || p.first == "*" else { return false }
            let q = p.dropFirst().first { $0.hasPrefix("q=") }.flatMap { Double($0.dropFirst(2)) } ?? 1
            return q > 0
        }
    }

    /// gzip (RFC 1952): header, raw Deflate, CRC-32 and length.
    static func gzip(_ d: Data) -> Data? {
        guard let deflated = Zip.deflate(d) else { return nil }
        var out = Data([0x1f, 0x8b, 8, 0, 0, 0, 0, 0, 0, 0xff])
        out.append(deflated)
        for v in [Zip.crc32(d), UInt32(truncatingIfNeeded: d.count)] { withUnsafeBytes(of: v.littleEndian) { out.append(contentsOf: $0) } }
        return out
    }

    /// Collects a response body (the box keeps the bytes, whatever the body does with the writer).
    final class Collector: ResponseBodyWriter, Sendable {
        let buffer = Mutex(ByteBuffer())
        func write(_ b: ByteBuffer) async throws { buffer.withLock { _ = $0.writeImmutableBuffer(b) } }
        func finish(_ trailingHeaders: HTTPFields?) async throws {}
    }
}
