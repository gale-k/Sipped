import SwiftData
import XCTest
@testable import Sipped

@MainActor
final class BackupV13Tests: XCTestCase {
    func testBarcodeLookupDoesNotMutateLegacyValuesOrTheirBackupRoundTrip() async throws {
        let codes = ["012345678905", "0012345678905", "01234565", "0012345678904", "  old-Code!  "]
        let can = Can(name: "Barcode owner", brandIDRaw: BrandID.redBull.rawValue,
                      manuallyStoredBarcodes: codes, status: .bought)
        let source = try makeContainer()
        source.mainContext.insert(can)
        try source.mainContext.save()
        let originalID = can.syncID
        let originalRevision = can.revision
        let snapshot = CollectionSnapshot((offset: 0, element: can), backupIDCount: 1, brandSearchTerms: [])
        let result = await BrandSearchIndexRepository().search(
            query: "00012345678905", documents: [snapshot.searchDocument])
        XCTAssertEqual(result.results.count, 1)
        XCTAssertFalse(source.mainContext.hasChanges)
        XCTAssertEqual(can.manuallyStoredBarcodes, codes)
        XCTAssertEqual(can.syncID, originalID)
        XCTAssertEqual(can.revision, originalRevision)
        XCTAssertEqual(can.status, .bought)

        // Validation at the editor boundary must not become validation or rewriting during restore.
        let export = CollectionExporter.makeSnapshot(from: [can], tags: [])
        let url = try writeZip(CollectionExporter.makeZipData(snapshot: export))
        defer { try? FileManager.default.removeItem(at: url) }
        let analysis = try BackupRestorer.analyze(at: url, existingCans: [])
        let destination = try makeContainer()
        _ = try BackupRestorer.restore(analysis, replacingIDs: [], context: destination.mainContext, existingTags: [])
        let restored = try XCTUnwrap(destination.mainContext.fetch(FetchDescriptor<Can>()).first)
        XCTAssertEqual(restored.manuallyStoredBarcodes, codes)
        XCTAssertEqual(restored.backupID, can.backupID)
    }

    func testRestoreAnalysisUsesArchivedCustomBrandNameBeforeCurrentPreferences() {
        let customBrand = BrandID(rawValue: "user:summer-soda")
        let archivedPreferences = BrandPreferencesDocument(brands: [
            BrandPreference(
                brandIDRaw: customBrand.rawValue,
                isEnabled: true,
                isVisibleInFridge: true,
                logicalOrder: 0,
                displayName: "Summer Soda"
            )
        ])
        let currentPreferences = BrandPreferencesDocument(brands: [
            BrandPreference(
                brandIDRaw: customBrand.rawValue,
                isEnabled: true,
                isVisibleInFridge: true,
                logicalOrder: 0,
                displayName: "Renamed Locally"
            )
        ])
        let export = CollectionExport(
            version: 13,
            exportDate: .now,
            cans: [],
            backupScope: BackupExportScope(kind: .completeApp),
            personalisation: BackupPersonalisation(brandPreferences: archivedPreferences)
        )
        let analysis = BackupRestoreAnalysis(
            export: export,
            scope: BackupExportScope(kind: .completeApp),
            newCans: [],
            duplicates: []
        )

        XCTAssertEqual(
            analysis.displayName(for: customBrand, currentPreferences: currentPreferences),
            "Summer Soda"
        )
    }

