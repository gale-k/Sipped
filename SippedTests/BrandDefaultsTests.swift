import XCTest
@testable import Sipped

final class BrandDefaultsTests: XCTestCase {
  func testUnconfiguredBrandsDoNotInheritMonsterLegacyValues() {
    let document = BrandDefaultsDocument()
    let monsterLegacy = BrandDefaultValues(
      estimatedPrice: 3.75,
      sizeRaw: CanSize.ml250.rawValue
    )

    XCTAssertEqual(
      document.values(for: .monsterEnergy, legacyMonsterValues: monsterLegacy),
      monsterLegacy
    )
    XCTAssertEqual(
      document.values(for: .redBull, legacyMonsterValues: monsterLegacy),
      .standard
    )
  }

  func testRoundTripKeepsBrandValuesIndependent() throws {
    let customBrand = BrandID(rawValue: "test-brand")
    var document = BrandDefaultsDocument()
    try document.setValues(
      BrandDefaultValues(estimatedPrice: 1.85, sizeRaw: CanSize.ml250.rawValue),
      for: .redBull
    )
    try document.setValues(
      BrandDefaultValues(estimatedPrice: 2.45, sizeRaw: CanSize.ml500.rawValue),
      for: customBrand
    )

    let decoded = try BrandDefaultsStore.decode(BrandDefaultsStore.encode(document))

    XCTAssertEqual(decoded.explicitValues(for: .redBull)?.estimatedPrice, 1.85)
    XCTAssertEqual(decoded.explicitValues(for: .redBull)?.size, .ml250)
    XCTAssertEqual(decoded.explicitValues(for: customBrand)?.estimatedPrice, 2.45)
    XCTAssertEqual(decoded.explicitValues(for: customBrand)?.size, .ml500)
  }

  func testEditionTextureDefaultsRoundTripByStableIdentityAndFallBackSafely() throws {
    let editionID = UUID()
    let otherEditionID = UUID()
    var values = BrandDefaultValues.standard

    XCTAssertTrue(values.canTextureDefault(forEditionSyncID: editionID, fallback: true))
    values.setCanTextureDefault(false, forEditionSyncID: editionID)

    var document = BrandDefaultsDocument()
    try document.setValues(values, for: .monsterEnergy)
    let decoded = try BrandDefaultsStore.decode(BrandDefaultsStore.encode(document))
    let restored = try XCTUnwrap(decoded.explicitValues(for: .monsterEnergy))

    XCTAssertFalse(restored.canTextureDefault(forEditionSyncID: editionID, fallback: true))
    XCTAssertTrue(restored.canTextureDefault(forEditionSyncID: otherEditionID, fallback: true))

    var reset = restored
    reset.setCanTextureDefault(nil, forEditionSyncID: editionID)
    XCTAssertNil(reset.editionCanTextureByTagSyncID)
  }

  func testValidationRejectsMalformedEditionTextureIdentity() {
    var invalidValues = BrandDefaultValues.standard
    invalidValues.editionCanTextureByTagSyncID = ["not-a-uuid": true]
    var document = BrandDefaultsDocument()

    XCTAssertThrowsError(try document.setValues(invalidValues, for: .monsterEnergy))
  }

  func testValidationRejectsDuplicateOrInvalidEntries() throws {
    let duplicate = BrandDefaultsDocument(entries: [
      BrandDefaultsEntry(brandIDRaw: "duplicate", values: .standard),
      BrandDefaultsEntry(brandIDRaw: "duplicate", values: .standard),
    ])
    XCTAssertThrowsError(try duplicate.validated())

    var invalid = BrandDefaultsDocument()
    XCTAssertThrowsError(try invalid.setValues(
      BrandDefaultValues(estimatedPrice: -.infinity, sizeRaw: CanSize.ml500.rawValue),
      for: .monsterEnergy
    ))
  }

  @MainActor
  func testPortableAppSettingsBackUpAndRestoreBrandDefaults() throws {
    let sourceSuite = "BrandDefaultsTests.source.\(UUID().uuidString)"
    let destinationSuite = "BrandDefaultsTests.destination.\(UUID().uuidString)"
    let source = try XCTUnwrap(UserDefaults(suiteName: sourceSuite))
    let destination = try XCTUnwrap(UserDefaults(suiteName: destinationSuite))
    defer {
      source.removePersistentDomain(forName: sourceSuite)
      destination.removePersistentDomain(forName: destinationSuite)
    }

    var document = BrandDefaultsDocument()
    let editionID = UUID()
    var redBullValues = BrandDefaultValues(
      estimatedPrice: 1.65,
      sizeRaw: CanSize.ml250.rawValue
    )
    redBullValues.setCanTextureDefault(false, forEditionSyncID: editionID)
    try document.setValues(
      redBullValues,
      for: .redBull
    )
    source.set(try BrandDefaultsStore.encode(document), forKey: BrandDefaultsStore.storageKey)

    let settings = BackupAppSettings.snapshot(defaults: source)
    try settings.apply(to: destination)

    let restored = try BrandDefaultsStore.decode(
      destination.data(forKey: BrandDefaultsStore.storageKey)
    )
    XCTAssertEqual(restored, document)
    XCTAssertFalse(
      restored.values(for: .redBull).canTextureDefault(
        forEditionSyncID: editionID,
        fallback: true
      )
    )
  }
}
