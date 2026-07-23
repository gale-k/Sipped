import XCTest

@testable import Sipped

final class FridgeHomeStyleTests: XCTestCase {
  func testStyleUsesStableRawValuesAndLegacyFallback() {
    XCTAssertEqual(FridgeHomeStyle.storageKey, "fridgeHomeStyle")
    XCTAssertEqual(FridgeHomeStyle.legacy.rawValue, "legacy")
    XCTAssertEqual(FridgeHomeStyle.display.rawValue, "display")
    XCTAssertEqual(FridgeHomeStyle.allBrands.rawValue, "all-brands")
    XCTAssertEqual(FridgeHomeStyle.resolve("display"), .display)
    XCTAssertEqual(FridgeHomeStyle.resolve("all-brands"), .allBrands)
    XCTAssertEqual(FridgeHomeStyle.resolve("future-fridge"), .legacy)
    XCTAssertEqual(FridgeHomeStyle.resolve(nil), .legacy)
    XCTAssertEqual(
      FridgeHomeStyle.allCases.map(\.title),
      ["Legacy", "Stylised Brands", "Mini Fridge"]
    )
  }

  func testPresentationUsesExistingStorageContractAndSafeFallback() {
    // Moving the control into Settings must not migrate or replace any saved List/Fridge choice.
    XCTAssertEqual(FridgeHomePresentation.storageKey, "fridgeHomePresentation")
    XCTAssertEqual(FridgeHomePresentation.fridge.rawValue, "fridge")
    XCTAssertEqual(FridgeHomePresentation.list.rawValue, "list")
    XCTAssertEqual(FridgeHomePresentation.allCases.map(\.title), ["Fridge", "List"])
    XCTAssertEqual(FridgeHomePresentation.resolve("list"), .list)
    XCTAssertEqual(FridgeHomePresentation.resolve("future-presentation"), .fridge)
    XCTAssertEqual(FridgeHomePresentation.resolve(nil), .fridge)
  }

  func testLayoutEditingModeFollowsTheEffectivePresentationAndStyle() {
    XCTAssertEqual(
      FridgeLayoutEditingMode.resolve(presentationRaw: "fridge", styleRaw: "legacy"),
      .legacy
    )
    XCTAssertEqual(
      FridgeLayoutEditingMode.resolve(presentationRaw: "fridge", styleRaw: "display"),
      .byBrand
    )
    XCTAssertEqual(
      FridgeLayoutEditingMode.resolve(presentationRaw: "fridge", styleRaw: "all-brands"),
      .allBrands
    )
    XCTAssertEqual(
      FridgeLayoutEditingMode.resolve(presentationRaw: "list", styleRaw: "all-brands"),
      .list
    )

    // List overrides the preserved visual style, while only Legacy retains two-dimensional moves.
    XCTAssertEqual(FridgeLayoutEditingMode.legacy.logicalMoveColumns, 2)
    XCTAssertEqual(FridgeLayoutEditingMode.byBrand.logicalMoveColumns, 1)
    XCTAssertEqual(FridgeLayoutEditingMode.allBrands.logicalMoveColumns, 1)
    XCTAssertEqual(FridgeLayoutEditingMode.list.logicalMoveColumns, 1)
    XCTAssertEqual(FridgeLayoutEditingMode.list.settingsActionTitle, "Customise List Order")
    XCTAssertEqual(
      FridgeLayoutEditingMode.byBrand.settingsActionTitle,
      "Customise Stylised Brands Layout"
    )
    XCTAssertEqual(
      FridgeLayoutEditingMode.allBrands.settingsActionTitle,
      "Customise Mini Fridge Layout"
    )
  }