    func testUserManagedRedBullSingleBrandRoundTripPreservesIdentityWithoutCatalogueListing() throws {
        let backupID = UUID()
        let flavour = Tag(
            name: "Wild cherry",
            kind: .flavour,
            brandIDRaw: BrandID.redBull.rawValue
        )
        let can = Can(
            name: "Red Bull found locally",
            backupID: backupID,
            brandIDRaw: BrandID.redBull.rawValue,
            catalogueDrinkIDRaw: nil,
            aliases: ["My cherry Red Bull"],
            manuallyStoredBarcodes: ["9012345678901"],
            status: .bought,
            notes: "Added manually",
            flavourTags: [flavour]
        )
        // A single-brand export is produced from only the selected brand's records and scoped
        // tags; no bundled definition is needed to preserve its stable Red Bull identity.
        let snapshot = CollectionExporter.makeSnapshot(from: [can], tags: [flavour])
        let url = try writeZip(CollectionExporter.makeZipData(snapshot: snapshot))
        defer { try? FileManager.default.removeItem(at: url) }

        let analysis = try BackupRestorer.analyze(at: url, existingCans: [])
        let exported = try XCTUnwrap(analysis.export.cans.first)
        XCTAssertEqual(analysis.export.cans.count, 1)
        XCTAssertEqual(exported.id, backupID)
        XCTAssertEqual(exported.brandIDRaw, BrandID.redBull.rawValue)
        XCTAssertNil(exported.catalogueDrinkIDRaw)
        XCTAssertEqual(analysis.export.tagNutrition.first?.brandIDRaw, BrandID.redBull.rawValue)

        let destination = try makeContainer()
        _ = try BackupRestorer.restore(
            analysis,
            replacingIDs: [],
            context: destination.mainContext,
            existingTags: []
        )
        try destination.mainContext.save()

        let restored = try XCTUnwrap(destination.mainContext.fetch(FetchDescriptor<Can>()).first)
        XCTAssertEqual(restored.backupID, backupID)
        XCTAssertEqual(restored.brandIDRaw, BrandID.redBull.rawValue)
        XCTAssertNil(restored.catalogueDrinkIDRaw)
        XCTAssertEqual(restored.aliases, ["My cherry Red Bull"])
        XCTAssertEqual(restored.manuallyStoredBarcodes, ["9012345678901"])
        XCTAssertEqual(restored.notes, "Added manually")
        XCTAssertEqual(restored.flavourTags.first?.brandIDRaw, BrandID.redBull.rawValue)
    }

    func testV13RoundTripPreservesDormantConsumptionHistoryOutsideDrankShelf() throws {
        let drankDate = Date(timeIntervalSince1970: 1_700_000_000)
        let can = Can(
            name: "Dormant history",
            backupID: UUID(),
            brandIDRaw: BrandID.redBull.rawValue,
            catalogueDrinkIDRaw: "original",
            status: .wishlist,
            buyAgain: .yes,
            rating: 4.5,
            tasteRating: 4,
            dateDrank: drankDate,
            occasionTags: ["late-night"],
            moodTags: ["focused"],
            temperature: .cold
        )
        let snapshot = CollectionExporter.makeSnapshot(from: [can], tags: [])
        let url = try writeZip(CollectionExporter.makeZipData(snapshot: snapshot))
        defer { try? FileManager.default.removeItem(at: url) }

        let analysis = try BackupRestorer.analyze(at: url, existingCans: [])
        let destination = try makeContainer()
        _ = try BackupRestorer.restore(
            analysis,
            replacingIDs: [],
            context: destination.mainContext,
            existingTags: []
        )
        try destination.mainContext.save()

        let restored = try XCTUnwrap(destination.mainContext.fetch(FetchDescriptor<Can>()).first)
        XCTAssertEqual(restored.status, .wishlist)
        XCTAssertEqual(restored.brandIDRaw, BrandID.redBull.rawValue)
        XCTAssertEqual(restored.catalogueDrinkIDRaw, "original")
        XCTAssertEqual(restored.buyAgain, .yes)
        XCTAssertEqual(restored.rating, 4.5)
        XCTAssertEqual(restored.tasteRating, 4)
        XCTAssertEqual(restored.dateDrank, drankDate)
        XCTAssertEqual(restored.displayOccasionTags, ["late-night"])
        XCTAssertEqual(restored.displayMoodTags, ["focused"])
        XCTAssertEqual(restored.temperature, .cold)
    }

