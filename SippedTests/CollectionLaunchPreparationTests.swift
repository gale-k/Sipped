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
        wishlistFeaturesEnabled: true,
        packagingFamilies: [], packagingVariants: [], packagingLinks: []
      ))
      XCTAssertEqual(Set(prepared.results.visibleEntries.compactMap(\.record?.name)), Set(names))
    }
    var navigated = preferences
    navigated.lastOpenedBrandIDRaw = BrandID.redBull.rawValue
    XCTAssertNotNil(cache.initialPresentation(
      scope: .brand(.redBull), cans: [first, second], preferences: navigated,
      wishlistFeaturesEnabled: true,
      packagingFamilies: [], packagingVariants: [], packagingLinks: []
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
      scope: .brand(.redBull), cans: [], preferences: preferences(), wishlistFeaturesEnabled: true,
      packagingFamilies: [], packagingVariants: [], packagingLinks: []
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
      scope: .brand(.redBull), cans: [], preferences: preferences(), wishlistFeaturesEnabled: true,
      packagingFamilies: [], packagingVariants: [], packagingLinks: []
    ))
    var disabled = preferences()
    disabled.setEnabled(false, for: .redBull)
    XCTAssertNil(cache.initialPresentation(
      scope: .brand(.redBull), cans: [can], preferences: disabled, wishlistFeaturesEnabled: true,
      packagingFamilies: [], packagingVariants: [], packagingLinks: []
    ))
    XCTAssertNil(cache.initialPresentation(
      scope: .brand(.redBull), cans: [can], preferences: preferences(), wishlistFeaturesEnabled: false,
      packagingFamilies: [], packagingVariants: [], packagingLinks: []
    ))
    can.name = "After edit"
    // The prepared result is rejected synchronously, before the deferred UI publication runs.
    XCTAssertNil(cache.initialPresentation(
      scope: .brand(.redBull), cans: [can], preferences: preferences(), wishlistFeaturesEnabled: true,
      packagingFamilies: [], packagingVariants: [], packagingLinks: []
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
      scope: .brand(.redBull), cans: [], preferences: preferences(), wishlistFeaturesEnabled: true,
      packagingFamilies: [], packagingVariants: [variant], packagingLinks: []
    ))
    try await cache.prepareForLaunch(
      in: container.mainContext, preferences: preferences(),
      wishlistFeaturesEnabled: true, shelfEnabled: false
    )
    XCTAssertNotNil(cache.initialPresentation(
      scope: .brand(.redBull), cans: [], preferences: preferences(), wishlistFeaturesEnabled: true,
      packagingFamilies: [], packagingVariants: [variant], packagingLinks: []
    ))
    // Changing a scalar without a save or timestamp bump must still reject the old first frame.
    variant.displayLabel = "Updated"
    XCTAssertNil(cache.initialPresentation(
      scope: .brand(.redBull), cans: [], preferences: preferences(), wishlistFeaturesEnabled: true,
      packagingFamilies: [], packagingVariants: [variant], packagingLinks: []
    ))
  }

  func testPackagingRevisionReusesUnchangedGraphAndTracksUnsavedLinkMutations() throws {
    let container = try SippedStoreConfiguration.makeV8TestContainer()
    let variant = PackagingVariant(brandIDRaw: BrandID.redBull.rawValue, displayLabel: "Original")
    let link = PackagingVariantLink(canSyncID: UUID(), variantID: variant.syncID,
      familyIDRaw: variant.familyIDRaw, brandIDRaw: BrandID.redBull.rawValue)
    container.mainContext.insert(variant)
    container.mainContext.insert(link)
    let cache = BrandCollectionDerivedRecords()
    let before = cache.packagingRevision(families: [], variants: [variant], links: [link])
    for _ in 0..<20 {
      XCTAssertEqual(cache.packagingRevision(families: [], variants: [variant], links: [link]), before)
    }
    XCTAssertEqual(cache.packagingCaptureCount, 1)
    link.isLinked = false
    let unlinked = cache.packagingRevision(families: [], variants: [variant], links: [link])
    XCTAssertNotEqual(unlinked, before)
    XCTAssertEqual(cache.packagingCaptureCount, 2)
    // Equal-size replacement must invalidate membership even before a save or import event.
    let replacement = PackagingVariant(brandIDRaw: BrandID.redBull.rawValue, displayLabel: "Replacement")
    container.mainContext.insert(replacement)
    XCTAssertNotEqual(cache.packagingRevision(families: [], variants: [replacement], links: [link]), unlinked)
    container.mainContext.delete(link)
    let removed = cache.packagingRevision(families: [], variants: [replacement], links: [])
    XCTAssertNotEqual(removed, unlinked)
    XCTAssertEqual(cache.packagingCaptureCount, 4)
  }

  func testMutationDuringStartupCaptureRefreshesBeforePublishing() async throws {
    let container = try SippedStoreConfiguration.makeV8TestContainer()
    let cans = (0..<81).map { Can(name: "Drink \($0)", brandIDRaw: BrandID.redBull.rawValue) }
    cans.forEach { container.mainContext.insert($0) }
    try container.mainContext.save()
    let cache = BrandCollectionDerivedRecords()
    let edit = Task { @MainActor in
      cans[0].name = "Changed while preparing"
    }
    try await cache.prepareForLaunch(in: container.mainContext, preferences: preferences(),
      wishlistFeaturesEnabled: true, shelfEnabled: false)
    await edit.value
    let prepared = try XCTUnwrap(cache.initialPresentation(scope: .brand(.redBull), cans: cans,
      preferences: preferences(), wishlistFeaturesEnabled: true,
      packagingFamilies: [], packagingVariants: [], packagingLinks: []))
    XCTAssertTrue(prepared.records.contains { $0.name == "Changed while preparing" })
    XCTAssertFalse(prepared.records.contains { $0.name == "Drink 0" })
  }

  func testMembershipRevisionChangesWhenInsertedRecordReceivesDurableIdentity() throws {
    let container = try SippedStoreConfiguration.makeV8TestContainer()
    let cache = BrandCollectionDerivedRecords()
    let can = Can(name: "New record")
    container.mainContext.insert(can)
    let temporaryID = can.persistentModelID
    let inserted = cache.membershipRevision(cans: [can])
    XCTAssertEqual(cache.membershipRevision(cans: [can]), inserted)
    try container.mainContext.save()
    XCTAssertNotEqual(can.persistentModelID, temporaryID)
    let saved = cache.membershipRevision(cans: [can])
    XCTAssertNotEqual(saved, inserted)
    XCTAssertEqual(cache.membershipRevision(cans: [can]), saved)
  }

  func testSavingPreparedUnsavedRecordsRejectsTemporaryIdentityLookup() async throws {
    let container = try SippedStoreConfiguration.makeV8TestContainer()
    let can = Can(name: "Unsaved", brandIDRaw: BrandID.redBull.rawValue)
    container.mainContext.insert(can)
    let cache = BrandCollectionDerivedRecords()
    try await cache.prepareForLaunch(in: container.mainContext, preferences: preferences(),
      wishlistFeaturesEnabled: true, shelfEnabled: false)
    XCTAssertNotNil(cache.initialPresentation(scope: .brand(.redBull), cans: [can],
      preferences: preferences(), wishlistFeaturesEnabled: true,
      packagingFamilies: [], packagingVariants: [], packagingLinks: []))
    try container.mainContext.save()
    XCTAssertNil(cache.initialPresentation(scope: .brand(.redBull), cans: [can],
      preferences: preferences(), wishlistFeaturesEnabled: true,
      packagingFamilies: [], packagingVariants: [], packagingLinks: []))
  }

  func testPreparedMembershipAllowsReorderingButRejectsSameCountReplacement() async throws {
    let container = try SippedStoreConfiguration.makeV8TestContainer()
    let first = Can(name: "First", brandIDRaw: BrandID.redBull.rawValue)
    let second = Can(name: "Second", brandIDRaw: BrandID.redBull.rawValue)
    container.mainContext.insert(first)
    container.mainContext.insert(second)
    try container.mainContext.save()
    let cache = BrandCollectionDerivedRecords()
    try await cache.prepareForLaunch(in: container.mainContext, preferences: preferences(),
      wishlistFeaturesEnabled: true, shelfEnabled: false)
    XCTAssertNotNil(cache.initialPresentation(scope: .brand(.redBull), cans: [second, first],
      preferences: preferences(), wishlistFeaturesEnabled: true,
      packagingFamilies: [], packagingVariants: [], packagingLinks: []))
    let replacement = Can(name: "Imported", brandIDRaw: BrandID.redBull.rawValue)
    container.mainContext.insert(replacement)
    container.mainContext.delete(second)
    XCTAssertNil(cache.initialPresentation(scope: .brand(.redBull), cans: [first, replacement],
      preferences: preferences(), wishlistFeaturesEnabled: true,
      packagingFamilies: [], packagingVariants: [], packagingLinks: []))
  }

  #if canImport(UIKit)
  func testPriorityGridAndShelfPhotosAreReadyBeforeDeferredWarmup() async throws {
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
      let deferredKey = try XCTUnwrap(ThumbnailCache.key(
        for: cans[1].persistentModelID, photoRevision: cans[1].photoRevision, photoData: data,
        variant: shelf ? "collection-shelf" : "grid"
      ))
      XCTAssertNil(ThumbnailCache.memoryImage(forKey: deferredKey))
      let priorityKey = try XCTUnwrap(ThumbnailCache.key(
        for: cans[0].persistentModelID, photoRevision: cans[0].photoRevision, photoData: data,
        variant: shelf ? "collection-shelf" : "grid"
      ))
      XCTAssertNotNil(ThumbnailCache.memoryImage(forKey: priorityKey))
      await cache.warmDeferredThumbnails()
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

  func testWarmupBudgetAndPriorityStayBoundedAcrossBrandCounts() async throws {
    for count in [1, 6, 12] {
      let container = try SippedStoreConfiguration.makeV8TestContainer()
      let brands = (0..<count).map { index in
        BrandPreference(brandIDRaw: UUID().uuidString.lowercased(), isEnabled: true,
                        isVisibleInFridge: true, logicalOrder: index, displayName: "Brand \(index)")
      }
      let document = BrandPreferencesDocument(brands: brands)
      for brand in brands {
        for index in 0..<12 {
          container.mainContext.insert(Can(name: "Drink \(index)", brandIDRaw: brand.brandIDRaw,
                                          photoData: Data(brand.brandIDRaw.utf8)))
        }
      }
      try container.mainContext.save()
      let cache = BrandCollectionDerivedRecords()
      var requests: [ThumbnailCache.Request] = []
      let loader: BrandCollectionDerivedRecords.ThumbnailLoader = { requests.append($0) }
      let priority = try XCTUnwrap(brands.last)
      try await cache.prepareForLaunch(
        in: container.mainContext, preferences: document, wishlistFeaturesEnabled: true,
        shelfEnabled: false, priorityScope: .brand(priority.id), thumbnailLoader: loader
      )
      // The last brand must win over saved brand order, and only one screen may block launch.
      XCTAssertEqual(requests.count, 12)
      XCTAssertTrue(requests.allSatisfy { $0.photoData == Data(priority.brandIDRaw.utf8) })
      await cache.warmDeferredThumbnails(loader: loader)
      XCTAssertEqual(requests.count, min(count * 12, 36))
      XCTAssertEqual(Set(requests.map(\.key)).count, requests.count)
      await cache.warmDeferredThumbnails(loader: loader)
      XCTAssertEqual(requests.count, min(count * 12, 36))
    }
  }

  func testObservedEditDiscardsDeferredWarmup() async throws {
    let container = try SippedStoreConfiguration.makeV8TestContainer()
    let first = Can(name: "First", brandIDRaw: BrandID.monsterEnergy.rawValue, photoData: Data([1]))
    let other = Can(name: "Other", brandIDRaw: BrandID.redBull.rawValue, photoData: Data([2]))
    container.mainContext.insert(first)
    container.mainContext.insert(other)
    try container.mainContext.save()
    let cache = BrandCollectionDerivedRecords()
    var reads = 0
    let loader: BrandCollectionDerivedRecords.ThumbnailLoader = { _ in reads += 1 }
    try await cache.prepareForLaunch(in: container.mainContext, preferences: preferences(),
      wishlistFeaturesEnabled: true, shelfEnabled: false, thumbnailLoader: loader)
    other.name = "Edited while covered"
    for _ in 0..<10 { await Task.yield() }
    await cache.warmDeferredThumbnails(loader: loader)
    XCTAssertEqual(reads, 1)
  }

  private func preferences() -> BrandPreferencesDocument {
    var document = BrandPreferencesDocument.legacySeedDocument()
    document.setEnabled(true, for: .redBull)
    return document
  }
}
