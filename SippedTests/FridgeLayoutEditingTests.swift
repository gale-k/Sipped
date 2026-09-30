import XCTest

@testable import Sipped

final class FridgeLayoutEditingTests: XCTestCase {
  private let editor = FridgeLayoutEditor()

  func testNormalisationDeterministicallyRepairsCollisionsAndExtremePositions() {
    let preferences = makePreferences([
      ("alpha", true),
      ("bravo", true),
      ("charlie", true),
      ("delta", true),
      ("hidden", false),
    ])
    let hidden = FridgePlacement(brandIDRaw: "hidden", shelf: 7, slot: 1, span: 2)
    let orphan = FridgePlacement(brandIDRaw: "future-orphan", shelf: 8, slot: 0)
    let malformed = FridgeLayoutDocument(placements: [
      // Two brands collide while an imported extreme coordinate remains structurally valid.
      FridgePlacement(brandIDRaw: "alpha", shelf: Int.max, slot: Int.max),
      FridgePlacement(brandIDRaw: "bravo", shelf: 0, slot: 0),
      FridgePlacement(brandIDRaw: "charlie", shelf: 0, slot: 0, span: 2),
      hidden,
      orphan,
    ])

    XCTAssertEqual(
      editor.orderedVisibleBrandIDs(preferences: preferences, layout: malformed).map(\.rawValue),
      ["bravo", "charlie", "alpha", "delta"]
    )

    let normalised = editor.normalised(preferences: preferences, layout: malformed)
    XCTAssertEqual(
      visiblePlacements(in: normalised, preferences: preferences),
      [
        FridgePlacement(brandIDRaw: "bravo", shelf: 0, slot: 0),
        FridgePlacement(brandIDRaw: "charlie", shelf: 0, slot: 1, span: 2),
        FridgePlacement(brandIDRaw: "alpha", shelf: 1, slot: 0),
        FridgePlacement(brandIDRaw: "delta", shelf: 1, slot: 1),
      ]
    )
    XCTAssertTrue(normalised.placements.contains(hidden))
    XCTAssertTrue(normalised.placements.contains(orphan))
    // Repeating repair must be byte-semantic stable rather than reshuffling equal coordinates.
    XCTAssertEqual(editor.normalised(preferences: preferences, layout: normalised), normalised)
  }

  func testDirectionalMovesUseTheCanonicalTwoColumnOrder() {
    let preferences = makePreferences([
      ("alpha", true), ("bravo", true), ("charlie", true), ("delta", true),
    ])
    let layout = FridgeLayoutDocument.defaultDocument(preferences: preferences)

    XCTAssertEqual(
      orderedRawIDs(
        editor.moving(
          BrandID(rawValue: "delta"),
          direction: .left,
          preferences: preferences,
          layout: layout
        ), preferences: preferences),
      ["alpha", "bravo", "delta", "charlie"]
    )
    XCTAssertEqual(
      orderedRawIDs(
        editor.moving(
          BrandID(rawValue: "alpha"),
          direction: .right,
          preferences: preferences,
          layout: layout
        ), preferences: preferences),
      ["bravo", "alpha", "charlie", "delta"]
    )
    XCTAssertEqual(
      orderedRawIDs(
        editor.moving(
          BrandID(rawValue: "alpha"),
          direction: .down,
          preferences: preferences,
          layout: layout
        ), preferences: preferences),
      ["bravo", "charlie", "alpha", "delta"]
    )
    XCTAssertEqual(
      orderedRawIDs(
        editor.moving(
          BrandID(rawValue: "delta"),
          direction: .up,
          preferences: preferences,
          layout: layout
        ), preferences: preferences),
      ["alpha", "delta", "bravo", "charlie"]
    )
  }

  func testSingleColumnStylesMoveOneBrandAtATime() {
    let preferences = makePreferences([
      ("alpha", true), ("bravo", true), ("charlie", true), ("delta", true),
    ])
    let layout = FridgeLayoutDocument.defaultDocument(preferences: preferences)

    let movedUp = editor.moving(
      BrandID(rawValue: "charlie"),
      direction: .up,
      preferences: preferences,
      layout: layout,
      logicalColumns: 1
    )
    XCTAssertEqual(
      orderedRawIDs(movedUp, preferences: preferences),
      ["alpha", "charlie", "bravo", "delta"]
    )

    let movedDown = editor.moving(
      BrandID(rawValue: "bravo"),
      direction: .down,
      preferences: preferences,
      layout: layout,
      logicalColumns: 1
    )
    XCTAssertEqual(
      orderedRawIDs(movedDown, preferences: preferences),
      ["alpha", "charlie", "bravo", "delta"]
    )
  }

