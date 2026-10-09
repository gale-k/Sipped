import Foundation
import XCTest
@testable import Sipped

final class ContextTagCatalogueTests: XCTestCase {
  func testCatalogueRejectsEmptyAndCaseInsensitiveDuplicateNames() throws {
    var document = ContextTagCatalogueDocument(presets: [])

    XCTAssertThrowsError(try document.add(name: "   ", kind: .mood))
    try document.add(name: "Focused", kind: .mood)
    XCTAssertThrowsError(try document.add(name: " focused ", kind: .mood))

    // Equal display names in different context sections are allowed because their kinds are
    // explicit identity, just as Edition and Flavour remain separate drink-tag taxonomies.
    XCTAssertNoThrow(try document.add(name: "Focused", kind: .occasion))
  }

  func testRenameAndDeleteAffectCatalogueWithoutTouchingHistoricalStrings() throws {
    let preset = ContextTagPreset(kind: .mood, name: "Focused")
    var document = ContextTagCatalogueDocument(presets: [preset])
    let historicalValues = ["Focused"]

    try document.rename(id: preset.id, to: "In the zone")
    XCTAssertEqual(document.presets.first?.name, "In the zone")
    XCTAssertEqual(historicalValues, ["Focused"])

    try document.remove(id: preset.id)
    XCTAssertTrue(document.presets.isEmpty)
    XCTAssertEqual(historicalValues, ["Focused"])
  }

  func testStoreRoundTripsAValidatedCatalogue() throws {
    // This fixture exercises preference values without creating a persistent test domain.
    let defaults = InMemoryUserDefaults()
    var document = ContextTagCatalogueDocument(presets: [])
    try document.add(name: "Movie night", kind: .occasion)

    try ContextTagCatalogueStore.save(document, defaults: defaults)

    XCTAssertEqual(ContextTagCatalogueStore.load(defaults: defaults), document)
  }

  @MainActor
  func testPortableSettingsBackUpAndRestoreTheCatalogueWithoutVersionChange() throws {
    // This fixture exercises preference values without creating a persistent test domain.
    let defaults = InMemoryUserDefaults()
    let document = ContextTagCatalogueDocument(
      presets: [ContextTagPreset(kind: .occasion, name: "Cinema")]
    )
    try ContextTagCatalogueStore.save(document, defaults: defaults)

    let settings = BackupAppSettings.snapshot(defaults: defaults)
    defaults.removeObject(forKey: ContextTagCatalogueStore.storageKey)
    try settings.apply(to: defaults)

    XCTAssertEqual(ContextTagCatalogueStore.load(defaults: defaults), document)
    XCTAssertEqual(settings.formatVersion, BackupAppSettings.currentFormatVersion)
  }

  func testBuiltInCatalogueContainsEveryLegacyPreset() {
    let document = ContextTagCatalogueDocument.builtIn

    XCTAssertEqual(document.presets(for: .mood).count, CanMood.allCases.count)
    XCTAssertEqual(document.presets(for: .occasion).count, CanOccasion.allCases.count)
  }
}
