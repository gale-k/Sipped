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

    func testFileAndPastedDataUseTheSameAnalysisPath() throws {
        let json = Self.validJSONString(type: "custom", geography: "")
            .replacingOccurrences(
                of: #""schemaVersion": 1"#,
                with: #""schemaVersion": 2, "brandID": "red-bull""#
            )
            .replacingOccurrences(
                of: #""packID": "fixture-pack""#,
                with: #""packID": "red-bull:fixture-pack""#
            )
            .replacingOccurrences(of: "monster-energy:", with: "red-bull:")
        let data = Data(json.utf8)
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("expedition-analysis-\(UUID().uuidString).json")
        try data.write(to: fileURL, options: .atomic)
        defer { try? FileManager.default.removeItem(at: fileURL) }

        // The system Files picker contributes only a URL; decoding and semantic validation must
        // produce the same source identity and preview content as the pasted-data route.
        let pastedAnalysis = try ExpeditionPackParser.analyze(data: data)
        let fileAnalysis = try ExpeditionPackParser.analyze(at: fileURL)

        XCTAssertEqual(fileAnalysis.sourceBrandID, pastedAnalysis.sourceBrandID)
        XCTAssertEqual(fileAnalysis.document.packID, pastedAnalysis.document.packID)
        XCTAssertEqual(fileAnalysis.document.items.map(\.globalDrinkKey), ["red-bull:ultra-white"])
        XCTAssertEqual(fileAnalysis.document.items.map(\.globalDrinkKey), pastedAnalysis.document.items.map(\.globalDrinkKey))
        XCTAssertEqual(fileAnalysis.lastUpdated, pastedAnalysis.lastUpdated)
        XCTAssertEqual(fileAnalysis.warnings, pastedAnalysis.warnings)
    }

    func testVersionTwoRequiresExplicitBrandAndMatchingStructuredKeys() throws {
        let redBullJSON = Self.validJSONString(type: "custom", geography: "")
            .replacingOccurrences(of: #""schemaVersion": 1"#, with: #""schemaVersion": 2, "brandID": "red-bull""#)
            .replacingOccurrences(of: #""packID": "fixture-pack""#, with: #""packID": "red-bull:fixture-pack""#)
            .replacingOccurrences(of: "monster-energy:", with: "red-bull:")
        let analysis = try ExpeditionPackParser.analyze(data: Data(redBullJSON.utf8))

        XCTAssertEqual(analysis.document.brandID, .redBull)
        XCTAssertEqual(analysis.sourceBrandID, .redBull)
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

        let mismatchedPackID = redBullJSON.replacingOccurrences(
            of: #""packID": "red-bull:fixture-pack""#,
            with: #""packID": "fixture-pack""#
        )
        XCTAssertThrowsError(try ExpeditionPackParser.analyze(data: Data(mismatchedPackID.utf8))) {
            XCTAssertTrue($0.localizedDescription.contains("packID must begin with brandID"))
        }

        // Portable IDs remain byte-exact. Display-name case folding is never applied to JSON IDs.
        let differentlyCasedBrandID = redBullJSON.replacingOccurrences(
            of: #""brandID": "red-bull""#,
            with: #""brandID": "Red-Bull""#
        )
        XCTAssertThrowsError(try ExpeditionPackParser.analyze(data: Data(differentlyCasedBrandID.utf8))) {
            XCTAssertTrue($0.localizedDescription.contains("packID must begin with brandID"))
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
    func testCanonicalSourceImportsIntoUUIDOwnerAndReusesAssignment() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let ownerBrandID = BrandID(rawValue: UUID().uuidString.lowercased())
        let analysis = makeAnalysis(sourceBrandID: .redBull)

        let firstAssignment = try ExpeditionStore.resolveBrandAssignment(
            for: analysis,
            ownerBrandID: ownerBrandID,
            packs: [],
            associations: []
        )
        XCTAssertEqual(firstAssignment.sourceBrandID, .redBull)
        XCTAssertEqual(firstAssignment.ownerBrandID, ownerBrandID)
        XCTAssertTrue(firstAssignment.isNewAssignment)

        let imported = try ExpeditionStore.importPack(
            analysis,
            replacing: nil,
            assignment: firstAssignment,
            context: context
        )
        XCTAssertEqual(imported.brandIDRaw, ownerBrandID.rawValue)
        XCTAssertEqual(imported.items.first?.brandIDRaw, ownerBrandID.rawValue)
        XCTAssertEqual(imported.items.first?.globalDrinkKey, "red-bull:original")

        let reusedAssignment = try ExpeditionStore.resolveBrandAssignment(
            for: analysis,
            ownerBrandID: ownerBrandID,
            packs: [imported],
            associations: []
        )
        XCTAssertFalse(reusedAssignment.isNewAssignment)
    }

    func testCanonicalRedBullOwnerRemainsCompatibleWithCanonicalSource() throws {
        let container = try makeContainer()
        let analysis = makeAnalysis(sourceBrandID: .redBull)
        let assignment = try ExpeditionStore.resolveBrandAssignment(
            for: analysis,
            ownerBrandID: .redBull,
            packs: [],
            associations: []
        )

        let imported = try ExpeditionStore.importPack(
            analysis,
            replacing: nil,
            assignment: assignment,
            context: container.mainContext
        )

        XCTAssertEqual(imported.brandIDRaw, BrandID.redBull.rawValue)
        XCTAssertEqual(imported.items.first?.brandIDRaw, BrandID.redBull.rawValue)
        XCTAssertEqual(imported.items.first?.globalDrinkKey, "red-bull:original")
    }

    func testResolverRejectsBothOneToOneAssignmentConflictDirections() throws {
        let firstOwner = BrandID(rawValue: UUID().uuidString.lowercased())
        let secondOwner = BrandID(rawValue: UUID().uuidString.lowercased())
        let existing = makePack(
            brandID: firstOwner,
            sourceBrandID: .redBull,
            packID: "red-bull:existing"
        )

        XCTAssertThrowsError(try ExpeditionStore.resolveBrandAssignment(
            for: makeAnalysis(sourceBrandID: .redBull),
            ownerBrandID: secondOwner,
            packs: [existing],
            associations: []
        )) {
            XCTAssertEqual(
                $0 as? ExpeditionStoreError,
                .sourceAlreadyAssigned(source: .redBull, owner: firstOwner)
            )
        }

        XCTAssertThrowsError(try ExpeditionStore.resolveBrandAssignment(
            for: makeAnalysis(sourceBrandID: .monsterEnergy),
            ownerBrandID: firstOwner,
            packs: [existing],
            associations: []
        )) {
            XCTAssertEqual(
                $0 as? ExpeditionStoreError,
                .ownerAlreadyAssigned(owner: firstOwner, source: .redBull)
            )
        }
    }

    func testResolverReusesAssociationOnlyAssignmentAndRejectsMixedPackSources() throws {
        let ownerBrandID = BrandID(rawValue: UUID().uuidString.lowercased())
        let savedAssociation = GlobalDrinkAssociation(
            globalDrinkKey: "red-bull:original",
            brandIDRaw: ownerBrandID.rawValue,
            targetDrinkBackupID: nil,
            lastKnownDrinkName: "Original",
            source: .manual,
            requiresResolution: true
        )
        let reused = try ExpeditionStore.resolveBrandAssignment(
            for: makeAnalysis(sourceBrandID: .redBull),
            ownerBrandID: ownerBrandID,
            packs: [],
            associations: [savedAssociation]
        )
        XCTAssertFalse(reused.isNewAssignment)

        let mixedPack = makePack(brandID: ownerBrandID, sourceBrandID: .redBull)
        mixedPack.items.append(ExpeditionItem(
            itemID: "mixed",
            globalDrinkKey: "monster-energy:mixed",
            brandIDRaw: ownerBrandID.rawValue,
            canonicalName: "Mixed",
            brand: "Display text",
            aliases: [],
            availability: "Current",
            rarity: "Standard",
            priority: 1,
            bestStores: [],
            itemNotes: "",
            originalOrder: 1
        ))
        XCTAssertThrowsError(try ExpeditionStore.resolveBrandAssignment(
            for: makeAnalysis(sourceBrandID: .redBull),
            ownerBrandID: ownerBrandID,
            packs: [mixedPack],
            associations: []
        )) {
            XCTAssertEqual($0 as? ExpeditionStoreError, .invalidStoredBrandAssignment)
        }
    }

    func testResolverAllowsRedBullAssignmentAlongsideProvenLegacyMonsterRowsWithoutOwners() throws {
        let redBullOwnerBrandID = BrandID(rawValue: UUID().uuidString.lowercased())
        let legacyMonsterPack = makePack(
            brandID: .monsterEnergy,
            sourceBrandID: .monsterEnergy,
            packID: "monster-energy-united-kingdom-2026"
        )
        // V1 Monster rows can reach the current store without explicit owner fields. Their exact
        // historical key namespace is the only evidence that may recover the built-in owner.
        legacyMonsterPack.brandIDRaw = nil
        legacyMonsterPack.items[0].brandIDRaw = nil
        legacyMonsterPack.items[0].globalDrinkKey = "monster:ultra-white"
        let legacyMonsterAssociation = GlobalDrinkAssociation(
            globalDrinkKey: "monster:ultra-white",
            brandIDRaw: nil,
            targetDrinkBackupID: nil,
            lastKnownDrinkName: "Ultra White",
            source: .manual,
            requiresResolution: true
        )

        let assignment = try ExpeditionStore.resolveBrandAssignment(
            for: makeAnalysis(sourceBrandID: .redBull),
            ownerBrandID: redBullOwnerBrandID,
            packs: [legacyMonsterPack],
            associations: [legacyMonsterAssociation]
        )

        XCTAssertEqual(assignment.sourceBrandID, .redBull)
        XCTAssertEqual(assignment.ownerBrandID, redBullOwnerBrandID)
        XCTAssertTrue(assignment.isNewAssignment)
    }

    func testResolverDoesNotInferMissingOwnersForNonMonsterRows() throws {
        let redBullOwnerBrandID = BrandID(rawValue: UUID().uuidString.lowercased())
        let unownedRedBullPack = makePack(
            brandID: redBullOwnerBrandID,
            sourceBrandID: .redBull,
            packID: "red-bull:legacy"
        )
        // Arbitrary source provenance cannot choose a local owner, even when every key agrees.
        unownedRedBullPack.brandIDRaw = nil
        unownedRedBullPack.items[0].brandIDRaw = nil

        XCTAssertThrowsError(try ExpeditionStore.resolveBrandAssignment(
            for: makeAnalysis(sourceBrandID: .redBull),
            ownerBrandID: redBullOwnerBrandID,
            packs: [unownedRedBullPack],
            associations: []
        )) {
            XCTAssertEqual($0 as? ExpeditionStoreError, .invalidStoredBrandAssignment)
        }

        let unownedRedBullAssociation = GlobalDrinkAssociation(
            globalDrinkKey: "red-bull:original",
            brandIDRaw: nil,
            targetDrinkBackupID: nil,
            lastKnownDrinkName: "Original",
            source: .manual,
            requiresResolution: true
        )
        XCTAssertThrowsError(try ExpeditionStore.resolveBrandAssignment(
            for: makeAnalysis(sourceBrandID: .redBull),
            ownerBrandID: redBullOwnerBrandID,
            packs: [],
            associations: [unownedRedBullAssociation]
        )) {
            XCTAssertEqual($0 as? ExpeditionStoreError, .invalidStoredBrandAssignment)
        }
    }

    func testResolverRejectsEmptyAndUnprovenStoredPackSources() throws {
        let ownerBrandID = BrandID(rawValue: UUID().uuidString.lowercased())
        let analysis = makeAnalysis(sourceBrandID: .redBull)
        let emptyPack = makePack(brandID: ownerBrandID, sourceBrandID: .redBull)
        emptyPack.items.removeAll()
        XCTAssertThrowsError(try ExpeditionStore.resolveBrandAssignment(
            for: analysis,
            ownerBrandID: ownerBrandID,
            packs: [emptyPack],
            associations: []
        )) {
            XCTAssertEqual($0 as? ExpeditionStoreError, .invalidStoredBrandAssignment)
        }

        let unprovenPack = makePack(brandID: ownerBrandID, sourceBrandID: .redBull)
        unprovenPack.items[0].globalDrinkKey = "unstructured-key"
        XCTAssertThrowsError(try ExpeditionStore.resolveBrandAssignment(
            for: analysis,
            ownerBrandID: ownerBrandID,
            packs: [unprovenPack],
            associations: []
        )) {
            XCTAssertEqual($0 as? ExpeditionStoreError, .invalidStoredBrandAssignment)
        }
    }

    func testResolverNormalizesOnlyHistoricalMonsterSourcePrefix() throws {
        let ownerBrandID = BrandID(rawValue: UUID().uuidString.lowercased())
        let existing = makePack(
            brandID: ownerBrandID,
            sourceBrandID: .monsterEnergy,
            packID: "legacy-monster"
        )
        existing.items[0].globalDrinkKey = "monster:ultra-white"

        let assignment = try ExpeditionStore.resolveBrandAssignment(
            for: makeAnalysis(sourceBrandID: .monsterEnergy, schemaVersion: 1),
            ownerBrandID: ownerBrandID,
            packs: [existing],
            associations: []
        )

        XCTAssertFalse(assignment.isNewAssignment)
        XCTAssertEqual(assignment.sourceBrandID, .monsterEnergy)
    }

    func testBrandMoveAllowsSameSourceButRejectsContradictorySavedTargets() throws {
        let sourceOwner = BrandID(rawValue: UUID().uuidString.lowercased())
        let destinationOwner = BrandID(rawValue: UUID().uuidString.lowercased())
        let sourcePack = makePack(brandID: sourceOwner, sourceBrandID: .redBull)
        let destinationPack = makePack(brandID: destinationOwner, sourceBrandID: .redBull)
        let sharedTarget = UUID()
        let matchingLinks = [
            GlobalDrinkAssociation(
                globalDrinkKey: "red-bull:original",
                brandIDRaw: sourceOwner.rawValue,
                targetDrinkBackupID: sharedTarget,
                lastKnownDrinkName: "Original",
                source: .manual,
                requiresResolution: false
            ),
            GlobalDrinkAssociation(
                globalDrinkKey: "red-bull:original",
                brandIDRaw: destinationOwner.rawValue,
                targetDrinkBackupID: sharedTarget,
                lastKnownDrinkName: "Original",
                source: .manual,
                requiresResolution: false
            )
        ]

        XCTAssertNoThrow(try ExpeditionStore.validateBrandMove(
            from: sourceOwner,
            to: destinationOwner,
            packs: [sourcePack, destinationPack],
            associations: matchingLinks
        ))

        matchingLinks[1].targetDrinkBackupID = UUID()
        XCTAssertThrowsError(try ExpeditionStore.validateBrandMove(
            from: sourceOwner,
            to: destinationOwner,
            packs: [sourcePack, destinationPack],
            associations: matchingLinks
        )) {
            XCTAssertEqual($0 as? ExpeditionStoreError, .conflictingBrandMoveAssociations)
        }

        let foreignOwner = BrandID(rawValue: UUID().uuidString.lowercased())
        let foreignCan = Can(
            name: "Foreign target",
            brandIDRaw: foreignOwner.rawValue,
            status: .drank
        )
        let wrongOwnerLink = GlobalDrinkAssociation(
            globalDrinkKey: "red-bull:original",
            brandIDRaw: sourceOwner.rawValue,
            targetDrinkBackupID: foreignCan.backupID,
            lastKnownDrinkName: foreignCan.name,
            source: .manual,
            requiresResolution: false,
            targetCan: foreignCan
        )
        XCTAssertThrowsError(try ExpeditionStore.validateBrandMove(
            from: sourceOwner,
            to: destinationOwner,
            packs: [sourcePack],
            associations: [wrongOwnerLink]
        )) {
            XCTAssertEqual($0 as? ExpeditionStoreError, .conflictingBrandMoveAssociations)
        }
    }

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
        let ownerBrandID = BrandID(rawValue: UUID().uuidString.lowercased())
        let existing = makePack(
            brandID: ownerBrandID,
            sourceBrandID: .monsterEnergy,
            packID: "monster-energy:shared-pack-id"
        )
        context.insert(existing)
        try context.save()
        let originalItemIDs = existing.items.map(\.itemID)
        let incoming = ExpeditionImportAnalysis(
            document: ExpeditionPackDocument(
                schemaVersion: 2,
                brandID: .redBull,
                packID: "red-bull:shared-pack-id",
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
            assignment: ExpeditionBrandAssignment(
                sourceBrandID: .redBull,
                ownerBrandID: ownerBrandID,
                isNewAssignment: false
            ),
            context: context
        ))
        XCTAssertEqual(existing.title, "Fixture")
        XCTAssertEqual(existing.items.map(\.itemID), originalItemIDs)
        XCTAssertEqual(existing.brandIDRaw, ownerBrandID.rawValue)
    }

    func testSameSourceReplacementPreservesOwnerInstanceAndActiveState() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let ownerBrandID = BrandID(rawValue: UUID().uuidString.lowercased())
        let existing = makePack(
            brandID: ownerBrandID,
            sourceBrandID: .redBull,
            packID: "red-bull:fixture-pack"
        )
        existing.isActive = true
        context.insert(existing)
        try context.save()
        let originalInstanceID = existing.instanceID
        let analysis = makeAnalysis(sourceBrandID: .redBull)
        let assignment = try ExpeditionStore.resolveBrandAssignment(
            for: analysis,
            ownerBrandID: ownerBrandID,
            packs: [existing],
            associations: []
        )

        let replaced = try ExpeditionStore.importPack(
            analysis,
            replacing: existing,
            assignment: assignment,
            context: context
        )

        XCTAssertTrue(replaced === existing)
        XCTAssertEqual(replaced.instanceID, originalInstanceID)
        XCTAssertTrue(replaced.isActive)
        XCTAssertEqual(replaced.brandIDRaw, ownerBrandID.rawValue)
        XCTAssertEqual(replaced.items.first?.globalDrinkKey, "red-bull:original")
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
    func testResponsiveBackupPreservesItemOrderTiesAndMatchesSynchronousProjection() async throws {
        let pack = makePack()
        let orders = [2, 0, 1, 1]
        pack.items = orders.enumerated().map { index, order in
            let item = makePack().items[0]
            item.itemID = "item-\(index)"
            item.originalOrder = order
            return item
        }
        // Sorting equal originalOrder values must preserve their relationship-array order.
        // A one-item batch also exercises the same projection across suspension points.
        let synchronous = ExpeditionStore.makeBackup(packs: [pack], associations: [])
        let responsive = try await ExpeditionStore.makeBackupResponsively(
            packs: [pack],
            associations: [],
            batchSize: 1
        )
        XCTAssertEqual(responsive, synchronous)
        XCTAssertEqual(responsive.packs.first?.items.map(\.itemID), ["item-1", "item-2", "item-3", "item-0"])
        XCTAssertEqual(responsive.packs.first?.items.map(\.originalOrder), [0, 1, 1, 2])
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

    func testRestoreDoesNotResolveAssociationToCanOwnedByAnotherBrand() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let associationOwner = BrandID(rawValue: UUID().uuidString.lowercased())
        let wrongOwner = BrandID(rawValue: UUID().uuidString.lowercased())
        let wrongCan = Can(
            name: "Wrong-owner restored target",
            brandIDRaw: wrongOwner.rawValue,
            status: .bought
        )
        context.insert(wrongCan)
        try context.save()
        let payload = ExpeditionBackupPayload(
            packs: [],
            activePackInstanceID: nil,
            associations: [.init(
                globalDrinkKey: "red-bull:wrong-owner",
                targetDrinkBackupID: wrongCan.backupID,
                lastKnownDrinkName: wrongCan.name,
                source: .manual,
                requiresResolution: false,
                updatedAt: .now,
                brandIDRaw: associationOwner.rawValue,
                targetCanSyncID: wrongCan.syncID
            )]
        )

        try ExpeditionStore.restore(payload, context: context)

        let association = try XCTUnwrap(
            context.fetch(FetchDescriptor<GlobalDrinkAssociation>()).first
        )
        XCTAssertEqual(association.brandIDRaw, associationOwner.rawValue)
        XCTAssertEqual(association.targetCanSyncID, wrongCan.syncID)
        XCTAssertNil(association.targetCan)
        XCTAssertTrue(association.requiresResolution)
    }

    func testRestoreKeepsDuplicateSyncTargetsUnresolvedAndLegacyTargetsBrandScoped() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let sharedSyncID = UUID()
        let sharedBackupID = UUID()
        let first = Can(
            syncID: sharedSyncID,
            name: "First target",
            backupID: sharedBackupID,
            brandIDRaw: BrandID.monsterEnergy.rawValue,
            status: .bought
        )
        let second = Can(
            syncID: sharedSyncID,
            name: "Other brand target",
            backupID: sharedBackupID,
            brandIDRaw: BrandID.redBull.rawValue,
            status: .bought
        )
        context.insert(first)
        context.insert(second)
        try context.save()
        // V14+ must not pick an arbitrary duplicate sync ID. V13 deliberately narrows a legacy
        // backup-ID group by brand before deciding whether exactly one target remains.
        let payload = ExpeditionBackupPayload(
            packs: [],
            activePackInstanceID: nil,
            associations: [
                .init(
                    globalDrinkKey: "monster-energy:ambiguous-sync",
                    targetDrinkBackupID: sharedBackupID,
                    lastKnownDrinkName: first.name,
                    source: .manual,
                    requiresResolution: false,
                    updatedAt: .now,
                    brandIDRaw: BrandID.monsterEnergy.rawValue,
                    targetCanSyncID: sharedSyncID
                ),
                .init(
                    globalDrinkKey: "monster-energy:legacy-scoped",
                    targetDrinkBackupID: sharedBackupID,
                    lastKnownDrinkName: first.name,
                    source: .manual,
                    requiresResolution: false,
                    updatedAt: .now,
                    brandIDRaw: BrandID.monsterEnergy.rawValue
                )
            ]
        )
        try ExpeditionStore.restore(payload, context: context)
        let associations = try context.fetch(FetchDescriptor<GlobalDrinkAssociation>())
        let ambiguous = try XCTUnwrap(associations.first { $0.globalDrinkKey.hasSuffix("ambiguous-sync") })
        let legacy = try XCTUnwrap(associations.first { $0.globalDrinkKey.hasSuffix("legacy-scoped") })
        XCTAssertTrue(ambiguous.requiresResolution)
        XCTAssertNil(ambiguous.targetCan)
        XCTAssertFalse(legacy.requiresResolution)
        XCTAssertEqual(legacy.targetCan?.persistentModelID, first.persistentModelID)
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
            brandIDRaw: BrandID.monsterEnergy.rawValue,
            targetDrinkBackupID: can.backupID,
            lastKnownDrinkName: can.name,
            source: .automatic
        )
        context.insert(can)
        context.insert(old)
        try context.save()
        try ExpeditionStore.link(
            globalDrinkKey: "monster-energy:ultra-white",
            ownerBrandID: .monsterEnergy,
            to: can,
            source: .manual,
            associations: [old],
            context: context
        )
        let links = try context.fetch(FetchDescriptor<GlobalDrinkAssociation>())
        XCTAssertEqual(links.filter { !$0.requiresResolution && $0.targetDrinkBackupID == can.backupID }.count, 1)
        XCTAssertTrue(try XCTUnwrap(links.first { $0.globalDrinkKey == "monster-energy:old-key" }).requiresResolution)
    }

    func testCanonicalKeyLinksAndRemovalsAreScopedByUUIDOwner() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let firstOwner = BrandID(rawValue: UUID().uuidString.lowercased())
        let secondOwner = BrandID(rawValue: UUID().uuidString.lowercased())
        let firstCan = Can(name: "First local Red Bull", brandIDRaw: firstOwner.rawValue, status: .drank)
        let secondCan = Can(name: "Second local Red Bull", brandIDRaw: secondOwner.rawValue, status: .bought)
        [firstCan, secondCan].forEach(context.insert)

        try ExpeditionStore.link(
            globalDrinkKey: "red-bull:original",
            ownerBrandID: firstOwner,
            to: firstCan,
            source: .manual,
            associations: [],
            context: context
        )
        let firstAssociation = try XCTUnwrap(
            context.fetch(FetchDescriptor<GlobalDrinkAssociation>()).first
        )
        XCTAssertEqual(firstAssociation.brandIDRaw, firstOwner.rawValue)
        XCTAssertTrue(firstAssociation.hasMatchingBrand(with: firstCan))

        try ExpeditionStore.link(
            globalDrinkKey: "red-bull:original",
            ownerBrandID: secondOwner,
            to: secondCan,
            source: .manual,
            associations: [firstAssociation],
            context: context
        )
        var associations = try context.fetch(FetchDescriptor<GlobalDrinkAssociation>())
        XCTAssertEqual(associations.count, 2)

        try ExpeditionStore.remove(
            globalDrinkKey: "red-bull:original",
            ownerBrandID: firstOwner,
            associations: associations,
            context: context
        )
        associations = try context.fetch(FetchDescriptor<GlobalDrinkAssociation>())
        XCTAssertEqual(associations.count, 1)
        XCTAssertEqual(associations.first?.brandIDRaw, secondOwner.rawValue)
        XCTAssertTrue(try XCTUnwrap(associations.first).hasMatchingBrand(with: secondCan))
    }

    func testAutomaticAndRerunMatchingStayWithinTheAssignedOwner() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let ownerBrandID = BrandID(rawValue: UUID().uuidString.lowercased())
        let otherBrandID = BrandID(rawValue: UUID().uuidString.lowercased())
        let item = makePack(
            brandID: ownerBrandID,
            sourceBrandID: .redBull,
            packID: "red-bull:owner-scoping"
        ).items[0]
        let ownedCan = Can(
            name: "Monster Energy Ultra White",
            brandIDRaw: ownerBrandID.rawValue,
            status: .bought
        )
        let sameNamedOtherCan = Can(
            name: ownedCan.name,
            brandIDRaw: otherBrandID.rawValue,
            status: .drank
        )
        context.insert(item)
        context.insert(ownedCan)
        context.insert(sameNamedOtherCan)
        try context.save()

        // Exact-name matching sees only the confirmed local owner even when another brand has an
        // indistinguishable display name and drink name.
        let initial = ExpeditionStore.match(
            item: item,
            cans: [sameNamedOtherCan, ownedCan],
            associations: []
        )
        XCTAssertEqual(initial.drinkBackupID, ownedCan.backupID)
        try ExpeditionStore.saveAutomaticMatches(
            for: [item],
            cans: [sameNamedOtherCan, ownedCan],
            associations: [],
            context: context
        )
        var associations = try context.fetch(FetchDescriptor<GlobalDrinkAssociation>())
        let firstLink = try XCTUnwrap(associations.first)
        XCTAssertEqual(firstLink.brandIDRaw, ownerBrandID.rawValue)
        XCTAssertEqual(firstLink.targetCanSyncID, ownedCan.syncID)

        _ = try ExpeditionStore.rerunAutomaticMatch(
            for: item,
            cans: [sameNamedOtherCan, ownedCan],
            associations: associations,
            context: context
        )
        associations = try context.fetch(FetchDescriptor<GlobalDrinkAssociation>())
        XCTAssertEqual(associations.count, 1)
        XCTAssertEqual(associations.first?.brandIDRaw, ownerBrandID.rawValue)
        XCTAssertEqual(associations.first?.targetCanSyncID, ownedCan.syncID)
    }

    func testWrongOwnerLinkFailureDoesNotAlterExistingAssociation() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let ownerBrandID = BrandID(rawValue: UUID().uuidString.lowercased())
        let otherBrandID = BrandID(rawValue: UUID().uuidString.lowercased())
        let ownedCan = Can(name: "Owned target", brandIDRaw: ownerBrandID.rawValue, status: .bought)
        let wrongOwnerCan = Can(name: "Wrong target", brandIDRaw: otherBrandID.rawValue, status: .drank)
        let existing = GlobalDrinkAssociation(
            globalDrinkKey: "red-bull:original",
            brandIDRaw: ownerBrandID.rawValue,
            targetDrinkBackupID: ownedCan.backupID,
            lastKnownDrinkName: ownedCan.name,
            source: .manual,
            requiresResolution: false,
            targetCan: ownedCan
        )
        context.insert(ownedCan)
        context.insert(wrongOwnerCan)
        context.insert(existing)
        try context.save()

        XCTAssertThrowsError(try ExpeditionStore.link(
            globalDrinkKey: existing.globalDrinkKey,
            ownerBrandID: ownerBrandID,
            to: wrongOwnerCan,
            source: .manual,
            associations: [existing],
            context: context
        )) {
            XCTAssertEqual($0 as? ExpeditionStoreError, .crossBrandAssociation)
        }
        XCTAssertEqual(existing.brandIDRaw, ownerBrandID.rawValue)
        XCTAssertEqual(existing.targetCanSyncID, ownedCan.syncID)
        XCTAssertEqual(existing.targetDrinkBackupID, ownedCan.backupID)
        XCTAssertFalse(existing.requiresResolution)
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
        sourceBrandID: BrandID? = nil,
        packID: String = "fixture-pack"
    ) -> ExpeditionPack {
        let sourceBrandID = sourceBrandID ?? brandID
        return ExpeditionPack(
            packID: packID,
            brandIDRaw: brandID.rawValue,
            packType: .custom,
            title: "Fixture",
            countryOrRegion: nil,
            lastUpdated: .now,
            sourceNotes: "",
            items: [ExpeditionItem(
                itemID: "white",
                globalDrinkKey: "\(sourceBrandID.rawValue):ultra-white",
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

    private func makeAnalysis(
        sourceBrandID: BrandID,
        schemaVersion: Int = ExpeditionPackParser.currentSchemaVersion
    ) -> ExpeditionImportAnalysis {
        ExpeditionImportAnalysis(
            document: ExpeditionPackDocument(
                schemaVersion: schemaVersion,
                brandID: schemaVersion == ExpeditionPackParser.currentSchemaVersion ? sourceBrandID : nil,
                packID: "\(sourceBrandID.rawValue):fixture-pack",
                packType: .custom,
                title: "Fixture",
                countryOrRegion: nil,
                lastUpdated: "2026-07-15",
                sourceNotes: "Test",
                items: [ExpeditionItemDocument(
                    itemID: "original",
                    globalDrinkKey: "\(sourceBrandID.rawValue):original",
                    canonicalName: "Original",
                    brand: "Display text",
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
    }
}