  func testDirectionalMovesDoNotClampAcrossTwoBrandGridEdges() {
    let preferences = makePreferences([("alpha", true), ("bravo", true)])
    let layout = FridgeLayoutDocument.defaultDocument(preferences: preferences)

    XCTAssertEqual(
      editor.moving(
        BrandID(rawValue: "alpha"),
        direction: .down,
        preferences: preferences,
        layout: layout
      ),
      layout
    )
    XCTAssertEqual(
      editor.moving(
        BrandID(rawValue: "bravo"),
        direction: .up,
        preferences: preferences,
        layout: layout
      ),
      layout
    )
    XCTAssertEqual(
      editor.moving(
        BrandID(rawValue: "alpha"),
        direction: .left,
        preferences: preferences,
        layout: layout
      ),
      layout
    )
    XCTAssertEqual(
      editor.moving(
        BrandID(rawValue: "bravo"),
        direction: .right,
        preferences: preferences,
        layout: layout
      ),
      layout
    )
  }

  func testMalformedDuplicatePlacementUsesFirstCoordinateWithoutTrapping() {
    let preferences = makePreferences([("alpha", true), ("bravo", true)])
    let malformed = FridgeLayoutDocument(placements: [
      FridgePlacement(brandIDRaw: "alpha", shelf: 0, slot: 1),
      // The persisted validator rejects this duplicate, while recovery-facing pure resolution
      // remains deterministic and safe if it receives the malformed value directly.
      FridgePlacement(brandIDRaw: "alpha", shelf: 99, slot: 99),
      FridgePlacement(brandIDRaw: "bravo", shelf: 0, slot: 0),
    ])

    XCTAssertEqual(
      editor.orderedVisibleBrandIDs(preferences: preferences, layout: malformed).map(\.rawValue),
      ["bravo", "alpha"]
    )
    XCTAssertNoThrow(editor.normalised(preferences: preferences, layout: malformed))
  }

  func testDropOnTargetUsesStableBrandIdentityInBothDirections() {
    let preferences = makePreferences([
      ("alpha", true), ("bravo", true), ("charlie", true), ("delta", true),
    ])
    let layout = FridgeLayoutDocument.defaultDocument(preferences: preferences)

    let movedEarlier = editor.moving(
      BrandID(rawValue: "delta"),
      to: BrandID(rawValue: "bravo"),
      preferences: preferences,
      layout: layout
    )
    XCTAssertEqual(
      orderedRawIDs(movedEarlier, preferences: preferences),
      ["alpha", "delta", "bravo", "charlie"]
    )

    let movedLater = editor.moving(
      BrandID(rawValue: "bravo"),
      to: BrandID(rawValue: "delta"),
      preferences: preferences,
      layout: layout
    )
    XCTAssertEqual(
      orderedRawIDs(movedLater, preferences: preferences),
      ["alpha", "charlie", "delta", "bravo"]
    )

    let adjacentForward = editor.moving(
      BrandID(rawValue: "alpha"),
      to: BrandID(rawValue: "bravo"),
      preferences: preferences,
      layout: layout
    )
    XCTAssertEqual(
      orderedRawIDs(adjacentForward, preferences: preferences),
      ["bravo", "alpha", "charlie", "delta"]
    )

    let movedToEnd = editor.moving(
      BrandID(rawValue: "alpha"),
      to: BrandID(rawValue: "delta"),
      preferences: preferences,
      layout: layout
    )
    XCTAssertEqual(
      orderedRawIDs(movedToEnd, preferences: preferences),
      ["bravo", "charlie", "delta", "alpha"]
    )
  }

  func testNativeDragOffsetsMoveToBothEndsWithoutChangingDormantPlacementsOrSpans() throws {
    let preferences = makePreferences([
      ("alpha", true), ("bravo", true), ("charlie", true), ("hidden", false),
    ])
    let hidden = FridgePlacement(brandIDRaw: "hidden", shelf: 8, slot: 1, span: 2)
    let unknown = FridgePlacement(brandIDRaw: "future-brand", shelf: 12, slot: 0)
    let layout = FridgeLayoutDocument(placements: [
      FridgePlacement(brandIDRaw: "alpha", shelf: 0, slot: 0, span: 2),
      FridgePlacement(brandIDRaw: "bravo", shelf: 0, slot: 1),
      FridgePlacement(brandIDRaw: "charlie", shelf: 1, slot: 0),
      hidden, unknown,
    ])

    // Moving to the end must adjust the native pre-removal insertion index.
    let movedDown = editor.moving(
      fromOffsets: IndexSet(integer: 0), toOffset: 3,
      preferences: preferences, layout: layout
    )
    XCTAssertEqual(orderedRawIDs(movedDown, preferences: preferences), ["bravo", "charlie", "alpha"])
    XCTAssertTrue(movedDown.placements.contains(hidden))
    XCTAssertTrue(movedDown.placements.contains(unknown))
    XCTAssertEqual(movedDown.placements.first { $0.brandIDRaw == "alpha" }?.span, 2)

    let movedUp = editor.moving(
      fromOffsets: IndexSet(integer: 2), toOffset: 0,
      preferences: preferences, layout: movedDown
    )
    let restored = try JSONDecoder().decode(
      FridgeLayoutDocument.self, from: JSONEncoder().encode(movedUp)
    )
    // Retained dormant records can precede the visible records after normalisation; compare
    // placement contents rather than treating array storage order as rendered fridge order.
    XCTAssertEqual(
      restored.placements.sorted { $0.brandIDRaw < $1.brandIDRaw },
      layout.placements.sorted { $0.brandIDRaw < $1.brandIDRaw }
    )
  }

