import XCTest
import SwiftData
@testable import Sipped

final class ExpeditionParserTests: XCTestCase {
    func testAllPackTypesAndOptionalGeography() throws {
        for type in ExpeditionPackType.allCases {
            let geography = type.requiresGeography ? #", "countryOrRegion": "United Kingdom""# : ""
            let analysis = try ExpeditionPackParser.analyze(data: validJSON(type: type.rawValue, geography: geography))
            XCTAssertEqual(analysis.document.packType, type)
            XCTAssertEqual(analysis.document.schemaVersion, 1)
        }
    }

    func testGeographicPackRequiresCountryOrRegion() {
        XCTAssertThrowsError(try ExpeditionPackParser.analyze(data: validJSON(type: "country", geography: ""))) { error in
            XCTAssertTrue(error.localizedDescription.contains("countryOrRegion is required"))
        }
    }

    func testStrictValidationRejectsPriorityDuplicateKeyAndBadDate() {
        let invalidValuesJSON = Self.validJSONString(type: "custom", geography: "")
            .replacingOccurrences(of: #""priority": 5"#, with: #""priority": 8"#)
            .replacingOccurrences(of: #""lastUpdated": "2026-07-10""#, with: #""lastUpdated": "10/07/2026""#)
        XCTAssertThrowsError(try ExpeditionPackParser.analyze(data: Data(invalidValuesJSON.utf8))) { error in
            let message = error.localizedDescription
            XCTAssertTrue(message.contains("priority must be from 1 to 5"))
            XCTAssertTrue(message.contains("lastUpdated must use YYYY-MM-DD"))
        }

        let duplicateItem = """
          ,{
            "itemID": "duplicate",
            "globalDrinkKey": "monster-energy:ultra-white",
            "canonicalName": "Ultra White",
            "brand": "Monster Energy",
            "aliases": [],
            "availability": "Current",
            "rarity": "Common",
            "priority": 3,
            "bestStores": [],
            "notes": ""
          }
        """
        let duplicateJSON = Self.validJSONString(type: "custom", geography: "")
            .replacingOccurrences(of: "\n  ]\n}", with: "\n\(duplicateItem)\n  ]\n}")
        XCTAssertThrowsError(try ExpeditionPackParser.analyze(data: Data(duplicateJSON.utf8))) { error in
            XCTAssertTrue(error.localizedDescription.contains("Duplicate globalDrinkKey"))
        }
    }

    func testUnknownFieldsProducePreviewWarnings() throws {
        let json = Self.validJSONString(type: "custom", geography: "")
            .replacingOccurrences(of: #""sourceNotes": "Fixture""#, with: #""sourceNotes": "Fixture", "futureField": true"#)
        let analysis = try ExpeditionPackParser.analyze(data: Data(json.utf8))
        XCTAssertTrue(analysis.warnings.contains { $0.contains("futureField") })
    }

    private func validJSON(type: String, geography: String) -> Data {
        Data(Self.validJSONString(type: type, geography: geography).utf8)
    }

    private static func validJSONString(type: String, geography: String) -> String {
        """
        {
          "schemaVersion": 1,
          "packID": "fixture-pack",
          "packType": "\(type)",
          "title": "Fixture Expedition"\(geography),
          "lastUpdated": "2026-07-10",
          "sourceNotes": "Fixture",
          "items": [
            {
              "itemID": "ultra-white",
              "globalDrinkKey": "monster-energy:ultra-white",
              "canonicalName": "Ultra White",
              "brand": "Monster Energy",
              "aliases": ["Monster Ultra White"],
              "availability": "Current",
              "rarity": "Common",
              "priority": 5,
              "bestStores": ["Tesco"],
              "notes": ""
            }
          ]
        }
        """
    }
}

final class ExpeditionMatchingTests: XCTestCase {
    private let item = ExpeditionItemSnapshot(
        globalDrinkKey: "monster-energy:ultra-white",
        canonicalName: "Ultra White",
        brand: "Monster Energy",
        aliases: ["Monster Ultra White"],
        priority: 5,
        originalOrder: 0
    )

    func testSavedAssociationWinsBeforeNameMatching() {
        let linkedID = UUID()
        let drinks = [
            ExpeditionDrinkSnapshot(backupID: linkedID, name: "Completely Different", statusRawValue: "Bought"),
            ExpeditionDrinkSnapshot(backupID: UUID(), name: "Monster Ultra White", statusRawValue: "Wishlist")
        ]
        let result = ExpeditionMatchingEngine.match(
            item: item,
            drinks: drinks,
            associations: [.init(globalDrinkKey: item.globalDrinkKey, targetDrinkBackupID: linkedID, requiresResolution: false)]
        )
        XCTAssertEqual(result.drinkBackupID, linkedID)
        XCTAssertEqual(result.state, .found)
        XCTAssertTrue(result.usedSavedAssociation)
    }

    func testAliasMatchingAndStatusMapping() {
        let id = UUID()
        let result = ExpeditionMatchingEngine.match(
            item: item,
            drinks: [.init(backupID: id, name: "Monster Ultra White 500ml can", statusRawValue: "Wishlist")],
            associations: []
        )
        XCTAssertEqual(result.drinkBackupID, id)
        XCTAssertEqual(result.state, .wishlisted)
    }

    func testAmbiguousNameRemainsMissing() {
        let drinks = [
            ExpeditionDrinkSnapshot(backupID: UUID(), name: "Monster Ultra White", statusRawValue: "Drank"),
            ExpeditionDrinkSnapshot(backupID: UUID(), name: "Monster Ultra White", statusRawValue: "Bought")
        ]
        let result = ExpeditionMatchingEngine.match(item: item, drinks: drinks, associations: [])
        XCTAssertTrue(result.isAmbiguous)
        XCTAssertNil(result.drinkBackupID)
        XCTAssertEqual(result.state, .missing)
    }

    func testFuzzyCandidateFindsCloseNameWithoutChangingMatchState() throws {
        let candidateID = UUID()
        let drinks = [
            ExpeditionDrinkSnapshot(backupID: candidateID, name: "Monster Energy Ultra Wite", statusRawValue: "Drank"),
            ExpeditionDrinkSnapshot(backupID: UUID(), name: "Red Bull Original", statusRawValue: "Bought")
        ]

        let candidate = try XCTUnwrap(ExpeditionMatchingEngine.fuzzyCandidate(item: item, drinks: drinks))
        XCTAssertEqual(candidate.drinkBackupID, candidateID)
        XCTAssertGreaterThan(candidate.score, 0.8)

        // A fuzzy suggestion must never count as ownership until the user confirms and saves an association.
        let unresolved = ExpeditionMatchingEngine.match(item: item, drinks: drinks, associations: [])
        XCTAssertNil(unresolved.drinkBackupID)
        XCTAssertEqual(unresolved.state, .missing)
    }

    func testFuzzyCandidateRejectsUnrelatedNames() {
        let drinks = [
            ExpeditionDrinkSnapshot(backupID: UUID(), name: "Red Bull Original", statusRawValue: "Bought"),
            ExpeditionDrinkSnapshot(backupID: UUID(), name: "Lucozade Orange", statusRawValue: "Drank")
        ]
        XCTAssertNil(ExpeditionMatchingEngine.fuzzyCandidate(item: item, drinks: drinks))
    }

    func testRequestedOrderingUsesStatusThenPriorityThenJSONOrder() {
        struct Row: Equatable { let name: String; let state: ExpeditionItemState; let priority: Int; let order: Int }
        let input = [
            Row(name: "found", state: .found, priority: 5, order: 0),
            Row(name: "missing-low", state: .missing, priority: 2, order: 1),
            Row(name: "wishlist", state: .wishlisted, priority: 5, order: 2),
            Row(name: "missing-first", state: .missing, priority: 5, order: 4),
            Row(name: "missing-second", state: .missing, priority: 5, order: 8)
        ]
        let sorted = ExpeditionMatchingEngine.sorted(input, state: \.state, priority: \.priority, originalOrder: \.order)
        XCTAssertEqual(sorted.map(\.name), ["missing-first", "missing-second", "missing-low", "wishlist", "found"])
    }
}

final class ExpeditionCountryFlagTests: XCTestCase {
    func testCountryNamesAndAliasesResolveOffline() {
        XCTAssertEqual(ExpeditionCountryFlag.emoji(for: "United Kingdom"), "🇬🇧")
        XCTAssertEqual(ExpeditionCountryFlag.emoji(for: "Japan"), "🇯🇵")
        XCTAssertEqual(ExpeditionCountryFlag.emoji(for: "USA"), "🇺🇸")
        XCTAssertEqual(ExpeditionCountryFlag.emoji(for: "de"), "🇩🇪")
    }

    func testUnknownOrBlankCountryUsesFallback() {
        XCTAssertNil(ExpeditionCountryFlag.emoji(for: "Atlantis"))
        XCTAssertNil(ExpeditionCountryFlag.emoji(for: "  "))
        XCTAssertNil(ExpeditionCountryFlag.emoji(for: nil))
    }
}

final class ExpeditionHomeBaseTests: XCTestCase {
    func testLegacyNamesAndStableIdentifiersResolveToSameCountry() throws {
        let stable = try XCTUnwrap(ExpeditionLocationCatalogue.resolve("country:GB"))
        XCTAssertEqual(ExpeditionLocationCatalogue.resolve("United Kingdom"), stable)
        XCTAssertEqual(ExpeditionLocationCatalogue.resolve("UK"), stable)
        XCTAssertEqual(stable.id, "country:GB")
    }

    func testExactRegionalAndAwayRelationshipsAreDeterministic() throws {
        let uk = try XCTUnwrap(ExpeditionLocationCatalogue.resolve("United Kingdom"))
        let france = try XCTUnwrap(ExpeditionLocationCatalogue.resolve("France"))
        let europe = try XCTUnwrap(ExpeditionLocationCatalogue.resolve("Europe"))
        let japan = try XCTUnwrap(ExpeditionLocationCatalogue.resolve("Japan"))

        XCTAssertEqual(ExpeditionLocationCatalogue.relationship(expedition: uk, home: uk), .exactHome)
        XCTAssertEqual(ExpeditionLocationCatalogue.relationship(expedition: france, home: uk), .withinHomeRegion)
        XCTAssertEqual(ExpeditionLocationCatalogue.relationship(expedition: europe, home: uk), .withinHomeRegion)
        XCTAssertEqual(ExpeditionLocationCatalogue.relationship(expedition: japan, home: uk), .away)
        XCTAssertEqual(ExpeditionLocationCatalogue.relationship(expedition: uk, home: nil), .unset)
        XCTAssertEqual(ExpeditionLocationCatalogue.relationship(expedition: nil, home: uk), .unknown)
    }

    func testSelectableLocationsOnlyUseRecognisedImportedGeographyAndRetainSelection() {
        let choices = ExpeditionLocationCatalogue.selectableLocations(
            from: ["United Kingdom", "Atlantis", nil],
            retaining: "country:JP"
        )
        XCTAssertEqual(Set(choices.map(\.id)), Set(["country:GB", "country:JP"]))
    }

    func testMalformedStoredIdentifierFallsBackWithoutRewritingRawValue() {
        let raw = "country:retired-example"
        XCTAssertNil(ExpeditionHomeBasePreference.resolvedLocation(rawIdentifier: raw))
        XCTAssertEqual(raw, "country:retired-example")
    }

    func testPresentationCoversNeutralHomeRegionAwayAndUnknownStates() {
        let neutral = presentation(geography: "France", home: "")
        let home = presentation(geography: "United Kingdom", home: "country:GB")
        let region = presentation(geography: "France", home: "country:GB")
        let away = presentation(geography: "Japan", home: "country:GB")
        let unknown = presentation(geography: "Atlantis", home: "country:GB")

        XCTAssertEqual(neutral.relationship, .unset)
        XCTAssertEqual(home.relationship, .exactHome)
        XCTAssertEqual(region.relationship, .withinHomeRegion)
        XCTAssertEqual(away.relationship, .away)
        XCTAssertEqual(unknown.relationship, .unknown)
        XCTAssertFalse(away.availabilityText.localizedCaseInsensitiveContains("import"))
        XCTAssertFalse(away.availabilityText.localizedCaseInsensitiveContains("bought"))
    }

    private func presentation(geography: String, home: String) -> ExpeditionPresentation {
        ExpeditionPresentationFormatter.presentation(
            packType: .country,
            geography: geography,
            homeIdentifier: home,
            missing: 2,
            wishlisted: 1
        )
    }
}

@MainActor
final class ExpeditionPersistenceTests: XCTestCase {
    func testBackupRestoreIsIdempotentAndDoesNotCreateDrinks() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let can = Can(name: "Monster Ultra White", backupID: UUID(), status: .drank)
        context.insert(can)
        let pack = makePack()
        pack.isActive = true
        context.insert(pack)
        let link = GlobalDrinkAssociation(
            globalDrinkKey: "monster-energy:ultra-white",
            targetDrinkBackupID: can.backupID,
            lastKnownDrinkName: can.name,
            source: .manual
        )
        context.insert(link)
        try context.save()

        let payload = ExpeditionStore.makeBackup(packs: [pack], associations: [link])
        try ExpeditionStore.restore(payload, context: context)
        try ExpeditionStore.restore(payload, context: context)

        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Can>()), 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ExpeditionPack>()), 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<GlobalDrinkAssociation>()), 1)
        XCTAssertTrue(try XCTUnwrap(context.fetch(FetchDescriptor<ExpeditionPack>()).first).isActive)
    }

    func testMissingRestoredDrinkLeavesResolvableAssociationWithoutCreatingCan() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let payload = ExpeditionBackupPayload(
            packs: [],
            activePackInstanceID: nil,
            associations: [.init(
                globalDrinkKey: "monster-energy:missing",
                targetDrinkBackupID: UUID(),
                lastKnownDrinkName: "Missing Drink",
                source: .manual,
                requiresResolution: false,
                updatedAt: .now
            )]
        )
        try ExpeditionStore.restore(payload, context: context)
        let association = try XCTUnwrap(context.fetch(FetchDescriptor<GlobalDrinkAssociation>()).first)
        XCTAssertTrue(association.requiresResolution)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Can>()), 0)
    }

    func testRestoreWithoutIncomingActivePackPreservesExistingSelection() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let existing = makePack()
        existing.isActive = true
        context.insert(existing)
        try context.save()
        let payload = ExpeditionBackupPayload(packs: [], activePackInstanceID: nil, associations: [])

        try ExpeditionStore.restore(payload, context: context)

        XCTAssertTrue(existing.isActive)
    }

    func testDeletedDrinkAssociationsRemainVisibleForResolution() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let can = Can(name: "Monster Ultra White", status: .drank)
        let association = GlobalDrinkAssociation(
            globalDrinkKey: "monster-energy:ultra-white",
            targetDrinkBackupID: can.backupID,
            lastKnownDrinkName: can.name,
            source: .manual
        )
        context.insert(can)
        context.insert(association)
        try context.save()

        try ExpeditionStore.invalidateAssociations(targeting: [can.backupID], context: context)

        XCTAssertNil(association.targetDrinkBackupID)
        XCTAssertTrue(association.requiresResolution)
        XCTAssertEqual(association.lastKnownDrinkName, can.name)
    }

    func testDeletingPackPreservesDrinkAndAssociation() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let can = Can(name: "Monster Ultra White", status: .bought)
        let pack = makePack()
        let link = GlobalDrinkAssociation(
            globalDrinkKey: "monster-energy:ultra-white",
            targetDrinkBackupID: can.backupID,
            lastKnownDrinkName: can.name,
            source: .automatic
        )
        context.insert(can)
        context.insert(pack)
        context.insert(link)
        try context.save()
        context.delete(pack)
        try context.save()
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Can>()), 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<GlobalDrinkAssociation>()), 1)
    }

    func testManualRelinkKeepsOneGlobalIdentityPerDrink() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let can = Can(name: "Monster Ultra White", status: .drank)
        let old = GlobalDrinkAssociation(
            globalDrinkKey: "monster-energy:old-key",
            targetDrinkBackupID: can.backupID,
            lastKnownDrinkName: can.name,
            source: .automatic
        )
        context.insert(can)
        context.insert(old)
        try context.save()
        try ExpeditionStore.link(
            globalDrinkKey: "monster-energy:ultra-white",
            to: can,
            source: .manual,
            associations: [old],
            context: context
        )
        let links = try context.fetch(FetchDescriptor<GlobalDrinkAssociation>())
        XCTAssertEqual(links.filter { !$0.requiresResolution && $0.targetDrinkBackupID == can.backupID }.count, 1)
        XCTAssertTrue(try XCTUnwrap(links.first { $0.globalDrinkKey == "monster-energy:old-key" }).requiresResolution)
    }

    func testCollectionZipRoundTripIncludesExpeditionState() throws {
        let can = Can(name: "Monster Ultra White", backupID: UUID(), status: .bought)
        let pack = makePack()
        pack.isActive = true
        pack.customIcon = "🧪"
        let link = GlobalDrinkAssociation(
            globalDrinkKey: "monster-energy:ultra-white",
            targetDrinkBackupID: can.backupID,
            lastKnownDrinkName: can.name,
            source: .manual
        )
        let snapshot = CollectionExporter.makeSnapshot(
            from: [can],
            tags: [],
            expeditionPacks: [pack],
            expeditionAssociations: [link]
        )
        let zipData = try CollectionExporter.makeZipData(snapshot: snapshot)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("expedition-roundtrip-\(UUID().uuidString).zip")
        try zipData.write(to: url, options: .atomic)
        defer { try? FileManager.default.removeItem(at: url) }

        let destination = try makeContainer()
        let context = destination.mainContext
        let analysis = try CollectionImporter.analyze(at: url, existingCans: [])
        _ = try CollectionImporter.execute(analysis, replacingIDs: [], context: context, existingTags: [])
        try context.save()

        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Can>()), 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ExpeditionPack>()), 1)
        XCTAssertEqual(try XCTUnwrap(context.fetch(FetchDescriptor<ExpeditionPack>()).first).customIcon, "🧪")
        let restoredLink = try XCTUnwrap(context.fetch(FetchDescriptor<GlobalDrinkAssociation>()).first)
        XCTAssertFalse(restoredLink.requiresResolution)
        XCTAssertEqual(restoredLink.targetDrinkBackupID, can.backupID)
    }

    private func makeContainer() throws -> ModelContainer {
        let schema = Schema([Can.self, Tag.self, ExpeditionPack.self, ExpeditionItem.self, GlobalDrinkAssociation.self])
        return try ModelContainer(for: schema, configurations: [.init(schema: schema, isStoredInMemoryOnly: true)])
    }

    private func makePack() -> ExpeditionPack {
        ExpeditionPack(
            packID: "fixture-pack",
            packType: .custom,
            title: "Fixture",
            countryOrRegion: nil,
            lastUpdated: .now,
            sourceNotes: "",
            items: [ExpeditionItem(
                itemID: "white",
                globalDrinkKey: "monster-energy:ultra-white",
                canonicalName: "Ultra White",
                brand: "Monster Energy",
                aliases: [],
                availability: "Current",
                rarity: "Common",
                priority: 5,
                bestStores: [],
                itemNotes: "",
                originalOrder: 0
            )]
        )
    }
}
