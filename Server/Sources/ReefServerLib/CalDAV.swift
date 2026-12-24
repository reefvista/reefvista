import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking  // URLSession on Linux
#endif

// CalDAV client (RFC 4791, since 2026-12-16): the server itself writes the water change and the days of a correction into a calendar
// of the user (iCloud, Nextcloud, Fastmail, Synology, mailbox.org …), so no device has to run. Google (OAuth only), Outlook and Proton
// (no CalDAV) are not supported; they keep the calendar file. Only what is needed: find the calendars (PROPFIND), make one
// (MKCALENDAR), write (PUT) and delete (DELETE) single events. No dependency beyond URLSession and the own XML reader.

public enum CalDAVError: Error, Equatable {
    /// Address not https (http only in the home network), or a link of the server to another domain.
    case badAddress
    /// 401: user name or password wrong.
    case unauthorized
    /// 403: the calendar may not be written (shared read-only, birthdays).
    case readOnly
    /// No CalDAV account found at this address.
    case notCalDAV
    case http(Int)
    /// Answer larger than `CalDAVClient.maxBytes`.
    case tooLarge
}

/// One HTTP exchange; the default goes over URLSession without following redirects (the client follows them itself, keeping method
/// and body, and only within the allowed hosts). Tests pass a fake CalDAV server.
public typealias CalDAVTransport = @Sendable (URLRequest) async throws -> (status: Int, headers: [String: String], body: Data)

public struct CalDAVCalendar: Codable, Sendable, Equatable {
    public var href: String
    public var name: String
}

public struct CalDAVClient: Sendable {
    static let maxBytes = 4_000_000
    static let maxRedirects = 5
    let base: URL
    let user: String
    let password: String
    let transport: CalDAVTransport

    init(base: URL, user: String, password: String, transport: @escaping CalDAVTransport = CalDAVClient.urlSession) throws {
        guard Self.acceptable(base) else { throw CalDAVError.badAddress }
        self.base = base; self.user = user; self.password = password; self.transport = transport
    }

    /// The account's address: https, or http only for a server in the home network (a Nextcloud on the NAS).
    static func acceptable(_ u: URL) -> Bool {
        guard let host = u.host?.lowercased(), !host.isEmpty, u.user == nil, u.password == nil else { return false }
        return u.scheme == "https" || (u.scheme == "http" && homeNetwork(host))
    }

    /// Names of the local network and private addresses – not every IP address (`Authentication.localHost` accepts any).
    static func homeNetwork(_ h: String) -> Bool {
        let parts = h.split(separator: ".").compactMap { Int($0) }
        if parts.count == 4, h.split(separator: ".").count == 4 {
            let (a, b) = (parts[0], parts[1])
            return a == 10 || a == 127 || (a == 172 && (16...31).contains(b)) || (a == 192 && b == 168)
        }
        if h.contains(":") { return h == "::1" || h.hasPrefix("[::1]") || h.hasPrefix("fd") || h.hasPrefix("[fd") || h.hasPrefix("fc") || h.hasPrefix("[fc") }
        return Authentication.localHost(h)
    }

    /// Links in answers and redirects may lead to the same host or to another host of the same domain (iCloud answers
    /// caldav.icloud.com with p52-caldav.icloud.com), never elsewhere: the server sends the password with each request.
    func allowed(_ u: URL) -> Bool {
        guard Self.acceptable(u), u.scheme == base.scheme || u.scheme == "https", let h = u.host?.lowercased(),
              let own = base.host?.lowercased() else { return false }
        if h == own { return true }
        let labels = own.split(separator: ".")
        guard labels.count >= 3 else { return false }   // „example.com“: only itself; „caldav.icloud.com“: *.icloud.com
        // not across a public suffix such as co.uk or com.au („example.co.uk“ must not open *.co.uk)
        let parent = labels.dropFirst()
        if parent.count == 2, parent.last!.count == 2, ["co", "com", "net", "org", "ac", "gov", "edu", "or", "ne", "go"].contains(String(parent.first!)) {
            return false
        }
        // nor across a domain whose subdomains belong to different people (dynamic DNS, hosting): „abc.myfritz.net“ opens only itself
        let domain = parent.joined(separator: ".")
        if Self.sharedDomains.contains(where: { domain == $0 || domain.hasSuffix("." + $0) }) { return false }
        return h.hasSuffix("." + domain)
    }

    /// Domains whose subdomains are handed out to many users (dynamic DNS, NAS access, hosting, tunnels; code review 2026-12-17).
    static let sharedDomains = ["myfritz.net", "duckdns.org", "dyndns.org", "dynv6.net", "ddns.net", "no-ip.org", "no-ip.com", "noip.me",
                                "hopto.org", "zapto.org", "freeddns.org", "synology.me", "quickconnect.to", "myqnapcloud.com", "ts.net",
                                "github.io", "gitlab.io", "netlify.app", "vercel.app", "herokuapp.com", "ngrok.io", "ngrok-free.app",
                                "trycloudflare.com", "nabu.casa", "duckdns.com"]

