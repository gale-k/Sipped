import SwiftData
import XCTest

@testable import Sipped

@MainActor
final class SmartShelfTests: XCTestCase {
  private let citrusID = UUID()
  private let editionID = UUID()
  private let specialID = UUID()
  private let moodID = UUID()
  private let occasionID = UUID()
  private let variantID = UUID()

  private func environment() -> SmartShelfReferenceEnvironment {
    var preferences = BrandPreferencesDocument.legacySeedDocument()
    preferences.setEnabled(true, for: .redBull)
    for index in preferences.brands.indices {
      preferences.brands[index].showsCanTexture = true
      preferences.brands[index].showsStories = true
    }
    return SmartShelfReferenceEnvironment(preferences: preferences,
      tags: [
        .init(kind: "flavour", id: citrusID, brandID: .monsterEnergy, name: "Citrus"),
        .init(kind: "edition", id: editionID, brandID: .monsterEnergy, name: "Summer"),
        .init(kind: "special", id: specialID, name: "Gift")
      ], contexts: [
        .init(kind: "mood", id: moodID, name: "Focus"),
        .init(kind: "occasion", id: occasionID, name: "Focus")
      ], variants: [.init(brandID: .monsterEnergy, familyID: "family-a", variantID: variantID)],
      catalogueFacts: [], catalogueBrandIDs: [.monsterEnergy], wishlistEnabled: true)
  }

  private func definition(name: String = "Citrus", scope: BrandScope = .allEnabled) throws -> SmartShelfDefinition {
    SmartShelfDefinition(id: UUID(), name: name, order: 0,
      criteriaData: try SmartShelfCriteria(scope: scope, query: "citrus").encoded())
  }

  private func row(_ definition: SmartShelfDefinition, generation: Int64 = 0, deleted: Bool = false) throws -> SmartShelfMutationValue {
    try SmartShelfMutationValue(shelfID: definition.id, generation: generation,
      isDeleted: deleted, definitionData: definition.encoded()).validated()
  }

