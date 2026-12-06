import Foundation
import Testing
import ReefCore
@testable import ReefServerLib

@Suite("Own catalog of dosing profiles")
struct DosingCatalogTests {
    func freshStore() throws -> Store {
        try Store(pathname: FileManager.default.temporaryDirectory.appending(path: "reefvista-dosing-\(UUID().uuidString).sqlite").path)
    }
    // Invented values
    let entry = DosingProfile(id: "testfirma-zwei-teile", name: "Testfirma Zwei Teile", manufacturer: "Testfirma",
                              solutions: [.init(name: "Ca", calcium: 40, maxPer100lPerDay: 25), .init(name: "KH", kh: 5)])

    /// One profile (the calculators' way) is translated like the list, so results name the solutions in the app's language.
    @Test func singleProfileIsLocalized() async throws {
        let store = try freshStore()
        var p = DosingProfile(id: "firma-salze", name: "Firma – Lösung", manufacturer: "Firma", solutions: [.init(name: "Lösung 1", calcium: 10)])
        p.translations = ["it": .init(solutionNames: ["Soluzione 1"])]
        try await store.saveDosingProfile(p)
        await Language.$overridden.withValue(.it) {
            #expect((try? await store.dosingProfile(id: "firma-salze"))??.solutions?.first?.name == "Soluzione 1")
        }
    }

    @Test func supplementCreatesUpdatesAndLeavesImportsAlone() async throws {
        let s = try freshStore()
        #expect(try await s.supplementDosingProfiles([entry]) == (1, 0, 0))
        #expect(try await s.supplementDosingProfiles([entry]) == (0, 0, 0))   // unchanged
        var changed = entry
        changed.solutions?[1].kh = 6
        #expect(try await s.supplementDosingProfiles([changed]) == (0, 1, 0))
        #expect(try await s.dosingProfile(id: entry.id)?.solutions?[1].kh == 6)

        // An imported profile (AquaCalculator) with the same ID is never overwritten by the catalog
        let imported = DosingProfile(id: "acalc-b7", name: "Importiert", calcium: 80, alkalinity: 0, magnesium: 0)
        _ = try await s.applySeed(Seed(source: "Test", createdAt: 0, tankName: "Riff Nord", measurements: [], salts: [], dosingProfiles: [imported]))
        let id = try #require(try await s.dosingProfiles().first { !$0.isCatalog }?.id)
        let clash = DosingProfile(id: id, name: "Katalog", manufacturer: "X", solutions: [.init(name: "A", calcium: 1)])
        #expect(try await s.supplementDosingProfiles([clash]) == (1, 0, 0))   // → "<id>-hersteller"
        #expect(try await s.dosingProfile(id: id)?.isCatalog == false)
        #expect(try await s.dosingProfile(id: id + "-hersteller")?.isCatalog == true)
        #expect(try await s.supplementDosingProfiles([clash]) == (0, 0, 0))   // found again there
        // The imported profile is deleted later: the catalog profile under "<id>-hersteller" is still updated
        #expect(try await s.deleteDosingProfile(id: id))
        var newer = clash
        newer.solutions?[0].calcium = 2
        #expect(try await s.supplementDosingProfiles([newer]) == (0, 1, 0))
        #expect(try await s.dosingProfile(id: id + "-hersteller")?.solutions?[0].calcium == 2)
        #expect(try await s.dosingProfile(id: id) == nil)
    }

    @Test func deletedProfilesStayDeleted() async throws {
        let s = try freshStore()
        _ = try await s.supplementDosingProfiles([entry])
        let imported = DosingProfile(id: "acalc-b9", name: "Alt importiert", calcium: 80, alkalinity: 0, magnesium: 0, deprecated: true)
        let seed = Seed(source: "Test", createdAt: 0, tankName: "Riff Nord", measurements: [], salts: [], dosingProfiles: [imported])
        _ = try await s.applySeed(seed)
        let id = try #require(try await s.dosingProfiles().first { !$0.isCatalog }?.id)
        let first = try await s.deleteDosingProfile(id: id), second = try await s.deleteDosingProfile(id: id)
        #expect(first && !second)
        #expect(try await s.deleteDosingProfile(id: entry.id))
        // Neither a new import nor the catalog brings them back
        #expect(try await s.applySeed(seed).dosingProfiles == 0)
        #expect(try await s.supplementDosingProfiles([entry]) == (0, 0, 0))
        #expect(try await s.dosingProfiles().isEmpty)
    }