    func testV13RoundTripPreservesUnknownRawBrandMetadata() throws {
        let unknownBrand = "future-brand"
        let backupID = UUID()
        let flavour = Tag(name: "Nebula", kind: .flavour, brandIDRaw: unknownBrand)
        let can = Can(
            name: "Future Drink",
            backupID: backupID,
            brandIDRaw: unknownBrand,
            catalogueDrinkIDRaw: "future-drink-01",
            aliases: ["Project Nebula", "F-01"],
            manuallyStoredBarcodes: ["5012345678900"],
            status: .bought,
            flavourTags: [flavour]
        )
        let item = ExpeditionItem(
            itemID: "future-drink-01",
            globalDrinkKey: "future-brand:future-drink",
            brandIDRaw: unknownBrand,
            canonicalName: "Future Drink",
            // A contradictory display label proves V13 identity comes from brandIDRaw only.
            brand: "Monster Energy",
            aliases: [],
            availability: "current",
            rarity: "common",
            priority: 1,
            bestStores: [],
            itemNotes: "",
            originalOrder: 0
        )
        let pack = ExpeditionPack(
            packID: "future-pack",
            brandIDRaw: unknownBrand,
            packType: .custom,
            title: "Future Pack",
            countryOrRegion: nil,
            lastUpdated: Date(timeIntervalSince1970: 1_750_000_000),
            sourceNotes: "Fixture",
            items: [item]
        )
        let association = GlobalDrinkAssociation(
            globalDrinkKey: item.globalDrinkKey,
            brandIDRaw: unknownBrand,
            targetDrinkBackupID: backupID,
            lastKnownDrinkName: can.name,
            source: .manual,
            // This fixture represents a proven local link rather than a partially hydrated row.
            requiresResolution: false,
            targetCan: can
        )

        let snapshot = CollectionExporter.makeSnapshot(
            from: [can],
            tags: [flavour],
            expeditionPacks: [pack],
            expeditionAssociations: [association]
        )
        let url = try writeZip(CollectionExporter.makeZipData(snapshot: snapshot))
        defer { try? FileManager.default.removeItem(at: url) }

        let destination = try makeContainer()
        let analysis = try BackupRestorer.analyze(at: url, existingCans: [])
        XCTAssertEqual(analysis.export.version, 19)
        XCTAssertEqual(analysis.export.cans.first?.brandIDRaw, unknownBrand)
        XCTAssertEqual(analysis.export.tagNutrition.first?.brandIDRaw, unknownBrand)
        XCTAssertEqual(analysis.export.expeditions?.packs.first?.brandIDRaw, unknownBrand)
        XCTAssertEqual(analysis.export.expeditions?.packs.first?.items.first?.brandIDRaw, unknownBrand)
        XCTAssertEqual(analysis.export.expeditions?.associations.first?.brandIDRaw, unknownBrand)

        _ = try BackupRestorer.restore(
            analysis,
            replacingIDs: [],
            context: destination.mainContext,
            existingTags: []
        )
        try destination.mainContext.save()

        let restoredCan = try XCTUnwrap(destination.mainContext.fetch(FetchDescriptor<Can>()).first)
        XCTAssertEqual(restoredCan.brandIDRaw, unknownBrand)
        XCTAssertEqual(restoredCan.catalogueDrinkIDRaw, "future-drink-01")
        XCTAssertEqual(restoredCan.aliases, ["Project Nebula", "F-01"])
        XCTAssertEqual(restoredCan.manuallyStoredBarcodes, ["5012345678900"])
        XCTAssertEqual(restoredCan.flavourTags.first?.brandIDRaw, unknownBrand)

        let restoredPack = try XCTUnwrap(destination.mainContext.fetch(FetchDescriptor<ExpeditionPack>()).first)
        XCTAssertEqual(restoredPack.brandIDRaw, unknownBrand)
        XCTAssertEqual(restoredPack.items.first?.brandIDRaw, unknownBrand)
        let restoredAssociation = try XCTUnwrap(
            destination.mainContext.fetch(FetchDescriptor<GlobalDrinkAssociation>()).first
        )
        XCTAssertEqual(restoredAssociation.brandIDRaw, unknownBrand)
        XCTAssertFalse(restoredAssociation.requiresResolution)
    }

