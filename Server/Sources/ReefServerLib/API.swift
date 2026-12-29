import Foundation
import Hummingbird
import ReefCore

extension MeasurementRecord: ResponseEncodable {}
extension TargetRange: ResponseEncodable {}
extension AppSettings: ResponseEncodable {}
extension SaltProfile: @retroactive ResponseEncodable {}
extension Store.SeedResult: ResponseEncodable {}
extension Tank: ResponseEncodable {}

// MARK: Requests and responses of the calculation endpoints

struct CorrectionRequest: Decodable {
    enum CodingKeys: String, CodingKey { case agent, parameter, actual, target, currentDailyAmount, waterChange }
    /// ID of a built-in product (`DosingAgent`) or of a dosing profile (`acalc-b…`).
    var agent: String
    var parameter: Parameter
    var actual: Double
    var target: Double
    var currentDailyAmount: Double?
    var waterChange: WaterChange?
}

struct ConsumptionRequest: Decodable {
    enum CodingKeys: String, CodingKey { case agent, parameter, firstMeasurement, lastMeasurement, days, previousDailyAmount, waterChange, target, adjustmentDays }
    var agent: String
    var parameter: Parameter
    var firstMeasurement: Double
    var lastMeasurement: Double
    var days: Double
    var previousDailyAmount: Double
    var waterChange: WaterChange?
    var target: Double?
    var adjustmentDays: Double?
}

struct FreshWaterRequest: Decodable {
    enum CodingKeys: String, CodingKey { case salt, dataSet, liters, targetSalinity, batchLiters, adjustTank, salinity, density, relativeDensity, temperature, tankValues }
    var salt: String?
    /// Manufacturer statements or measured values; default from the settings.
    var dataSet: SaltDataSet?
    var liters: Double
    var targetSalinity: Double
    var batchLiters: Double?
    /// Adjust the tank's salinity with the water change (since 2026-11-29), measured as in the correction: salinity (‰), density (kg/l)
    /// or relative density, plus the temperature.
    var adjustTank: Bool?
    var salinity: Double?
    var density: Double?
    var relativeDensity: Double?
    var temperature: Double?
    /// Ca, Mg, KH of the tank before the change (entered or taken from the latest measurement in the app; since 2026-11-29). With them the
    /// result says how the water change changes each value; values left out are not reckoned.
    var tankValues: [Parameter: Double]?
}

struct SaltCorrectionRequest: Decodable {
    enum CodingKeys: String, CodingKey { case salt, dataSet, salinity, density, relativeDensity, temperature, targetSalinity }
    var salt: String?
    var dataSet: SaltDataSet?
    /// One of three inputs: salinity (‰), density (kg/l) or relative density, plus the temperature.
    var salinity: Double?
    var density: Double?
    var relativeDensity: Double?
    var temperature: Double?
    var targetSalinity: Double
}

struct ProductInfo: Codable {
    enum CodingKeys: String, CodingKey { case id, name, unit, maxPer100lPerDay, hint }
    var id: String
    var name: String
    var unit: String
    var maxPer100lPerDay: Double?
    var hint: String?
    init(_ p: Product) {
        id = p.id
        name = p.name
        unit = p.unit.symbol
        maxPer100lPerDay = p.maxPer100lPerDay
        hint = p.hint
    }
}

struct AgentInfo: Codable, ResponseEncodable {
    enum CodingKeys: String, CodingKey { case id, name, groupName = "group", unit, parameter, maxPer100lPerDay, hint, solutions, checkNotes, deprecated, units, limits, source, sourceDate }
    var id: String
    var name: String
    var groupName: String
    var unit: String
    var parameter: [Parameter]
    var maxPer100lPerDay: Double?
    var hint: String?
    /// Dosing profiles only: name of the solution per value and verification notes.
    var solutions: [String: String]? = nil
    var checkNotes: [String]? = nil
    var deprecated: Bool? = nil
    /// Catalog systems: unit and manufacturer's daily maximum per 100 l per value (they differ per solution), source links and date.
    var units: [String: String]? = nil
    var limits: [String: Double]? = nil
    var source: String? = nil
    var sourceDate: String? = nil
}

/// Response of a calculation endpoint: either `result` or `failure`.
struct Calculation<E: Codable>: Codable, ResponseEncodable {
    enum CodingKeys: String, CodingKey { case dosingProduct = "product", volume, result, failure = "error" }
    var dosingProduct: ProductInfo?
    var volume: Double
    var result: E?
    var failure: String?
}

struct SaltCalculation<E: Codable>: Codable, ResponseEncodable {
    enum CodingKeys: String, CodingKey { case salt, dataSet, data, borrowed, volume, salinityActual, result, failure = "error" }
    var salt: SaltProfile
    /// Data set actually used (the preferred one, or the other one if the salt lacks it).
    var dataSet: SaltDataSet?
    /// The values used, converted to 35 ‰.
    var data: SaltData?
    /// Values the data set lacks, taken from the other one (missing if none).
    var borrowed: [SaltData.Field]?
    var volume: Double
    var salinityActual: Double?
    var result: E?
    var failure: String?
}

struct Overview: Codable, ResponseEncodable {
    enum CodingKeys: String, CodingKey { case tankId, tanks, settings, parameters, latest, latestPerValue, measurementCount }
    /// Tank shown (the requested one, or the first if it does not exist) and all tanks for the switcher.
    var tankId: Int
    var tanks: [Tank]
    var settings: AppSettings
    var parameters: [ValueInfo]
    var latest: MeasurementRecord?
    /// Per value the latest measurement that contains it (for the tiles).
    var latestPerValue: [String: ValueStatus]
    var measurementCount: Int
}

struct ValueStatus: Codable {
    enum CodingKeys: String, CodingKey { case value, time }
    var value: Double
    var time: Double
}

// MARK: Router

