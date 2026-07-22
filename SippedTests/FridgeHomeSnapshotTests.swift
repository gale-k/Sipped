import XCTest
@testable import Sipped

final class FridgeHomeSnapshotTests: XCTestCase {
  func testLongCustomBrandNameIsPreservedAsFridgeIdentity() throws {
    let fullName = "Northern Lights Extra Sparkling Energy Company"
    let preferences = BrandPreferencesDocument(brands: [
      BrandPreference(
        brandIDRaw: "user:northern-lights",
        isEnabled: true,
        isVisibleInFridge: true,
        logicalOrder: 0,
        displayName: fullName
      )
    ])

    let snapshot = FridgeHomeSnapshot.make(
      preferences: preferences,
      layout: .defaultDocument(preferences: preferences),
      drinks: []
    )

    // The view uses this exact value as both its visible text and accessibility label; keeping it
    // lossless here prevents presentation code from falling back to the stable ID or a short name.
    XCTAssertEqual(try XCTUnwrap(snapshot.brands.first).displayName, fullName)
  }

  func testShowsOnlyEnabledVisibleBrandsInLogicalOrder() {
    let preferences = BrandPreferencesDocument(brands: [
      BrandPreference(brandIDRaw: BrandID.redBull.rawValue, isEnabled: true, isVisibleInFridge: true, logicalOrder: 0),
      BrandPreference(brandIDRaw: BrandID.monsterEnergy.rawValue, isEnabled: true, isVisibleInFridge: true, logicalOrder: 1),
      BrandPreference(brandIDRaw: "hidden-brand", isEnabled: true, isVisibleInFridge: false, logicalOrder: 2),
      BrandPreference(brandIDRaw: "disabled-brand", isEnabled: false, isVisibleInFridge: false, logicalOrder: 3),
    ])

    let snapshot = FridgeHomeSnapshot.make(
      preferences: preferences,
      layout: .defaultDocument(preferences: preferences),
      drinks: []
    )

    XCTAssertEqual(snapshot.brands.map(\.id), [.redBull, .monsterEnergy])
  }

  func testSummaryCountsOnlyMatchingBrandRecords() {
    let preferences = BrandPreferencesDocument(brands: [
      BrandPreference(brandIDRaw: BrandID.monsterEnergy.rawValue, isEnabled: true, isVisibleInFridge: true, logicalOrder: 0),
      BrandPreference(brandIDRaw: BrandID.redBull.rawValue, isEnabled: true, isVisibleInFridge: true, logicalOrder: 1),
    ])
    let drinks = [
      FridgeDrinkSnapshot(brandID: .monsterEnergy, status: .drank, rating: 0),
      FridgeDrinkSnapshot(brandID: .monsterEnergy, status: .drank, rating: 4),
      FridgeDrinkSnapshot(brandID: .monsterEnergy, status: .wishlist, rating: 0),
      FridgeDrinkSnapshot(brandID: .redBull, status: .bought, rating: 0),
    ]

    let snapshot = FridgeHomeSnapshot.make(
      preferences: preferences,
      layout: .defaultDocument(preferences: preferences),
      drinks: drinks
    )
    let monster = try! XCTUnwrap(snapshot.brands.first { $0.id == .monsterEnergy })
    let redBull = try! XCTUnwrap(snapshot.brands.first { $0.id == .redBull })

    XCTAssertEqual(monster.trackedCount, 3)
    XCTAssertEqual(monster.drankCount, 2)
    XCTAssertEqual(monster.wishlistCount, 1)
    XCTAssertEqual(monster.unratedCount, 1)
    XCTAssertEqual(redBull.trackedCount, 1)
    XCTAssertEqual(redBull.drankCount, 0)
    XCTAssertEqual(redBull.unratedCount, 0)
  }

