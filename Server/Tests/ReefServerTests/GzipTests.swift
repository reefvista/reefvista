import Foundation
import Hummingbird
import HummingbirdTesting
import Testing
@testable import ReefServerLib

/// gzip of answers (since 2026-12-06): smaller, the same content after unpacking, only when the client accepts it.
@Suite("Gzip")
struct GzipTests {
    /// Unpacks gzip as written by `GzipMiddleware.gzip` (10-byte header, raw Deflate, CRC-32, length).
    func gunzip(_ d: Data) throws -> Data {
        #expect(d.prefix(3) == Data([0x1f, 0x8b, 8]))
        let size = d.suffix(4).enumerated().reduce(0) { $0 | Int($1.element) << (8 * $1.offset) }
        let raw = try #require(Zip.inflate(d.dropFirst(10).dropLast(8), size: size))
        let crc = d.suffix(8).prefix(4).enumerated().reduce(UInt32(0)) { $0 | UInt32($1.element) << (8 * UInt32($1.offset)) }
        #expect(crc == Zip.crc32(raw))
        return raw
    }

    @Test func answersAndFilesAreCompressed() async throws {
        let store = try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-gzip-\(UUID().uuidString).sqlite").path)
        let dir = FileManager.default.temporaryDirectory.appending(path: "reefvista-gzip-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let script = String(repeating: "const value = 'invented test content';\n", count: 200)
        try script.write(to: dir.appending(path: "app.js"), atomically: true, encoding: .utf8)
        let app = Application(router: API.router(store: store, publicDir: dir.path, access: .noLogin))
        let gzip: HTTPFields = [.acceptEncoding: "gzip, deflate, br"]
        try await app.test(.router) { client in
            let plain = try await client.execute(uri: "/api/additional-parameters", method: .get) { r in
                #expect(r.headers[.contentEncoding] == nil)
                return Data(buffer: r.body)
            }
            #expect(plain.count > GzipMiddleware.minimumSize)
            let packed = try await client.execute(uri: "/api/additional-parameters", method: .get, headers: gzip) { r in
                #expect(r.headers[.contentEncoding] == "gzip" && r.headers[.vary] == "Accept-Encoding")
                let d = Data(buffer: r.body)
                #expect(d.count < plain.count / 2 && Int(r.headers[.contentLength] ?? "") == d.count)
                return d
            }
            // the same content (keys of JSON objects may come in another order)
            let json = { (d: Data) in try JSONSerialization.jsonObject(with: d) as? NSArray }
            #expect(try json(gunzip(packed)) == json(plain) && json(plain) != nil)
            // a static file twice: the second answer comes from the kept copy and is the same
            var files: [Data] = []
            for _ in 0..<2 {
                files.append(try await client.execute(uri: "/app.js", method: .get, headers: gzip) { r in
                    #expect(r.status == .ok && r.headers[.contentEncoding] == "gzip")
                    return Data(buffer: r.body)
                })
            }
            #expect(try String(decoding: gunzip(files[0]), as: UTF8.self) == script && files[0] == files[1])
            // not accepted (q=0) or a small answer: unchanged
            try await client.execute(uri: "/app.js", method: .get, headers: [.acceptEncoding: "gzip;q=0, identity"]) { r in
                #expect(r.headers[.contentEncoding] == nil && String(buffer: r.body) == script)
            }
            // endless spellings of the same path do not fill the memory
            for i in 1...(GzipMiddleware.cacheLimit + 10) {
                try await client.execute(uri: String(repeating: "/", count: i) + "app.js", method: .get, headers: gzip) { #expect($0.status == .ok) }
            }
            #expect(GzipMiddleware.cache.withLock { $0.count } <= GzipMiddleware.cacheLimit)
            try await client.execute(uri: "/api/health", method: .get, headers: gzip) { r in
                #expect(r.headers[.contentEncoding] == nil && String(buffer: r.body) == "ok")
            }
        }
    }

    @Test func acceptEncodingHeader() {
        #expect(GzipMiddleware.acceptsGzip("gzip, deflate, br") && GzipMiddleware.acceptsGzip("br;q=1.0, gzip;q=0.8") && GzipMiddleware.acceptsGzip("*"))
        #expect(!GzipMiddleware.acceptsGzip(nil) && !GzipMiddleware.acceptsGzip("br") && !GzipMiddleware.acceptsGzip("gzip;q=0"))
    }
}