    public static let urlSession: CalDAVTransport = { request in
        let (data, h) = try await LimitedLoad.run(request, maxBytes: maxBytes)
        var headers: [String: String] = [:]
        for (k, v) in h.allHeaderFields { if let k = k as? String, let v = v as? String { headers[k.lowercased()] = v } }
        return (h.statusCode, headers, data)
    }

    func send(_ method: String, _ url: URL, body: String? = nil, depth: String? = nil,
              contentType: String = "application/xml; charset=utf-8") async throws -> (status: Int, url: URL, body: Data) {
        var url = url
        for _ in 0...Self.maxRedirects {
            guard allowed(url) else { throw CalDAVError.badAddress }
            var r = URLRequest(url: url, timeoutInterval: 30)
            r.httpMethod = method
            r.setValue("Basic " + Data("\(user):\(password)".utf8).base64EncodedString(), forHTTPHeaderField: "Authorization")
            r.setValue("reefserver", forHTTPHeaderField: "User-Agent")
            if let depth { r.setValue(depth, forHTTPHeaderField: "Depth") }
            if let body { r.httpBody = Data(body.utf8); r.setValue(contentType, forHTTPHeaderField: "Content-Type") }
            let (status, headers, data) = try await transport(r)
            guard data.count <= Self.maxBytes else { throw CalDAVError.tooLarge }
            // 303 asks for a GET elsewhere, which none of these requests wants: it ends as an HTTP error (code review 2026-12-17)
            if [301, 302, 307, 308].contains(status), let to = headers["location"].flatMap({ URL(string: $0, relativeTo: url)?.absoluteURL }) {
                url = to; continue
            }
            if status == 401 { throw CalDAVError.unauthorized }
            if status == 403 { throw CalDAVError.readOnly }
            return (status, url, data)
        }
        throw CalDAVError.badAddress
    }

    // MARK: Finding the calendars

    /// The calendar home: current-user-principal, then its calendar-home-set (RFC 6764 §6, RFC 4791 §6.2.1). Tries the given address,
    /// then `/.well-known/caldav` on the same host (Nextcloud, Synology).
    func home() async throws -> URL {
        var principal: URL?, unreachable: Error?
        for start in [base, URL(string: "/.well-known/caldav", relativeTo: base)!.absoluteURL] where principal == nil {
            do {
                let r = try await propfind(start, props: "<d:current-user-principal/>", depth: "0")
                principal = r.first.flatMap { Self.find($0.prop, "current-user-principal")?.child("href") }
                    .flatMap { URL(string: Self.text($0), relativeTo: r.first!.base)?.absoluteURL }
            } catch CalDAVError.unauthorized { throw CalDAVError.unauthorized } catch CalDAVError.readOnly { throw CalDAVError.unauthorized }
            catch is CalDAVError {} catch is ExchangeError {} catch { unreachable = error }   // no answer at all: say so, not „no CalDAV“
        }
        guard let principal else { throw unreachable ?? CalDAVError.notCalDAV }
        let r = try await propfind(principal, props: "<c:calendar-home-set/>", depth: "0")
        guard let first = r.first, let href = Self.find(first.prop, "calendar-home-set")?.child("href"),
              let home = URL(string: Self.text(href), relativeTo: first.base)?.absoluteURL else { throw CalDAVError.notCalDAV }
        return home
    }

    /// Calendars that take events (VEVENT), with their names.
    func calendars() async throws -> [CalDAVCalendar] {
        let home = try await home()
        let r = try await propfind(home, props: "<d:resourcetype/><d:displayname/><c:supported-calendar-component-set/><d:current-user-privilege-set/>",
                                   depth: "1")
        return r.compactMap { item in
            // a calendar, on a host the password may go to
            guard Self.find(item.prop, "resourcetype")?.child("calendar") != nil, allowed(item.href) else { return nil }
            if let set = Self.find(item.prop, "supported-calendar-component-set"), !set.all("comp").isEmpty,
               !set.all("comp").contains(where: { $0.attributes["name"]?.uppercased() == "VEVENT" }) { return nil }
            // only calendars this account may write (not shared read-only ones or Nextcloud's birthdays); without the property: offered
            if let rights = Self.find(item.prop, "current-user-privilege-set") {
                let granted = Set(rights.all("privilege").flatMap { $0.children.map(\.name) })
                guard !granted.isDisjoint(with: ["all", "write", "write-content", "bind"]) else { return nil }
            }
            let name = Self.find(item.prop, "displayname").map(Self.text) ?? ""
            return CalDAVCalendar(href: item.href.absoluteString, name: name.isEmpty ? item.href.lastPathComponent : name)
        }
    }

