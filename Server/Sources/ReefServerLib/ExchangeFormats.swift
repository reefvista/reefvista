#if canImport(Compression)
import Compression
#else
import CZlib
#endif
import Foundation

// File formats for the export and import of measurements and ICP analyses (since 2026-11-21): CSV, Excel (.xlsx) and a
// small XML tree, without third-party libraries. Excel files are ZIP archives with XML parts (Office Open XML,
// ECMA-376); the archive is written and read here (deflate through Apple's Compression framework, raw DEFLATE).

/// One cell of a table read from or written to a file.
enum Cell: Equatable, Sendable {
    case empty
    case text(String)
    case number(Double)

    var text: String? {
        switch self {
        case .empty: nil
        case .text(let t): t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : t
        case .number(let v): Plain.number(v)
        }
    }
}

/// A table: header row and data rows (CSV file, Excel sheet, repeated XML element, JSON array).
struct Table: Sendable {
    var name: String
    var headers: [String]
    var rows: [[Cell]]
    /// Numbers written as text use a decimal comma (CSV with semicolon or tab, e.g. from German or Italian Excel).
    var decimalComma = false
}

/// Numbers without locale, grouping or exponent („440“, „0.035“, „1.0234“).
enum Plain {
    static func number(_ v: Double) -> String {
        if v == v.rounded(), abs(v) < 1e15 { return String(Int64(v)) }
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.usesGroupingSeparator = false
        f.minimumIntegerDigits = 1
        f.maximumFractionDigits = 10
        return f.string(from: NSNumber(value: v)) ?? String(v)
    }
}

// MARK: - CSV

enum CSV {
    /// UTF-8 with byte order mark (so Excel shows umlauts), CRLF line ends, fields quoted when needed.
    static func write(headers: [String], rows: [[Cell]], separator: Character, decimalComma: Bool) -> Data {
        func field(_ c: Cell) -> String {
            var t: String
            switch c {
            case .empty: return ""
            case .number(let v): t = Plain.number(v); if decimalComma { t = t.replacingOccurrences(of: ".", with: ",") }
            case .text(let s): t = s; if formulaStart(s) { t = "'" + s }   // Excel must not run a note such as „=HYPERLINK(…)“
            }
            if t.contains(separator) || t.contains("\"") || t.contains("\n") || t.contains("\r") {
                t = "\"" + t.replacingOccurrences(of: "\"", with: "\"\"") + "\""
            }
            return t
        }
        var lines = [headers.map { field(.text($0)) }.joined(separator: String(separator))]
        for r in rows { lines.append(r.map(field).joined(separator: String(separator))) }
        return Data("\u{FEFF}".utf8) + Data((lines.joined(separator: "\r\n") + "\r\n").utf8)
    }

    /// Text that a spreadsheet would read as a formula (CSV injection); written with a leading apostrophe, which the import removes.
    static func formulaStart(_ s: String) -> Bool { s.first.map { "=+-@\t\r".contains($0) } ?? false }
    static func withoutFormulaGuard(_ s: String) -> String {
        s.hasPrefix("'") && formulaStart(String(s.dropFirst())) ? String(s.dropFirst()) : s
    }

