import XCTest

@testable import Sipped

final class SippedCanEditConflictTests: XCTestCase {
  func testLocalizedPriceDraftPreservesPrecisionAndParsesExplicitCommaDecimals() {
    for identifier in ["de_DE", "fr_FR"] {
      // The displayed amount is rounded, but an unchanged field does not stage a price edit.
      var draft = CanFormPriceDraft(savedValue: 2.4917, locale: Locale(identifier: identifier))
      XCTAssertEqual(draft.text, "2,49", identifier)
      XCTAssertEqual(draft.value, 2.4917, identifier)
      XCTAssertFalse(draft.isInvalid, identifier)

      draft.text = "3,75"
      XCTAssertEqual(draft.value, 3.75, identifier)
      XCTAssertFalse(draft.isInvalid, identifier)

      draft.text = "-3,75"
      XCTAssertTrue(draft.isInvalid, identifier)
      draft.text = "3,75oops"
      XCTAssertNil(draft.value, identifier)
      XCTAssertTrue(draft.isInvalid, identifier)
      draft.text = "3.75"
      XCTAssertNil(draft.value, identifier)
      XCTAssertTrue(draft.isInvalid, identifier)
      draft.text = ""
      XCTAssertNil(draft.value, identifier)
      XCTAssertFalse(draft.isInvalid, identifier)
    }
  }

  @MainActor
  func testDelayedRemoteImportCreatesNotesOnlyPatchThatPreservesServerName() throws {
    let base = makeValues(name: "Absolutely Zero", notes: "")
    var iphoneDraft = base
    iphoneDraft.notes = "iCloud non-overlap test"
    let session = SippedCanEditSession(
      syncID: UUID(),
      baseRevision: 4,
      baseValues: base
    )

    // The iPhone has not imported the Mac rename yet, so its current snapshot is still the base.
    let evaluation = session.evaluate(
      currentRevision: 4,
      currentValues: base,
      draftValues: iphoneDraft
    )
    guard case .ready(let merge) = evaluation else {
      return XCTFail("Expected a merge result")
    }
    let patch = SippedCanEditPatch(
      baseValues: base,
      draftValues: iphoneDraft,
      resolvedValues: merge.valuesKeepingMine,
      currentValues: merge.remoteValues
    )

    XCTAssertEqual(patch.fields, [.notes])

    // Applying the exported field patch to the newer server representation models CloudKit's
    // delayed-import case: the Mac name must survive while the iPhone note is added.
    let serverCan = Can(
      name: "Absolutely Zero [Mac sync test]",
      updatedAt: Date(timeIntervalSince1970: 1_700_000_010),
      revision: 5,
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      notes: ""
    )
    patch.apply(to: serverCan, tagsBySyncID: [:])
    serverCan.recordMutation(at: Date(timeIntervalSince1970: 1_700_000_020))

    XCTAssertEqual(serverCan.name, "Absolutely Zero [Mac sync test]")
    XCTAssertEqual(serverCan.notes, "iCloud non-overlap test")
    XCTAssertEqual(serverCan.revision, 6)
    XCTAssertEqual(serverCan.updatedAt, Date(timeIntervalSince1970: 1_700_000_020))
  }

  @MainActor
  func testOneFieldPatchMutatesOnlyNotesAndMutationMetadata() {
    let can = Can(
      name: "Original",
      updatedAt: Date(timeIntervalSince1970: 1_700_000_000),
      revision: 9,
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      notes: "Before",
      story: "Preserve this story",
      isFavourite: true
    )
    let base = SippedCanEditValues(can: can)
    var draft = base
    draft.notes = "After"
    let patch = SippedCanEditPatch(
      baseValues: base,
      draftValues: draft,
      resolvedValues: draft,
      currentValues: base
    )
    let mutationDate = Date(timeIntervalSince1970: 1_700_000_030)

    patch.apply(to: can, tagsBySyncID: [:])
    can.recordMutation(at: mutationDate)

    let after = SippedCanEditValues(can: can)
    XCTAssertEqual(after.changedFields(comparedTo: base), [.notes])
    XCTAssertEqual(can.revision, 10)
    XCTAssertEqual(can.updatedAt, mutationDate)
    XCTAssertEqual(can.story, "Preserve this story")
    XCTAssertTrue(can.isFavourite)
  }

