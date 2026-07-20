import XCTest

@testable import Sipped

final class FridgeLayoutTests: XCTestCase {
  func testDefaultLayoutUsesLogicalPlacementForVisibleEnabledBrandsOnly() {
    var preferences = BrandPreferencesDocument.legacySeedDocument()
    preferences.setEnabled(true, for: .redBull)
    preferences.setVisibleInFridge(true, for: .redBull)

    let layout = FridgeLayoutDocument.defaultDocument(preferences: preferences)

    XCTAssertEqual(
      layout.placements,
      [
        FridgePlacement(brandIDRaw: BrandID.monsterEnergy.rawValue, shelf: 0, slot: 0),
        FridgePlacement(brandIDRaw: BrandID.redBull.rawValue, shelf: 0, slot: 1),
      ]
    )
  }

  func testValidationAcceptsUnknownBrandsAndRejectsEveryMalformedPlacementShape() throws {
    let valid = FridgeLayoutDocument(
      placements: [
        FridgePlacement(brandIDRaw: "future-brand", shelf: 4, slot: 7, span: 2)
      ]
    )
    XCTAssertEqual(try valid.validated(), valid)

    assertValidationError(
      FridgeLayoutDocument(formatVersion: 99, placements: []),
      equals: .unsupportedVersion(99)
    )
    assertValidationError(
      FridgeLayoutDocument(layoutVersion: 0, placements: []),
      equals: .invalidLayoutVersion
    )
    assertValidationError(
      FridgeLayoutDocument(placements: [FridgePlacement(brandIDRaw: " ", shelf: 0, slot: 0)]),
      equals: .emptyBrandID
    )
    assertValidationError(
      FridgeLayoutDocument(
        placements: [
          FridgePlacement(brandIDRaw: "duplicate", shelf: 0, slot: 0),
          FridgePlacement(brandIDRaw: "duplicate", shelf: 1, slot: 0),
        ]
      ),
      equals: .duplicateBrandID("duplicate")
    )
    assertValidationError(
      FridgeLayoutDocument(
        placements: [FridgePlacement(brandIDRaw: "negative", shelf: -1, slot: 0)]
      ),
      equals: .negativePosition("negative")
    )
    assertValidationError(
      FridgeLayoutDocument(
        placements: [FridgePlacement(brandIDRaw: "span", shelf: 0, slot: 0, span: 0)]
      ),
      equals: .invalidSpan("span")
    )
  }

  func testFileStoreRoundTripsLogicalPlacementAndJSONContainsNoPixelCoordinates() throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = FridgeLayoutFileStore(directoryURL: directory)
    let source = FridgeLayoutDocument(
      placements: [
        FridgePlacement(
          brandIDRaw: BrandID.monsterEnergy.rawValue,
          shelf: 2,
          slot: 3,
          span: 2
        )
      ]
    )

    try store.save(source)
    XCTAssertEqual(try store.load(defaultDocument: .init(placements: [])), source)

    let root = try XCTUnwrap(
      JSONSerialization.jsonObject(with: Data(contentsOf: store.fileURL)) as? [String: Any]
    )
    let placements = try XCTUnwrap(root["placements"] as? [[String: Any]])
    let placement = try XCTUnwrap(placements.first)
    // The persisted contract is layout intent, never renderer-specific points or dimensions.
    XCTAssertEqual(Set(placement.keys), ["brandIDRaw", "shelf", "slot", "span"])
    XCTAssertNil(placement["x"])
    XCTAssertNil(placement["y"])
    XCTAssertNil(placement["width"])
    XCTAssertNil(placement["height"])
  }

  func testMissingLayoutFileReturnsTheProvidedDefaultWithoutWritingIt() throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = FridgeLayoutFileStore(directoryURL: directory)
    let fallback = FridgeLayoutDocument(
      placements: [
        FridgePlacement(brandIDRaw: BrandID.monsterEnergy.rawValue, shelf: 0, slot: 0)
      ]
    )

    XCTAssertEqual(try store.load(defaultDocument: fallback), fallback)
    XCTAssertFalse(FileManager.default.fileExists(atPath: store.fileURL.path))
  }

  @MainActor
  func testTwoLayoutControllersRejectAStaleSecondWindow() throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = FridgeLayoutFileStore(directoryURL: directory)
    let original = FridgeLayoutDocument(placements: [])
    let first = FridgeLayoutController(document: original, store: store)
    let stale = FridgeLayoutController(document: original, store: store)
    let firstLayout = FridgeLayoutDocument(placements: [
      FridgePlacement(brandIDRaw: BrandID.monsterEnergy.rawValue, shelf: 0, slot: 0)
    ])
    try first.commit(firstLayout, expectedSource: original)
    let staleLayout = FridgeLayoutDocument(placements: [
      FridgePlacement(brandIDRaw: BrandID.redBull.rawValue, shelf: 0, slot: 0)
    ])

    XCTAssertThrowsError(try stale.commit(staleLayout, expectedSource: original)) { error in
      XCTAssertEqual(error as? FridgeLayoutDocumentError, .staleWrite)
    }
    // The first window's complete logical placement remains authoritative on disk.
    XCTAssertEqual(try store.load(defaultDocument: original), firstLayout)
  }

  private func assertValidationError(
    _ document: FridgeLayoutDocument,
    equals expected: FridgeLayoutDocumentError,
    file: StaticString = #filePath,
    line: UInt = #line
  ) {
    XCTAssertThrowsError(try document.validated(), file: file, line: line) { error in
      XCTAssertEqual(error as? FridgeLayoutDocumentError, expected, file: file, line: line)
    }
  }

  private func temporaryDirectory() -> URL {
    FileManager.default.temporaryDirectory
      .appendingPathComponent("SippedFridgeLayoutTests-\(UUID().uuidString)", isDirectory: true)
  }
}
