import Foundation

/// Small, non-validating XML reader for the Excel parts and XML imports (since 2026-11-30). It replaces Foundation's `XMLParser`,
/// which on Linux links libxml2 – whose library name changed between distributions (`libxml2.so.2` up to Ubuntu 24.04 and
/// Debian 13, `libxml2.so.16` from Ubuntu 26.04), so one Linux build could not run on both. Without it the server needs no libxml2.
///
/// Reads elements, attributes, text, CDATA, character references and the five predefined entities (XML 1.0, §4.6). It skips the
/// XML declaration, processing instructions, comments and the document type declaration; entities declared there are not expanded
/// and external entities are never loaded (left as written). Encoding: UTF-8 (with or without BOM), UTF-16 with BOM, and the
/// single-byte encodings named in the declaration (ISO-8859-1, Windows-1252, US-ASCII).
enum XMLReader {
    /// Deepest element nesting accepted (the tree is walked recursively elsewhere).
    static let maxDepth = 512
    /// Elements in one document (a measurement export has some ten thousand): each costs memory, and a file of tiny elements
    /// otherwise grew to gigabytes before any other limit was checked (security report 2026-12-06).
    static let maxElements = 1_000_000

    static func parse(_ data: Data) throws -> XMLNode {
        var r = Reader(bytes: decode(data))
        return try r.document()
    }

    /// Bytes as UTF-8.
    static func decode(_ data: Data) -> [UInt8] {
        let b = [UInt8](data)
        if b.starts(with: [0xEF, 0xBB, 0xBF]) { return Array(b.dropFirst(3)) }
        if b.starts(with: [0xFF, 0xFE]) || b.starts(with: [0xFE, 0xFF]) {
            return Array((String(data: data, encoding: .utf16) ?? "").utf8)
        }
        // encoding named in the declaration <?xml … encoding="…"?>
        if b.starts(with: Array("<?xml".utf8)), let end = b.firstIndex(of: UInt8(ascii: ">")) {
            let decl = String(decoding: b[..<end], as: UTF8.self).lowercased()
            if let range = decl.range(of: #"encoding\s*=\s*["']([^"']+)["']"#, options: .regularExpression) {
                let name = decl[range].split(whereSeparator: { $0 == "\"" || $0 == "'" }).dropFirst().first.map(String.init) ?? ""
                let single: String.Encoding? = switch name {
                case "iso-8859-1", "latin1", "iso8859-1": .isoLatin1
                case "windows-1252", "cp1252": .windowsCP1252
                case "us-ascii", "ascii": .ascii
                default: nil
                }
                if let single, let s = String(data: data, encoding: single) { return Array(s.utf8) }
            }
        }
        return b
    }

    private struct Reader {
        let bytes: [UInt8]
        var i = 0
        var elements = 0

        init(bytes: [UInt8]) { self.bytes = bytes }

        func fail(_ why: String) -> Error { ExchangeError.unreadable("XML (\(why))") }
        var atEnd: Bool { i >= bytes.count }
        func peek(_ s: String) -> Bool { bytes[i...].starts(with: Array(s.utf8)) }

        /// Skips to just after `marker`; false if it never comes.
        mutating func skip(past marker: String) -> Bool {
            let m = Array(marker.utf8)
            while i + m.count <= bytes.count {
                if bytes[i] == m[0], bytes[i..<(i + m.count)].elementsEqual(m) { i += m.count; return true }
                i += 1
            }
            i = bytes.count
            return false
        }

        mutating func skipSpace() { while !atEnd, Self.isSpace(bytes[i]) { i += 1 } }
        static func isSpace(_ c: UInt8) -> Bool { c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D }

        /// Declaration, comments, processing instructions and the DOCTYPE before or after the root element.
        mutating func skipMisc() throws {
            while true {
                skipSpace()
                if atEnd { return }
                if peek("<?") { guard skip(past: "?>") else { throw fail("processing instruction") } }
                else if peek("<!--") { guard skip(past: "-->") else { throw fail("comment") } }
                else if peek("<!DOCTYPE") || peek("<!doctype") { try skipDoctype() }
                else { return }
            }
        }

        /// DOCTYPE with an optional internal subset in [ … ] (quoted strings may contain brackets).
        mutating func skipDoctype() throws {
            var depth = 0
            var quote: UInt8? = nil
            while !atEnd {
                let c = bytes[i]; i += 1
                if let q = quote { if c == q { quote = nil }; continue }
                switch c {
                case UInt8(ascii: "\""), UInt8(ascii: "'"): quote = c
                case UInt8(ascii: "["): depth += 1
                case UInt8(ascii: "]"): depth -= 1
                case UInt8(ascii: ">") where depth <= 0: return
                default: break
                }
            }
            throw fail("DOCTYPE")
        }

        mutating func name() throws -> String {
            let start = i
            while !atEnd {
                let c = bytes[i]
                if Self.isSpace(c) || c == UInt8(ascii: ">") || c == UInt8(ascii: "/") || c == UInt8(ascii: "=") { break }
                i += 1
            }
            guard i > start else { throw fail("name") }
            return String(decoding: bytes[start..<i], as: UTF8.self)
        }