    /// A new calendar for events in the home (MKCALENDAR, RFC 4791 §5.3.1).
    func makeCalendar(named name: String) async throws -> CalDAVCalendar {
        let url = try await home().appending(path: UUID().uuidString.lowercased() + "/")
        let body = """
            <?xml version="1.0" encoding="utf-8"?><c:mkcalendar xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav"><d:set><d:prop>\
            <d:displayname>\(Self.xmlEscape(name))</d:displayname><c:supported-calendar-component-set><c:comp name="VEVENT"/>\
            </c:supported-calendar-component-set></d:prop></d:set></c:mkcalendar>
            """
        let r = try await send("MKCALENDAR", url, body: body)
        guard (200..<300).contains(r.status) else { throw CalDAVError.http(r.status) }
        return CalDAVCalendar(href: r.url.absoluteString, name: name)
    }

    // MARK: Events

    /// Writes one event (a whole VCALENDAR) as `<name>.ics` into the calendar, replacing what is there; returns its address.
    func put(calendar: String, name: String, ics: String) async throws -> String {
        guard let cal = URL(string: calendar) else { throw CalDAVError.badAddress }
        let url = (cal.absoluteString.hasSuffix("/") ? cal : URL(string: cal.absoluteString + "/")!).appending(path: name + ".ics")
        let r = try await send("PUT", url, body: ics, contentType: "text/calendar; charset=utf-8")
        guard (200..<300).contains(r.status) else { throw CalDAVError.http(r.status) }
        return r.url.absoluteString
    }

    /// Paths of the resources in a calendar (PROPFIND, depth 1), percent-decoded.
    func events(in calendar: String) async throws -> Set<String> {
        guard let url = URL(string: calendar) else { throw CalDAVError.badAddress }
        let items = try await propfind(url, props: "<d:getetag/>", depth: "1")
        return Set(items.map { $0.href.path.removingPercentEncoding ?? $0.href.path })
    }

    /// Deletes one event; already gone (404, 410) counts as done.
    func delete(_ href: String) async throws {
        guard let url = URL(string: href) else { throw CalDAVError.badAddress }
        let r = try await send("DELETE", url)
        guard (200..<300).contains(r.status) || r.status == 404 || r.status == 410 else { throw CalDAVError.http(r.status) }
    }

    // MARK: XML

    struct Item { var href: URL; var base: URL; var prop: XMLNode }

    func propfind(_ url: URL, props: String, depth: String) async throws -> [Item] {
        let body = """
            <?xml version="1.0" encoding="utf-8"?><d:propfind xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav"><d:prop>\(props)</d:prop></d:propfind>
            """
        let r = try await send("PROPFIND", url, body: body, depth: depth)
        guard r.status == 207 else { throw r.status == 404 ? CalDAVError.notCalDAV : CalDAVError.http(r.status) }
        let root = try XMLReader.parse(r.body)
        guard root.name == "multistatus" else { throw CalDAVError.notCalDAV }
        return root.all("response").compactMap { resp in
            guard let href = resp.child("href").flatMap({ URL(string: Self.text($0), relativeTo: r.url)?.absoluteURL }) else { return nil }
            // only the properties found (status 200); a 404 propstat lists what the server does not have
            let found = resp.all("propstat").first { ($0.child("status").map(Self.text) ?? "").contains(" 200") }
            guard let prop = found?.child("prop") else { return nil }
            return Item(href: href, base: r.url, prop: prop)
        }
    }

    static func find(_ n: XMLNode, _ name: String) -> XMLNode? { n.children.first { $0.name == name } }
    static func text(_ n: XMLNode) -> String { n.deepText.trimmingCharacters(in: .whitespacesAndNewlines) }
    static func xmlEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }
}

/// One request whose answer is stopped as soon as it is larger than `maxBytes` (an endless answer used to fill the memory; code review
/// 2026-12-24). Redirects come back to the client as they are (URLSession would turn a PROPFIND into a GET and follow them anywhere).
final class LimitedLoad: NSObject, URLSessionDataDelegate, @unchecked Sendable {   // used only on the session's serial delegate queue
    private let maxBytes: Int
    private var data = Data(), tooLarge = false
    private var continuation: CheckedContinuation<(Data, HTTPURLResponse), Error>?
    private init(maxBytes: Int) { self.maxBytes = maxBytes }

    static func run(_ request: URLRequest, maxBytes: Int) async throws -> (Data, HTTPURLResponse) {
        let load = LimitedLoad(maxBytes: maxBytes)
        let session = URLSession(configuration: .ephemeral, delegate: load, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        return try await withCheckedThrowingContinuation { c in
            load.continuation = c
            session.dataTask(with: request).resume()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive part: Data) {
        guard !tooLarge else { return }
        data.append(part)
        if data.count > maxBytes { tooLarge = true; data = Data(); dataTask.cancel() }
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let c = continuation else { return }
        continuation = nil
        if tooLarge { c.resume(throwing: CalDAVError.tooLarge) }
        else if let error { c.resume(throwing: error) }
        else if let h = task.response as? HTTPURLResponse { c.resume(returning: (data, h)) }
        else { c.resume(throwing: CalDAVError.http(0)) }
    }
}