    /// Delete a catalog product with all its forms, refused while a running dosing uses it, and restore it (since 2026-12-02)
    @Test func deleteAndRestoreCatalogProduct() async throws {
        let s = try freshStore()
        var liquid = entry, powder = entry
        liquid.product = "testfirma-set"; liquid.productName = "Testfirma Set"
        powder.id = "testfirma-zwei-teile-pulver"; powder.product = "testfirma-set"; powder.productName = "Testfirma Set"
        _ = try await s.supplementDosingProfiles([liquid, powder])
        // in the running dosing: not deleted
        var e = try await s.settings()
        e.dosings = [CurrentDosing(agent: "Testfirma Set", product: "testfirma-set", form: liquid.id, parts: [])]
        try await s.setSettings(e)
        await #expect(throws: Store.DosingProductError.self) { try await s.deleteDosingProduct(id: "testfirma-set") }
        e.dosings = []
        try await s.setSettings(e)
        #expect(try await s.deleteDosingProduct(id: "testfirma-set"))
        #expect(try await s.dosingProfiles().isEmpty)
        #expect(try await s.deleteDosingProduct(id: "testfirma-set") == false)
        #expect(try await s.deleteDosingProduct(id: "afrSolution") == false)   // built-in agents are no catalog products
        // the catalog does not bring it back, but it can be restored with both forms
        #expect(try await s.supplementDosingProfiles([liquid, powder]) == (0, 0, 0))
        #expect(try await s.restorableDosingProducts() == [.init(id: "testfirma-set", name: "Testfirma Set")])
        #expect(try await s.restoreDosingProduct(id: "testfirma-set"))
        #expect(Set(try await s.dosingProfiles().map(\.id)) == [liquid.id, powder.id])
        #expect(try await s.restorableDosingProducts().isEmpty)
        #expect(try await s.restoreDosingProduct(id: "testfirma-set") == false)
        // after the restore the catalog updates it again
        var newer = liquid
        newer.solutions?[0].calcium = 41
        #expect(try await s.supplementDosingProfiles([newer, powder]) == (0, 1, 0))
    }

    /// An imported profile was deleted while the catalog version lives under "<id>-hersteller": nothing to restore
    @Test func deletedImportWithCatalogVersionIsNotOffered() async throws {
        let s = try freshStore()
        let imported = DosingProfile(id: "acalc-b5", name: "Importiert", calcium: 80, alkalinity: 0, magnesium: 0)
        _ = try await s.applySeed(Seed(source: "Test", createdAt: 0, tankName: "Riff Nord", measurements: [], salts: [], dosingProfiles: [imported]))
        let id = try #require(try await s.dosingProfiles().first { !$0.isCatalog }?.id)
        let clash = DosingProfile(id: id, name: "Katalog", manufacturer: "X", solutions: [.init(name: "A", calcium: 1)])
        _ = try await s.supplementDosingProfiles([clash])
        #expect(try await s.deleteDosingProfile(id: id))
        #expect(try await s.restorableDosingProducts().isEmpty)
        // the catalog version is deleted too: it comes back under its own ID, which is free now
        #expect(try await s.deleteDosingProduct(id: id + "-hersteller"))
        #expect(try await s.restorableDosingProducts().map(\.id) == [id])
        #expect(try await s.restoreDosingProduct(id: id))
        #expect(try await s.dosingProfile(id: id)?.isCatalog == true)
    }

