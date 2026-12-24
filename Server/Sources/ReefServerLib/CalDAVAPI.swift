import Foundation
import Hummingbird
import ReefCore

/// Routes of the calendar over CalDAV (see CalendarSync.swift); all behind the login like every /api route.
enum CalDAVAPI {
    struct Account: Decodable {
        var url: String
        var user: String
        /// Empty: keep the stored one (same address and user).
        var password: String?
        /// One of the calendars from `POST caldav/calendars`, or a name for a new one.
        var calendar: CalDAVCalendar?
        var newCalendar: String?
    }

    static func state(_ store: Store) async throws -> CalDAVState {
        var s = try await store.calDAVSettings()
        let want = CalDAVSync.wanted(&s, intervals: try await store.waterChangeIntervals())
        let pending = want.filter { s.events[$0.key]?.hash != CalDAVSync.hash($0.value) }.count + s.events.keys.filter { want[$0] == nil }.count
        return CalDAVState(connected: s.connected, url: s.url, user: s.user, calendar: s.calendar?.name,
                           entries: s.entries.map { e in
                               let u = upcoming(e, deleted: Set(s.deleted ?? []))
                               return .init(uid: e.uid, title: e.title, start: e.start, days: e.days, every: e.every, next: u?.next, day: u?.day)
                           },
                           pending: s.connected ? pending : 0, error: s.connected ? s.failure : nil, syncedAt: s.syncedAt)
    }

    /// The next appointment of a series (first one not before now), or the day of a correction that is today or ahead and was not
    /// deleted in the calendar.
    static func upcoming(_ e: CalDAVEntry, deleted: Set<String> = [], now: Date = Date()) -> (next: String, day: Int?)? {
        let cal = Calendar.current
        guard let start = CalendarFile.localTime(e.start).flatMap(cal.date(from:)) else { return nil }
        func text(_ d: Date) -> String {
            let c = cal.dateComponents([.year, .month, .day, .hour, .minute], from: d)
            return String(format: "%04d-%02d-%02dT%02d:%02d", c.year ?? 2000, c.month ?? 1, c.day ?? 1, c.hour ?? 0, c.minute ?? 0)
        }
        if let every = e.every, every >= 1 {
            guard start < now else { return (text(start), nil) }
            let passed = cal.dateComponents([.day], from: start, to: now).day ?? 0
            var next = cal.date(byAdding: .day, value: passed / every * every, to: start) ?? start
            while next < now { next = cal.date(byAdding: .day, value: every, to: next) ?? now.addingTimeInterval(86_400) }
            return (text(next), nil)
        }
        let today = cal.startOfDay(for: now), names = CalDAVSync.names(e)
        for i in 0..<max(1, e.days ?? 1) where !deleted.contains(names[i]) {
            if let d = cal.date(byAdding: .day, value: i, to: start), d >= today { return (text(d), (e.days ?? 1) > 1 ? i + 1 : nil) }
        }
        return nil
    }