    func testV13RejectsCanWithoutStableBrandIdentity() throws {
        let export = CollectionExport(
            version: 13,
            exportDate: .now,
            cans: [makeCanExport(name: "Missing Brand", brandIDRaw: nil)]
        )
        let url = try writeBackupZIP(export)
        defer { try? FileManager.default.removeItem(at: url) }

        XCTAssertThrowsError(try BackupRestorer.analyze(at: url, existingCans: [])) { error in
            XCTAssertTrue(error.localizedDescription.contains("stable brand ID"))
        }
    }

    func testV13RejectsAssociationWhoseExplicitBrandContradictsStructuredKey() throws {
        let can = makeCanExport(name: "Red Bull target", brandIDRaw: BrandID.redBull.rawValue)
        let payload = ExpeditionBackupPayload(
            packs: [],
            activePackInstanceID: nil,
            associations: [
                ExpeditionAssociationBackup(
                    globalDrinkKey: "monster-energy:hostile-link",
                    targetDrinkBackupID: can.id,
                    lastKnownDrinkName: can.name,
                    source: .restored,
                    requiresResolution: false,
                    updatedAt: .now,
                    brandIDRaw: BrandID.redBull.rawValue
                )
            ]
        )
        let export = CollectionExport(
            version: 13,
            exportDate: .now,
            cans: [can],
            expeditions: payload
        )
        let url = try writeBackupZIP(export)
        defer { try? FileManager.default.removeItem(at: url) }

        XCTAssertThrowsError(try BackupRestorer.analyze(at: url, existingCans: [])) { error in
            XCTAssertTrue(error.localizedDescription.contains("does not match its global drink key"))
        }
    }

    func testV13RejectsPackWhoseExplicitBrandContradictsAnItem() throws {
        let item = ExpeditionItemBackup(
            itemID: "monster-item",
            globalDrinkKey: "monster-energy:item",
            canonicalName: "Monster item",
            brand: "Display only",
            aliases: [],
            availability: "current",
            rarity: "common",
            priority: 1,
            bestStores: [],
            notes: "",
            originalOrder: 0,
            brandIDRaw: BrandID.monsterEnergy.rawValue
        )
        let payload = ExpeditionBackupPayload(
            packs: [ExpeditionPackBackup(
                instanceID: UUID(),
                packID: "hostile-pack",
                packType: .custom,
                title: "Hostile pack",
                countryOrRegion: nil,
                lastUpdated: .now,
                sourceNotes: "",
                customIcon: nil,
                importedAt: .now,
                items: [item],
                brandIDRaw: BrandID.redBull.rawValue
            )],
            activePackInstanceID: nil,
            associations: []
        )
        let export = CollectionExport(version: 13, exportDate: .now, cans: [], expeditions: payload)
        let url = try writeBackupZIP(export)
        defer { try? FileManager.default.removeItem(at: url) }

        XCTAssertThrowsError(try BackupRestorer.analyze(at: url, existingCans: [])) { error in
            XCTAssertTrue(error.localizedDescription.contains("does not match one of its item brands"))
        }
    }

    func testV13RejectsInvalidTagScopeTaxonomy() throws {
        let missingBrand = TagNutritionExport(
            name: "Unscoped flavour",
            kind: TagKind.flavour.rawValue,
            caffeineMilligrams: nil,
            taurineMilligrams: nil,
            sugarGrams: nil,
            completionTotal: nil,
            brandIDRaw: nil
        )
        let scopedSpecial = TagNutritionExport(
            name: "Scoped special",
            kind: TagKind.special.rawValue,
            caffeineMilligrams: nil,
            taurineMilligrams: nil,
            sugarGrams: nil,
            completionTotal: nil,
            brandIDRaw: BrandID.monsterEnergy.rawValue
        )

        for (tag, expectedMessage) in [
            (missingBrand, "missing its brand scope"),
            (scopedSpecial, "must remain global")
        ] {
            let export = CollectionExport(
                version: 13,
                exportDate: .now,
                cans: [],
                tagNutrition: [tag]
            )
            let url = try writeBackupZIP(export)
            defer { try? FileManager.default.removeItem(at: url) }

            XCTAssertThrowsError(try BackupRestorer.analyze(at: url, existingCans: [])) { error in
                XCTAssertTrue(error.localizedDescription.contains(expectedMessage))
            }
        }
    }