        mutating func document() throws -> XMLNode {
            try skipMisc()
            guard !atEnd, bytes[i] == UInt8(ascii: "<") else { throw fail("no element") }
            let root = try element()
            try skipMisc()
            guard atEnd else { throw fail("content after the root element") }
            return root
        }

        /// One element with everything inside; iterative, so deep nesting cannot overflow the stack here.
        mutating func element() throws -> XMLNode {
            var stack: [(node: XMLNode, raw: String)] = []
            while true {
                guard !atEnd else { throw fail("unclosed element \(stack.last?.raw ?? "")") }
                if bytes[i] == UInt8(ascii: "<") {
                    if peek("</") {
                        i += 2
                        let n = try name()
                        skipSpace()
                        guard !atEnd, bytes[i] == UInt8(ascii: ">") else { throw fail("end tag") }
                        i += 1
                        guard let open = stack.popLast(), open.raw == n else { throw fail("end tag \(n) does not match") }
                        if stack.isEmpty { return open.node }
                    } else if peek("<!--") {
                        guard skip(past: "-->") else { throw fail("comment") }
                    } else if peek("<![CDATA[") {
                        i += 9
                        let start = i
                        guard skip(past: "]]>") else { throw fail("CDATA") }
                        stack.last?.node.text += String(decoding: bytes[start..<(i - 3)], as: UTF8.self)
                    } else if peek("<?") {
                        guard skip(past: "?>") else { throw fail("processing instruction") }
                    } else if peek("<!") {
                        throw fail("declaration inside an element")
                    } else {
                        i += 1
                        let raw = try name()
                        var attributes: [String: String] = [:]
                        var selfClosing = false
                        while true {
                            skipSpace()
                            guard !atEnd else { throw fail("start tag \(raw)") }
                            if bytes[i] == UInt8(ascii: ">") { i += 1; break }
                            if peek("/>") { i += 2; selfClosing = true; break }
                            let key = try name()
                            skipSpace()
                            guard !atEnd, bytes[i] == UInt8(ascii: "=") else { throw fail("attribute \(key)") }
                            i += 1
                            skipSpace()
                            guard !atEnd, bytes[i] == UInt8(ascii: "\"") || bytes[i] == UInt8(ascii: "'") else { throw fail("attribute \(key)") }
                            let q = bytes[i]; i += 1
                            let start = i
                            while !atEnd, bytes[i] != q { i += 1 }
                            guard !atEnd else { throw fail("attribute \(key)") }
                            // attribute value normalization (§3.3.3): white space characters become spaces
                            let value = Self.unescape(bytes[start..<i]).map { $0 == "\t" || $0 == "\n" ? " " : $0 }
                            attributes[XMLNode.local(key)] = String(value)
                            i += 1
                        }
                        elements += 1
                        guard elements <= XMLReader.maxElements else { throw fail("too many elements") }
                        let node = XMLNode(name: XMLNode.local(raw), attributes: attributes)
                        stack.last?.node.children.append(node)
                        if selfClosing {
                            if stack.isEmpty { return node }
                        } else {
                            stack.append((node, raw))
                            guard stack.count <= XMLReader.maxDepth else { throw fail("nested too deeply") }
                        }
                    }
                } else {
                    let start = i
                    while !atEnd, bytes[i] != UInt8(ascii: "<") { i += 1 }
                    guard let current = stack.last else { throw fail("text outside an element") }
                    current.node.text += Self.unescape(bytes[start..<i])
                }
            }
        }

        /// Text with references resolved and line ends normalized (§2.11); unknown entities stay as written.
        static func unescape(_ s: ArraySlice<UInt8>) -> String {
            var text = String(decoding: s, as: UTF8.self)
            // on the bytes: in a Swift String "\r\n" is one character, so contains("\r") would miss it
            if s.contains(0x0D) { text = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n") }
            guard text.contains("&") else { return text }
            var out = ""
            var rest = Substring(text)
            while let amp = rest.firstIndex(of: "&") {
                out += rest[..<amp]
                let after = rest[rest.index(after: amp)...]
                // look for „;“ only within the longest reference (one pass; searching the whole rest made many „&“ quadratic)
                guard let semi = after.prefix(11).firstIndex(of: ";") else {
                    out += "&"; rest = after; continue
                }
                let ref = after[..<semi]
                var replacement: String? = switch ref {
                case "lt": "<"
                case "gt": ">"
                case "amp": "&"
                case "quot": "\""
                case "apos": "'"
                default: nil
                }
                if replacement == nil, ref.hasPrefix("#") {
                    let code = ref.hasPrefix("#x") || ref.hasPrefix("#X") ? UInt32(ref.dropFirst(2), radix: 16) : UInt32(ref.dropFirst(), radix: 10)
                    if let code, let u = Unicode.Scalar(code) { replacement = String(Character(u)) }
                }
                if let replacement { out += replacement; rest = after[after.index(after: semi)...] }
                else { out += "&"; rest = after }
            }
            return out + rest
        }
    }
}