  @MainActor
  func testTextureChoiceUsesItsOwnConflictSafePatchField() {
    let base = makeValues(hasTexture: true)
    var draft = base
    draft.hasTexture = false
    let patch = SippedCanEditPatch(
      baseValues: base,
      draftValues: draft,
      resolvedValues: draft,
      currentValues: base
    )
    let can = Can(
      name: base.name,
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      notes: "Preserve this note",
      hasTexture: true
    )

    patch.apply(to: can, tagsBySyncID: [:])

    XCTAssertEqual(patch.fields, [.hasTexture])
    XCTAssertFalse(can.hasTexture)
    XCTAssertEqual(can.notes, "Preserve this note")
  }

  @MainActor
  func testStoryChoiceUsesItsOwnConflictSafePatchFieldAndPreservesText() {
    let base = makeValues(hasStory: true)
    var draft = base
    draft.hasStory = false
    let patch = SippedCanEditPatch(
      baseValues: base,
      draftValues: draft,
      resolvedValues: draft,
      currentValues: base
    )
    let can = Can(
      name: base.name,
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      story: "Keep this dormant story",
      hasStory: true,
      hasTexture: true
    )

    patch.apply(to: can, tagsBySyncID: [:])

    XCTAssertEqual(patch.fields, [.hasStory])
    XCTAssertFalse(can.hasStory)
    XCTAssertEqual(can.story, "Keep this dormant story")
    XCTAssertTrue(can.hasTexture)
  }

  @MainActor
  func testPatchRetainsOptionalPhotoAndTagRelationshipSemantics() {
    let base = makeValues()
    let photoRevision = UUID()
    let flavourID = UUID()
    var draft = base
    draft.aliases = []
    draft.photo = SippedCanEditPhoto(revision: photoRevision, data: Data([0xCA, 0xFE]))
    draft.flavourTagSyncIDs = [flavourID]
    let patch = SippedCanEditPatch(
      baseValues: base,
      draftValues: draft,
      resolvedValues: draft,
      currentValues: base
    )
    let can = Can(
      name: base.name,
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      aliases: nil,
      photoData: nil,
      photoRevision: base.photo.revision
    )
    let flavour = Tag(
      syncID: flavourID,
      name: "Citrus",
      kind: .flavour,
      brandIDRaw: BrandID.monsterEnergy.rawValue
    )

    patch.apply(to: can, tagsBySyncID: [flavourID: flavour])

    XCTAssertEqual(patch.fields, [.aliases, .photo, .flavourTags])
    XCTAssertEqual(can.aliases, [])
    XCTAssertEqual(can.photoData, Data([0xCA, 0xFE]))
    XCTAssertEqual(can.photoRevision, photoRevision)
    XCTAssertEqual(can.flavourTags.map(\.syncID), [flavourID])
    // SwiftData may materialise an untouched optional to-many relationship as an empty
    // collection, so assert its semantic value instead of its internal nil representation.
    XCTAssertTrue(can.editionTagRecords?.isEmpty ?? true)
    XCTAssertTrue(can.specialTagRecords?.isEmpty ?? true)
  }