  func testNamesAndEverySupportedCriterionRoundTripWithoutStoreLocalIdentity() throws {
    XCTAssertEqual(try SmartShelfDefinition.validatedName(" \n Bought citrus \n"), "Bought citrus")
    XCTAssertThrowsError(try SmartShelfDefinition.validatedName(" \n "))
    let start = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_700_000_000))
    let filter = BrandCollectionFilter(brandIDs: [.monsterEnergy], statuses: [.bought],
      availabilities: [.current], buyAgainRaw: BuyAgain.yes.rawValue,
      flavourTokens: [.init(brandID: .monsterEnergy, name: "Citrus")],
      editionTokens: [.init(brandID: .monsterEnergy, name: "Summer")], specialTagNames: ["Gift"],
      contextTagNames: ["Focus"], minimumRating: 4.5, dateDrankAfter: start, dateDrankBefore: start,
      favouritesOnly: true, missingDataOnly: true, textureFilter: .hasValue, storyFilter: .hasNoValue,
      packagingVariantFilter: .hasValue, exactPackagingVariantID: variantID, includesUntracked: false,
      sortField: .name, sortDirection: .ascending)
    let recipe = try environment().capture(scope: .allEnabled, query: "Citrus notes", filter: filter)
    let bytes = try recipe.encoded()
    let restored = try SmartShelfCriteria.decode(bytes)
    XCTAssertEqual(restored, recipe)
    XCTAssertEqual(environment().resolve(restored).filter, filter)
    XCTAssertEqual(Set(recipe.references.compactMap(\.id)), [citrusID, editionID, specialID, moodID, occasionID])
    XCTAssertEqual(recipe.exactPackaging?.familyID, "family-a")
    XCTAssertFalse(String(decoding: bytes, as: UTF8.self).contains("PersistentIdentifier"))
  }

  func testInvalidDatesAndUnsupportedCriteriaRejectBeforeSave() throws {
    var filter = BrandCollectionFilter()
    filter.dateDrankAfter = Date(timeIntervalSince1970: 1_800_000_000)
    filter.dateDrankBefore = Date(timeIntervalSince1970: 1_700_000_000)
    XCTAssertThrowsError(try environment().capture(scope: .allEnabled, query: "", filter: filter))
    var recipe = SmartShelfCriteria(scope: .allEnabled, query: "")
    recipe.sortField = "future-sort"
    XCTAssertThrowsError(try recipe.encoded())
    recipe.sortField = "name"
    recipe.minimumRating = .infinity
    XCTAssertThrowsError(try recipe.encoded())
  }

  func testSaveAsNewFromDeletedShelfStillRequiresAllOriginalReferences() throws {
    var environment = environment()
    var shelf = try definition()
    shelf.criteriaData = try environment.capture(scope: .allEnabled, query: "", filter: .init(
      flavourTokens: [.init(brandID: .monsterEnergy, name: "Citrus")])).encoded()
    let session = SmartShelfSession()
    let saved = try row(shelf)
    session.apply(saved)
    XCTAssertEqual(try session.recipeForSaving(environment: environment, query: "new search").references,
      shelf.criteria?.references)
    environment.tags = []
    XCTAssertFalse(session.issues(environment: environment, rows: [saved, try row(shelf, deleted: true)]).isEmpty)
    XCTAssertThrowsError(try session.recipeForSaving(environment: environment, query: "new search"))
    XCTAssertEqual(session.working, shelf.criteria)
  }

  func testTagRenameFollowsUUIDAndRemovalNeverReattachesSameName() throws {
    var environment = environment()
    let filter = BrandCollectionFilter(flavourTokens: [.init(brandID: .monsterEnergy, name: "Citrus")])
    let recipe = try environment.capture(scope: .allEnabled, query: "", filter: filter)
    environment.tags[0].name = "Lemon"
    let renamed = environment.resolve(recipe)
    XCTAssertTrue(renamed.issues.isEmpty)
    XCTAssertEqual(renamed.filter.flavourTokens, [.init(brandID: .monsterEnergy, name: "Lemon")])
    XCTAssertTrue(environment.summary(recipe).contains("Lemon"))
    environment.tags[0].id = UUID()
    environment.tags[0].name = "Citrus"
    XCTAssertFalse(environment.resolve(recipe).issues.isEmpty)
    XCTAssertEqual(recipe.references.first?.id, citrusID)
    // A temporary hydration gap is repaired only by the original identity returning.
    environment.tags[0].id = citrusID
    XCTAssertTrue(environment.resolve(recipe).issues.isEmpty)
  }

  func testEqualNamesRemainScopedAndContextKindsRetainDistinctIdentity() throws {
    var environment = environment()
    let otherID = UUID()
    environment.tags.append(.init(kind: "flavour", id: otherID, brandID: .redBull, name: "Citrus"))
    let recipe = try environment.capture(scope: .allEnabled, query: "", filter: .init(
      flavourTokens: [.init(brandID: .redBull, name: "Citrus")], contextTagNames: ["Focus"]))
    XCTAssertEqual(recipe.references.first?.id, otherID)
    XCTAssertEqual(Set(recipe.references.filter { $0.name == "Focus" }.map(\.kind)), ["mood", "occasion"])
    environment.contexts.removeAll { $0.id == moodID }
    XCTAssertFalse(environment.resolve(recipe).issues.isEmpty)
  }

  func testHistoricalContextAndAmbiguousTagsExplainWhyTheyCannotBeSaved() {
    var environment = environment()
    XCTAssertThrowsError(try environment.capture(scope: .allEnabled, query: "", filter: .init(contextTagNames: ["Old context"])))
    environment.tags.append(.init(kind: "flavour", id: UUID(), brandID: .monsterEnergy, name: "Citrus"))
    XCTAssertThrowsError(try environment.capture(scope: .allEnabled, query: "", filter: .init(
      flavourTokens: [.init(brandID: .monsterEnergy, name: "Citrus")])))
  }

  func testContextCapitalisationVariantsKeepTheirSavedIdentities() throws {
    var environment = environment()
    // One visible choice must retain both preset identities across a saved shelf round trip.
    environment.contexts[1].name = "focus"
    let recipe = try environment.capture(scope: .allEnabled, query: "", filter: .init(contextTagNames: ["FOCUS"]))
    XCTAssertEqual(Set(recipe.references.compactMap(\.id)), [moodID, occasionID])
    XCTAssertTrue(environment.resolve(recipe).issues.isEmpty)
    let restored = environment.resolve(recipe).filter
    XCTAssertTrue(BrandCollectionFilterNames.contains(restored.contextTagNames, "Focus"))
    XCTAssertEqual(try environment.capture(scope: .allEnabled, query: "", filter: restored).references.count, 2)
  }

  func testTagCapitalisationVariantsResolveWithoutGuessingIdentities() throws {
    var environment = environment()
    // Display spelling can differ from the durable tag spelling; ambiguous identities still fail.
    let filter = BrandCollectionFilter(flavourTokens: [.init(brandID: .monsterEnergy, name: "citrus")],
      specialTagNames: ["gift"])
    let recipe = try environment.capture(scope: .allEnabled, query: "", filter: filter)
    XCTAssertEqual(Set(recipe.references.compactMap(\.id)), [citrusID, specialID])
    environment.tags.append(.init(kind: "flavour", id: UUID(), brandID: .monsterEnergy, name: "citrus"))
    XCTAssertThrowsError(try environment.capture(scope: .allEnabled, query: "", filter: filter))
  }

  func testCataloguePredicatesRemainTypedBrandFactsAndMissingFactsBlock() throws {
    var environment = environment()
    let fact = SmartShelfReference(kind: "catalogue-flavour", brandID: .redBull, name: "Pear")
    environment.catalogueFacts = [fact]
    let recipe = try environment.capture(scope: .allEnabled, query: "", filter: .init(
      flavourTokens: [.init(brandID: .redBull, name: "Pear")]))
    XCTAssertEqual(recipe.references, [fact])
    XCTAssertNil(recipe.references.first?.id)
    environment.catalogueFacts = []
    XCTAssertFalse(environment.resolve(recipe).issues.isEmpty)
  }

  func testUnavailableBrandsFeaturesAndPackagingDoNotProduceAnApplicableRecipe() throws {
    var environment = environment()
    let recipe = try environment.capture(scope: .brand(.monsterEnergy), query: "", filter: .init(
      statuses: [.wishlist], textureFilter: .hasValue, storyFilter: .hasValue,
      exactPackagingVariantID: variantID))
    environment.preferences.setEnabled(false, for: .monsterEnergy)
    environment.wishlistEnabled = false
    environment.variants = []
    let resolution = environment.resolve(recipe)
    XCTAssertGreaterThanOrEqual(resolution.issues.count, 5)
    XCTAssertEqual(recipe.statuses, [CanStatus.wishlist.rawValue])
    XCTAssertEqual(recipe.exactPackaging?.variantID, variantID)
    let subset = SmartShelfCriteria(scope: .allEnabled, query: "", brandIDs: [.monsterEnergy])
    XCTAssertFalse(environment.resolve(subset).issues.isEmpty)
  }

  func testSavedPipelineMatchesOrdinaryFilteringAndSearchWithDuplicateLegacyIDs() async throws {
    let environment = environment()
    let duplicateID = UUID()
    let records = [
      BrandCollectionRecordSnapshot(brandID: .monsterEnergy, backupID: duplicateID, name: "Citrus", status: .bought, rating: 4),
      BrandCollectionRecordSnapshot(brandID: .monsterEnergy, backupID: duplicateID, name: "Citrus", status: .bought, rating: 5),
      BrandCollectionRecordSnapshot(brandID: .redBull, backupID: duplicateID, name: "Citrus", status: .drank, rating: 3)
    ]
    let repository = BrandCollectionResultsRepository()
    for scope in [BrandScope.allEnabled, .brand(.monsterEnergy)] {
      for query in ["", "citrus"] {
        let filter = BrandCollectionFilter(statuses: [.bought], sortField: .rating, sortDirection: .ascending)
        let recipe = try environment.capture(scope: scope, query: query, filter: filter)
        let ordinary = await repository.results(scope: scope, preferences: environment.preferences, records: records,
          cataloguePacks: [:], catalogueErrorsByBrand: [:], filter: filter, searchText: query)
        let saved = await repository.results(scope: scope, preferences: environment.preferences, records: records,
          cataloguePacks: [:], catalogueErrorsByBrand: [:], filter: environment.resolve(recipe).filter,
          searchText: recipe.query, preservesCriteria: true)
        XCTAssertEqual(saved.visibleEntries, ordinary.visibleEntries)
        XCTAssertEqual(saved.visibleEntries.count, 2)
        XCTAssertEqual(Set(saved.visibleEntries.map(\.id)).count, 2)
      }
    }
  }

  func testSortOnlyAndZeroMatchShelvesPreserveSelectionWhenLastMatchingDrinkDisappears() async throws {
    let environment = environment()
    let filter = BrandCollectionFilter(flavourTokens: [.init(brandID: .monsterEnergy, name: "Citrus")],
      sortField: .name, sortDirection: .ascending)
    let recipe = try environment.capture(scope: .allEnabled, query: "", filter: filter)
    let record = BrandCollectionRecordSnapshot(brandID: .monsterEnergy, backupID: UUID(), name: "Berry", status: .bought)
    let repository = BrandCollectionResultsRepository()
    let empty = await repository.results(scope: recipe.scope, preferences: environment.preferences, records: [record],
      cataloguePacks: [:], catalogueErrorsByBrand: [:], filter: filter, searchText: "", preservesCriteria: true)
    XCTAssertTrue(empty.visibleEntries.isEmpty)
    XCTAssertEqual(empty.reconciledFilter, filter)
    let added = BrandCollectionRecordSnapshot(brandID: .monsterEnergy, backupID: UUID(), name: "Lemon", status: .bought, flavourNames: ["Citrus"])
    let refreshed = await repository.results(scope: recipe.scope, preferences: environment.preferences, records: [record, added],
      cataloguePacks: [:], catalogueErrorsByBrand: [:], filter: filter, searchText: "", preservesCriteria: true)
    XCTAssertEqual(refreshed.visibleEntries.map(\.displayName), ["Lemon"])
    let sortOnly = try environment.capture(scope: .allEnabled, query: "", filter: .init(sortField: .name, sortDirection: .ascending))
    XCTAssertEqual(try SmartShelfCriteria.decode(sortOnly.encoded()).sortDirection, "ascending")
  }

  func testAllEnabledRemainsDynamicIncludesHiddenAndExcludesDisabled() async throws {
    var environment = environment()
    let third = BrandID(rawValue: "newly-enabled")
    environment.preferences.brands.append(BrandPreference(brandIDRaw: third.rawValue,
      isEnabled: true, isVisibleInFridge: false, logicalOrder: 2))
    environment.preferences.setEnabled(false, for: .redBull)
    let recipe = try environment.capture(scope: .allEnabled, query: "", filter: .init())
    let records = [BrandID.monsterEnergy, .redBull, third].map {
      BrandCollectionRecordSnapshot(brandID: $0, backupID: UUID(), name: "Same", status: .bought)
    }
    let result = await BrandCollectionResultsRepository().results(scope: recipe.scope,
      preferences: environment.preferences, records: records, cataloguePacks: [:], catalogueErrorsByBrand: [:],
      filter: recipe.scalarFilter, searchText: "", preservesCriteria: true)
    XCTAssertEqual(Set(result.visibleEntries.map(\.brandID)), [.monsterEnergy, third])
  }

  func testBeforeDateIncludesWholeLocalCalendarDay() throws {
    let calendar = Calendar.current
    let start = calendar.startOfDay(for: .now)
    let next = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: start))
    let filter = BrandCollectionFilter(dateDrankAfter: start, dateDrankBefore: start)
    let recipe = try environment().capture(scope: .allEnabled, query: "", filter: filter)
    let records = [start, next.addingTimeInterval(-1), next].map {
      BrandCollectionRecordSnapshot(brandID: .monsterEnergy, backupID: UUID(), name: "Date", status: .drank, dateDrank: $0)
    }
    let overlay = BrandCollectionOverlayBuilder.build(scope: .allEnabled, preferences: environment().preferences,
      records: records, cataloguePacks: [:])
    XCTAssertEqual(environment().resolve(recipe).filter.apply(to: overlay.entries).count, 2)
  }

  func testIndependentEqualNamesConflictOrderAndDeletionConverge() throws {
    let first = try definition()
    let second = try definition()
    let initial = try row(first)
    var changed = first
    changed.name = "Renamed"
    let edited = try row(changed, generation: 1)
    let deleted = try row(first, deleted: true)
    let other = try row(second)
    let input = [edited, other, initial, deleted]
    XCTAssertEqual(SmartShelfMerge.winners(input), SmartShelfMerge.winners(input.reversed()))
    XCTAssertEqual(SmartShelfMerge.shelves(input).map(\.id), [second.id])
    XCTAssertEqual(SmartShelfMerge.shelves([initial, other]).count, 2)
    var concurrent = edited
    concurrent.id = UUID()
    XCTAssertEqual(SmartShelfMerge.winners([edited, concurrent]), SmartShelfMerge.winners([concurrent, edited]))
  }

  func testFailedSaveAndStaleUpdatePreserveShelfAndUnrelatedDrinkDraft() throws {
    let container = try SippedStoreConfiguration.makeV10TestContainer()
    let context = container.mainContext
    let original = try definition()
    try SmartShelfStore.save(original, in: context)
    let baseline = try XCTUnwrap(SmartShelfStore.rows(in: ModelContext(container)).first)
    let draftCan = Can(name: "Unsaved drink", brandIDRaw: BrandID.monsterEnergy.rawValue)
    context.insert(draftCan)
    var changed = original
    changed.name = "Must fail"
    XCTAssertThrowsError(try SmartShelfStore.save(changed, in: context, persist: { _ in
      throw SmartShelfError.invalid("Injected disk failure")
    }))
    XCTAssertTrue(context.hasChanges)
    XCTAssertEqual(draftCan.name, "Unsaved drink")
    XCTAssertEqual(try SmartShelfStore.rows(in: ModelContext(container)), [baseline])
    try SmartShelfStore.save(changed, expectedEventID: baseline.id, in: context)
    XCTAssertThrowsError(try SmartShelfStore.save(original, expectedEventID: baseline.id, in: context))
    XCTAssertEqual(SmartShelfMerge.shelves(try SmartShelfStore.rows(in: ModelContext(container))).first?.name, "Must fail")
    context.rollback()
  }

  func testReorderRenameAndDeleteLeaveCollectionDataUntouched() throws {
    let container = try SippedStoreConfiguration.makeV10TestContainer()
    let context = container.mainContext
    let can = Can(name: "Keep me", brandIDRaw: BrandID.monsterEnergy.rawValue)
    context.insert(can)
    try context.save()
    let first = try definition(name: "First")
    let second = try definition(name: "Second")
    try SmartShelfStore.save(first, in: context)
    try SmartShelfStore.save(second, in: context)
    try SmartShelfStore.reorder([second, first], in: context)
    XCTAssertEqual(SmartShelfMerge.shelves(try SmartShelfStore.rows(in: ModelContext(container))).map(\.id), [second.id, first.id])
    try SmartShelfStore.save(first, deleted: true, in: context)
    XCTAssertEqual(try ModelContext(container).fetch(FetchDescriptor<Can>()).map(\.syncID), [can.syncID])
    XCTAssertThrowsError(try SmartShelfStore.save(first, in: context))
  }

  func testFutureDefinitionsRetainOpaquePayloadAndCannotApply() throws {
    var shelf = try definition()
    shelf.criteriaData = Data("{\"version\":\(SmartShelfCriteria.currentVersion + 1),\"newRules\":[\"opaque\"]}".utf8)
    let mutation = try row(shelf)
    XCTAssertNil(mutation.definition?.criteria)
    let container = try SippedStoreConfiguration.makeV10TestContainer()
    try SmartShelfStore.insert([mutation], in: container.mainContext)
    try container.mainContext.save()
    let capture = try XCTUnwrap(SippedV10SmartShelfAdoptionSnapshot.capture(from: container))
    XCTAssertEqual(capture.rows.first?.definition?.criteriaData, shelf.criteriaData)
    let session = SmartShelfSession()
    session.apply(mutation)
    XCTAssertFalse(session.issues(environment: environment(), rows: [mutation]).isEmpty)
  }

  func testBackupReimportIntoOriginalStorePreservesEventIdentityAndFutureBytes() async throws {
    let container = try SippedStoreConfiguration.makeV10TestContainer()
    var shelf = try definition()
    shelf.criteriaData = Data("{\"version\":\(SmartShelfCriteria.currentVersion + 1),\"newRules\":[\"retain exactly\"]}".utf8)
    try SmartShelfStore.save(shelf, in: container.mainContext)
    shelf.name = "Renamed future recipe"
    try SmartShelfStore.save(shelf, in: container.mainContext)
    let original = try SmartShelfStore.rows(in: ModelContext(container))
    let snapshot = CollectionExporter.makeSnapshot(from: [], tags: [],
      smartShelfMutations: try container.mainContext.fetch(FetchDescriptor<SmartShelfMutation>()))
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("smart-shelf-reimport-\(UUID()).zip")
    defer { try? FileManager.default.removeItem(at: url) }
    try CollectionExporter.makeZipData(snapshot: snapshot).write(to: url)
    let analysis = try BackupRestorer.analyze(at: url, existingCans: [])
    XCTAssertEqual(analysis.export.smartShelves, SmartShelfMerge.winners(original))
    let plan = try analysis.makeCommitPlan(replacingIDs: [], replacingExpeditionPackIDs: [], mode: .merge)
    _ = try await BackupRestorer.commitInBackground(plan, container: container)
    XCTAssertEqual(Set(try SmartShelfStore.rows(in: ModelContext(container)).map(\.id)), Set(original.map(\.id)))
    XCTAssertEqual(SmartShelfMerge.shelves(try SmartShelfStore.rows(in: ModelContext(container))), [shelf])
  }

  func testLargeFixtureShelfSwitchesReuseExistingCollectionAndSearchIndexes() async throws {
    let specification = try XCTUnwrap(SippedRealisticPerformanceFixtureSpecification(canCount: 5_000))
    let container = try SippedStoreConfiguration.makeV10TestContainer()
    SippedRealisticPerformanceFixture.install(specification: specification, in: container.mainContext,
      thumbnailPhotoData: nil, largePhotoData: nil)
    try container.mainContext.save()
    let records = try container.mainContext.fetch(FetchDescriptor<Can>()).map { BrandCollectionRecordSnapshot(can: $0, hasPhoto: false) }
    let preferences = SippedRealisticPerformanceFixture.brandPreferencesDocument()
    let repository = BrandCollectionResultsRepository()
    let filter = BrandCollectionFilter(statuses: [.bought], sortField: .name, sortDirection: .ascending)
    let start = ContinuousClock.now
    let ordinary = await repository.results(scope: .allEnabled, preferences: preferences,
      records: records, cataloguePacks: [:], catalogueErrorsByBrand: [:], filter: filter, searchText: "")
    let coldDuration = start.duration(to: .now)
    let warmStart = ContinuousClock.now
    for query in ["", "fixture", "", "nothing matches this", "fixture", ""] {
      let saved = await repository.results(scope: .allEnabled, preferences: preferences,
        records: records, cataloguePacks: [:], catalogueErrorsByBrand: [:], filter: filter,
        searchText: query, preservesCriteria: true)
      if query.isEmpty { XCTAssertEqual(saved.visibleEntries, ordinary.visibleEntries) }
      if query == "nothing matches this" { XCTAssertTrue(saved.visibleEntries.isEmpty) }
    }
    // Switching recipes reuses the shared per-brand overlay; the whole 5,000-row fixture is not
    // rebuilt on the main actor for each shelf, and no separate shelf search engine is introduced.
    for brand in preferences.orderedBrands.filter(\.isEnabled).map(\.id) {
      let count = await repository.buildCount(for: brand)
      XCTAssertEqual(count, 1)
    }
    let attachment = XCTAttachment(string: "5,000 synthetic records; cold ordinary pipeline: \(coldDuration); six saved-view requests: \(warmStart.duration(to: .now)). Simulator fixture only.")
    attachment.name = "Smart Shelf shared pipeline measurement"
    attachment.lifetime = .keepAlways
    add(attachment)
  }

  func testV9ToV10MigrationAndRelaunchPreserveRecordsAndShelves() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("smart-shelf-migration-\(UUID())")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("store.sqlite")
    let canID: UUID
    do {
      let old = try SippedStoreConfiguration.makeV9LocalApplicationContainer(at: url)
      let can = Can(name: "Existing drink", brandIDRaw: BrandID.monsterEnergy.rawValue)
      canID = can.syncID
      old.mainContext.insert(can)
      try old.mainContext.save()
    }
    var shelf = try definition()
    // Pin metadata shares the opaque definition across migration and a real store relaunch.
    shelf.fridgePinOrder = 0
    do {
      let migrated = try SippedStoreConfiguration.makeV10LocalApplicationContainer(at: url)
      XCTAssertEqual(try migrated.mainContext.fetch(FetchDescriptor<Can>()).map(\.syncID), [canID])
      try SmartShelfStore.save(shelf, in: migrated.mainContext)
    }
    let relaunched = try SippedStoreConfiguration.makeV10LocalApplicationContainer(at: url)
    XCTAssertEqual(SmartShelfMerge.shelves(try SmartShelfStore.rows(in: relaunched.mainContext)), [shelf])
    let entity = try XCTUnwrap(SippedStoreConfiguration.v10Schema.entitiesByName["SmartShelfMutation"])
    XCTAssertTrue(entity.relationships.isEmpty)
    for attribute in entity.attributes where !attribute.isOptional { XCTAssertNotNil(attribute.defaultValue) }
  }

  func testManagedAdoptionVerificationIncludesShelvesAndCopyHydratesThem() async throws {
    let source = try SippedStoreConfiguration.makeV10TestContainer()
    // Only the managed SwiftData stores need persistence; preference input stays in memory.
    let defaults = InMemoryUserDefaults()
    let portable = try SippedV4PortablePreferencesSnapshot.capture(preferences: environment().preferences,
      layout: .defaultDocument(preferences: environment().preferences), defaults: defaults)
    _ = try SippedV4PortablePreferencesCopy.copy(portable, to: source)
    let before = try SippedV4VerificationSnapshot.capture(from: source)
    var shelf = try definition()
    // Managed copy/verification must retain portable pin metadata as well as criteria bytes.
    shelf.fridgePinOrder = 1
    try SmartShelfStore.save(shelf, in: source.mainContext)
    let snapshot = try await SippedV4AdoptionSnapshot.captureForLaunch(from: source)
    XCTAssertNotEqual(before.combinedHash, snapshot.verification.combinedHash)
    XCTAssertEqual(snapshot.verification.smartShelfCount, 1)
    let destination = try SippedStoreConfiguration.makeV10TestContainer()
    try snapshot.copy(to: destination)
    XCTAssertEqual(SmartShelfMerge.shelves(try SmartShelfStore.rows(in: destination.mainContext)), [shelf])
    try SippedV4VerificationSnapshot.capture(from: destination).verify(matches: snapshot.verification)
    // Reading either mounted store keeps its own managed definitions, with no defaults projection.
    XCTAssertEqual(SmartShelfMerge.shelves(try SmartShelfStore.rows(in: source.mainContext)), [shelf])
  }

  func testBackupMergeReplacementAndLegacyAbsencePreserveStableReferences() async throws {
    let source = try SippedStoreConfiguration.makeV10TestContainer()
    let tag = Tag(syncID: citrusID, name: "Citrus", kind: .flavour, brandIDRaw: BrandID.monsterEnergy.rawValue)
    source.mainContext.insert(tag)
    try source.mainContext.save()
    var shelf = try definition(scope: .brand(.monsterEnergy))
    // Exercise actual ZIP merge/replace with a pin, including legacy archives without shelf intent.
    shelf.fridgePinOrder = 2
    shelf.criteriaData = try environment().capture(scope: .brand(.monsterEnergy), query: "",
      filter: .init(flavourTokens: [.init(brandID: .monsterEnergy, name: "Citrus")])).encoded()
    try SmartShelfStore.save(shelf, in: source.mainContext)
    let mutations = try source.mainContext.fetch(FetchDescriptor<SmartShelfMutation>())
    let snapshot = CollectionExporter.makeSnapshot(from: [], tags: [tag], smartShelfMutations: mutations)
    for mode in [BackupRestoreMode.merge, .replace] {
      let destination = try SippedStoreConfiguration.makeV10TestContainer()
      let unrelated = try definition(name: "Unrelated")
      try SmartShelfStore.save(unrelated, in: destination.mainContext)
      let url = FileManager.default.temporaryDirectory.appendingPathComponent("smart-shelf-backup-\(UUID()).zip")
      defer { try? FileManager.default.removeItem(at: url) }
      try CollectionExporter.makeZipData(snapshot: snapshot).write(to: url)
      let analysis = try BackupRestorer.analyze(at: url, existingCans: [])
      let plan = try analysis.makeCommitPlan(replacingIDs: [], replacingExpeditionPackIDs: [], mode: mode)
      _ = try await BackupRestorer.commitInBackground(plan, container: destination)
      let restored = SmartShelfMerge.shelves(try SmartShelfStore.rows(in: ModelContext(destination)))
      XCTAssertEqual(Set(restored.map(\.id)), [shelf.id, unrelated.id])
      XCTAssertEqual(restored.first { $0.id == shelf.id }?.criteria?.references.first?.id, citrusID)
      XCTAssertEqual(try ModelContext(destination).fetch(FetchDescriptor<Tag>()).map(\.syncID), [citrusID])
      // An older archive, including scope replacement, carries no shelf deletion intent.
      try CollectionExporter.makeZipData(snapshot: snapshot, version: 18).write(to: url)
      let old = try BackupRestorer.analyze(at: url, existingCans: [],
        existingTags: ModelContext(destination).fetch(FetchDescriptor<Tag>()))
      let oldPlan = try old.makeCommitPlan(replacingIDs: [], replacingExpeditionPackIDs: [], mode: mode)
      _ = try await BackupRestorer.commitInBackground(oldPlan, container: destination)
      XCTAssertEqual(SmartShelfMerge.shelves(try SmartShelfStore.rows(in: ModelContext(destination))), restored)
    }
  }

  func testSelectedBrandExportOmitsSpanningShelvesAndImportFailureIsAtomic() async throws {
    let single = try row(definition(scope: .brand(.monsterEnergy)))
    let dynamic = try row(definition())
    let other = try row(definition(scope: .brand(.redBull)))
    let scope = BackupExportScope(kind: .selectedBrand, selectedBrandIDRaw: BrandID.monsterEnergy.rawValue)
    XCTAssertEqual(SmartShelfBackup.projected([single, dynamic, other], scope: scope), [single])
    XCTAssertThrowsError(try SmartShelfBackup.validate([dynamic], version: 19, scope: scope))
    let container = try SippedStoreConfiguration.makeV10TestContainer()
    try SmartShelfStore.insert([single], in: container.mainContext)
    try container.mainContext.save()
    var corrupt = single
    corrupt.shelfID = UUID()
    XCTAssertThrowsError(try SmartShelfStore.insert([other, corrupt], in: container.mainContext))
    XCTAssertFalse(container.mainContext.hasChanges)
    XCTAssertEqual(try SmartShelfStore.rows(in: container.mainContext), [single])
  }

  func testConflictingBackupEventCannotReplaceCollectionOrExistingShelf() async throws {
    let container = try SippedStoreConfiguration.makeV10TestContainer()
    let can = Can(name: "Keep this drink", brandIDRaw: BrandID.monsterEnergy.rawValue)
    container.mainContext.insert(can)
    let shelf = try definition()
    let original = try row(shelf)
    try SmartShelfStore.insert([original], in: container.mainContext)
    try container.mainContext.save()
    var conflicting = original
    var changed = shelf
    changed.name = "Conflicting bytes under same event ID"
    conflicting.definitionData = try changed.encoded()
    var snapshot = CollectionExporter.makeSnapshot(from: [], tags: [])
    snapshot.smartShelves = [conflicting]
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("smart-shelf-conflict-\(UUID()).zip")
    defer { try? FileManager.default.removeItem(at: url) }
    try CollectionExporter.makeZipData(snapshot: snapshot).write(to: url)
    let analysis = try BackupRestorer.analyze(at: url, existingCans: [can])
    let plan = try analysis.makeCommitPlan(replacingIDs: [], replacingExpeditionPackIDs: [], mode: .replace)
    do {
      _ = try await BackupRestorer.commitInBackground(plan, container: container)
      XCTFail("Conflicting shelf events must reject the whole replacement before deleting drinks.")
    } catch {
      XCTAssertTrue(error.localizedDescription.contains("conflicting data"))
    }
    XCTAssertEqual(try SmartShelfStore.rows(in: ModelContext(container)), [original])
    XCTAssertEqual(try ModelContext(container).fetch(FetchDescriptor<Can>()).map(\.syncID), [can.syncID])
  }
}