  func testSummaryOrdersDecorativeStockByMostRecentAddedOrDrankActivity() throws {
    let brandID = BrandID(rawValue: "recent-stock")
    let preferences = BrandPreferencesDocument(brands: [
      BrandPreference(
        brandIDRaw: brandID.rawValue,
        isEnabled: true,
        isVisibleInFridge: true,
        logicalOrder: 0,
        displayName: "Recent Stock"
      )
    ])
    let oldest = Date(timeIntervalSinceReferenceDate: 100)
    let middle = Date(timeIntervalSinceReferenceDate: 200)
    let newest = Date(timeIntervalSinceReferenceDate: 300)
    let mostRecentlyDrank = Date(timeIntervalSinceReferenceDate: 400)
    let drinks = [
      FridgeDrinkSnapshot(
        brandID: brandID,
        status: .drank,
        rating: 4,
        dateAdded: oldest,
        dateDrank: mostRecentlyDrank
      ),
      FridgeDrinkSnapshot(
        brandID: brandID,
        status: .bought,
        rating: 0,
        isFavourite: true,
        dateAdded: middle
      ),
      FridgeDrinkSnapshot(
        brandID: brandID,
        status: .wishlist,
        rating: 0,
        isFavourite: true,
        dateAdded: newest
      ),
    ]

    let snapshot = FridgeHomeSnapshot.make(
      preferences: preferences,
      layout: .defaultDocument(preferences: preferences),
      drinks: drinks
    )

    // Drinking an older record is newer activity than merely adding either of the other records.
    XCTAssertEqual(
      try XCTUnwrap(snapshot.brands.first).recentStockItems,
      [
        FridgeDisplayStockItem(status: .drank, isFavourite: false),
        FridgeDisplayStockItem(status: .wishlist, isFavourite: true),
        FridgeDisplayStockItem(status: .bought, isFavourite: true),
      ]
    )
    XCTAssertEqual(
      try XCTUnwrap(snapshot.brands.first).recentDrankItems,
      [FridgeDisplayStockItem(status: .drank, isFavourite: false)]
    )
  }

  func testUnknownVisibleBrandUsesNeutralTextualFallback() {
    let preferences = BrandPreferencesDocument(brands: [
      BrandPreference(brandIDRaw: "future-brand", isEnabled: true, isVisibleInFridge: true, logicalOrder: 0),
    ])

    let snapshot = FridgeHomeSnapshot.make(
      preferences: preferences,
      layout: .defaultDocument(preferences: preferences),
      drinks: []
    )
    let brand = try! XCTUnwrap(snapshot.brands.first)

    XCTAssertEqual(brand.id, BrandID(rawValue: "future-brand"))
    XCTAssertEqual(brand.displayName, "Unknown brand")
    XCTAssertEqual(brand.monogram, "?")
    XCTAssertEqual(brand.canDesign, .classic)
    XCTAssertEqual(brand.canDesignSecondaryColour, .adaptiveMonochrome)
  }

  func testSummaryCarriesEachBrandsResolvedCanDesignIndependently() throws {
    let firstID = BrandID(rawValue: "first-brand")
    let secondID = BrandID(rawValue: "second-brand")
    let preferences = BrandPreferencesDocument(brands: [
      BrandPreference(
        brandIDRaw: firstID.rawValue,
        isEnabled: true,
        isVisibleInFridge: true,
        logicalOrder: 0,
        selectedCanDesignRawID: CanDesignPreset.stripe.rawValue,
        selectedCanDesignSecondaryColourRawID: CanDesignSecondaryColour.themeAccent.rawValue,
        displayName: "First Brand"
      ),
      BrandPreference(
        brandIDRaw: secondID.rawValue,
        isEnabled: true,
        isVisibleInFridge: true,
        logicalOrder: 1,
        selectedCanDesignRawID: CanDesignPreset.minimal.rawValue,
        selectedCanDesignSecondaryColourRawID:
          CanDesignSecondaryColour.adaptiveMonochrome.rawValue,
        displayName: "Second Brand"
      ),
    ])

    let snapshot = FridgeHomeSnapshot.make(
      preferences: preferences,
      layout: .defaultDocument(preferences: preferences),
      drinks: []
    )

    XCTAssertEqual(snapshot.brands.first { $0.id == firstID }?.canDesign, .stripe)
    XCTAssertEqual(snapshot.brands.first { $0.id == secondID }?.canDesign, .minimal)
    XCTAssertEqual(
      snapshot.brands.first { $0.id == firstID }?.canDesignSecondaryColour,
      .themeAccent
    )
    XCTAssertEqual(
      snapshot.brands.first { $0.id == secondID }?.canDesignSecondaryColour,
      .adaptiveMonochrome
    )
  }