  func testAllBrandsStockKeepsRecentDrankFavouriteMetadata() {
    let lightlyDrank = FridgeAllBrandsStockPlan.make(
      recentDrankItems: [FridgeDisplayStockItem(status: .drank, isFavourite: true)],
      drankCount: 1
    )
    let oftenDrank = FridgeAllBrandsStockPlan.make(
      recentDrankItems: Array(
        repeating: FridgeDisplayStockItem(status: .drank, isFavourite: false),
        count: 4
      ),
      drankCount: 4
    )

    XCTAssertEqual(lightlyDrank.filledCount, 1)
    XCTAssertEqual(lightlyDrank.slots.filter { $0.state == .drank }.count, 1)
    XCTAssertEqual(lightlyDrank.slots.filter { $0.state == .empty }.count, 5)
    XCTAssertEqual(lightlyDrank.slots.first?.badgeSystemImage, "heart.fill")
    XCTAssertEqual(oftenDrank.filledCount, 4)
    XCTAssertEqual(oftenDrank.slots.filter { $0.state == .drank }.count, 4)
    XCTAssertEqual(oftenDrank.slots.filter { $0.state == .empty }.count, 2)
  }

  func testAllBrandsStockCapsLargeHistoriesAndReportsExactOverflow() {
    let plan = FridgeAllBrandsStockPlan.make(
      recentDrankItems: Array(
        repeating: FridgeDisplayStockItem(status: .drank, isFavourite: false),
        count: FridgeAllBrandsStockPlan.slotsPerBrand
      ),
      drankCount: 1_000
    )

    XCTAssertEqual(plan.slots.count, FridgeAllBrandsStockPlan.slotsPerBrand)
    XCTAssertEqual(plan.filledCount, FridgeAllBrandsStockPlan.slotsPerBrand)
    XCTAssertEqual(plan.overflowCount, 1_000 - FridgeAllBrandsStockPlan.slotsPerBrand)
    XCTAssertTrue(plan.slots.allSatisfy { $0.state == .drank })
  }

  func testAllBrandsStockClampsMalformedNegativeCountToEmpty() {
    let plan = FridgeAllBrandsStockPlan.make(
      recentDrankItems: [FridgeDisplayStockItem(status: .drank, isFavourite: true)],
      drankCount: -8
    )

    XCTAssertEqual(plan.drankCount, 0)
    XCTAssertEqual(plan.filledCount, 0)
    XCTAssertEqual(plan.overflowCount, 0)
    XCTAssertTrue(plan.slots.allSatisfy { $0.state == .empty })
  }

  func testCanSilhouettePrefersSavedChoiceThenUsesBrandFallback() {
    XCTAssertEqual(
      FridgeCanSilhouette.resolve(preferredRaw: "slim-can", fallbackRaw: "standard-can"),
      .slim
    )
    XCTAssertEqual(
      FridgeCanSilhouette.resolve(preferredRaw: nil, fallbackRaw: "slim-can"),
      .slim
    )
    XCTAssertEqual(
      FridgeCanSilhouette.resolve(preferredRaw: "future-shape", fallbackRaw: "slim-can"),
      .slim
    )
  }

  func testEmptyCollectionKeepsThreeIntentionalEmptyShelves() {
    let plan = FridgeDisplayStockPlan.make(recentItems: [])

    XCTAssertEqual(plan.shelves.count, 3)
    XCTAssertTrue(plan.shelves.allSatisfy { $0.count == 6 })
    XCTAssertTrue(plan.shelves.flatMap { $0 }.allSatisfy { $0.state == .empty })
    XCTAssertEqual(Set(plan.shelves.flatMap { $0 }.map(\.id)).count, 18)
  }

