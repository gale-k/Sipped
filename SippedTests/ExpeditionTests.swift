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

    func testVersionTwoRequiresExplicitBrandAndMatchingStructuredKeys() throws {
        let redBullJSON = Self.validJSONString(type: "custom", geography: "")
            .replacingOccurrences(of: #""schemaVersion": 1"#, with: #""schemaVersion": 2, "brandID": "red-bull""#)
            .replacingOccurrences(of: "monster-energy:", with: "red-bull:")
        let analysis = try ExpeditionPackParser.analyze(data: Data(redBullJSON.utf8))

        XCTAssertEqual(analysis.document.brandID, .redBull)
        XCTAssertEqual(analysis.resolvedBrandID, .redBull)

        let futureBrandJSON = redBullJSON
            .replacingOccurrences(of: "red-bull", with: "future-brand")
        XCTAssertEqual(
            try ExpeditionPackParser.analyze(data: Data(futureBrandJSON.utf8)).resolvedBrandID,
            BrandID(rawValue: "future-brand")
        )

        let missingBrand = redBullJSON.replacingOccurrences(of: #", "brandID": "red-bull""#, with: "")
        XCTAssertThrowsError(try ExpeditionPackParser.analyze(data: Data(missingBrand.utf8))) {
            XCTAssertTrue($0.localizedDescription.contains("brandID is required"))
        }

        let mismatchedKey = redBullJSON.replacingOccurrences(of: "red-bull:", with: "monster-energy:")
        XCTAssertThrowsError(try ExpeditionPackParser.analyze(data: Data(mismatchedKey.utf8))) {
            XCTAssertTrue($0.localizedDescription.contains("belongs to a different brand"))
        }
    }

    func testVersionOneOnlyResolvesStructurallyProvenMonsterIdentity() throws {
        let monster = try ExpeditionPackParser.analyze(
            data: validJSON(type: "custom", geography: "")
        )
        XCTAssertEqual(monster.resolvedBrandID, .monsterEnergy)

        // Changing both the structured key and display label proves that v1 compatibility does
        // not infer a new brand from either user-facing text or a non-Monster key prefix.
        let redBull = Self.validJSONString(type: "custom", geography: "")
            .replacingOccurrences(of: "monster-energy:", with: "red-bull:")
            .replacingOccurrences(of: "Monster Energy", with: "Red Bull")
        let unresolved = try ExpeditionPackParser.analyze(data: Data(redBull.utf8))
        XCTAssertNil(unresolved.resolvedBrandID)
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
    func testActivePackSelectionIsIndependentForEachBrand() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let monsterFirst = makePack(brandID: .monsterEnergy, packID: "monster-first")
        let monsterSecond = makePack(brandID: .monsterEnergy, packID: "monster-second")
        let redBull = makePack(brandID: .redBull, packID: "red-bull-first")
        monsterFirst.isActive = true
        redBull.isActive = true
        [monsterFirst, monsterSecond, redBull].forEach(context.insert)
        try context.save()

        try ExpeditionStore.setActive(
            monsterSecond,
            for: .monsterEnergy,
            among: [monsterFirst, monsterSecond, redBull],
            context: context
        )

        XCTAssertFalse(monsterFirst.isActive)
        XCTAssertTrue(monsterSecond.isActive)
        XCTAssertTrue(redBull.isActive)

        try ExpeditionStore.setActive(
            nil,
            for: .redBull,
            among: [monsterFirst, monsterSecond, redBull],
            context: context
        )
        XCTAssertTrue(monsterSecond.isActive)
        XCTAssertFalse(redBull.isActive)
    }

    func testActivePackResolutionFiltersByBrandAndRepairsDisplayDeterministically() {
        let olderMonster = makePack(brandID: .monsterEnergy, packID: "older")
        let newerMonster = makePack(brandID: .monsterEnergy, packID: "newer")
        let redBull = makePack(brandID: .redBull, packID: "red-bull")
        olderMonster.importedAt = Date(timeIntervalSince1970: 100)
        newerMonster.importedAt = Date(timeIntervalSince1970: 200)
        olderMonster.isActive = true
        newerMonster.isActive = true
        redBull.isActive = true

        let packs = [olderMonster, newerMonster, redBull]
        XCTAssertEqual(
            ExpeditionStore.packs(for: .monsterEnergy, among: packs).map(\.packID),
            ["older", "newer"]
        )
        XCTAssertTrue(ExpeditionStore.activePack(for: .monsterEnergy, among: packs) === newerMonster)
        XCTAssertTrue(ExpeditionStore.activePack(for: .redBull, among: packs) === redBull)
    }

    func testCrossBrandActiveSelectionIsRejectedWithoutChangingEitherBrand() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let monster = makePack(brandID: .monsterEnergy, packID: "monster")
        let redBull = makePack(brandID: .redBull, packID: "red-bull")
        monster.isActive = true
        [monster, redBull].forEach(context.insert)
        try context.save()

        XCTAssertThrowsError(try ExpeditionStore.setActive(
            redBull,
            for: .monsterEnergy,
            among: [monster, redBull],
            context: context
        )) {
            XCTAssertEqual(
                $0 as? ExpeditionStoreError,
                .packBrandMismatch(expected: .monsterEnergy, actual: .redBull)
            )
        }
        XCTAssertTrue(monster.isActive)
        XCTAssertFalse(redBull.isActive)
    }

    func testCrossBrandReplacementFailsBeforeExistingPackIsMutated() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let existing = makePack(brandID: .monsterEnergy, packID: "shared-pack-id")
        context.insert(existing)
        try context.save()
        let originalItemIDs = existing.items.map(\.itemID)
        let incoming = ExpeditionImportAnalysis(
            document: ExpeditionPackDocument(
                schemaVersion: 2,
                brandID: .redBull,
                packID: "shared-pack-id",
                packType: .custom,
                title: "Red Bull replacement",
                countryOrRegion: nil,
                lastUpdated: "2026-07-15",
                sourceNotes: "Test",
                items: [ExpeditionItemDocument(
                    itemID: "original",
                    globalDrinkKey: "red-bull:original",
                    canonicalName: "Original",
                    brand: "Red Bull",
                    aliases: [],
                    availability: "Current",
                    rarity: "Standard",
                    priority: 3,
                    bestStores: [],
                    notes: ""
                )]
            ),
            lastUpdated: .now,
            warnings: []
        )

        XCTAssertThrowsError(try ExpeditionStore.importPack(
            incoming,
            replacing: existing,
            expectedBrandID: .monsterEnergy,
            context: context
        ))
        XCTAssertEqual(existing.title, "Fixture")
        XCTAssertEqual(existing.items.map(\.itemID), originalItemIDs)
        XCTAssertEqual(existing.brandIDRaw, BrandID.monsterEnergy.rawValue)
    }

    func testBackupRoundTripPreservesOneActivePackPerBrand() throws {
        let source = try makeContainer()
        let monster = makePack(brandID: .monsterEnergy, packID: "monster-active")
        let redBull = makePack(brandID: .redBull, packID: "red-bull-active")
        monster.isActive = true
        redBull.isActive = true
        [monster, redBull].forEach(source.mainContext.insert)
        try source.mainContext.save()

        let payload = ExpeditionStore.makeBackup(packs: [monster, redBull], associations: [])
        XCTAssertEqual(payload.activePackInstanceIDsByBrand?[BrandID.monsterEnergy.rawValue], monster.instanceID)
        XCTAssertEqual(payload.activePackInstanceIDsByBrand?[BrandID.redBull.rawValue], redBull.instanceID)
        XCTAssertEqual(payload.activePackInstanceID, monster.instanceID)

        let destination = try makeContainer()
        try ExpeditionStore.restore(payload, context: destination.mainContext)
        let restored = try destination.mainContext.fetch(FetchDescriptor<ExpeditionPack>())
        XCTAssertTrue(try XCTUnwrap(restored.first { $0.brandIDRaw == BrandID.monsterEnergy.rawValue }).isActive)
        XCTAssertTrue(try XCTUnwrap(restored.first { $0.brandIDRaw == BrandID.redBull.rawValue }).isActive)
    }

    func testLegacyActiveScalarChangesOnlyItsProvenBrandOnMergeRestore() throws {
        let incomingMonster = makePack(brandID: .monsterEnergy, packID: "legacy-monster")
        incomingMonster.isActive = true
        var payload = ExpeditionStore.makeBackup(packs: [incomingMonster], associations: [])
        // Removing the map models a v12/v13 payload written before per-brand active selections.
        payload.activePackInstanceIDsByBrand = nil

        let destination = try makeContainer()
        let localRedBull = makePack(brandID: .redBull, packID: "local-red-bull")
        localRedBull.isActive = true
        destination.mainContext.insert(localRedBull)
        try destination.mainContext.save()

        try ExpeditionStore.restore(payload, context: destination.mainContext)
        let restored = try destination.mainContext.fetch(FetchDescriptor<ExpeditionPack>())
        XCTAssertTrue(try XCTUnwrap(restored.first { $0.packID == "legacy-monster" }).isActive)
        XCTAssertTrue(try XCTUnwrap(restored.first { $0.packID == "local-red-bull" }).isActive)
    }
    func testBackupRestoreIsIdempotentAndDoesNotCreateDrinks() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let can = Can(
            name: "Monster Ultra White",
            backupID: UUID(),
            brandIDRaw: BrandID.monsterEnergy.rawValue,
            status: .drank
        )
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
        let can = Can(name: "Monster Ultra White", brandIDRaw: BrandID.monsterEnergy.rawValue, status: .drank)
        let association = GlobalDrinkAssociation(
            globalDrinkKey: "monster-energy:ultra-white",
            targetDrinkBackupID: can.backupID,
            lastKnownDrinkName: can.name,
            source: .manual,
            requiresResolution: false,
            targetCan: can
        )
        context.insert(can)
        context.insert(association)
        try context.save()

        try ExpeditionStore.invalidateAssociations(targeting: [can], context: context)

        XCTAssertNil(association.targetDrinkBackupID)
        XCTAssertTrue(association.requiresResolution)
        XCTAssertEqual(association.lastKnownDrinkName, can.name)
    }

    func testDeletingPackPreservesDrinkAndAssociation() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let can = Can(name: "Monster Ultra White", brandIDRaw: BrandID.monsterEnergy.rawValue, status: .bought)
        let pack = makePack()
        let link = GlobalDrinkAssociation(
            globalDrinkKey: "monster-energy:ultra-white",
            targetDrinkBackupID: can.backupID,
            lastKnownDrinkName: can.name,
            source: .automatic,
            // The stored fixture starts as a complete, proven V4 association.
            requiresResolution: false,
            targetCan: can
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
        let can = Can(name: "Monster Ultra White", brandIDRaw: BrandID.monsterEnergy.rawValue, status: .drank)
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
        let can = Can(
            name: "Monster Ultra White",
            backupID: UUID(),
            brandIDRaw: BrandID.monsterEnergy.rawValue,
            status: .bought
        )
        let pack = makePack()
        pack.isActive = true
        pack.customIcon = "🧪"
        let link = GlobalDrinkAssociation(
            globalDrinkKey: "monster-energy:ultra-white",
            targetDrinkBackupID: can.backupID,
            lastKnownDrinkName: can.name,
            source: .manual,
            // Round-trip fixtures model an already resolved association.
            requiresResolution: false,
            targetCan: can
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
        let analysis = try BackupRestorer.analyze(at: url, existingCans: [])
        _ = try BackupRestorer.restore(analysis, replacingIDs: [], context: context, existingTags: [])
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
        // Expedition fixtures must never discover a production CloudKit entitlement implicitly.
        let configuration = ModelConfiguration(
            nil,
            schema: schema,
            isStoredInMemoryOnly: true,
            allowsSave: true,
            groupContainer: .none,
            cloudKitDatabase: .none
        )
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    private func makePack(
        brandID: BrandID = .monsterEnergy,
        packID: String = "fixture-pack"
    ) -> ExpeditionPack {
        ExpeditionPack(
            packID: packID,
            brandIDRaw: brandID.rawValue,
            packType: .custom,
            title: "Fixture",
            countryOrRegion: nil,
            lastUpdated: .now,
            sourceNotes: "",
            items: [ExpeditionItem(
                itemID: "white",
                globalDrinkKey: "\(brandID.rawValue):ultra-white",
                brandIDRaw: brandID.rawValue,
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
