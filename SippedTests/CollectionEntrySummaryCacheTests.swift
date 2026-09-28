import SwiftData
import XCTest
@testable import Sipped

@MainActor
final class CollectionEntrySummaryCacheTests: XCTestCase {
  func testFridgeReusesNavigationOnlyUpdatesAndRefreshesUnsavedCounts() throws {
    let container = try SippedStoreConfiguration.makeV8TestContainer()
    let can = Can(name: "Original", brandIDRaw: BrandID.monsterEnergy.rawValue)
    container.mainContext.insert(can)
    can.status = .bought
    let cache = FridgeHomeSnapshotCache()
    var preferences = BrandPreferencesDocument.legacySeedDocument()
    let layout = FridgeLayoutDocument.defaultDocument(preferences: preferences)
    let first = cache.snapshot(cans: [can], preferences: preferences, layout: layout)
    for _ in 0..<20 {
      XCTAssertEqual(cache.snapshot(cans: [can], preferences: preferences, layout: layout), first)
    }
    preferences.lastOpenedBrandIDRaw = BrandID.monsterEnergy.rawValue
    XCTAssertEqual(cache.snapshot(cans: [can], preferences: preferences, layout: layout), first)
    XCTAssertEqual(cache.captureCount, 1)
    can.status = .drank
    let edited = cache.snapshot(cans: [can], preferences: preferences, layout: layout)
    XCTAssertEqual(edited.brands.first?.drankCount, 1)
    XCTAssertEqual(cache.captureCount, 2)
    XCTAssertEqual(cache.snapshot(cans: [], preferences: preferences, layout: layout)
      .brands.first?.trackedCount, 0)
    preferences.setEnabled(false, for: .monsterEnergy)
    XCTAssertTrue(cache.snapshot(cans: [can], preferences: preferences, layout: layout).brands.isEmpty)
  }

  func testExpeditionReusesMatchingAndRefreshesStatusItemsAndMembership() throws {
    let container = try SippedStoreConfiguration.makeV8TestContainer()
    let can = Can(name: "Original", brandIDRaw: BrandID.monsterEnergy.rawValue)
    can.status = .bought
    let pack = ExpeditionPack(packID: "fixture", brandIDRaw: BrandID.monsterEnergy.rawValue,
      packType: .custom, title: "Fixture", countryOrRegion: nil, lastUpdated: .now,
      sourceNotes: "", items: [ExpeditionItem(itemID: "original", globalDrinkKey: "fixture:original",
        brandIDRaw: BrandID.monsterEnergy.rawValue, canonicalName: "Original", brand: "Monster",
        aliases: [], availability: "Current", rarity: "Common", priority: 5,
        bestStores: [], itemNotes: "", originalOrder: 0)])
    container.mainContext.insert(can)
    container.mainContext.insert(pack)
    let cache = CollectionExpeditionSummaryCache()
    XCTAssertEqual(cache.summary(pack: pack, cans: [can], associations: []).found, 1)
    for _ in 0..<20 { _ = cache.summary(pack: pack, cans: [can], associations: []) }
    XCTAssertEqual(cache.captureCount, 1)
    can.status = .wishlist
    XCTAssertEqual(cache.summary(pack: pack, cans: [can], associations: []).wishlisted, 1)
    pack.items[0].canonicalName = "Unmatched"
    XCTAssertEqual(cache.summary(pack: pack, cans: [can], associations: []).missing, 1)
    let association = GlobalDrinkAssociation(globalDrinkKey: "fixture:original",
      brandIDRaw: BrandID.monsterEnergy.rawValue, lastKnownDrinkName: can.name,
      source: .manual, requiresResolution: false, targetCan: can)
    container.mainContext.insert(association)
    XCTAssertEqual(cache.summary(pack: pack, cans: [can], associations: [association]).wishlisted, 1)
    association.requiresResolution = true
    XCTAssertEqual(cache.summary(pack: pack, cans: [can], associations: [association]).missing, 1)
    pack.items[0].canonicalName = "Original"
    XCTAssertEqual(cache.summary(pack: pack, cans: [], associations: []).missing, 1)
    pack.items = []
    XCTAssertEqual(cache.summary(pack: pack, cans: [can], associations: []).total, 0)
  }
}
