import SwiftData
import XCTest
@testable import Sipped
#if canImport(UIKit)
import UIKit
#endif

@MainActor
final class CollectionLaunchPreparationTests: XCTestCase {
  func testEveryEnabledBrandAndAllCollectionsHavePreparedResults() async throws {
    let container = try SippedStoreConfiguration.makeV8TestContainer()
    let preferences = preferences()
    let first = Can(name: "First", brandIDRaw: BrandID.monsterEnergy.rawValue)
    let second = Can(name: "Second", brandIDRaw: BrandID.redBull.rawValue)
    container.mainContext.insert(first)
    container.mainContext.insert(second)
    try container.mainContext.save()
    let cache = BrandCollectionDerivedRecords()
    try await cache.prepareForLaunch(
      in: container.mainContext, preferences: preferences,
      wishlistFeaturesEnabled: true, shelfEnabled: false
    )

    // A brand need not be the saved or first brand to receive an already populated first frame.
    for (scope, names) in [
      (BrandScope.brand(.monsterEnergy), ["First"]),
      (.brand(.redBull), ["Second"]),
      (.allEnabled, ["First", "Second"])
    ] {
      let prepared = try XCTUnwrap(cache.initialPresentation(
        scope: scope, cans: [first, second], preferences: preferences,
        wishlistFeaturesEnabled: true
      ))
      XCTAssertEqual(Set(prepared.results.visibleEntries.compactMap(\.record?.name)), Set(names))
    }
    var navigated = preferences
    navigated.lastOpenedBrandIDRaw = BrandID.redBull.rawValue
    XCTAssertNotNil(cache.initialPresentation(
      scope: .brand(.redBull), cans: [first, second], preferences: navigated,
      wishlistFeaturesEnabled: true
    ))
  }

  func testEmptyBrandIsPreparedWithoutManufacturingRecords() async throws {
    let container = try SippedStoreConfiguration.makeV8TestContainer()
    let cache = BrandCollectionDerivedRecords()
    try await cache.prepareForLaunch(
      in: container.mainContext, preferences: preferences(),
      wishlistFeaturesEnabled: true, shelfEnabled: false
    )
    let prepared = try XCTUnwrap(cache.initialPresentation(
      scope: .brand(.redBull), cans: [], preferences: preferences(), wishlistFeaturesEnabled: true
    ))
    XCTAssertTrue(prepared.results.visibleEntries.isEmpty)
    XCTAssertEqual(try container.mainContext.fetchCount(FetchDescriptor<Can>()), 0)
  }

  func testMembershipPreferencesAndObservedEditsInvalidatePreparedResults() async throws {
    let container = try SippedStoreConfiguration.makeV8TestContainer()
    let can = Can(name: "Before edit", brandIDRaw: BrandID.redBull.rawValue)
    container.mainContext.insert(can)
    try container.mainContext.save()
    let cache = BrandCollectionDerivedRecords()
    try await cache.prepareForLaunch(
      in: container.mainContext, preferences: preferences(),
      wishlistFeaturesEnabled: true, shelfEnabled: false
    )
    XCTAssertNil(cache.initialPresentation(
      scope: .brand(.redBull), cans: [], preferences: preferences(), wishlistFeaturesEnabled: true
    ))
    var disabled = preferences()
    disabled.setEnabled(false, for: .redBull)
    XCTAssertNil(cache.initialPresentation(
      scope: .brand(.redBull), cans: [can], preferences: disabled, wishlistFeaturesEnabled: true
    ))
    XCTAssertNil(cache.initialPresentation(
      scope: .brand(.redBull), cans: [can], preferences: preferences(), wishlistFeaturesEnabled: false
    ))
    can.name = "After edit"
    // Observation delivers the edit on MainActor, just as it does between user interactions.
    for _ in 0..<10 { await Task.yield() }
    XCTAssertNil(cache.initialPresentation(
      scope: .brand(.redBull), cans: [can], preferences: preferences(), wishlistFeaturesEnabled: true
    ))
  }

  func testUnsavedPackagingInsertionAndEditInvalidatePreparedResults() async throws {
    let container = try SippedStoreConfiguration.makeV8TestContainer()
    let cache = BrandCollectionDerivedRecords()
    try await cache.prepareForLaunch(
      in: container.mainContext, preferences: preferences(),
      wishlistFeaturesEnabled: true, shelfEnabled: false
    )
    let variant = PackagingVariant(brandIDRaw: BrandID.redBull.rawValue, displayLabel: "Original")
    container.mainContext.insert(variant)
    XCTAssertNil(cache.initialPresentation(
      scope: .brand(.redBull), cans: [], preferences: preferences(), wishlistFeaturesEnabled: true
    ))
    try await cache.prepareForLaunch(
      in: container.mainContext, preferences: preferences(),
      wishlistFeaturesEnabled: true, shelfEnabled: false
    )
    XCTAssertNotNil(cache.initialPresentation(
      scope: .brand(.redBull), cans: [], preferences: preferences(), wishlistFeaturesEnabled: true
    ))
    // Changing a scalar without a save or timestamp bump must still reject the old first frame.
    variant.displayLabel = "Updated"
    XCTAssertNil(cache.initialPresentation(
      scope: .brand(.redBull), cans: [], preferences: preferences(), wishlistFeaturesEnabled: true
    ))
  }

  #if canImport(UIKit)
  func testGridAndShelfPhotosAreInMemoryWhenPreparationReturns() async throws {
    let container = try SippedStoreConfiguration.makeV8TestContainer()
    let data = try XCTUnwrap(UIGraphicsImageRenderer(size: CGSize(width: 40, height: 80)).image {
      UIColor.red.setFill()
      $0.fill(CGRect(x: 0, y: 0, width: 40, height: 80))
    }.pngData())
    let cans = [BrandID.monsterEnergy, .redBull].map {
      Can(name: $0.rawValue, brandIDRaw: $0.rawValue)
    }
    for can in cans {
      can.photoData = data
      container.mainContext.insert(can)
    }
    try container.mainContext.save()
    defer { cans.forEach { ThumbnailCache.invalidate(for: $0.persistentModelID) } }
    for shelf in [false, true] {
      let cache = BrandCollectionDerivedRecords()
      try await cache.prepareForLaunch(
        in: container.mainContext, preferences: preferences(),
        wishlistFeaturesEnabled: true, shelfEnabled: shelf
      )
      for can in cans {
        let key = try XCTUnwrap(ThumbnailCache.key(
          for: can.persistentModelID, photoRevision: can.photoRevision, photoData: data,
          variant: shelf ? "collection-shelf" : "grid"
        ))
        XCTAssertNotNil(ThumbnailCache.memoryImage(forKey: key))
      }
    }
  }
  #endif

  private func preferences() -> BrandPreferencesDocument {
    var document = BrandPreferencesDocument.legacySeedDocument()
    document.setEnabled(true, for: .redBull)
    return document
  }
}
