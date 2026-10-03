import XCTest
@testable import Sipped

final class BackupRestoreValidationTests: XCTestCase {
    func testStoredZipUsesStandardCRCForKnownAndEmptyPayloads() throws {
        // A published CRC-32 check vector verifies compatibility independently of our reader,
        // which could otherwise agree with the writer on the same incorrect checksum.
        let data = try StoredZipArchive.makeData(entries: [("vector", Data("123456789".utf8))])
        XCTAssertEqual(Array(data[14..<18]), [0x26, 0x39, 0xf4, 0xcb])
        XCTAssertEqual(try StoredZipArchive.readEntries(from: data)["vector"], Data("123456789".utf8))
        let empty = try StoredZipArchive.makeData(entries: [("empty", Data())])
        XCTAssertEqual(Array(empty[14..<18]), [0, 0, 0, 0])
        XCTAssertEqual(try StoredZipArchive.readEntries(from: empty)["empty"], Data())
    }

    func testStoredZipChecksCancellationWithinLargeMember() throws {
        // Multiple chunks within one member must remain cancellable, not just entry boundaries.
        let bytes = Data(repeating: 0x5a, count: 3 * 64 * 1024 + 1)
        let archive = try StoredZipArchive.makeData(entries: [("large", bytes)])
        var checks = 0
        XCTAssertThrowsError(try StoredZipArchive.readEntries(from: archive) {
            checks += 1
            if checks == 4 { throw CancellationError() }
        }) { error in
            XCTAssertTrue(error is CancellationError)
        }
        XCTAssertEqual(checks, 4)
        XCTAssertEqual(try StoredZipArchive.readEntries(from: archive)["large"], bytes)
    }

    func testCurrentRestoreAcceptsUserManagedRedBullWithoutCatalogueIdentity() throws {
        var incoming = makeCanExport(brandID: .redBull)
        incoming.catalogueDrinkIDRaw = nil
        incoming.name = "User-added Red Bull"
        let url = try writeZIP(makeBackup(cans: [incoming]))
        defer { try? FileManager.default.removeItem(at: url) }

        let analysis = try BackupRestorer.analyze(at: url, existingCans: [])

        XCTAssertTrue(analysis.duplicates.isEmpty)
        XCTAssertEqual(analysis.newCans.count, 1)
        XCTAssertEqual(analysis.newCans.first?.0.brandIDRaw, BrandID.redBull.rawValue)
        XCTAssertNil(analysis.newCans.first?.0.catalogueDrinkIDRaw)
    }

    func testRestoreRejectsRatingAboveFive() throws {
        let can = makeCanExport(rating: 5.5)
        let url = try writeZIP(makeBackup(cans: [can]))
        defer { try? FileManager.default.removeItem(at: url) }

        XCTAssertThrowsError(try BackupRestorer.analyze(at: url, existingCans: [])) { error in
            XCTAssertTrue(error.localizedDescription.contains("0 to 5"))
        }
    }

    func testRestoreRejectsNegativeTagNutrition() throws {
        let tag = TagNutritionExport(
            name: "Ultra",
            kind: TagKind.edition.rawValue,
            caffeineMilligrams: -1,
            taurineMilligrams: nil,
            sugarGrams: nil,
            completionTotal: nil,
            brandIDRaw: BrandID.monsterEnergy.rawValue
        )
        let url = try writeZIP(makeBackup(tags: [tag]))
        defer { try? FileManager.default.removeItem(at: url) }

        XCTAssertThrowsError(try BackupRestorer.analyze(at: url, existingCans: [])) { error in
            XCTAssertTrue(error.localizedDescription.contains("negative nutrition"))
        }
    }

    func testRestoreRejectsCurrentRecordWithoutStableID() throws {
        let url = try writeZIP(makeBackup(cans: [makeCanExport(id: nil)]))
        defer { try? FileManager.default.removeItem(at: url) }

        XCTAssertThrowsError(try BackupRestorer.analyze(at: url, existingCans: [])) { error in
            XCTAssertTrue(error.localizedDescription.contains("version 13"))
        }
    }

    func testRestoreRejectsRawJSONEvenWhenItContainsAValidV13Document() throws {
        let url = try writeRawJSON(makeBackup())
        defer { try? FileManager.default.removeItem(at: url) }

        XCTAssertThrowsError(try BackupRestorer.analyze(at: url, existingCans: [])) { error in
            XCTAssertTrue(error.localizedDescription.contains("JSON"))
            XCTAssertTrue(error.localizedDescription.contains("v13 through v19 ZIP"))
        }
    }