    /// „caldav.icloud.com“ → https://caldav.icloud.com
    static func address(_ s: String) -> URL? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t.count <= 300 else { return nil }
        return URL(string: t.contains("://") ? t : "https://" + t)
    }

    static func message(_ e: Error) -> HTTPError {
        switch e {
        case CalDAVError.unauthorized: HTTPError(.badRequest, message: T("caldav.unauthorized"))
        case CalDAVError.readOnly: HTTPError(.badRequest, message: T("caldav.readOnly"))
        case CalDAVError.badAddress: HTTPError(.badRequest, message: T("caldav.badAddress"))
        case CalDAVError.notCalDAV: HTTPError(.badRequest, message: T("caldav.notCalDAV"))
        default: HTTPError(.badGateway, message: T("caldav.failed"))
        }
    }

    /// A client for the account in the request; without a password the stored one, if address and user are the same.
    static func client(_ a: Account, store: Store, sync: CalDAVSync) async throws -> (CalDAVClient, password: String) {
        guard let url = address(a.url), a.user.count <= 200, (a.password ?? "").count <= 300 else { throw message(CalDAVError.badAddress) }
        let user = a.user.trimmingCharacters(in: .whitespacesAndNewlines)
        var password = a.password ?? ""
        if password.isEmpty {
            let s = try await store.calDAVSettings()
            if s.url == url.absoluteString, s.user == user, let stored = s.secret.flatMap({ CalDAVSecret.open($0, database: store.pathname) }) {
                password = stored
            }
        }
        guard !user.isEmpty, !password.isEmpty else { throw HTTPError(.badRequest, message: T("caldav.missing")) }
        do { return (try CalDAVClient(base: url, user: user, password: password, transport: sync.transport), password) }
        catch { throw message(error) }
    }

    static func add(to api: RouterGroup<ReefRequestContext>, store: Store, sync: CalDAVSync) {
        api.get("caldav") { _, _ in
            // events deleted in the calendar leave the list (at most every 30 seconds), in the background: a slow or unreachable
            // calendar service must not hold up the dialog (code review 2026-12-17)
            Task { await sync.look(store) }
            return try await state(store)
        }

        // Test the account and list its calendars (nothing is stored)
        api.post("caldav/calendars") { req, ctx -> [CalDAVCalendar] in
            let (client, _) = try await client(try await req.decode(as: Account.self, context: ctx), store: store, sync: sync)
            do { return try await client.calendars() } catch { throw message(error) }
        }

        // Connect (or change) the account and calendar; events in a calendar left behind are deleted there first
        api.put("caldav") { req, ctx -> CalDAVState in
            let a = try await req.decode(as: Account.self, context: ctx)
            let (client, password) = try await client(a, store: store, sync: sync)
            let calendar: CalDAVCalendar
            do {
                if let name = a.newCalendar?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
                    calendar = try await client.makeCalendar(named: String(name.prefix(TextLimit.name)))
                } else if let chosen = a.calendar, let found = try await client.calendars().first(where: { $0.href == chosen.href }) {
                    calendar = found   // only a calendar the server itself listed
                } else { throw HTTPError(.badRequest, message: T("caldav.chooseCalendar")) }
            } catch let e as HTTPError { throw e } catch { throw message(error) }
            try await sync.serial {
                // sealed in the queue: two connections at once cannot each write a key file of their own (code review 2026-12-17)
                let secret = try CalDAVSecret.seal(password, database: store.pathname)
                let old = try await store.calDAVSettings()
                let same = old.calendar?.href == calendar.href && old.url == client.base.absoluteString && old.user == client.user
                if old.connected, !same { await sync.removeAll(old, store: store) }
                try await store.changeCalDAV {
                    $0.url = client.base.absoluteString; $0.user = client.user; $0.secret = secret; $0.calendar = calendar
                    $0.failure = nil
                    if !same { $0.events = [:] }
                }
            }
            await sync.run(store)
            return try await state(store)
        }

        // Disconnect: ?events=keep leaves the written events in the calendar, otherwise they are deleted
        api.delete("caldav") { req, _ -> CalDAVState in
            let keep = req.uri.queryParameters.get("events") == "keep"
            try await sync.serial {
                let old = try await store.calDAVSettings()
                if !keep { await sync.removeAll(old, store: store) }
                try await store.saveCalDAV(CalDAVSettings())
                try? FileManager.default.removeItem(at: CalDAVSecret.keyFile(database: store.pathname))
            }
            return try await state(store)
        }

        // An entry from „Add to calendar“: the same UID replaces the earlier one (and its days no longer wanted)
        api.post("caldav/entries") { req, ctx -> CalDAVState in
            var e = try await req.decode(as: CalDAVEntry.self, context: ctx)
            e.uid = e.uid.trimmingCharacters(in: .whitespaces)
            guard try await store.calDAVSettings().connected else { throw HTTPError(.conflict, message: T("caldav.notConnected")) }
            if let tank = e.waterChangeTank {
                guard let every = try await store.waterChangeIntervals()[tank], every >= 1 else { throw HTTPError(.badRequest, message: T("caldav.badEntry")) }
                e.every = every
            } else { e.every = nil }
            guard CalendarFile.entries(e.query) != nil else { throw HTTPError(.badRequest, message: T("caldav.badEntry")) }
            let existing = try await store.calDAVSettings().entries
            guard existing.count < 200 || existing.contains(where: { $0.uid == e.uid }) else {
                throw HTTPError(.conflict, message: T("caldav.tooMany"))
            }
            e.stamp = e.waterChangeTank == nil ? String(e.start.prefix(10).filter(\.isNumber)) : nil
            let entry = e
            try await sync.serial {
                try await store.changeCalDAV { s in
                    let old = s.entries.filter { $0.uid == entry.uid }
                    for x in old where CalDAVSync.isOver(x) { CalDAVSync.forget(x, &s) }   // finished: its days stay in the calendar
                    s.entries.removeAll { $0.uid == entry.uid }
                    // added again: written again
                    let names = Set((old + [entry]).flatMap(CalDAVSync.names))
                    s.deleted?.removeAll { names.contains($0) }
                    s.entries.append(entry)
                }
            }
            await sync.run(store)
            return try await state(store)
        }

        api.delete("caldav/entries/:uid") { _, ctx -> CalDAVState in
            let uid = try ctx.parameters.require("uid")
            try await sync.serial { try await store.changeCalDAV { $0.entries.removeAll { $0.uid == uid } } }
            await sync.run(store)
            return try await state(store)
        }
    }
}