public enum API {
    public static func router(store: Store, publicDir: String?, access: AccessPolicy = AccessPolicy(),
                              backups: BackupSettings? = nil,
                              updates: UpdateConfig = UpdateConfig(supported: false, installation: "unknown"),
                              usage: UsageConfig = UsageConfig(installation: "unknown", send: nil),
                              calDAV: CalDAVSync = CalDAVSync()) -> Router<ReefRequestContext> {
        let router = Router(context: ReefRequestContext.self)
        router.add(middleware: LogRequestsMiddleware(.info))
        router.add(middleware: SecurityHeadersMiddleware())
        router.add(middleware: LanguageMiddleware())
        router.add(middleware: AuthMiddleware(store: store, policy: access))
        router.add(middleware: GzipMiddleware())   // before the files, so that they are compressed too
        let loginThrottle = LoginThrottle()
        if let publicDir {
            router.add(middleware: FileMiddleware(publicDir, cacheControl: .init([(MediaType(type: .any), [.noCache])]),
                                                  searchForIndexHtml: true))
        }

        let api = router.group("api")

        api.get("health") { _, _ in "ok" }
        // Version of server and web app, and the API version the apps compare with theirs (no login needed)
        // `label` with the pre-release stage („2026.12.0 Beta“) for display; `version` stays the plain number
        // `stage` („beta.5“, missing for a release) lets the Mac app tell betas of one version apart (since 2026-12-08)
        struct VersionInfo: Codable, ResponseEncodable { var version: String; var label: String; var stage: String?; var apiVersion: Int; var instance: String? }
        // The installation's identity only for devices directly in the private network (as the addresses in /api/setup): the Mac app
        // remembers it and sends its session to the home address only when the same server answers there.
        api.get("version") { req, ctx in
            VersionInfo(version: AppVersion.version, label: AppVersion.label, stage: AppVersion.stage, apiVersion: AppVersion.apiVersion,
                        instance: Authentication.fromPrivateNetwork(req, peer: ctx.remoteAddress) ? try await store.instanceId() : nil)
        }

        // Login (needed for all data, see Authentication.swift)
        struct LoginRequest: Decodable {
    enum CodingKeys: String, CodingKey { case user, passwordText = "password" }; var user: String; var passwordText: String }
        struct Me: Codable, ResponseEncodable {
    enum CodingKeys: String, CodingKey { case user, authRequired }; var user: String?; var authRequired: Bool }
        api.get("me") { req, ctx -> Me in
            let name = try await Authentication.sessionToken(req).asyncFlatMap { try await store.loginSession($0) }
            let exempt = access.loginExempt || AuthMiddleware.fromIngress(ctx, policy: access)
            return Me(user: name, authRequired: !exempt && name == nil)
        }
        api.post("login") { req, ctx -> Response in
            let a = try await req.decode(as: LoginRequest.self, context: ctx)
            let client = Authentication.client(req, peer: ctx.remoteAddress)
            guard await loginThrottle.begin(client) else {
                throw HTTPError(.tooManyRequests, message: T("common.tooManyAttempts"))
            }
            let device = req.headers[.userAgent].map { String($0.prefix(200)) }
            guard let token = try await store.login(name: a.user.trimmingCharacters(in: .whitespaces), passwordText: a.passwordText, device: device) else {
                try await Task.sleep(for: .seconds(1))
                throw HTTPError(.unauthorized, message: T("login.wrongCredentials"))
            }
            await loginThrottle.success(client)
            var httpResponse = Response(status: .ok, headers: [.contentType: "application/json"],
                                   body: .init(byteBuffer: ByteBuffer(string: #"{"ok":true}"#)))
            httpResponse.setCookie(Authentication.sessionCookie(token, req))
            return httpResponse
        }
        // Change password: only with a valid session (i.e. after signing in via the reverse proxy)
        struct PasswordRequest: Decodable {
    enum CodingKeys: String, CodingKey { case old, new }; var old: String; var new: String }
        api.post("password") { req, ctx -> Response in
            guard let token = Authentication.sessionToken(req), let name = try await store.loginSession(token) else {
                throw HTTPError(.unauthorized, message: T("settings.passwordNeedsLogin"))
            }
            let p = try await req.decode(as: PasswordRequest.self, context: ctx)
            guard p.new.count >= Authentication.minimumLength else {
                throw HTTPError(.badRequest, message: T("settings.passwordTooShort", ["count": "\(Authentication.minimumLength)"]))
            }
            guard p.new != p.old else { throw HTTPError(.badRequest, message: T("settings.passwordUnchanged")) }
            let client = Authentication.client(req, peer: ctx.remoteAddress)
            guard await loginThrottle.begin(client) else {
                throw HTTPError(.tooManyRequests, message: T("common.tooManyAttempts"))
            }
            guard try await store.changePassword(name: name, old: p.old, new: p.new, keep: token) else {
                try await Task.sleep(for: .seconds(1))
                throw HTTPError(.forbidden, message: T("settings.currentPasswordWrong"))
            }
            await loginThrottle.success(client)
            return Response(status: .ok, headers: [.contentType: "application/json"], body: .init(byteBuffer: ByteBuffer(string: #"{"ok":true}"#)))
        }
        api.post("logout") { req, _ -> Response in
            if let t = Authentication.sessionToken(req) { try await store.logout(t) }
            var httpResponse = Response(status: .noContent)
            httpResponse.setCookie(Authentication.sessionCookie("", req, maxAge: 0))
            httpResponse.setCookie(Authentication.sessionCookie("", req, name: Authentication.legacyCookieName, maxAge: 0))
            return httpResponse
        }

        // Overview for the start page: settings, value descriptions, latest values.
        api.get("overview") { req, _ -> Overview in try await overview(store, tank: try await tankId(store, req)) }

        // Measurements (JSON read interface, also for the wiki)
        // Tanks: list, create (name + volume; the other tank settings as in the tank of the request), delete
        // (with its measurements and ICP analyses; not the last one). Renaming goes through the settings (`tankName`).
        struct NewTankRequest: Decodable {
            enum CodingKeys: String, CodingKey { case name, volume }
            var name: String
            var volume: Double
        }
        api.get("tanks") { _, _ in try await store.tanks() }
        api.post("tanks") { req, ctx -> EditedResponse<Tank> in
            let a = try await req.decode(as: NewTankRequest.self, context: ctx)
            let name = TextLimit.cut(a.name, TextLimit.tankName)
            guard !name.isEmpty else { throw HTTPError(.badRequest, message: T("tank.nameMissing")) }
            guard a.volume > 0 else { throw HTTPError(.badRequest, message: T("settings.volumePositive")) }
            let template = try await store.settings(tank: try await tankId(store, req))
            let id = try await store.createTank(AppSettings.newTank(name: name, volume: a.volume, template: template))
            guard let t = try await store.tanks().first(where: { $0.id == id }) else { throw HTTPError(.internalServerError) }
            return EditedResponse(status: .created, response: t)
        }
        api.delete("tanks/:id") { _, ctx -> HTTPResponse.Status in
            let id = try ctx.parameters.require("id", as: Int.self)
            do {
                guard try await store.deleteTank(id: id) else { return .notFound }
                Task { await calDAV.run(store) }   // its water change series leaves a CalDAV calendar
                return .noContent
            }
            catch Store.TankError.lastTank { throw HTTPError(.conflict, message: T("tank.lastTank")) }
        }

        // Measurements of the tank of the request (`X-Tank` or `?tank=`; JSON read interface, also for the wiki)
        api.get("measurements") { req, _ -> [MeasurementRecord] in
            let since = req.uri.queryParameters.get("since", as: Double.self)
            let limit = req.uri.queryParameters.get("limit", as: Int.self)
            return try await store.measurements(tank: try await tankId(store, req), since: since, limit: limit)
        }
        api.get("measurements/:id") { _, ctx -> MeasurementRecord in
            let id = try ctx.parameters.require("id", as: Int.self)
            guard let m = try await store.measurement(id: id) else { throw HTTPError(.notFound) }
            return m
        }
        api.post("measurements") { req, ctx -> EditedResponse<MeasurementRecord> in
            var m = try await req.decode(as: MeasurementRecord.self, context: ctx)
            m.id = nil
            m.acalcId = nil
            // Tank from the body (queued offline entries of the Mac app), otherwise the tank of the request
            m.tankId = try await writeTankId(store, req, body: m.tankId)
            m.source = m.source ?? "app"
            m.salinityCalculated = nil
            m.cleanAdditional()
            guard m.hasValues || m.hasNote else { throw HTTPError(.badRequest, message: T("measurements.enterOneValue")) }
            return EditedResponse(status: .created, response: try await store.createMeasurement(m))
        }
        api.put("measurements/:id") { req, ctx -> MeasurementRecord in
            let id = try ctx.parameters.require("id", as: Int.self)
            var m = try await req.decode(as: MeasurementRecord.self, context: ctx)
            try await refuseDissolved(store, try await store.measurement(id: id)?.tankId)
            m.salinityCalculated = nil
            m.cleanAdditional()
            guard m.hasValues || m.hasNote else { throw HTTPError(.badRequest, message: T("measurements.enterOneValue")) }
            guard let new = try await store.updateMeasurement(id: id, m) else { throw HTTPError(.notFound) }
            return new
        }
        api.delete("measurements/:id") { _, ctx -> HTTPResponse.Status in
            let id = try ctx.parameters.require("id", as: Int.self)
            try await refuseDissolved(store, try await store.measurement(id: id)?.tankId)
            return try await store.deleteMeasurement(id: id) ? .noContent : .notFound
        }

        // Additional values from home tests (catalogue + settings)
        api.get("additional-parameters") { _, _ in try await store.additionalParameters().map(\.translated) }
        api.put("additional-parameters") { req, ctx -> [AdditionalParameter] in
            for z in try await req.decode(as: [AdditionalParameter].self, context: ctx) { try await store.setAdditionalParameter(z) }
            return try await store.additionalParameters().map(\.translated)
        }

        // Target ranges
        api.get("target-ranges") { _, _ in try await store.targetRanges() }
        api.put("target-ranges") { req, ctx -> [TargetRange] in
            let list = try await req.decode(as: [TargetRange].self, context: ctx)
            for z in list { try await store.setTargetRange(z) }
            return try await store.targetRanges()
        }

        // Settings
        api.get("settings") { req, _ in try await store.settings(tank: try await tankId(store, req)) }
        api.put("settings") { req, ctx -> AppSettings in
            let tank = try await writeTankId(store, req, allowDissolved: true)
            var e = try await req.decode(as: AppSettings.self, context: ctx)
            // a dissolved tank: only putting it back in use, the settings of all tanks and the date itself may change (since 2026-12-11)
            let before = try await store.settings(tank: tank)
            if before.dissolvedOn != nil, e.dissolvedOn != nil {
                let old = try Store.dictionary(before), new = try Store.dictionary(e)
                for k in AppSettings.tankKeys where k != "dissolvedOn" && !sameJSON(old[k], new[k]) {
                    throw HTTPError(.conflict, message: T("tank.dissolved"))
                }
            }
            e.dosings = e.dosings.filter { !$0.agent.trimmingCharacters(in: .whitespaces).isEmpty }
            e.reconcile()
            guard e.volume > 0 else {
                throw HTTPError(.badRequest, message: e.volumeCalculated
                    ? T("settings.totalVolumeZero")
                    : T("settings.volumePositive"))
            }
            e.tankName = e.tankName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !e.tankName.isEmpty else { throw HTTPError(.badRequest, message: T("tank.nameMissing")) }
            // a daily limit of 0 or below would stop every correction (code review 29)
            for p in Parameter.allCases where !(e.limits[p] > 0) || !e.limits[p].isFinite {
                throw HTTPError(.badRequest, message: ReefCore.T("dosing.limitInvalid", ["parameter": p.name]))
            }
            // the same for the salinity: 0 per day used to be shown as „on target“ (code review 2026-12-24)
            if !(e.maxSalinityPerDay > 0) || !e.maxSalinityPerDay.isFinite {
                // stored before this check: put right, so that it does not hold up every other change
                guard e.maxSalinityPerDay == before.maxSalinityPerDay else { throw HTTPError(.badRequest, message: T("settings.salinityLimitInvalid")) }
                e.maxSalinityPerDay = SaltCalculator.maxChangePerDayDefault
            }
            // grams of the own Balling batch above 0, Part D from 0 (0 = without Part D); scoop weights of 0 or below are dropped when read
            let a = e.agent
            for (v, zero) in [(a.ballingAGramsPerLiter, false), (a.ballingBGramsPerLiter, false), (a.ballingCGramsPerLiter, false),
                              (a.ballingDGramsPerLiter, true)] where !v.isFinite || v < 0 || v == 0 && !zero {
                throw HTTPError(.badRequest, message: T("settings.recipeAmountInvalid"))
            }
            try await store.setSettings(e, tank: tank)
            // the water change series in a CalDAV calendar follows the interval (nothing to do when unchanged or not connected)
            if before.tankName != e.tankName {
                // … and the tank's name in its title (code review 2026-12-17)
                let (from, to) = (before.tankName, e.tankName)
                Task { await calDAV.renameTank(store, tank: tank, from: from, to: to) }
            } else if before.waterChangeIntervalDays != e.waterChangeIntervalDays || before.dissolvedOn != e.dissolvedOn {
                Task { await calDAV.run(store) }
            }
            return e
        }
        // Ongoing dosing as a note with the changes since the last such note (button in the settings, since 2026-11-28); the
        // apps send the dosing they show (the settings may not be saved yet), otherwise the stored one
        api.post("dosing-note") { req, ctx -> EditedResponse<MeasurementRecord> in
            // `previous`: state before an adjustment by the dosing calculator (the note then names that change)
            struct Body: Decodable { var dosings: [CurrentDosing]?; var previous: [CurrentDosing]? }
            let tank = try await writeTankId(store, req)
            let body = try? await req.decode(as: Body.self, context: ctx)
            var dosings = body?.dosings ?? []
            if body?.dosings == nil { dosings = try await store.settings(tank: tank).dosings }
            dosings = dosings.filter { !$0.agent.trimmingCharacters(in: .whitespaces).isEmpty }
            return EditedResponse(status: .created, response: try await store.recordDosingNote(tank: tank, dosings: dosings, adjustedFrom: body?.previous))
        }

        // One-off dose from the dosing calculator: a line in the one-off note of the last 3 hours, else a new note (since 2026-11-28)
        api.post("dosing-once") { req, ctx -> MeasurementRecord in
            struct Body: Decodable { var entry: String }
            let tank = try await writeTankId(store, req)
            let body = try await req.decode(as: Body.self, context: ctx)
            // one line of the calculator; longer text would only bloat the notes (code review 45)
            guard !body.entry.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, body.entry.count <= SaltNoteKind.maxLineLength else {
                throw HTTPError(.badRequest)
            }
            return try await store.recordOnceDose(tank: tank, entry: body.entry)
        }

        // Water change or salinity adjustment from the salt calculator as a note (since 2026-11-29)
        api.post("salt-note") { req, ctx -> EditedResponse<MeasurementRecord> in
            struct Body: Decodable { var kind: SaltNoteKind; var lines: [String] }
            let tank = try await writeTankId(store, req)
            let body = try await req.decode(as: Body.self, context: ctx)
            // at least one line; the apps send at most about 8 short lines, so 20 lines of 300 characters leave room without letting a
            // faulty client bloat the measurement list and the exports
            guard body.lines.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
                  body.lines.count <= SaltNoteKind.maxLines, body.lines.allSatisfy({ $0.count <= SaltNoteKind.maxLineLength }) else { throw HTTPError(.badRequest) }
            return EditedResponse(status: .created, response: try await store.recordSaltNote(tank: tank, kind: body.kind, lines: body.lines))
        }

        // Salt profiles
        api.get("salts") { _, _ in try await store.salts() }
        api.post("salts") { req, ctx -> EditedResponse<SaltProfile> in
            var s = try await req.decode(as: SaltProfile.self, context: ctx)
            s.name = TextLimit.cut(s.name, TextLimit.saltName)
            let existing = s.id.isEmpty ? nil : try await store.salt(id: s.id)
            if s.id.isEmpty || existing != nil { s.id = try await store.newSaltId(s.name) }
            s.isCustom = true
            s.catalog = nil
            s.translations = nil   // the texts of a copied catalog salt belong to the catalog, not to the own salt
            s = SaltProfile(name: s.name).takingTexts(of: s)   // comment and remarks in the language of the request
            try check(s)
            try await store.saveSalt(s)
            return EditedResponse(status: .created, response: s)
        }
        api.put("salts/:id") { req, ctx -> SaltProfile in
            let id = try ctx.parameters.require("id")
            var s = try await req.decode(as: SaltProfile.self, context: ctx)
            s.name = TextLimit.cut(s.name, TextLimit.saltName)
            guard let old = try await store.salt(id: id) else { throw HTTPError(.notFound) }
            let catalog = await store.catalogSalt(id: id)
            s = old.takingTexts(of: s.delocalized(catalog: catalog))   // another language adds a version of the texts (2026-12-06)
            s.translations = nil
            s.catalog = nil
            s.id = id
            // a catalog salt keeps the catalog's manufacturer statements (since 2026-12-04); copying it gives an own salt
            if Store.isLocked(old, catalog: catalog) {
                s.manufacturer = old.manufacturer
                s.isCustom = false
            } else {
                s.isCustom = old.isCustom || s.isCustom
            }
            try check(s)
            try await store.saveSalt(s)
            return Store.served(s, catalog: catalog)
        }
        // Deleted catalog salts (Settings → Salts, since 2026-12-02): list and restore with the catalog's manufacturer statements
        api.get("salts/removed") { _, _ in try await store.restorableSalts().map { $0.localized(catalog: $0) } }
        api.post("salts/:id/restore") { _, ctx -> EditedResponse<SaltProfile> in
            let id = try ctx.parameters.require("id")
            guard let s = try await store.restoreSalt(id: id) else { throw HTTPError(.notFound) }
            return EditedResponse(status: .created, response: Store.served(s, catalog: await store.catalogSalt(id: id)))
        }
        api.delete("salts/:id") { _, ctx -> HTTPResponse.Status in
            let id = try ctx.parameters.require("id")
            return try await store.deleteSalt(id: id) ? .noContent : .notFound
        }

        // ICP analyses
        struct ICPImportRequest: Decodable {
    enum CodingKeys: String, CodingKey { case link, lab, analysisNumber = "number", sampling }
            /// Share link, or laboratory + analysis ID.
            var link: String?
            var lab: String?
            var analysisNumber: String?
            /// Sampling date (yyyy-mm-dd), if the lab page does not state it (Tropic Marin).
            var sampling: String?
        }
        struct ICPLinkRequest: Decodable { var measurementId: Int? }
        api.get("icp") { req, _ in try await store.icpAnalysesWithIdealRanges(tank: try await tankId(store, req)) }
        api.get("icp/elements") { _, _ in ICPElements.allItems.map(\.translated) }
        api.post("icp/import") { req, ctx -> Store.ICPResult in
            let a = try await req.decode(as: ICPImportRequest.self, context: ctx)
            do {
                let link: String
                if let l = a.link, !l.trimmingCharacters(in: .whitespaces).isEmpty {
                    link = l
                } else if let lab = a.lab.flatMap(ICPImport.Lab.init(rawValue:)), let nr = a.analysisNumber {
                    link = try ICPImport.link(lab: lab, analysisNumber: nr)
                } else {
                    throw ICPError.linkInvalid
                }
                var analysis = try await ICPImport.load(link)
                analysis.tankId = try await writeTankId(store, req)
                if let e = a.sampling, !e.isEmpty {
                    let f = DateFormatter()
                    f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH:mm"
                    guard let d = f.date(from: e + " 12:00") else { throw HTTPError(.badRequest, message: T("icp.samplingDateFormat")) }
                    analysis.date = d.timeIntervalSince1970
                }
                var result = try await store.importICP(analysis)
                result.analysis = result.analysis.withIdealRanges(try await store.icpIdealRanges(), source: try await store.settings().icpRangeSource)
                return result
            } catch let f as ICPError {
                throw HTTPError(.badRequest, message: f.description)
            } catch let f as URLError {
                throw HTTPError(.badGateway, message: T("icp.labUnreachable", ["code": "\(f.code.rawValue)"]))
            }
        }
        // Link an analysis to an own measurement of the same sample by hand, or remove the link (measurementId null)
        api.put("icp/:id/measurement") { req, ctx -> ICPAnalysis in
            let id = try ctx.parameters.require("id")
            let body = try await req.decode(as: ICPLinkRequest.self, context: ctx)
            try await refuseDissolved(store, try await store.icpTankId(id))
            do {
                guard let a = try await store.linkICP(id: id, measurementId: body.measurementId) else { throw HTTPError(.notFound) }
                return a.withIdealRanges(try await store.icpIdealRanges(), source: try await store.settings().icpRangeSource)
            } catch let e as ICPLinkError {
                throw HTTPError(.badRequest, message: e.description)
            }
        }
        api.delete("icp/:id") { _, ctx -> HTTPResponse.Status in
            let id = try ctx.parameters.require("id")
            try await refuseDissolved(store, try await store.icpTankId(id))
            return try await store.deleteICP(id: id) ? .noContent : .notFound
        }

        // Water test instructions
        api.get("test-instructions") { _, _ in try await store.testInstructions() }
        api.post("test-instructions") { req, ctx -> EditedResponse<TestInstruction> in
            var t = try await req.decode(as: TestInstruction.self, context: ctx)
            t.id = "eigen-" + UUID().uuidString.lowercased()
            t.own = true
            t.templateBase = nil
            t.cleanUp()
            guard t.valid else { throw HTTPError(.badRequest, message: T("testEditor.requiredFields")) }
            try await store.saveTestInstruction(t)
            return EditedResponse(status: .created, response: await store.served(t))
        }
        api.put("test-instructions/:id") { req, ctx -> TestInstruction in
            let id = try ctx.parameters.require("id")
            var t = try await req.decode(as: TestInstruction.self, context: ctx)
            guard let old = try await store.testInstruction(id: id) else { throw HTTPError(.notFound) }
            // German text changed: existing translations no longer fit (the apps then show German)
            if old.steps.map(\.text) != t.steps.map(\.text) || old.name != t.name {
                t.translations = t.translations == old.translations ? nil : t.translations
            }
            // Likewise the source: a translation that was not changed with it still names the old one
            if old.source != t.source {
                t.translations = t.translations.map { all in
                    Dictionary(uniqueKeysWithValues: all.map { language, x in
                        var x = x
                        if x.source == old.translations?[language]?.source { x.source = nil }
                        return (language, x)
                    })
                }
            }
            t.id = id
            t.own = true
            // based on the template it was edited from: an older edit keeps its base, an edit of the template the current one
            let template = await store.testTemplate(id: id)
            t.templateBase = template.map { old.own == true || old.verified == true ? old.templateBase ?? Store.templateHash($0) : Store.templateHash($0) }
            t.cleanUp()
            guard t.valid else { throw HTTPError(.badRequest, message: T("testEditor.requiredFields")) }
            try await store.saveTestInstruction(t)
            return await store.served(t)
        }
        // Back to the template, or keep the own version after the template changed (since 2026-12-04)
        api.post("test-instructions/:id/reset") { _, ctx -> TestInstruction in
            guard let t = try await store.resetTestInstruction(id: try ctx.parameters.require("id")) else { throw HTTPError(.notFound) }
            return t
        }
        api.post("test-instructions/:id/keep") { _, ctx -> TestInstruction in
            guard let t = try await store.keepTestInstruction(id: try ctx.parameters.require("id")) else { throw HTTPError(.notFound) }
            return t
        }
        api.delete("test-instructions/:id") { _, ctx -> HTTPResponse.Status in
            let id = try ctx.parameters.require("id")
            return try await store.deleteTestInstruction(id: id) ? .noContent : .notFound
        }

        // First-time setup: user and addresses (see Setup.swift)
        SetupAPI.add(to: api, store: store)

        // MCP server for AI agents (read only, see MCP.swift) and its read keys
        MCP.add(to: router, store: store, publicDir: publicDir)
        struct NewKeyRequest: Decodable { enum CodingKeys: String, CodingKey { case name }; var name: String }
        api.get("mcp-tokens") { _, _ -> [MCPTokenInfo] in try await store.mcpTokenList().map { MCPTokenInfo($0) } }
        api.post("mcp-tokens") { req, ctx -> EditedResponse<MCPTokenInfo> in
            let name = try await req.decode(as: NewKeyRequest.self, context: ctx).name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { throw HTTPError(.badRequest, message: T("mcp.nameMissing")) }
            let (t, token) = try await store.createMCPToken(name: String(name.prefix(80)))
            return EditedResponse(status: .created, response: MCPTokenInfo(t, token: token))
        }
        api.delete("mcp-tokens/:id") { _, ctx -> HTTPResponse.Status in
            try await store.revokeMCPToken(id: try ctx.parameters.require("id")) ? .noContent : .notFound
        }

        // Import from AquaCalculator (upload of a copy, preview, apply; see Import.swift)
        ImportAPI.add(to: api, store: store)
        ExchangeAPI.add(to: api, store: store)
        // Water change and dosing days as a calendar file for the web app (see CalendarFile.swift)
        CalendarAPI.add(to: api)
        // … or written by the server into a CalDAV calendar (see CalendarSync.swift)
        CalDAVAPI.add(to: api, store: store, sync: calDAV)
        // Backups: list, back up now, download without login data (see Backup.swift)
        UpdateAPI.add(to: api, store: store, config: updates)
        UsageAPI.add(to: api, store: store, config: usage)
        BackupAPI.add(to: api, store: store,
                      settings: backups ?? BackupSettings(folder: Backup.defaultFolder(database: store.pathname), daily: false))

        // Products and calculations
        api.get("agents") { _, _ -> [AgentInfo] in
            agentInfos(settings: try await store.settings().agent, profiles: try await store.dosingProfiles())
        }
        // Products with their forms and components (selection in the calculator and the ongoing dosing, since 2026-11-27)
        // with the water-change note for Balling without NaCl-free salt from the tank of the request (since 2026-12-03)
        api.get("dosing-products") { req, _ -> [DosingProductInfo] in
            let s = try await store.settings(tank: try await tankId(store, req))
            return DosingProducts.withWaterChangeAdvice(try await dosingProducts(store), volume: s.volume, waterChangeLiters: s.waterChangeLiters,
                                                        intervalDays: s.waterChangeIntervalDays)
        }
        // „Lösung ansetzen“ for a form (since 2026-11-28): ?form=<id>&liters=<batch per container>, without liters the saved one
        // (`AgentSettings.batchLiters`), else the manufacturer's
        api.get("mix") { req, _ -> MixRecipe.Sheet in
            guard let id = req.uri.queryParameters.get("form"),
                  let mix = try await dosingProducts(store).flatMap(\.forms).first(where: { $0.id == id })?.mix else { throw HTTPError(.notFound) }
            let saved = try await store.settings().agent.batchLiters[id]
            let liters = req.uri.queryParameters.get("liters").flatMap { Double($0) } ?? saved
            return mix.sheet(liters: liters)
        }
        // Dosing profiles (own catalog and AquaCalculator; for the Mac app, which uses them to calculate offline)
        api.get("dosing-profiles") { _, _ in try await store.dosingProfiles() }
        api.delete("dosing-profiles/:id") { _, ctx -> HTTPResponse.Status in
            try await store.deleteDosingProfile(id: try ctx.parameters.require("id")) ? .noContent : .notFound
        }
        // Catalog products: delete with all forms (dosing calculator), list the deleted ones and restore them (since 2026-12-02)
        api.delete("dosing-products/:id") { _, ctx -> HTTPResponse.Status in
            do { return try await store.deleteDosingProduct(id: try ctx.parameters.require("id")) ? .noContent : .notFound }
            catch Store.DosingProductError.inUse(let tank) { throw HTTPError(.conflict, message: T("dosing.productInUse", ["tank": tank])) }
            catch Store.DosingProductError.baseOfOwn(let name) { throw HTTPError(.conflict, message: T("dosing.productBaseOfOwn", ["name": name])) }
        }
        api.get("dosing-products/removed") { _, _ in try await store.restorableDosingProducts() }
        api.post("dosing-products/:id/restore") { _, ctx -> HTTPResponse.Status in
            try await store.restoreDosingProduct(id: try ctx.parameters.require("id")) ? .noContent : .notFound
        }
        api.post("calculate/correction") { req, ctx -> Calculation<CorrectionResult> in
            try await correction(store, tank: try await tankId(store, req), try await req.decode(as: CorrectionRequest.self, context: ctx))
        }
        api.post("calculate/consumption") { req, ctx -> Calculation<DosingCalculator.ConsumptionResult> in
            try await consumption(store, tank: try await tankId(store, req), try await req.decode(as: ConsumptionRequest.self, context: ctx))
        }
        api.post("calculate/fresh-water") { req, ctx -> SaltCalculation<SaltCalculator.FreshWater> in
            try await freshWater(store, tank: try await tankId(store, req), try await req.decode(as: FreshWaterRequest.self, context: ctx))
        }
        // Additives (since 2026-11-28): catalog for the Mac app, and correction/guideline for a form of an additive product
        api.get("additives") { _, _ -> [Additive] in await store.additives }
        api.post("calculate/additive") { req, ctx -> AdditiveCalculation in
            try await additiveCalculation(store, tank: try await tankId(store, req), try await req.decode(as: AdditiveRequest.self, context: ctx))
        }
        api.post("calculate/salt-correction") { req, ctx -> SaltCalculation<SaltCalculator.CorrectionResult> in
            try await saltCorrection(store, tank: try await tankId(store, req), try await req.decode(as: SaltCorrectionRequest.self, context: ctx))
        }

        return router
    }

    /// Tank asked for by the request: header `X-Tank` (both apps), otherwise query `?tank=`.
    static func requestedTank(_ req: Request) -> Int? {
        if let h = req.headers.first(where: { $0.name.canonicalName == "x-tank" })?.value, let id = Int(h) { return id }
        return req.uri.queryParameters.get("tank", as: Int.self)
    }

    /// Requested tank if it exists, otherwise the first one.
    static func tankId(_ store: Store, _ req: Request) async throws -> Int {
        try await store.tankId(requestedTank(req))
    }

    /// Tank for a request that **writes** (since 2026-11-30, code review 16): a tank that was asked for but no longer exists (deleted on
    /// another device) is an error instead of silently the first tank – otherwise its settings or notes would land in another tank.
    /// Reading requests keep falling back to the first tank (wiki and other readers without a tank).
    static func writeTankId(_ store: Store, _ req: Request, body: Int? = nil, allowDissolved: Bool = false) async throws -> Int {
        let requested = body ?? requestedTank(req)
        if let requested, try await !store.tankExists(requested) {
            throw HTTPError(.conflict, message: T("tank.gone"))
        }
        let tank = try await store.tankId(requested)
        if !allowDissolved { try await refuseDissolved(store, tank) }
        return tank
    }
    /// Two values decoded by JSONSerialization are the same (nested dictionaries and arrays included; missing = missing).
    /// Compared as JSON text with sorted keys: works on Linux too, where `isEqual` (Objective-C) does not exist.
    static func sameJSON(_ a: Any?, _ b: Any?) -> Bool {
        let json = { (v: Any?) -> Data? in v.flatMap { try? JSONSerialization.data(withJSONObject: [$0], options: [.sortedKeys]) } }
        return json(a) == json(b)
    }
    /// A dissolved tank is read-only (since 2026-12-11): new or changed measurements, notes and ICP analyses are refused with 409.
    static func refuseDissolved(_ store: Store, _ tank: Int?) async throws {
        if let tank, try await store.tankDissolved(tank) { throw HTTPError(.conflict, message: T("tank.dissolved")) }
    }

    // MARK: Shared by the HTTP API and the MCP server (MCP.swift)

    /// Overview of a tank: latest value per parameter, targets, settings.
    static func overview(_ store: Store, tank: Int) async throws -> Overview {
        let allItems = try await store.measurements(tank: tank)
        var latest: [String: ValueStatus] = [:]
        // Salinity: measured or computed from density, whichever is more recent.
        func value(_ m: MeasurementRecord, _ w: WaterParameter) -> Double? { w == .salinity ? m.salinityEffective : m[w] }
        for w in WaterParameter.allCases {
            if let m = allItems.first(where: { value($0, w) != nil }), let v = value(m, w) { latest[w.rawValue] = ValueStatus(value: v, time: m.time) }
        }
        for k in AdditionalParameters.keys {
            if let m = allItems.first(where: { $0.additional?[k] != nil }), let v = m.additional?[k] { latest[k] = ValueStatus(value: v, time: m.time) }
        }
        return Overview(tankId: tank, tanks: try await store.tanks(), settings: try await store.settings(tank: tank),
                        parameters: try await parameterInfos(store), latest: allItems.first(where: \.hasValues),
                        latestPerValue: latest, measurementCount: allItems.filter(\.hasValues).count)
    }

    struct AdditiveRequest: Decodable {
        /// Form ID of the additive product (= additive ID).
        var form: String
        /// Value to correct (app parameter ID); without it only the guideline.
        var parameter: String?
        var actual: Double?
        var target: Double?
        var currentDailyAmount: Double?
        /// Measured values for the dosing table; missing ones are taken from the latest measurement of the tank. Also `calciumPerDay`
        /// (otherwise from the ongoing dosing) and `tankAgeYears` (otherwise from the tank's set-up date).
        var values: [String: Double]?
        /// Tank type for the table (otherwise the tank's setting) and the row the user chose (table index); since 2026-11-29.
        var tankType: String?
        var choice: Int?
        /// Amount to adopt into the ongoing dosing, checked against the manufacturer's limits.
        var amount: Double?
    }
    struct AdditiveCalculation: ResponseEncodable {
        var volume: Double
        var additive: Additive
        var correction: AdditiveCorrection?
        var guideline: AdditiveGuideline
        /// Values used for the table (latest measurement plus the request) and the time of the measurement per value.
        var values: [String: Double]
        var valueTimes: [String: Double]
        var tankType: String
        /// Calcium per day from the ongoing dosing (mg/l), if anything with calcium is dosed.
        var calciumFromDosing: Double?
        var setupDate: String?
        /// Messages about `amount` (above the maximum or the daily limit).
        var amountMessages: [Message]
    }

    /// mg → unit of the value per liter: 1000 for values in µg/l (copper, iron, ICP traces), otherwise 1.
    static func unitFactors(_ store: Store) async throws -> [String: Double] {
        var f: [String: Double] = [:]
        for p in try await store.additionalParameters() where p.unit == "µg/l" { f[p.key] = 1000 }
        return f
    }

    static func additiveCalculation(_ store: Store, tank: Int, _ a: AdditiveRequest) async throws -> AdditiveCalculation {
        let e = try await store.settings(tank: tank)
        guard let additive = try await dosingProducts(store).flatMap(\.forms).first(where: { $0.id == a.form })?.additive else {
            throw HTTPError(.notFound)
        }
        var values: [String: Double] = [:], times: [String: Double] = [:]
        // latest value of each parameter (newest measurement that has it, like latestPerValue of the overview)
        for m in try await store.measurements(tank: tank) where m.hasValues {
            for w in WaterParameter.allCases where values[w.rawValue] == nil { if let v = m[w] { values[w.rawValue] = v; times[w.rawValue] = m.time } }
            for (k, v) in m.additional ?? [:] where values[k] == nil { values[k] = v; times[k] = m.time }
        }
        let products = try await dosingProducts(store)
        let calcium = DosingProducts.calciumPerDay(e.dosings.flatMap { d in d.parts.compactMap { p in
            d.form.flatMap { f in p.dailyAmount.map { DosingProducts.DailyPart(form: f, component: p.component, perDay: $0, unit: p.unit) } } } },
            products: products, profiles: try await store.dosingProfiles(), settings: e.agent, volume: e.volume)
        if let c = calcium { values[Additive.calciumPerDayKey] = (c * 100).rounded() / 100 }
        if let y = e.tankAgeYears() { values[Additive.tankAgeKey] = y }
        for (k, v) in a.values ?? [:] { values[k] = v; times[k] = nil }
        let tankType = a.tankType.flatMap { Additive.TankType(rawValue: $0)?.rawValue } ?? e.tankType ?? Additive.TankType.standard.rawValue
        let factors = try await unitFactors(store)
        var correction: AdditiveCorrection? = nil
        if let p = a.parameter, let actual = a.actual, let target = a.target {
            correction = AdditiveCalculator.correction(additive, key: p, actual: actual, target: target, volume: e.volume,
                                                       unitFactor: factors[p] ?? 1, unitFactors: factors, currentDailyAmount: a.currentDailyAmount ?? 0,
                                                       doseStep: e.agent.doseStepMl)
        }
        let guideline = AdditiveCalculator.guideline(additive, volume: e.volume, values: values, currentDailyAmount: a.currentDailyAmount,
                                                     tankType: tankType, choice: a.choice, doseStep: e.agent.doseStepMl)
        return AdditiveCalculation(volume: e.volume, additive: additive, correction: correction, guideline: guideline, values: values,
                                   valueTimes: times, tankType: tankType, calciumFromDosing: calcium, setupDate: e.setupDate,
                                   amountMessages: a.amount.map { AdditiveCalculator.check($0, additive, volume: e.volume, doseStep: e.agent.doseStepMl) } ?? [])
    }

    static func correction(_ store: Store, tank: Int, _ a: CorrectionRequest) async throws -> Calculation<CorrectionResult> {
        let e = try await store.settings(tank: tank)
        let (p, additional) = try await dosingProduct(store, a.agent, a.parameter, e)
        do {
            let r = try DosingCalculator.correction(parameter: a.parameter, actual: a.actual, target: a.target, volume: e.volume,
                                                dosingProduct: p, currentDailyAmount: p.maxPer100lPerDay == nil ? 0 : (a.currentDailyAmount ?? 0),
                                                waterChange: a.waterChange, limits: e.limits, doseStep: e.agent.doseStepMl,
                                                targetMax: try await store.targetRanges().first { $0.parameter.rawValue == a.parameter.rawValue }?.max)
            return Calculation(dosingProduct: ProductInfo(p), volume: e.volume, result: withAdditional(r, additional))
        } catch {
            return Calculation(dosingProduct: ProductInfo(p), volume: e.volume, failure: error.text)
        }
    }

    static func consumption(_ store: Store, tank: Int, _ a: ConsumptionRequest) async throws -> Calculation<DosingCalculator.ConsumptionResult> {
        let e = try await store.settings(tank: tank)
        let (p, additional) = try await dosingProduct(store, a.agent, a.parameter, e)
        do {
            let r = try DosingCalculator.consumption(parameter: a.parameter, firstMeasurement: a.firstMeasurement, lastMeasurement: a.lastMeasurement,
                                                days: a.days, previousDailyAmount: a.previousDailyAmount, volume: e.volume,
                                                dosingProduct: p, waterChange: a.waterChange, target: a.target,
                                                adjustmentDays: a.adjustmentDays ?? 7, doseStep: e.agent.doseStepMl, limits: e.limits)
            return Calculation(dosingProduct: ProductInfo(p), volume: e.volume, result: withAdditional(r, additional))
        } catch {
            return Calculation(dosingProduct: ProductInfo(p), volume: e.volume, failure: error.text)
        }
    }

    static func freshWater(_ store: Store, tank: Int, _ a: FreshWaterRequest) async throws -> SaltCalculation<SaltCalculator.FreshWater> {
        let e = try await store.settings(tank: tank)
        let s = try await saltProfile(store, a.salt ?? e.defaultSalt)
        guard let v = s.resolved(a.dataSet ?? e.saltDataSet) else {
            return SaltCalculation(salt: s, volume: e.volume, failure: T("salt.perLiterPositive"))
        }
        let borrowed = v.borrowed.isEmpty ? nil : v.borrowed
        guard a.liters > 0 else {
            return SaltCalculation(salt: s, dataSet: v.set, data: v.data, borrowed: borrowed, volume: e.volume, failure: T("salt.amountPositive"))
        }
        if a.adjustTank == true {
            guard let actual = measuredSalinity(salinity: a.salinity, density: a.density, relativeDensity: a.relativeDensity, temperature: a.temperature) else {
                return SaltCalculation(salt: s, dataSet: v.set, data: v.data, borrowed: borrowed, volume: e.volume, failure: T("salt.readingOutOfRange"))
            }
            let r = SaltCalculator.freshWaterAdjusting(liters: a.liters, targetSalinity: a.targetSalinity, tankVolume: e.volume, tankSalinity: actual,
                                                       salt: v.data, batchLiters: a.batchLiters, maxPerDay: e.maxSalinityPerDay)
            return SaltCalculation(salt: s, dataSet: v.set, data: v.data, borrowed: borrowed, volume: e.volume, salinityActual: actual,
                                   result: SaltCalculator.withTankChange(r, liters: a.liters, tankVolume: e.volume, tankValues: a.tankValues ?? [:]))
        }
        let r = SaltCalculator.freshWater(liters: a.liters, targetSalinity: a.targetSalinity, salt: v.data, batchLiters: a.batchLiters)
        return SaltCalculation(salt: s, dataSet: v.set, data: v.data, borrowed: borrowed, volume: e.volume,
                               result: SaltCalculator.withTankChange(r, liters: a.liters, tankVolume: e.volume, tankValues: a.tankValues ?? [:]))
    }

    /// Salinity from one of the three readings (salinity, density, relative density at `temperature`, default 25 °C); nil if none or out of range.
    static func measuredSalinity(salinity: Double?, density: Double?, relativeDensity: Double?, temperature: Double?) -> Double? {
        let t = temperature ?? 25
        if let x = salinity { return x }
        if let d = density { return Density.salinity(densityKgPerLiter: d, temperature: t) }
        if let r = relativeDensity { return Density.salinity(relativeDensity: r, temperature: t) }
        return nil
    }

    static func saltCorrection(_ store: Store, tank: Int, _ a: SaltCorrectionRequest) async throws -> SaltCalculation<SaltCalculator.CorrectionResult> {
        let e = try await store.settings(tank: tank)
        let s = try await saltProfile(store, a.salt ?? e.defaultSalt)
        guard let v = s.resolved(a.dataSet ?? e.saltDataSet) else {
            return SaltCalculation(salt: s, volume: e.volume, failure: T("salt.perLiterPositive"))
        }
        let borrowed = v.borrowed.isEmpty ? nil : v.borrowed
        let t = a.temperature ?? 25
        let actual: Double? = if let x = a.salinity { x }
            else if let d = a.density { Density.salinity(densityKgPerLiter: d, temperature: t) }
            else if let r = a.relativeDensity { Density.salinity(relativeDensity: r, temperature: t) }
            else { nil }
        guard let actual else {
            return SaltCalculation(salt: s, dataSet: v.set, data: v.data, borrowed: borrowed, volume: e.volume, failure: T("salt.readingOutOfRange"))
        }
        let r = SaltCalculator.correction(volume: e.volume, actualSalinity: actual, targetSalinity: a.targetSalinity,
                                      salt: v.data, maxPerDay: e.maxSalinityPerDay)
        return SaltCalculation(salt: s, dataSet: v.set, data: v.data, borrowed: borrowed, volume: e.volume, salinityActual: actual, result: r)
    }

    /// Products of the dosing calculator in display order (both apps group by the order of `group`): pure chemicals, Balling
    /// solutions (with the catalog recipes marked `balling`), then one group per manufacturer in alphabetical order (the catalog systems of the
    /// manufacturer), finally the profiles from AquaCalculator.
    /// Group of a dosing profile in the selection (as in `agentInfos`).
    static func profileGroup(_ d: DosingProfile) -> String {
        if !d.isCatalog { return Names.t(d.deprecated ? "agentGroup.aquaCalculatorProfilesOutdated" : "agentGroup.aquaCalculatorProfiles") }
        if d.category == "balling" { return DosingAgent.ballingA.groupName }
        return d.manufacturer.flatMap { $0.isEmpty ? nil : $0 } ?? Names.t("agentGroup.manufacturerProfiles")
    }

    static func dosingProducts(_ store: Store) async throws -> [DosingProductInfo] {
        DosingProducts.all(settings: try await store.settings().agent, profiles: try await store.dosingProfiles(),
                           additives: await store.additives, group: profileGroup)
    }

    static func agentInfos(settings: AgentSettings, profiles: [DosingProfile]) -> [AgentInfo] {
        func info(_ m: DosingAgent) -> AgentInfo {
            let p = m.dosingProduct(settings)
            return AgentInfo(id: m.rawValue, name: m.name, groupName: m.groupName, unit: p.unit.symbol,
                             parameter: m.parameter, maxPer100lPerDay: p.maxPer100lPerDay, hint: p.hint)
        }
        func info(_ d: DosingProfile, group: String) -> AgentInfo {
            AgentInfo(id: d.id, name: d.name, groupName: group,
                      unit: d.profileComponents.first?.dosingProduct.unit.symbol ?? "ml", parameter: d.parameter,
                      maxPer100lPerDay: nil, hint: d.hint?.text,
                      solutions: Dictionary(uniqueKeysWithValues: d.parameter.compactMap { p in d.component(for: p).map { (p.rawValue, $0.name) } }),
                      checkNotes: d.checkNotes, deprecated: d.deprecated,
                      units: d.isCatalog ? Dictionary(uniqueKeysWithValues: d.parameter.compactMap { p in d.component(for: p).map { (p.rawValue, $0.dosingProduct.unit.symbol) } }) : nil,
                      limits: d.isCatalog ? Dictionary(uniqueKeysWithValues: d.parameter.compactMap { p in d.component(for: p)?.dosingProduct.maxPer100lPerDay.map { (p.rawValue, $0) } }) : nil,
                      source: d.source, sourceDate: d.sourceDate)
        }
        let chemicals: [DosingAgent] = [.caCl2, .nahco3, .na2co3, .mgCl2, .mgSO4, .mgMix]
        let balling: [DosingAgent] = [.ballingA, .ballingB, .ballingC]
        let usable = profiles.filter { !$0.parameter.isEmpty }
        // Manufacturer → the catalog systems by name
        var byManufacturer: [String: [AgentInfo]] = [:]
        let byName: (DosingProfile, DosingProfile) -> Bool = { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        // Catalog recipes marked `balling` (classic Balling) go with the Balling solutions
        let ballingProfiles = usable.filter { $0.isCatalog && $0.category == "balling" }.sorted(by: byName)
            .map { info($0, group: DosingAgent.ballingA.groupName) }
        for d in usable.filter({ $0.isCatalog && $0.category != "balling" }).sorted(by: byName) {
            let group = d.manufacturer.flatMap { $0.isEmpty ? nil : $0 } ?? Names.t("agentGroup.manufacturerProfiles")
            byManufacturer[group, default: []].append(info(d, group: group))
        }
        let manufacturers = byManufacturer.keys.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        let imported = usable.filter { !$0.isCatalog }.map { d in
            info(d, group: Names.t(d.deprecated ? "agentGroup.aquaCalculatorProfilesOutdated" : "agentGroup.aquaCalculatorProfiles"))
        }
        return chemicals.map(info) + balling.map(info) + ballingProfiles + manufacturers.flatMap { byManufacturer[$0] ?? [] } + imported
    }

    /// Product for a built-in agent or the matching solution of a dosing profile, plus additional messages
    /// (logic in `ReefCore.AgentSelection`, shared with the Mac app).
    static func dosingProduct(_ store: Store, _ id: String, _ p: Parameter, _ e: AppSettings) async throws -> (Product, [Message]) {
        var profile: DosingProfile? = nil
        if let pid = AgentSelection.profileId(id) { profile = try await store.dosingProfile(id: pid) }
        guard let r = AgentSelection.dosingProduct(id: id, parameter: p, settings: e.agent, profile: profile) else {
            throw HTTPError(.badRequest, message: T("dosing.unknownAgent", ["agent": id]))
        }
        return (r.dosingProduct, r.messages)
    }

    static func withAdditional(_ r: CorrectionResult, _ z: [Message]) -> CorrectionResult { var r = r; r.messages += z; return r }
    static func withAdditional(_ r: DosingCalculator.ConsumptionResult, _ z: [Message]) -> DosingCalculator.ConsumptionResult { var r = r; r.messages += z; return r }

    static func parameterInfos(_ store: Store) async throws -> [ValueInfo] {
        let targetEntries = Dictionary(uniqueKeysWithValues: try await store.targetRanges().map { ($0.parameter, $0) })
        let fixed = WaterParameter.allCases.map { w in
            ValueInfo(id: w.rawValue, name: Names.t(w.name), short: Names.t(w.short), unit: w.unit, decimals: w.decimals,
                     min: targetEntries[w]?.min, max: targetEntries[w]?.max, scaleMin: targetEntries[w]?.scaleMin, scaleMax: targetEntries[w]?.scaleMax,
                     active: targetEntries[w]?.active == false ? false : nil, tests: Names.list(w.homeTests))
        }
        // Describe active additional values (home tests) like fixed values so the web app treats them the same
        let additional = try await store.additionalParameters().filter(\.active).map { z in
            ValueInfo(id: z.key, name: Names.t(z.name), short: Names.t(z.short), unit: z.unit, decimals: z.decimals,
                     min: z.min, max: z.max, scaleMin: z.scaleMin, scaleMax: z.scaleMax, additional: true, tests: Names.list(z.tests))
        }
        return fixed + additional
    }

    static func saltProfile(_ store: Store, _ id: String) async throws -> SaltProfile {
        if let s = try await store.salt(id: id) { return s }
        if let s = try await store.salts().first { return s }
        throw HTTPError(.badRequest, message: T("salt.noProfiles"))
    }

    static func check(_ s: SaltProfile) throws {
        guard !s.name.trimmingCharacters(in: .whitespaces).isEmpty else { throw HTTPError(.badRequest, message: T("salt.nameMissing")) }
        // At least one data set with the salt amount; each data set present has at least one value, none negative
        // (a source may leave values out, e.g. a manufacturer that only gives the dosage), reference salinity 20–45 ‰
        let sets = [s.manufacturer, s.measured].compactMap { $0 }
        guard sets.contains(where: { ($0.gramsPerLiter ?? 0) > 0 }),
              sets.allSatisfy({ d in d.missing.count < SaltData.Field.allCases.count && SaltData.Field.allCases.allSatisfy { (d[$0] ?? 0) >= 0 } && d.gramsPerLiter != 0 }) else {
            throw HTTPError(.badRequest, message: T("salt.perLiterPositive"))
        }
        guard sets.allSatisfy({ (20...45).contains($0.referenceSalinity) }) else {
            throw HTTPError(.badRequest, message: T("salt.referenceSalinityRange"))
        }
    }
}

extension Error {
    var text: String { (self as? DosingError)?.text ?? String(describing: self) }
}

extension Seed: ResponseEncodable {}
extension DosingProfile: @retroactive ResponseEncodable {}
extension DosingProductInfo: @retroactive ResponseEncodable {}
extension MixRecipe.Sheet: @retroactive ResponseEncodable {}
extension Additive: @retroactive ResponseEncodable {}

/// Headers that keep other sites from using the app (since 2026-12-06): no embedding in a frame of another site (clickjacking: a page
/// that lays the settings invisibly over its own buttons); the Home Assistant ingress embeds the app from its own origin, which
/// `'self'` allows. Files are only used as the type the server names, and links to other sites carry no address of the server.
struct SecurityHeadersMiddleware: RouterMiddleware {
    typealias Context = ReefRequestContext
    func handle(_ request: Request, context: Context, next: (Request, Context) async throws -> Response) async throws -> Response {
        var response: Response
        do { response = try await next(request, context) }
        catch let error as HTTPResponseError { response = try error.response(from: request, context: context) }   // also on errors (401 …)
        response.headers[.contentSecurityPolicy] = "frame-ancestors 'self'"
        response.headers[.xContentTypeOptions] = "nosniff"
        response.headers[.init("Referrer-Policy")!] = "same-origin"
        return response
    }
}