    func testV13CodableKeepsUnsetAndExplicitlyEmptyUserMetadataDistinct() throws {
        let unset = makeCanExport(name: "Unset", brandIDRaw: "future-brand")
        var explicitlyEmpty = makeCanExport(name: "Empty", brandIDRaw: "future-brand")
        explicitlyEmpty.aliases = []
        explicitlyEmpty.manuallyStoredBarcodes = []
        let source = CollectionExport(
            version: 13,
            exportDate: .now,
            cans: [unset, explicitlyEmpty]
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(CollectionExport.self, from: encoder.encode(source))

        XCTAssertNil(decoded.cans[0].aliases)
        XCTAssertNil(decoded.cans[0].manuallyStoredBarcodes)
        XCTAssertEqual(decoded.cans[1].aliases, [])
        XCTAssertEqual(decoded.cans[1].manuallyStoredBarcodes, [])
    }

    func testNormalAndSafetyBackupsAdvanceIndependently() {
        XCTAssertEqual(CollectionExporter.currentVersion, 19)
        XCTAssertEqual(CollectionExporter.readableVersions, [13, 14, 15, 16, 17, 18, 19])
        XCTAssertEqual(V1SafetyBackupArchive.collectionFormatVersion, 12)
    }

    private func makeContainer() throws -> ModelContainer {
        let schema = Schema([
            Can.self,
            Tag.self,
            ExpeditionPack.self,
            ExpeditionItem.self,
            GlobalDrinkAssociation.self
        ])
        return try ModelContainer(
            for: schema,
            configurations: [
                // Backup fixtures stay local even when the app target later gains iCloud.
                ModelConfiguration(
                    nil,
                    schema: schema,
                    isStoredInMemoryOnly: true,
                    allowsSave: true,
                    groupContainer: .none,
                    cloudKitDatabase: .none
                )
            ]
        )
    }

    private func makeCanExport(name: String, brandIDRaw: String?) -> CanExport {
        // The fixture fills every pre-V13 required field so brand compatibility is isolated.
        CanExport(
            id: UUID(),
            brandIDRaw: brandIDRaw,
            name: name,
            flavourTags: [],
            editionTags: [],
            specialTags: [],
            status: CanStatus.bought.rawValue,
            buyAgain: nil,
            rating: 0,
            tasteRating: nil,
            canDesignRating: nil,
            chaosRating: nil,
            emotionalAttachmentRating: nil,
            notes: "",
            story: "",
            dateAdded: .now,
            dateBought: .now,
            dateDrank: nil,
            customPrice: nil,
            customCaffeineMilligrams: nil,
            customTaurineMilligrams: nil,
            customSugarGrams: nil,
            customSizeMilliliters: nil,
            isFavourite: false,
            shelfNames: [],
            contextTags: [],
            occasionTag: nil,
            moodTag: nil,
            temperature: nil,
            size: CanSize.ml500.rawValue,
            photoFilename: nil,
            photoBase64: nil
        )
    }

    private func writeBackupZIP(_ source: CollectionExport) throws -> URL {
        var export = source
        // Validation tests construct focused payloads directly, so the helper supplies the normal
        // explicit v13 scope unless the test is exercising a different scope itself.
        export.backupScope = export.backupScope ?? BackupExportScope(kind: .completeApp)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try writeZip(
            StoredZipArchive.makeData(
                entries: [("collection.json", try encoder.encode(export))]
            )
        )
    }

    private func writeZip(_ data: Data) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("backup-v13-\(UUID().uuidString).zip")
        try data.write(to: url, options: .atomic)
        return url
    }
}