    func testRestoreRejectsVersionTwelveInsideAZIP() throws {
        let url = try writeZIP(makeBackup(version: 12))
        defer { try? FileManager.default.removeItem(at: url) }

        XCTAssertThrowsError(try BackupRestorer.analyze(at: url, existingCans: [])) { error in
            XCTAssertTrue(error.localizedDescription.contains("Version 12"))
            XCTAssertTrue(error.localizedDescription.contains("versions 13 through 19 ZIP"))
        }
    }

    func testRestoreRejectsScopeLessVersionThirteenZIP() throws {
        let url = try writeZIP(makeBackup(scope: nil))
        defer { try? FileManager.default.removeItem(at: url) }

        XCTAssertThrowsError(try BackupRestorer.analyze(at: url, existingCans: [])) { error in
            XCTAssertTrue(error.localizedDescription.contains("explicitly scoped"))
        }
    }

    func testRestoreReportsSafeCodingPathAndRecordIndexForMalformedArchiveMember() throws {
        // Keep a v13 ZIP envelope but omit a required drink field so this verifies the friendly
        // decoder diagnostic instead of the separate ZIP and schema-version validation paths.
        let malformedJSON = Data("""
        {
          "version": 13,
          "exportDate": "2026-07-20T10:00:00Z",
          "cans": [{}],
          "backupScope": { "formatVersion": 1, "kind": "completeApp" }
        }
        """.utf8)
        let url = try writeZIPData(malformedJSON)
        defer { try? FileManager.default.removeItem(at: url) }

        XCTAssertThrowsError(try BackupRestorer.analyze(at: url, existingCans: [])) { error in
            XCTAssertTrue(error.localizedDescription.contains("collection.json"))
            XCTAssertTrue(error.localizedDescription.contains("cans[0]"))
            XCTAssertTrue(error.localizedDescription.contains("record 1"))
            XCTAssertFalse(error.localizedDescription.contains("Swift.DecodingError"))
        }
    }

    @MainActor
    func testCurrentRestoreRejectsCrossBrandStableIDCollision() throws {
        let id = UUID()
        let existing = Can(
            name: "Monster record",
            backupID: id,
            brandIDRaw: BrandID.monsterEnergy.rawValue
        )
        let incoming = makeCanExport(id: id, brandID: .redBull)
        let url = try writeZIP(makeBackup(cans: [incoming]))
        defer { try? FileManager.default.removeItem(at: url) }

        XCTAssertThrowsError(try BackupRestorer.analyze(at: url, existingCans: [existing])) { error in
            XCTAssertTrue(error.localizedDescription.contains("another brand"))
        }
        XCTAssertEqual(existing.brandIDRaw, BrandID.monsterEnergy.rawValue)
    }

    @MainActor
    func testCurrentRestoreRejectsAmbiguousDuplicateLocalStableIDs() throws {
        let duplicateID = UUID()
        let existing = [
            Can(name: "First", backupID: duplicateID, brandIDRaw: BrandID.monsterEnergy.rawValue),
            Can(name: "Second", backupID: duplicateID, brandIDRaw: BrandID.monsterEnergy.rawValue),
        ]
        let url = try writeZIP(makeBackup(cans: [makeCanExport(id: duplicateID)]))
        defer { try? FileManager.default.removeItem(at: url) }

        XCTAssertThrowsError(try BackupRestorer.analyze(at: url, existingCans: existing)) { error in
            // Exact duplicate sets can now be matched safely one-to-one, but a changed incoming
            // record still cannot choose between malformed local duplicates.
            XCTAssertTrue(error.localizedDescription.contains("require recovery"))
        }
    }

    private func makeBackup(
        version: Int = 13,
        scope: BackupExportScope? = BackupExportScope(kind: .completeApp),
        cans: [CanExport] = [],
        tags: [TagNutritionExport] = []
    ) -> CollectionExport {
        // Validation fixtures use the readable legacy v13 shape unless a test explicitly selects
        // another envelope version; v14 identity coverage lives in CloudKitAwareBackupTests.
        CollectionExport(
            version: version,
            exportDate: .now,
            cans: cans,
            tagNutrition: tags,
            backupScope: scope
        )
    }

    private func writeZIP(_ export: CollectionExport) throws -> URL {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("backup-restore-validation-\(UUID().uuidString).zip")
        let data = try StoredZipArchive.makeData(
            entries: [("collection.json", try encoder.encode(export))]
        )
        try data.write(to: url, options: .atomic)
        return url
    }

    private func writeZIPData(_ collectionJSON: Data) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("backup-restore-malformed-\(UUID().uuidString).zip")
        let data = try StoredZipArchive.makeData(entries: [("collection.json", collectionJSON)])
        try data.write(to: url, options: .atomic)
        return url
    }

    private func writeRawJSON(_ export: CollectionExport) throws -> URL {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("retired-collection-\(UUID().uuidString).json")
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