  func testNativeDragSupportsMultipleSourcesAndRejectsInvalidOffsets() {
    let preferences = makePreferences([
      ("alpha", true), ("bravo", true), ("charlie", true), ("delta", true),
    ])
    let layout = FridgeLayoutDocument.defaultDocument(preferences: preferences)
    let moved = editor.moving(
      fromOffsets: IndexSet([0, 2]), toOffset: 4,
      preferences: preferences, layout: layout
    )
    XCTAssertEqual(orderedRawIDs(moved, preferences: preferences), ["bravo", "delta", "alpha", "charlie"])
    for (source, destination) in [(IndexSet(), 0), (IndexSet(integer: 9), 0), (IndexSet(integer: 0), 5)] {
      XCTAssertEqual(
        editor.moving(fromOffsets: source, toOffset: destination, preferences: preferences, layout: layout),
        layout
      )
    }
  }

  func testHideShowAndDefaultRestorePreserveDormantAndUnknownPlacements() throws {
    let preferences = makePreferences([
      ("alpha", true),
      ("bravo", true),
      ("hidden", false),
    ])
    let hidden = FridgePlacement(brandIDRaw: "hidden", shelf: 6, slot: 1, span: 2)
    let unknown = FridgePlacement(brandIDRaw: "unknown-placement", shelf: 9, slot: 0)
    let layout = FridgeLayoutDocument(placements: [
      FridgePlacement(brandIDRaw: "bravo", shelf: 0, slot: 0),
      FridgePlacement(brandIDRaw: "alpha", shelf: 0, slot: 1),
      hidden,
      unknown,
    ])

    let hiddenAlpha = editor.hiding(
      BrandID(rawValue: "alpha"),
      preferences: preferences,
      layout: layout
    )
    XCTAssertFalse(
      try XCTUnwrap(hiddenAlpha.preferences.preference(for: BrandID(rawValue: "alpha")))
        .isVisibleInFridge
    )
    XCTAssertEqual(hiddenAlpha.layout, layout)

    let shown = editor.showing(
      BrandID(rawValue: "hidden"),
      preferences: preferences,
      layout: layout
    )
    XCTAssertTrue(
      try XCTUnwrap(shown.preferences.preference(for: BrandID(rawValue: "hidden")))
        .isVisibleInFridge
    )
    XCTAssertTrue(shown.layout.placements.contains(unknown))
    XCTAssertEqual(
      orderedRawIDs(shown.layout, preferences: shown.preferences),
      ["bravo", "alpha", "hidden"]
    )

    let restored = editor.restoringDefault(preferences: preferences, layout: layout)
    XCTAssertEqual(orderedRawIDs(restored, preferences: preferences), ["alpha", "bravo"])
    XCTAssertTrue(restored.placements.contains(hidden))
    XCTAssertTrue(restored.placements.contains(unknown))
  }

  func testShowingDisabledBrandIsACompleteNoOp() {
    let preferences = makePreferences([("disabled", false)], enabled: false)
    let layout = FridgeLayoutDocument(placements: [
      FridgePlacement(brandIDRaw: "future-orphan", shelf: 3, slot: 0)
    ])

    let result = editor.showing(
      BrandID(rawValue: "disabled"),
      preferences: preferences,
      layout: layout
    )

    XCTAssertEqual(result.preferences, preferences)
    XCTAssertEqual(result.layout, layout)
  }

  private func makePreferences(
    _ values: [(rawID: String, visible: Bool)],
    enabled: Bool = true
  ) -> BrandPreferencesDocument {
    BrandPreferencesDocument(
      brands: values.enumerated().map { index, value in
        BrandPreference(
          brandIDRaw: value.rawID,
          isEnabled: enabled,
          isVisibleInFridge: value.visible,
          logicalOrder: index
        )
      }
    )
  }

  private func orderedRawIDs(
    _ layout: FridgeLayoutDocument,
    preferences: BrandPreferencesDocument
  ) -> [String] {
    editor.orderedVisibleBrandIDs(preferences: preferences, layout: layout).map(\.rawValue)
  }

  private func visiblePlacements(
    in layout: FridgeLayoutDocument,
    preferences: BrandPreferencesDocument
  ) -> [FridgePlacement] {
    let visible = Set(
      preferences.brands
        .filter { $0.isEnabled && $0.isVisibleInFridge }
        .map(\.brandIDRaw)
    )
    return layout.placements.filter { visible.contains($0.brandIDRaw) }
  }
}