  func testNoVisibleBrandsProducesEmptySnapshotWithoutMutatingPreferences() {
    let preferences = BrandPreferencesDocument(brands: [
      BrandPreference(brandIDRaw: BrandID.monsterEnergy.rawValue, isEnabled: true, isVisibleInFridge: false, logicalOrder: 0),
      BrandPreference(brandIDRaw: BrandID.redBull.rawValue, isEnabled: false, isVisibleInFridge: false, logicalOrder: 1),
    ])

    let snapshot = FridgeHomeSnapshot.make(
      preferences: preferences,
      layout: .defaultDocument(preferences: preferences),
      drinks: []
    )

    XCTAssertTrue(snapshot.brands.isEmpty)
    XCTAssertTrue(preferences.preference(for: .monsterEnergy)?.isEnabled == true)
    XCTAssertFalse(preferences.preference(for: .monsterEnergy)?.isVisibleInFridge == true)
  }

  func testThousandRecordFixtureKeepsCountsBrandIsolated() throws {
    let preferences = BrandPreferencesDocument(brands: [
      BrandPreference(brandIDRaw: BrandID.monsterEnergy.rawValue, isEnabled: true, isVisibleInFridge: true, logicalOrder: 0),
      BrandPreference(brandIDRaw: BrandID.redBull.rawValue, isEnabled: true, isVisibleInFridge: true, logicalOrder: 1),
    ])
    // Alternating stable brand identity proves the Home aggregation remains one linear pass and
    // never guesses a brand from a name, even at the release fixture's 1,000-record size.
    let drinks = (0..<1_000).map { index in
      FridgeDrinkSnapshot(
        brandID: index.isMultiple(of: 2) ? .monsterEnergy : .redBull,
        status: index.isMultiple(of: 3) ? .wishlist : .drank,
        rating: index.isMultiple(of: 5) ? 0 : 4
      )
    }

    let layout = FridgeLayoutDocument.defaultDocument(preferences: preferences)
    var samples: [TimeInterval] = []
    var snapshot: FridgeHomeSnapshot?
    // Rebuild from the same immutable 1,000-record fixture so this measures Home aggregation,
    // not fixture allocation. UI rendering remains covered by the simulator journey tests.
    for _ in 0..<20 {
      let start = CFAbsoluteTimeGetCurrent()
      snapshot = FridgeHomeSnapshot.make(
        preferences: preferences,
        layout: layout,
        drinks: drinks
      )
      samples.append(CFAbsoluteTimeGetCurrent() - start)
    }
    let resolvedSnapshot = try XCTUnwrap(snapshot)
    let p95 = samples.sorted()[18]
    print("PERF FridgeHome 1,000-record aggregation p95=\(p95)s")
    XCTAssertLessThan(p95, 0.100, "Fridge aggregation p95 exceeded the 100 ms hitch gate")

    XCTAssertEqual(resolvedSnapshot.brands.first { $0.id == .monsterEnergy }?.trackedCount, 500)
    XCTAssertEqual(resolvedSnapshot.brands.first { $0.id == .redBull }?.trackedCount, 500)
    XCTAssertEqual(resolvedSnapshot.brands.reduce(0) { $0 + $1.trackedCount }, 1_000)
  }
}
