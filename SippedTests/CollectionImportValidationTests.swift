import XCTest
@testable import Sipped

final class CollectionImportValidationTests: XCTestCase {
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

    private func write(_ export: CollectionExport) throws -> URL {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("collection-validation-\(UUID().uuidString).json")
        try encoder.encode(export).write(to: url, options: .atomic)
        return url
    }

    private func makeCanExport(id: UUID? = UUID(), rating: Double = 4) -> CanExport {
        // The helper supplies one otherwise-valid current record so each test isolates one rejected field.
        CanExport(
            id: id,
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