  func testNonOverlappingLocalAndRemoteEditsMergeAutomatically() throws {
    let base = makeValues(name: "Original", notes: "Original notes")
    var local = base
    local.name = "My renamed can"
    var remote = base
    remote.notes = "Notes from Mac"
    let session = SippedCanEditSession(
      syncID: UUID(),
      baseRevision: 4,
      baseValues: base
    )

    let evaluation = session.evaluate(
      currentRevision: 5,
      currentValues: remote,
      draftValues: local
    )
    guard case .ready(let merge) = evaluation else {
      return XCTFail("Expected a merge result")
    }

    XCTAssertTrue(merge.didObserveRemoteChange)
    XCTAssertTrue(merge.conflictingFields.isEmpty)
    XCTAssertEqual(merge.valuesKeepingMine.name, "My renamed can")
    XCTAssertEqual(merge.valuesKeepingMine.notes, "Notes from Mac")
  }

  func testOverlappingFieldEditsRequireReviewAndPrepareKeepMineResult() throws {
    let base = makeValues(name: "Original", notes: "Shared")
    var local = base
    local.name = "iPhone name"
    local.rating = 4
    var remote = base
    remote.name = "Mac name"
    remote.notes = "Remote-only note"
    let session = SippedCanEditSession(
      syncID: UUID(),
      baseRevision: 7,
      baseValues: base
    )

    let evaluation = session.evaluate(
      currentRevision: 8,
      currentValues: remote,
      draftValues: local
    )
    guard case .ready(let merge) = evaluation else {
      return XCTFail("Expected a merge result")
    }

    XCTAssertEqual(merge.conflictingFields, [.name])
    XCTAssertEqual(merge.valuesKeepingMine.name, "iPhone name")
    XCTAssertEqual(merge.valuesKeepingMine.rating, 4)
    XCTAssertEqual(merge.valuesKeepingMine.notes, "Remote-only note")
    XCTAssertEqual(merge.remoteValues.name, "Mac name")
  }

  func testRemoteDeletionWinsUntilDraftIsExplicitlyRecreated() {
    let base = makeValues()
    let session = SippedCanEditSession(
      syncID: UUID(),
      baseRevision: 2,
      baseValues: base
    )

    XCTAssertEqual(
      session.evaluate(
        currentRevision: nil,
        currentValues: nil,
        draftValues: base
      ),
      .deleted
    )
  }

  func testEqualConcurrentValueDoesNotCreateFalseConflict() throws {
    let base = makeValues(name: "Original")
    var local = base
    local.name = "Same final name"
    var remote = base
    remote.name = "Same final name"
    let session = SippedCanEditSession(
      syncID: UUID(),
      baseRevision: 1,
      baseValues: base
    )

    let evaluation = session.evaluate(
      currentRevision: 2,
      currentValues: remote,
      draftValues: local
    )
    guard case .ready(let merge) = evaluation else {
      return XCTFail("Expected a merge result")
    }

    XCTAssertTrue(merge.conflictingFields.isEmpty)
    XCTAssertEqual(merge.valuesKeepingMine.name, "Same final name")
  }

  private func makeValues(
    name: String = "Original",
    notes: String = "",
    hasStory: Bool = true,
    hasTexture: Bool = false
  ) -> SippedCanEditValues {
    SippedCanEditValues(
      name: name,
      aliases: nil,
      manuallyStoredBarcodes: nil,
      statusRaw: CanStatus.drank.rawValue,
      notes: notes,
      hasStory: hasStory,
      hasTexture: hasTexture,
      rating: 0,
      tasteRating: nil,
      canDesignRating: nil,
      chaosRating: nil,
      emotionalAttachmentRating: nil,
      photo: SippedCanEditPhoto(revision: UUID(), data: nil),
      dateAdded: Date(timeIntervalSince1970: 1_700_000_000),
      dateBought: nil,
      dateDrank: nil,
      customPrice: nil,
      customCaffeineMilligrams: nil,
      customTaurineMilligrams: nil,
      customSugarGrams: nil,
      customSizeMilliliters: nil,
      occasionTags: nil,
      moodTags: nil,
      temperatureRaw: nil,
      sizeRaw: CanSize.ml500.rawValue,
      buyAgainRaw: nil,
      flavourTagSyncIDs: [],
      editionTagSyncIDs: [],
      specialTagSyncIDs: []
    )
  }
}