    /// Reads UTF-8 (with or without BOM), UTF-16 (Excel „Unicode text“) or Windows-1252; separator is detected
    /// from the header line (semicolon, tab or comma).
    static func read(_ data: Data, name: String) throws -> Table {
        var text: String
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            text = String(data: data, encoding: .utf16) ?? ""
        } else {
            text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252) ?? ""
        }
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        let firstLine = text.prefix { $0 != "\n" && $0 != "\r" }
        let counts: [(Character, Int)] = [";", "\t", ","].map { c in (c, firstLine.filter { $0 == c }.count) }
        let separator = counts.max { $0.1 < $1.1 }.flatMap { $0.1 > 0 ? $0.0 : nil } ?? ";"
        var rows = try parse(text, separator: separator)
        while let last = rows.last, last.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) { rows.removeLast() }
        guard !rows.isEmpty else { throw ExchangeError.empty }
        let headers = rows.removeFirst().map { $0.trimmingCharacters(in: .whitespaces) }
        return Table(name: name, headers: headers, rows: rows.map { $0.map { $0.isEmpty ? .empty : .text(withoutFormulaGuard($0)) } },
                     decimalComma: separator == ";" || (separator == "\t" && Self.commaDecimals(rows)))
    }

    /// A tab-separated file has no fixed notation (code review 14): decimal comma when numbers like „9,3“ occur and none like „9.3“.
    static func commaDecimals(_ rows: [[String]]) -> Bool {
        var comma = 0, dot = 0
        for v in rows.prefix(200).joined() {
            let t = v.trimmingCharacters(in: .whitespaces)
            if t.range(of: #"^-?\d+,\d+$"#, options: .regularExpression) != nil { comma += 1 }
            else if t.range(of: #"^-?\d+\.\d+$"#, options: .regularExpression) != nil { dot += 1 }
        }
        return comma > 0 && dot == 0
    }

    /// RFC 4180 with any separator; quoted fields may contain separators, quotes ("") and line breaks.
    static func parse(_ text: String, separator: Character) throws -> [[String]] {
        var rows: [[String]] = [], row: [String] = [], field = "", cells = 0
        var quoted = false, atFieldStart = true
        var it = text.makeIterator()
        var pending: Character?
        while let c = pending ?? it.next() {
            pending = nil
            if quoted {
                if c == "\"" {
                    let next = it.next()
                    if next == "\"" { field.append("\"") } else { quoted = false; pending = next }
                } else { field.append(c) }
                continue
            }
            switch c {
            case "\"" where atFieldStart: quoted = true; atFieldStart = false
            case separator:
                row.append(field); field = ""; atFieldStart = true
                cells += 1; if cells > ExchangeLimit.cells { throw ExchangeError.tooLarge }
            case "\r\n", "\n", "\r":
                row.append(field); rows.append(row); row = []; field = ""; atFieldStart = true
                cells += 1; if cells > ExchangeLimit.cells { throw ExchangeError.tooLarge }
            default: field.append(c); atFieldStart = false
            }
        }
        if !field.isEmpty || !row.isEmpty { row.append(field); rows.append(row) }
        return rows
    }
}

// MARK: - XML tree

/// Minimal XML tree (element names without namespace prefix) for Excel parts and XML imports.
final class XMLNode {
    let name: String
    let attributes: [String: String]
    var children: [XMLNode] = []
    var text = ""
    init(name: String, attributes: [String: String]) { self.name = name; self.attributes = attributes }

    func child(_ n: String) -> XMLNode? { children.first { $0.name == n } }
    func all(_ n: String) -> [XMLNode] { children.filter { $0.name == n } }
    /// Text of this element and all descendants (Excel rich text: several <t> parts).
    var deepText: String { children.isEmpty ? text : text + children.map(\.deepText).joined() }

    /// Own reader instead of Foundation's XMLParser (no libxml2 on Linux, see `XMLReader`).
    static func parse(_ data: Data) throws -> XMLNode { try XMLReader.parse(data) }

    static func local(_ name: String) -> String { name.split(separator: ":").last.map(String.init) ?? name }
}

enum XMLText {
    static func escape(_ s: String) -> String {
        var t = ""
        for c in s.unicodeScalars {
            switch c {
            case "&": t += "&amp;"
            case "<": t += "&lt;"
            case ">": t += "&gt;"
            case "\"": t += "&quot;"
            case "\t", "\n", "\r": t.unicodeScalars.append(c)
            default:
                // Control characters are not allowed in XML 1.0
                if c.value >= 0x20 { t.unicodeScalars.append(c) }
            }
        }
        return t
    }
}

// MARK: - Excel (.xlsx)

enum XLSX {
    struct Sheet {
        var name: String
        var headers: [String]
        var rows: [[Cell]]
        /// Columns whose numbers are Excel dates (shown as „yyyy-mm-dd hh:mm“).
        var dateColumns: Set<Int> = []
        /// Column widths in characters (index → width).
        var widths: [Int: Double] = [:]
    }

    /// Workbook with one sheet each, header row bold and frozen, dates as real Excel dates.
    static func write(_ sheets: [Sheet]) -> Data {
        let ns = #"xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main""#
        let head = #"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>"# + "\n"
        var files: [(String, String)] = []
        let overrides = sheets.indices.map {
            #"<Override PartName="/xl/worksheets/sheet\#($0 + 1).xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>"#
        }.joined()
        files.append(("[Content_Types].xml", head + #"<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>"# + overrides + "</Types>"))
        files.append(("_rels/.rels", head + #"<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>"#))
        let sheetList = sheets.enumerated().map { i, s in
            #"<sheet name="\#(XMLText.escape(sheetName(s.name)))" sheetId="\#(i + 1)" r:id="rId\#(i + 1)"/>"#
        }.joined()
        files.append(("xl/workbook.xml", head + "<workbook \(ns) " + #"xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets>"# + sheetList + "</sheets></workbook>"))
        let rels = sheets.indices.map {
            #"<Relationship Id="rId\#($0 + 1)" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet\#($0 + 1).xml"/>"#
        }.joined() + #"<Relationship Id="rId\#(sheets.count + 1)" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>"#
        files.append(("xl/_rels/workbook.xml.rels", head + #"<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">"# + rels + "</Relationships>"))
        // Styles: 0 normal, 1 bold (header), 2 date and time
        files.append(("xl/styles.xml", head + "<styleSheet \(ns)>" + #"<numFmts count="1"><numFmt numFmtId="164" formatCode="yyyy\-mm\-dd hh:mm"/></numFmts><fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts><fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills><borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="3"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/><xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/><xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/></cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>"#))
        for (i, s) in sheets.enumerated() {
            var x = head + "<worksheet \(ns)>"
            x += #"<sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews>"#
            if !s.widths.isEmpty {
                x += "<cols>" + s.widths.keys.sorted().map { c in
                    #"<col min="\#(c + 1)" max="\#(c + 1)" width="\#(Plain.number(s.widths[c]!))" customWidth="1"/>"#
                }.joined() + "</cols>"
            }
            x += "<sheetData>"
            func cell(_ c: Cell, row: Int, col: Int, header: Bool) -> String {
                let ref = column(col) + String(row)
                switch c {
                case .empty: return ""
                case .text(let t):
                    return #"<c r="\#(ref)" t="inlineStr"\#(header ? #" s="1""# : "")><is><t xml:space="preserve">\#(XMLText.escape(t))</t></is></c>"#
                case .number(let v):
                    return #"<c r="\#(ref)"\#(s.dateColumns.contains(col) ? #" s="2""# : "")><v>\#(Plain.number(v))</v></c>"#
                }
            }
            x += #"<row r="1">"# + s.headers.enumerated().map { cell(.text($1), row: 1, col: $0, header: true) }.joined() + "</row>"
            for (r, cells) in s.rows.enumerated() {
                x += #"<row r="\#(r + 2)">"# + cells.enumerated().map { cell($1, row: r + 2, col: $0, header: false) }.joined() + "</row>"
            }
            x += "</sheetData></worksheet>"
            files.append(("xl/worksheets/sheet\(i + 1).xml", x))
        }
        return Zip.write(files.map { ($0.0, Data($0.1.utf8)) })
    }

    /// „A“ … „Z“, „AA“ … for a 0-based column index.
    static func column(_ i: Int) -> String {
        var n = i + 1, s = ""
        while n > 0 { let r = (n - 1) % 26; s = String(UnicodeScalar(65 + r)!) + s; n = (n - 1) / 26 }
        return s
    }

    /// 0-based column index of a cell reference such as „AB12“.
    /// `nil` for a reference without letters or beyond Excel's last column XFD (16,384 columns), so a forged „ZZZZZZZZZZ1“ can
    /// neither overflow nor make the reader fill millions of empty cells.
    static func columnIndex(_ ref: String) -> Int? {
        var n = 0, letters = 0
        for c in ref.uppercased().unicodeScalars {
            guard c.value >= 65 && c.value <= 90 else { break }
            letters += 1
            guard letters <= 3 else { return nil }
            n = n * 26 + Int(c.value - 64)
        }
        return letters > 0 && n <= maxColumns ? n - 1 : nil
    }
    /// Excel's column limit (XFD).
    static let maxColumns = 16_384

    /// Excel sheet names: at most 31 characters, without : \ / ? * [ ].
    static func sheetName(_ s: String) -> String {
        String(s.filter { !":\\/?*[]".contains($0) }.prefix(31))
    }

    /// All sheets of a workbook as tables (first non-empty row = header row).
    static func read(_ data: Data) throws -> [Table] {
        let files = try Zip.read(data) { $0.hasSuffix(".xml") || $0.hasSuffix(".rels") }   // the workbook needs nothing else
        guard let workbookData = files["xl/workbook.xml"] else { throw ExchangeError.unreadable("Excel") }
        let workbook = try XMLNode.parse(workbookData)
        var targets: [String: String] = [:]
        if let relsData = files["xl/_rels/workbook.xml.rels"] {
            for r in try XMLNode.parse(relsData).all("Relationship") {
                if let id = r.attributes["Id"], let t = r.attributes["Target"] { targets[id] = t }
            }
        }
        var shared: [String] = []
        if let s = files["xl/sharedStrings.xml"] { shared = try XMLNode.parse(s).all("si").map(\.deepText) }
        var tables: [Table] = []
        var total = 0   // cells of all sheets, empty ones filled in before a far cell included (`ExchangeLimit`)
        for (i, sheet) in (workbook.child("sheets")?.all("sheet") ?? []).enumerated() {
            var target = sheet.attributes["id"].flatMap { targets[$0] } ?? "worksheets/sheet\(i + 1).xml"
            if target.hasPrefix("/") { target.removeFirst() } else if !target.hasPrefix("xl/") { target = "xl/" + target }
            guard let sheetData = files[target] else { continue }
            let root = try XMLNode.parse(sheetData)
            var rows: [[Cell]] = []
            for row in root.child("sheetData")?.all("row") ?? [] {
                var cells: [Cell] = []
                for c in row.all("c") {
                    let col: Int
                    if let r = c.attributes["r"] {
                        guard let i = columnIndex(r) else { continue }   // forged reference beyond the last column: skip the cell
                        col = i
                    } else { col = cells.count }
                    guard col < maxColumns else { continue }
                    let v = c.child("v")?.text ?? ""
                    let value: Cell = switch c.attributes["t"] {
                    case "s": Int(v).flatMap { shared.indices.contains($0) ? .text(shared[$0]) : nil } ?? .empty
                    case "inlineStr": .text(c.child("is")?.deepText ?? "")
                    case "str": .text(v)
                    case "b": .text(v == "1" ? "TRUE" : "FALSE")
                    case "e": .empty
                    default: Double(v).map(Cell.number) ?? (v.isEmpty ? .empty : .text(v))
                    }
                    if col >= cells.count {
                        total += col + 1 - cells.count
                        guard total <= ExchangeLimit.cells else { throw ExchangeError.tooLarge }
                    }
                    while cells.count < col { cells.append(.empty) }
                    if cells.count == col { cells.append(value) } else if col < cells.count { cells[col] = value }
                }
                rows.append(cells)
            }
            rows = rows.drop { $0.allSatisfy { $0.text == nil } }.map { $0 }
            while let last = rows.last, last.allSatisfy({ $0.text == nil }) { rows.removeLast() }
            guard !rows.isEmpty else { continue }
            let headers = rows.removeFirst().map { $0.text ?? "" }
            tables.append(Table(name: sheet.attributes["name"] ?? "", headers: headers, rows: rows))
        }
        return tables
    }
}

// MARK: - ZIP

/// ZIP archives (PKWARE APPNOTE): writing with deflate, reading stored and deflated entries (no ZIP64, no encryption).
enum Zip {
    static func write(_ files: [(String, Data)]) -> Data {
        var out = Data(), central = Data()
        let (time, date) = dosTime(Date())
        for (name, content) in files {
            let nameData = Data(name.utf8)
            let crc = crc32(content)
            var method: UInt16 = 8
            var stored = deflate(content)
            if stored == nil || stored!.count >= content.count { method = 0; stored = content }
            let offset = UInt32(out.count)
            var local = Data()
            local.le32(0x0403_4B50); local.le16(20); local.le16(0x0800); local.le16(method); local.le16(time); local.le16(date)
            local.le32(crc); local.le32(UInt32(stored!.count)); local.le32(UInt32(content.count))
            local.le16(UInt16(nameData.count)); local.le16(0)
            out += local + nameData + stored!
            central.le32(0x0201_4B50); central.le16(20); central.le16(20); central.le16(0x0800); central.le16(method)
            central.le16(time); central.le16(date); central.le32(crc); central.le32(UInt32(stored!.count)); central.le32(UInt32(content.count))
            central.le16(UInt16(nameData.count)); central.le16(0); central.le16(0); central.le16(0); central.le16(0); central.le32(0)
            central.le32(offset)
            central += nameData
        }
        let centralOffset = UInt32(out.count)
        out += central
        var end = Data()
        end.le32(0x0605_4B50); end.le16(0); end.le16(0); end.le16(UInt16(files.count)); end.le16(UInt16(files.count))
        end.le32(UInt32(central.count)); end.le32(centralOffset); end.le16(0)
        return out + end
    }

    /// Limits against ZIP bombs: unpacked size of all entries together and number of entries (an Excel file of a few thousand
    /// measurements unpacks to a few MB).
    static let maxUnpackedTotal = 64 * 1024 * 1024, maxEntries = 10_000   // 64 MB: a real workbook of ReefVista data has a few MB (until 2026-12-06 256 MB)

    /// Entries of the archive (only those `wanted` accepts); throws when the declared unpacked sizes exceed `maxUnpackedTotal`.
    /// The declared size bounds what `inflate` produces, so the limit holds even for forged headers.
    static func read(_ data: Data, wanted: (String) -> Bool = { _ in true }) throws -> [String: Data] {
        let b = [UInt8](data)
        func u16(_ i: Int) -> Int { i + 1 < b.count ? Int(b[i]) | Int(b[i + 1]) << 8 : 0 }
        func u32(_ i: Int) -> Int { u16(i) | u16(i + 2) << 16 }
        guard b.count >= 22 else { throw ExchangeError.unreadable("ZIP") }
        var end = b.count - 22
        while end >= 0 && u32(end) != 0x0605_4B50 { end -= 1 }
        guard end >= 0 else { throw ExchangeError.unreadable("ZIP") }
        let count = u16(end + 10)
        guard count <= maxEntries else { throw ExchangeError.unreadable("ZIP") }
        var p = u32(end + 16)
        var files: [String: Data] = [:]
        var total = 0
        for _ in 0..<count {
            guard p + 46 <= b.count, u32(p) == 0x0201_4B50 else { throw ExchangeError.unreadable("ZIP") }
            let method = u16(p + 10), compressed = u32(p + 20), size = u32(p + 24)
            let nameLength = u16(p + 28), extraLength = u16(p + 30), commentLength = u16(p + 32), offset = u32(p + 42)
            guard p + 46 + nameLength <= b.count else { throw ExchangeError.unreadable("ZIP") }
            let name = String(decoding: b[(p + 46)..<(p + 46 + nameLength)], as: UTF8.self)
            p += 46 + nameLength + extraLength + commentLength
            guard wanted(name), offset + 30 <= b.count, u32(offset) == 0x0403_4B50 else { continue }
            total += method == 0 ? compressed : size
            guard total <= maxUnpackedTotal else { throw ExchangeError.unreadable("ZIP") }
            let start = offset + 30 + u16(offset + 26) + u16(offset + 28)
            guard start + compressed <= b.count else { continue }
            let raw = Data(b[start..<(start + compressed)])
            switch method {
            case 0: files[name] = raw
            case 8: if let d = inflate(raw, size: size) { files[name] = d }
            default: continue
            }
        }
        return files
    }

    static func deflate(_ d: Data) -> Data? {
        guard !d.isEmpty else { return Data() }
        #if !canImport(Compression)
        return zlibDeflate(d)
        #else
        let capacity = d.count + 1024
        var out = [UInt8](repeating: 0, count: capacity)
        let n = d.withUnsafeBytes { src in
            compression_encode_buffer(&out, capacity, src.bindMemory(to: UInt8.self).baseAddress!, d.count, nil, COMPRESSION_ZLIB)
        }
        return n == 0 ? nil : Data(out[0..<n])
        #endif
    }

    static func inflate(_ d: Data, size: Int) -> Data? {
        guard size > 0 else { return Data() }
        guard !d.isEmpty, size < 512 * 1024 * 1024 else { return nil }
        #if !canImport(Compression)
        return zlibInflate(d, size: size)
        #else
        var out = [UInt8](repeating: 0, count: size)
        let n = d.withUnsafeBytes { src in
            compression_decode_buffer(&out, size, src.bindMemory(to: UInt8.self).baseAddress!, d.count, nil, COMPRESSION_ZLIB)
        }
        return n == size ? Data(out) : nil
        #endif
    }

    #if !canImport(Compression)
    // Linux: raw Deflate (RFC 1951, as in ZIP and like COMPRESSION_ZLIB on macOS) with the system zlib; windowBits -15 = no header.
    static func zlibDeflate(_ d: Data) -> Data? {
        var stream = z_stream()
        guard deflateInit2_(&stream, Z_DEFAULT_COMPRESSION, Z_DEFLATED, -15, 8, Z_DEFAULT_STRATEGY,
                            ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { return nil }
        defer { deflateEnd(&stream) }
        let capacity = Int(deflateBound(&stream, uLong(d.count)))
        var input = [UInt8](d), out = [UInt8](repeating: 0, count: capacity)
        let result = input.withUnsafeMutableBufferPointer { src in
            out.withUnsafeMutableBufferPointer { dst in
                stream.next_in = src.baseAddress; stream.avail_in = uInt(src.count)
                stream.next_out = dst.baseAddress; stream.avail_out = uInt(dst.count)
                return CZlib.deflate(&stream, Z_FINISH)
            }
        }
        guard result == Z_STREAM_END else { return nil }
        return Data(out[0..<Int(stream.total_out)])
    }

    static func zlibInflate(_ d: Data, size: Int) -> Data? {
        var stream = z_stream()
        guard inflateInit2_(&stream, -15, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { return nil }
        defer { inflateEnd(&stream) }
        var input = [UInt8](d), out = [UInt8](repeating: 0, count: size)
        let result = input.withUnsafeMutableBufferPointer { src in
            out.withUnsafeMutableBufferPointer { dst in
                stream.next_in = src.baseAddress; stream.avail_in = uInt(src.count)
                stream.next_out = dst.baseAddress; stream.avail_out = uInt(dst.count)
                return CZlib.inflate(&stream, Z_FINISH)
            }
        }
        return result == Z_STREAM_END && Int(stream.total_out) == size ? Data(out) : nil
    }
    #endif

    static let crcTable: [UInt32] = (0..<256).map { i -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 { c = c & 1 != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }

    static func crc32(_ d: Data) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        for byte in d { c = crcTable[Int((c ^ UInt32(byte)) & 0xFF)] ^ (c >> 8) }
        return c ^ 0xFFFF_FFFF
    }

    static func dosTime(_ date: Date) -> (UInt16, UInt16) {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let time = UInt16((c.hour ?? 0) << 11 | (c.minute ?? 0) << 5 | (c.second ?? 0) / 2)
        let day = UInt16(max(0, (c.year ?? 1980) - 1980) << 9 | (c.month ?? 1) << 5 | (c.day ?? 1))
        return (time, day)
    }
}

private extension Data {
    mutating func le16(_ v: UInt16) { append(UInt8(v & 0xFF)); append(UInt8(v >> 8)) }
    mutating func le32(_ v: UInt32) { le16(UInt16(v & 0xFFFF)); le16(UInt16(v >> 16)) }
}
