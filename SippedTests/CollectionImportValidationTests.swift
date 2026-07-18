import XCTest
@testable import Sipped

final class CollectionImportValidationTests: XCTestCase {
    func testCurrentImportAcceptsUserManagedRedBullWithoutCatalogueIdentity() throws {
        var incoming = makeCanExport(brandID: .redBull)
        incoming.catalogueDrinkIDRaw = nil
        incoming.name = "User-added Red Bull"
        let url = try write(CollectionExport(
            version: CollectionExporter.currentVersion,
            exportDate: .now,
            cans: [incoming]
        ))
        defer { try? FileManager.default.removeItem(at: url) }

        let analysis = try CollectionImporter.analyze(at: url, existingCans: [])

        XCTAssertTrue(analysis.duplicates.isEmpty)
        XCTAssertEqual(analysis.newCans.count, 1)
        XCTAssertEqual(analysis.newCans.first?.0.brandIDRaw, BrandID.redBull.rawValue)
        XCTAssertNil(analysis.newCans.first?.0.catalogueDrinkIDRaw)
    }

    func testImportRejectsRatingAboveFive() throws {
        let can = makeCanExport(rating: 5.5)
        let url = try write(CollectionExport(version: CollectionExporter.currentVersion, exportDate: .now, cans: [can]))
        defer { try? FileManager.default.removeItem(at: url) }

        XCTAssertThrowsError(try CollectionImporter.analyze(at: url, existingCans: [])) { error in
            XCTAssertTrue(error.localizedDescription.contains("0 to 5"))
        }
    }

    func testImportRejectsNegativeTagNutrition() throws {
        let tag = TagNutritionExport(
            name: "Ultra",
            kind: TagKind.edition.rawValue,
            caffeineMilligrams: -1,
            taurineMilligrams: nil,
            sugarGrams: nil,
            completionTotal: nil
        )
        let export = CollectionExport(
            version: CollectionExporter.currentVersion,
            exportDate: .now,
            cans: [],
            tagNutrition: [tag]
        )
        let url = try write(export)
        defer { try? FileManager.default.removeItem(at: url) }

        XCTAssertThrowsError(try CollectionImporter.analyze(at: url, existingCans: [])) { error in
            XCTAssertTrue(error.localizedDescription.contains("negative nutrition"))
        }
    }

    func testStableIDErrorReportsIncomingBackupVersion() throws {
        let export = CollectionExport(version: 9, exportDate: .now, cans: [makeCanExport(id: nil)])
        let url = try write(export)
        defer { try? FileManager.default.removeItem(at: url) }

        XCTAssertThrowsError(try CollectionImporter.analyze(at: url, existingCans: [])) { error in
            XCTAssertTrue(error.localizedDescription.contains("version 9"))
        }
    }

    @MainActor
    func testCurrentImportRejectsCrossBrandStableIDCollision() throws {
        let id = UUID()
        let existing = Can(
            name: "Monster record",
            backupID: id,
            brandIDRaw: BrandID.monsterEnergy.rawValue
        )
        let incoming = makeCanExport(id: id, brandID: .redBull)
        let url = try write(CollectionExport(
            version: CollectionExporter.currentVersion,
            exportDate: .now,
            cans: [incoming]
        ))
        defer { try? FileManager.default.removeItem(at: url) }

        XCTAssertThrowsError(try CollectionImporter.analyze(at: url, existingCans: [existing])) { error in
            XCTAssertTrue(error.localizedDescription.contains("another brand"))
        }
        XCTAssertEqual(existing.brandIDRaw, BrandID.monsterEnergy.rawValue)
    }

    @MainActor
    func testCurrentImportRejectsAmbiguousDuplicateLocalStableIDs() throws {
        let duplicateID = UUID()
        let existing = [
            Can(name: "First", backupID: duplicateID),
            Can(name: "Second", backupID: duplicateID),
        ]
        let url = try write(CollectionExport(
            version: CollectionExporter.currentVersion,
            exportDate: .now,
            cans: [makeCanExport(id: duplicateID)]
        ))
        defer { try? FileManager.default.removeItem(at: url) }

        XCTAssertThrowsError(try CollectionImporter.analyze(at: url, existingCans: existing)) { error in
            // Exact duplicate sets can now be matched safely one-to-one, but a changed incoming
            // record still cannot choose between malformed local duplicates.
            XCTAssertTrue(error.localizedDescription.contains("require recovery"))
        }
    }

    @MainActor
    func testLegacyMonsterFallbackDoesNotReplaceSameNameRedBullRecord() throws {
        let added = Date(timeIntervalSince1970: 1_700_000_000)
        let redBull = Can(
            name: "Shared name",
            backupID: UUID(),
            brandIDRaw: BrandID.redBull.rawValue,
            dateAdded: added
        )
        var legacy = makeCanExport(id: nil)
        legacy.brandIDRaw = nil
        legacy.name = redBull.name
        legacy.dateAdded = added
        let url = try write(CollectionExport(
            // V8 exercises the original name/date duplicate fallback. V9 and later correctly
            // require the durable ID even though they remain brandless legacy formats.
            version: 8,
            exportDate: .now,
            cans: [legacy]
        ))
        defer { try? FileManager.default.removeItem(at: url) }

        let analysis = try CollectionImporter.analyze(at: url, existingCans: [redBull])
        XCTAssertTrue(analysis.duplicates.isEmpty)
        XCTAssertEqual(analysis.newCans.count, 1)
        XCTAssertEqual(analysis.newCans.first?.0.brandIDRaw, BrandID.monsterEnergy.rawValue)
    }

    private func write(_ export: CollectionExport) throws -> URL {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("collection-validation-\(UUID().uuidString).json")
        try encoder.encode(export).write(to: url, options: .atomic)
        return url
    }

    private func makeCanExport(
        id: UUID? = UUID(),
        brandID: BrandID = .monsterEnergy,
        rating: Double = 4
    ) -> CanExport {
        // The helper supplies one otherwise-valid current record so each test isolates one rejected field.
        CanExport(
            id: id,
            brandIDRaw: brandID.rawValue,
            name: "Monster Ultra White",
            flavourTags: [],
            editionTags: [],
            specialTags: [],
            status: CanStatus.drank.rawValue,
            buyAgain: BuyAgain.yes.rawValue,
            rating: rating,
            tasteRating: nil,
            canDesignRating: nil,
            chaosRating: nil,
            emotionalAttachmentRating: nil,
            notes: "",
            story: "",
            dateAdded: .now,
            dateBought: nil,
            dateDrank: .now,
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
}