  func testPartialCollectionKeepsRecentOrderAndEmptyShelfSpaces() {
    let recentItems: [FridgeDisplayStockItem] = [
      FridgeDisplayStockItem(status: .wishlist, isFavourite: true),
      FridgeDisplayStockItem(status: .bought, isFavourite: false),
      FridgeDisplayStockItem(status: .drank, isFavourite: false),
      FridgeDisplayStockItem(status: .bought, isFavourite: true),
      FridgeDisplayStockItem(status: .drank, isFavourite: false),
    ]
    let plan = FridgeDisplayStockPlan.make(recentItems: recentItems)
    let slots = plan.shelves.flatMap { $0 }
    let states = slots.map(\.state)

    XCTAssertEqual(plan.filledCount, 5)
    // The model fills row-major, so the exact newest-first sequence starts at the top-left slot.
    XCTAssertEqual(Array(states.prefix(recentItems.count)), [
      .wishlist, .bought, .drank, .bought, .drank,
    ])
    XCTAssertEqual(Array(slots.prefix(recentItems.count)).map(\.isFavourite), [
      true, false, false, true, false,
    ])
    XCTAssertEqual(states.filter { $0 == .drank }.count, 2)
    XCTAssertEqual(states.filter { $0 == .bought }.count, 2)
    XCTAssertEqual(states.filter { $0 == .wishlist }.count, 1)
    XCTAssertEqual(states.filter { $0 == .empty }.count, 13)
  }

  func testLargeCollectionCapsRenderedCansAndReportsOverflow() {
    let plan = FridgeDisplayStockPlan.make(
      recentItems: Array(
        repeating: FridgeDisplayStockItem(status: .drank, isFavourite: false),
        count: 1_000
      )
    )

    XCTAssertEqual(plan.shelves.flatMap { $0 }.count, FridgeDisplayStockPlan.capacity)
    XCTAssertEqual(plan.filledCount, FridgeDisplayStockPlan.capacity)
    XCTAssertEqual(plan.overflowCount, 1_000 - FridgeDisplayStockPlan.capacity)
    XCTAssertFalse(plan.shelves.flatMap { $0 }.contains { $0.state == .empty })
  }

  func testFavouriteHeartOverridesStatusBadgeWithoutChangingState() {
    let favouriteWishlist = FridgeDisplayStockSlot(
      shelf: 0,
      position: 0,
      state: .wishlist,
      isFavourite: true
    )
    let regularWishlist = FridgeDisplayStockSlot(shelf: 0, position: 1, state: .wishlist)
    let empty = FridgeDisplayStockSlot(shelf: 0, position: 2, state: .empty)

    XCTAssertEqual(favouriteWishlist.state, .wishlist)
    XCTAssertEqual(favouriteWishlist.badgeSystemImage, "heart.fill")
    XCTAssertEqual(regularWishlist.badgeSystemImage, "star.fill")
    XCTAssertNil(empty.badgeSystemImage)
  }

  func testSnapshotCarriesValidatedBrandColourAndShelfChoice() throws {
    let preferences = BrandPreferencesDocument(brands: [
      BrandPreference(
        brandIDRaw: "user:styled",
        isEnabled: true,
        isVisibleInFridge: true,
        logicalOrder: 0,
        displayName: "Styled",
        colourHex: "7a5cfa",
        defaultShelfStyleRaw: "slim-can"
      )
    ])
    let snapshot = FridgeHomeSnapshot.make(
      preferences: preferences,
      layout: .defaultDocument(preferences: preferences),
      drinks: []
    )
    let summary = try XCTUnwrap(snapshot.brands.first)

    XCTAssertEqual(summary.configuredFridgeColourHex, "#7A5CFA")
    XCTAssertEqual(summary.canSilhouette, .slim)
  }

  func testSnapshotLeavesInvalidOrMissingBrandColourForThemeFallback() throws {
    let preferences = BrandPreferencesDocument(brands: [
      BrandPreference(
        brandIDRaw: "user:theme-fallback",
        isEnabled: true,
        isVisibleInFridge: true,
        logicalOrder: 0,
        displayName: "Theme Fallback",
        colourHex: "not-a-colour"
      )
    ])
    let snapshot = FridgeHomeSnapshot.make(
      preferences: preferences,
      layout: .defaultDocument(preferences: preferences),
      drinks: []
    )

    XCTAssertNil(try XCTUnwrap(snapshot.brands.first).configuredFridgeColourHex)
  }
}