    /// A catalog additive is left out of the selection and comes back; refused while an own additive builds on it (since 2026-12-02)
    @Test func deleteAndRestoreCatalogAdditive() async throws {
        let s = try freshStore()
        // invented additives
        let json = #"[{"id":"testfirma-jod","manufacturer":"Testfirma","name":"Testfirma – Jod","category":"trace","unit":"ml","effects":{"iodine":0.1}},"#
            + #"{"id":"testfirma-kohle","manufacturer":"Testfirma","name":"Testfirma – Kohle","category":"carbon","unit":"ml"}]"#
        try await s.setAdditives(try JSONDecoder().decode([Additive].self, from: Data(json.utf8)))
        #expect(try await s.deleteDosingProduct(id: "additive-testfirma-jod"))
        #expect(await s.additives.map(\.id) == ["testfirma-kohle"])
        #expect(try await s.restorableDosingProducts() == [.init(id: "additive-testfirma-jod", name: "Testfirma – Jod")])
        // stays deleted after a restart (catalog loaded again)
        try await s.setAdditives(try JSONDecoder().decode([Additive].self, from: Data(json.utf8)))
        #expect(await s.additives.count == 1)
        #expect(try await s.restoreDosingProduct(id: "additive-testfirma-jod"))
        #expect(await s.additives.count == 2)
        #expect(try await s.restorableDosingProducts().isEmpty)
        // an own additive builds on the carbon source: not deleted
        var e = try await s.settings()
        var own = try JSONDecoder().decode(Additive.self, from: Data(#"{"id":"own-kohle","name":"Meine Kohle","category":"own","unit":"ml","basedOn":"testfirma-kohle"}"#.utf8))
        own.strength = 50
        e.agent.ownAdditives = [own]
        try await s.setSettings(e)
        await #expect(throws: Store.DosingProductError.self) { try await s.deleteDosingProduct(id: "additive-testfirma-kohle") }
        #expect(await s.additives.count == 2)
    }

    /// Pure chemicals are basic material (since 2026-12-02): not deletable, one deleted before comes back and is not offered to restore.
    @Test func pureChemicalsCannotBeDeleted() async throws {
        let s = try freshStore()
        let json = #"[{"id":"chemikalie-testnitrat","manufacturer":"Chemikalie","name":"Testnitrat","category":"raise","unit":"g","effects":{"nitrate":600}}]"#
        let catalog = try JSONDecoder().decode([Additive].self, from: Data(json.utf8))
        try await s.setAdditives(catalog)
        #expect(try await s.deleteDosingProduct(id: "additive-chemikalie-testnitrat") == false)
        #expect(await s.additives.count == 1)
        try await s.saveSetting("removedAdditiveIds", ["chemikalie-testnitrat"])   // deleted with an earlier version
        try await s.setAdditives(catalog)
        #expect(await s.additives.count == 1)
        #expect(try await s.restorableDosingProducts().isEmpty)
        let p = DosingProducts.all(settings: AgentSettings(), profiles: [], additives: catalog, group: { _ in "Test" })
            .first { $0.id == "additive-chemikalie-testnitrat" }
        #expect(p != nil && p?.catalog == nil)   // no delete button
    }

    @Test func agentOrderChemicalsBallingManufacturers() throws {
        // Invented catalog systems of two manufacturers, one of them also has built-in products (Tropic Marin)
        let zeta = DosingProfile(id: "zeta-a", name: "Zeta – A", manufacturer: "Zeta", solutions: [.init(name: "A", calcium: 50)])
        let tm = DosingProfile(id: "tm-x", name: "Tropic Marin – X", manufacturer: "Tropic Marin", solutions: [.init(name: "X", kh: 3)])
        let alpha = DosingProfile(id: "alpha-b", name: "Alpha – B", manufacturer: "Alpha", solutions: [.init(name: "B", magnesium: 9)])
        let imported = DosingProfile(id: "imp", name: "AAA Import", calcium: 80, alkalinity: 0, magnesium: 0)
        var recipe = DosingProfile(id: "rezept", name: "Original Balling", manufacturer: "Autor", solutions: [.init(name: "1", calcium: 20)])
        recipe.category = "balling"
        let list = API.agentInfos(settings: AgentSettings(), profiles: [zeta, imported, tm, alpha, recipe])
        // The recipe marked `balling` follows the built-in Balling solutions, no group of its own for the author
        #expect(list.filter { $0.groupName == DosingAgent.ballingA.groupName }.map(\.id) == ["ballingA", "ballingB", "ballingC", "rezept"])
        #expect(!list.contains { $0.groupName == "Autor" })
        var groups: [String] = []
        for g in list.map(\.groupName) where !groups.contains(g) { groups.append(g) }
        #expect(Array(groups.prefix(2)) == [DosingAgent.caCl2.groupName, DosingAgent.ballingA.groupName])
        #expect(Array(groups.dropFirst(2).prefix(3)) == ["Alpha", "Tropic Marin", "Zeta"])
        #expect(groups.last == Names.t("agentGroup.aquaCalculatorProfiles"))
        // All-For-Reef and Bio-Magnesium are catalog systems since 2026-12-02: no built-in agents in the Tropic Marin group
        #expect(list.filter { $0.groupName == "Tropic Marin" }.map(\.id) == ["tm-x"])
    }

    @Test func agentListGroupsCatalogFirst() async throws {
        let s = try freshStore()
        _ = try await s.supplementDosingProfiles([entry])
        _ = try await s.applySeed(Seed(source: "Test", createdAt: 0, tankName: "Riff Nord", measurements: [], salts: [],
                                       dosingProfiles: [DosingProfile(id: "acalc-b1", name: "AAA Import", calcium: 80, alkalinity: 0, magnesium: 0)]))
        let profiles = try await s.dosingProfiles()
        #expect(profiles.contains { $0.isCatalog } && profiles.contains { !$0.isCatalog })
    }

    /// The catalog that a new installation gets: manufacturer statements only, no AquaCalculator data or keys,
    /// every profile with manufacturer, source and at least one solution with an effect; IDs unique and no built-in agent ID.
    @Test func catalogFile() async throws {
        let url = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Data/dosing-profiles.json")
        let data = try Data(contentsOf: url)
        let text = String(decoding: data, as: UTF8.self)
        #expect(!text.contains("acalc") && !text.contains("AquaCalculator"))
        let catalog = try JSONDecoder().decode([DosingProfile].self, from: data)
        #expect(!catalog.isEmpty)
        for p in catalog {
            #expect(p.isCatalog && p.manufacturer?.isEmpty == false && p.source?.isEmpty == false && !p.parameter.isEmpty, "\(p.id)")
            #expect(DosingAgent(rawValue: p.id) == nil, "\(p.id)")
            // hint and recipe in all three languages (since 2026-12-02)
            for text in [p.hint, p.recipe].compactMap({ $0 }) {
                #expect(["de", "it", "en"].allSatisfy { text.texts[$0]?.isEmpty == false }, "\(p.id)")
            }
            for t in (p.translations ?? [:]).values {
                #expect(t.solutionNames == nil || t.solutionNames?.count == p.solutions?.count, "\(p.id)")
            }
            // the remark, shown as a warning with every result, in Italian and English too (code review 2026-12-06)
            if p.remark?.isEmpty == false {
                #expect(["it", "en"].allSatisfy { p.translations?[$0]?.remark?.isEmpty == false }, "\(p.id)")
            }
        }
        #expect(Set(catalog.map(\.id)).count == catalog.count)
        // recipes for „Lösung ansetzen“: only for solutions from powder, every container a component of the form with a positive amount
        for p in catalog where p.mix != nil {
            #expect(p.form == .powderMixed, "\(p.id)")
            for part in p.mix!.parts {
                #expect((Int(part.component) ?? 0) >= 1 && (Int(part.component) ?? 0) <= (p.solutions?.count ?? 0) && part.liters > 0, "\(p.id)")
                #expect(!part.items.isEmpty && part.items.allSatisfy { $0.amount > 0 && ["g", "ml"].contains($0.unit) }, "\(p.id)")
            }
        }
        #expect(catalog.filter { $0.mix != nil }.count >= 14)
        let s = try freshStore()
        #expect(try await s.supplementDosingProfiles(catalog).new == catalog.count)
    }
}

/// Additives catalog (since 2026-11-28): manufacturer statements only, decodable, known value keys, sensible numbers.
@Suite("Additives catalog")
struct AdditivesCatalogTests {
    @Test func catalogFile() throws {
        let url = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Data/additives.json")
        let data = try Data(contentsOf: url)
        let text = String(decoding: data, as: UTF8.self)
        #expect(!text.contains("acalc") && !text.contains("AquaCalculator"))
        let list = try JSONDecoder().decode([Additive].self, from: data)
        #expect(list.count >= 90 && Set(list.map(\.id)).count == list.count)
        let keys = Set(WaterParameter.allCases.map(\.rawValue) + AdditionalParameters.catalog.map(\.key))
        for a in list {
            #expect(a.category != .own && ["ml", "g", "drops"].contains(a.unit), "\(a.id)")
            for (k, v) in a.effects ?? [:] { #expect(keys.contains(k) && v != 0, "\(a.id) \(k)") }
            #expect(a.effects != nil || a.dose != nil || !(a.table ?? []).isEmpty, "\(a.id) has neither effects nor guideline")
            if a.category == .lower { #expect((a.effects ?? [:]).values.allSatisfy { $0 < 0 }, "\(a.id)") }
            // potassium nitrate and potassium dihydrogen phosphate: nitrate or phosphate only, never potassium as the target
            if a.effects?["potassium"] != nil, a.effects?["nitrate"] != nil || a.effects?["phosphate"] != nil {
                #expect(!a.parameters.contains("potassium") && a.parameters.count == 1, "\(a.id)")
            }
            if a.manufacturer != "Chemikalie" { #expect(a.source?.isEmpty == false, "\(a.id)") }
            #expect(a.hint?.isEmpty == false, "\(a.id)")
            // hint and remark also in Italian and English (since 2026-12-02); an uncertain remark stays recognisable
            for lang in ["it", "en"] {
                let t = a.translations?[lang]
                #expect(t?.hint?.isEmpty == false && (a.remark == nil) == (t?.remark == nil), "\(a.id) \(lang)")
                if let r = a.remark, Additive.isUncertainRemark(r) { #expect(Additive.isUncertainRemark(t?.remark ?? ""), "\(a.id) \(lang)") }
            }
            // conditions (since 2026-11-29): known tank types and value keys, steps with a rhythm
            let pseudo: Set<String> = [Additive.tankAgeKey, Additive.calciumPerDayKey]
            for r in a.table ?? [] {
                for t in r.tank ?? [] { #expect(Additive.TankType(rawValue: t) != nil, "\(a.id) \(t)") }
                for k in Array((r.min ?? [:]).keys) + Array((r.max ?? [:]).keys) { #expect(keys.contains(k) || pseudo.contains(k), "\(a.id) \(k)") }
            }
            for st in [a.dose?.step] + (a.table ?? []).map(\.step) { if let st { #expect((st.everyDays ?? 0) > 0, "\(a.id) step") } }
        }
        // Red Sea NO3:PO4-X: mixed reef and SPS rows apart, every tank type has rows
        let x = try #require(list.first { $0.id == "red-sea-no3-po4-x" })
        for t in Additive.TankType.allCases { #expect((x.table ?? []).contains { $0.tank?.contains(t.rawValue) == true }, "\(t)") }
        #expect(list.first { $0.id == "tropic-marin-np-bacto-balance" }?.inputs.tankAge == true)
        #expect(list.first { $0.id == "red-sea-trace-colors-a-iodine-plus" }?.inputs.calcium == true)
    }
}
