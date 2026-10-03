import XCTest
import SwiftData
@testable import Sipped

@MainActor
final class PersistenceTransactionTests: XCTestCase {
    func testStatusRoundTripPreservesHistoricalDrinkMetadata() {
        let drankDate = Date(timeIntervalSince1970: 1_700_000_000)
        let can = Can(
            name: "History",
            brandIDRaw: "test-persistence-brand",
            status: .drank,
            buyAgain: .yes,
            rating: 4.5,
            tasteRating: 5,
            dateDrank: drankDate,
            occasionTags: ["study"],
            moodTags: ["focused"],
            temperature: .cold
        )

        // A shelf correction must not turn into an irreversible deletion of the drink log.
        can.transition(to: .wishlist)
        can.transition(to: .drank)

        XCTAssertEqual(can.rating, 4.5)
        XCTAssertEqual(can.tasteRating, 5)
        XCTAssertEqual(can.buyAgain, .yes)
        XCTAssertEqual(can.dateDrank, drankDate)
        XCTAssertEqual(can.displayOccasionTags, ["study"])
        XCTAssertEqual(can.displayMoodTags, ["focused"])
        XCTAssertEqual(can.temperature, .cold)
    }

    func testDeletingDrinkInvalidatesExpeditionAssociationInsideSameTransaction() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let can = Can(name: "Linked", backupID: UUID(), brandIDRaw: "test-persistence-brand")
        let association = GlobalDrinkAssociation(
            globalDrinkKey: "brand:linked",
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
        context.delete(can)
        try context.saveWithRollback()

        let storedAssociation = try XCTUnwrap(context.fetch(FetchDescriptor<GlobalDrinkAssociation>()).first)
        XCTAssertNil(storedAssociation.targetDrinkBackupID)
        XCTAssertTrue(storedAssociation.requiresResolution)
    }

    func testBackupRestoreRemainsRollbackableUntilCallerSaves() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let original = Can(
            name: "Original",
            backupID: UUID(),
            brandIDRaw: "test-persistence-brand",
            status: .drank
        )
        context.insert(original)
        try context.save()

        let incoming = makeExport(id: original.backupID, name: "Restored")
        let duplicate = BackupRestoreConflictItem(existing: original, incoming: incoming, photoData: nil)
        let analysis = BackupRestoreAnalysis(
            export: CollectionExport(
                version: CollectionExporter.currentVersion,
                exportDate: .now,
                cans: [incoming],
                expeditions: ExpeditionBackupPayload(packs: [], activePackInstanceID: nil, associations: []),
                backupScope: BackupExportScope(kind: .completeApp),
                packagingVariants: .empty,
                smartShelves: []
            ),
            scope: BackupExportScope(kind: .completeApp),
            newCans: [],
            duplicates: [duplicate]
        )

        _ = try BackupRestorer.restore(
            analysis,
            replacingIDs: [duplicate.id],
            context: context,
            existingTags: []
        )
        XCTAssertEqual(original.name, "Restored")

        // A failed outer restore can recover the original store because no nested save commits early.
        context.rollback()
        let restored = try XCTUnwrap(context.fetch(FetchDescriptor<Can>()).first)
        XCTAssertEqual(restored.name, "Original")
    }

    func testWishlistRestorePreservesDormantConsumptionHistory() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let drankDate = Date(timeIntervalSince1970: 1_700_000_000)
        let incoming = makeExport(
            id: UUID(),
            name: "Dormant history",
            status: .wishlist,
            rating: 4.5,
            dateDrank: drankDate,
            buyAgain: .yes,
            contextTags: ["late-night"]
        )
        let analysis = BackupRestoreAnalysis(
            export: CollectionExport(
                version: CollectionExporter.currentVersion,
                exportDate: .now,
                cans: [incoming],
                backupScope: BackupExportScope(kind: .completeApp),
                packagingVariants: .empty,
                smartShelves: []
            ),
            scope: BackupExportScope(kind: .completeApp),
            newCans: [(incoming, nil)],
            duplicates: []
        )

        _ = try BackupRestorer.restore(
            analysis,
            replacingIDs: [],
            context: context,
            existingTags: []
        )
        try context.save()

        let restored = try XCTUnwrap(context.fetch(FetchDescriptor<Can>()).first)
        XCTAssertEqual(restored.status, .wishlist)
        XCTAssertEqual(restored.rating, 4.5)
        XCTAssertEqual(restored.dateDrank, drankDate)
        XCTAssertEqual(restored.buyAgain, .yes)
        XCTAssertEqual(restored.displayContextTags, ["late-night"])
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
                // Transaction tests require an isolated local store with no CloudKit side effects.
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

    private func makeExport(
        id: UUID,
        name: String,
        status: CanStatus = .drank,
        rating: Double = 4,
        dateDrank: Date? = .now,
        buyAgain: BuyAgain? = nil,
        contextTags: [String] = []
    ) -> CanExport {
        CanExport(
            id: id,
            brandIDRaw: "test-persistence-brand",
            name: name,
            flavourTags: [],
            editionTags: [],
            specialTags: [],
            status: status.rawValue,
            buyAgain: buyAgain?.rawValue,
            rating: rating,
            tasteRating: nil,
            canDesignRating: nil,
            chaosRating: nil,
            emotionalAttachmentRating: nil,
            notes: "",
            story: "",
            dateAdded: .now,
            dateBought: .now,
            dateDrank: dateDrank,
            customPrice: nil,
            customCaffeineMilligrams: nil,
            customTaurineMilligrams: nil,
            customSugarGrams: nil,
            customSizeMilliliters: nil,
            isFavourite: false,
            shelfNames: [],
            contextTags: contextTags,
            occasionTag: nil,
            moodTag: nil,
            temperature: nil,
            size: CanSize.ml500.rawValue,
            photoFilename: nil,
            photoBase64: nil
        )
    }
}
