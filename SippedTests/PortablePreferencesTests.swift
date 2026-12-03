import SwiftData
import Synchronization
import XCTest

@testable import Sipped

@MainActor
final class PortablePreferencesTests: XCTestCase {
  // Each logical source/destination gets its own volatile defaults. Managed preference records
  // still use real SwiftData containers, so copying, hydration and mutation checks stay intact.
  func testStableIdentitiesAreDeterministicAndScopedByRecordType() {
    let firstBrand = SippedPortablePreferenceIdentity.brand("custom-brand")
    let secondBrand = SippedPortablePreferenceIdentity.brand("custom-brand")
    let appPreference = SippedPortablePreferenceIdentity.appPreference("custom-brand")

    XCTAssertEqual(firstBrand, secondBrand)
    XCTAssertNotEqual(firstBrand, appPreference)
    XCTAssertEqual(
      SippedPortablePreferenceIdentity.fridgeLayout(),
      SippedPortablePreferenceIdentity.fridgeLayout(roleRaw: "primary")
    )
  }

  func testSnapshotIncludesPortableValuesAndExcludesEveryDeviceLocalClass() throws {
    let defaults = InMemoryUserDefaults()
    defaults.set("midnight", forKey: SippedAppTheme.storageKey)
    defaults.set(true, forKey: CollectionShelfPreference.storageKey)
    defaults.set("chips", forKey: FlavourTagCloudDisplayStyle.storageKey)
    defaults.set(true, forKey: DailyAppearanceController.enabledStorageKey)

    // These values may deliberately differ between an iPhone and Mac and must not become records.
    defaults.set("dark", forKey: SippedAppearanceMode.storageKey)
    defaults.set("compact", forKey: DrinkDetailHeaderLayout.storageKey)
    defaults.set(true, forKey: SippedBackgroundMotionPreference.storageKey)
    defaults.set("list", forKey: FridgeHomePresentation.storageKey)
    defaults.set(Data([0x01]), forKey: DailyAppearanceController.stateStorageKey)
    defaults.set(true, forKey: AchievementNotificationPreference.normalEnabledKey)
    defaults.set("alternate", forKey: AppIconSelectionController.storageKey)

    let records = try PortableAppPreferences.snapshot(defaults: defaults)
    let keys = Set(records.map(\.keyRaw))

    XCTAssertTrue(keys.contains(SippedAppTheme.storageKey))
    XCTAssertTrue(keys.contains(CollectionShelfPreference.storageKey))
    XCTAssertTrue(keys.contains(FlavourTagCloudDisplayStyle.storageKey))
    XCTAssertTrue(keys.contains(DailyAppearanceController.enabledStorageKey))
    XCTAssertFalse(keys.contains(SippedAppearanceMode.storageKey))
    XCTAssertFalse(keys.contains(DrinkDetailHeaderLayout.storageKey))
    XCTAssertFalse(keys.contains(SippedBackgroundMotionPreference.storageKey))
    XCTAssertFalse(keys.contains(FridgeHomePresentation.storageKey))
    XCTAssertFalse(keys.contains(DailyAppearanceController.stateStorageKey))
    XCTAssertFalse(keys.contains(AchievementNotificationPreference.normalEnabledKey))
    XCTAssertFalse(keys.contains(AppIconSelectionController.storageKey))
  }

  func testApplyingOnePortableRecordPreservesUnrelatedAndDeviceLocalValues() throws {
    let source = InMemoryUserDefaults()
    let target = InMemoryUserDefaults()
    source.set(true, forKey: CollectionShelfPreference.storageKey)
    source.set("berry", forKey: SippedAppTheme.storageKey)
    target.set("classic", forKey: SippedAppTheme.storageKey)
    target.set("dark", forKey: SippedAppearanceMode.storageKey)

    let collectionRecord = try XCTUnwrap(
      PortableAppPreferences.snapshot(defaults: source).first {
        $0.keyRaw == CollectionShelfPreference.storageKey
      }
    )
    try PortableAppPreferences.apply(collectionRecord, to: target)

    XCTAssertTrue(target.bool(forKey: CollectionShelfPreference.storageKey))
    XCTAssertEqual(target.string(forKey: SippedAppTheme.storageKey), "classic")
    XCTAssertEqual(target.string(forKey: SippedAppearanceMode.storageKey), "dark")
  }

  func testBrandDefaultsBecomeIndependentRecordsAndMergeOneAtATime() throws {
    let source = InMemoryUserDefaults()
    let target = InMemoryUserDefaults()
    let firstID = BrandID(rawValue: "first-brand")
    let secondID = BrandID(rawValue: "second-brand")
    let editionID = UUID()
    var sourceDocument = BrandDefaultsDocument()
    var firstValues = BrandDefaultValues(
      estimatedPrice: 3.25,
      sizeRaw: CanSize.ml250.rawValue
    )
    firstValues.setCanTextureDefault(false, forEditionSyncID: editionID)
    try sourceDocument.setValues(
      firstValues,
      for: firstID
    )
    try sourceDocument.setValues(
      BrandDefaultValues(estimatedPrice: 4.50, sizeRaw: CanSize.ml500.rawValue),
      for: secondID
    )
    source.set(try BrandDefaultsStore.encode(sourceDocument), forKey: BrandDefaultsStore.storageKey)

    var targetDocument = BrandDefaultsDocument()
    try targetDocument.setValues(
      BrandDefaultValues(estimatedPrice: 9, sizeRaw: CanSize.ml500.rawValue),
      for: secondID
    )
    target.set(try BrandDefaultsStore.encode(targetDocument), forKey: BrandDefaultsStore.storageKey)

    let records = try PortableAppPreferences.snapshot(defaults: source)
      .filter { PortableAppPreferenceKey.brandIDRaw(from: $0.keyRaw) != nil }
    XCTAssertEqual(records.count, 2)
    let firstRecord = try XCTUnwrap(
      records.first {
        PortableAppPreferenceKey.brandIDRaw(from: $0.keyRaw) == firstID.rawValue
      })
    try PortableAppPreferences.apply(firstRecord, to: target)

    let merged = try BrandDefaultsStore.decode(target.data(forKey: BrandDefaultsStore.storageKey))
    XCTAssertEqual(merged.explicitValues(for: firstID)?.estimatedPrice, 3.25)
    XCTAssertEqual(
      merged.explicitValues(for: firstID)?.canTextureDefault(
        forEditionSyncID: editionID,
        fallback: true
      ),
      false
    )
    XCTAssertEqual(merged.explicitValues(for: secondID)?.estimatedPrice, 9)
  }

  func testV4PortableCopyContainsNoNavigationAndIsIdempotent() throws {
    let defaults = InMemoryUserDefaults()
    let updatedDefaults = InMemoryUserDefaults()
    defaults.set("berry", forKey: SippedAppTheme.storageKey)
    defaults.set(true, forKey: CollectionShelfPreference.storageKey)
    var preferences = BrandPreferencesDocument.legacySeedDocument()
    preferences.setStartupMode(.lastDestination)
    preferences.recordNavigationSnapshot(
      AppNavigationSnapshot(
        selectedTab: .settings,
        scope: .brand(.monsterEnergy),
        path: [.brandManagement]
      ))
    let layout = FridgeLayoutDocument.defaultDocument(preferences: preferences)
    let snapshot = try SippedV4PortablePreferencesSnapshot.capture(
      preferences: preferences,
      layout: layout,
      defaults: defaults,
      migrationDate: Date(timeIntervalSince1970: 1_800_000_000)
    )
    let container = try SippedStoreConfiguration.makeV4TestContainer()

    let first = try SippedV4PortablePreferencesCopy.copy(snapshot, to: container)
    let second = try SippedV4PortablePreferencesCopy.copy(snapshot, to: container)

    XCTAssertEqual(first, second)
    let context = ModelContext(container)
    let brands = try context.fetch(FetchDescriptor<SippedSchemaV4.PortableBrandPreference>())
    let appPreferences = try context.fetch(
      FetchDescriptor<SippedSchemaV4.PortableAppPreference>()
    )
    let layouts = try context.fetch(FetchDescriptor<SippedSchemaV4.FridgeLayout>())
    XCTAssertEqual(brands.count, preferences.brands.count)
    XCTAssertEqual(appPreferences.count, 2)
    XCTAssertEqual(layouts.count, 1)
    XCTAssertEqual(
      brands.map(\.syncID).sorted(by: uuidLessThan),
      snapshot.brands.map(\.syncID).sorted(by: uuidLessThan)
    )
    XCTAssertNil(
      SippedStoreConfiguration.v4Schema.entitiesByName["DeviceLocalPreferencesDocument"],
      "The device-local navigation document must never enter the CloudKit-backed schema"
    )

    updatedDefaults.set("ocean", forKey: SippedAppTheme.storageKey)
    let themeOnlyUpdate = try SippedV4PortablePreferencesSnapshot.capture(
      preferences: preferences,
      layout: layout,
      defaults: updatedDefaults,
      migrationDate: Date(timeIntervalSince1970: 1_800_000_100)
    )
    _ = try SippedV4PortablePreferencesCopy.copy(themeOnlyUpdate, to: container)
    let updatedRecords = try ModelContext(container).fetch(
      FetchDescriptor<SippedSchemaV4.PortableAppPreference>()
    )
    XCTAssertEqual(updatedRecords.count, 2)
    let theme = try XCTUnwrap(updatedRecords.first { $0.keyRaw == SippedAppTheme.storageKey })
    XCTAssertEqual(try theme.decodedValue()?.textValue, "ocean")
    let collection = try XCTUnwrap(
      updatedRecords.first { $0.keyRaw == CollectionShelfPreference.storageKey }
    )
    XCTAssertEqual(try collection.decodedValue()?.booleanValue, true)
  }

  func testRefreshingPortableSnapshotPreservesAndAdvancesMutationMetadata() throws {
    let defaults = InMemoryUserDefaults()
    let migrationDate = Date(timeIntervalSince1970: 1_800_100_000)
    let changeDate = Date(timeIntervalSince1970: 1_800_100_500)
    defaults.set("berry", forKey: SippedAppTheme.storageKey)
    defaults.set(true, forKey: CollectionShelfPreference.storageKey)
    var preferences = BrandPreferencesDocument.legacySeedDocument()
    var layout = FridgeLayoutDocument.defaultDocument(preferences: preferences)
    let initial = try SippedV4PortablePreferencesSnapshot.capture(
      preferences: preferences,
      layout: layout,
      defaults: defaults,
      migrationDate: migrationDate
    )
    let container = try SippedStoreConfiguration.makeV4TestContainer()
    _ = try SippedV4PortablePreferencesCopy.copy(initial, to: container)

    let unchanged = try SippedV4PortablePreferencesSnapshot.captureRefreshing(
      preferences: preferences,
      layout: layout,
      defaults: defaults,
      existingIn: container,
      migrationDate: migrationDate,
      now: changeDate
    )
    XCTAssertEqual(unchanged, initial)

    defaults.set("ocean", forKey: SippedAppTheme.storageKey)
    preferences.brands[0].isVisibleInFridge.toggle()
    layout.placements[0].slot += 1
    let changed = try SippedV4PortablePreferencesSnapshot.captureRefreshing(
      preferences: preferences,
      layout: layout,
      defaults: defaults,
      existingIn: container,
      migrationDate: migrationDate,
      now: changeDate
    )

    let initialBrand = try XCTUnwrap(initial.brands.first)
    let changedBrand = try XCTUnwrap(
      changed.brands.first { $0.syncID == initialBrand.syncID }
    )
    XCTAssertEqual(changedBrand.createdAt, initialBrand.createdAt)
    XCTAssertEqual(changedBrand.updatedAt, changeDate)
    XCTAssertEqual(changedBrand.revision, initialBrand.revision + 1)
    XCTAssertEqual(changedBrand.preference.createdAt, changedBrand.createdAt)
    XCTAssertEqual(changedBrand.preference.updatedAt, changedBrand.updatedAt)

    let initialTheme = try XCTUnwrap(
      initial.appPreferences.first { $0.keyRaw == SippedAppTheme.storageKey }
    )
    let changedTheme = try XCTUnwrap(
      changed.appPreferences.first { $0.keyRaw == SippedAppTheme.storageKey }
    )
    XCTAssertEqual(changedTheme.createdAt, initialTheme.createdAt)
    XCTAssertEqual(changedTheme.updatedAt, changeDate)
    XCTAssertEqual(changedTheme.revision, initialTheme.revision + 1)
    let unchangedCollection = try XCTUnwrap(
      changed.appPreferences.first { $0.keyRaw == CollectionShelfPreference.storageKey }
    )
    XCTAssertEqual(unchangedCollection.revision, 0)
    XCTAssertEqual(unchangedCollection.updatedAt, migrationDate)

    XCTAssertEqual(changed.layout.createdAt, initial.layout.createdAt)
    XCTAssertEqual(changed.layout.updatedAt, changeDate)
    XCTAssertEqual(changed.layout.revision, initial.layout.revision + 1)
    _ = try SippedV4PortablePreferencesCopy.replaceLocalSnapshot(
      changed,
      in: container
    )
    XCTAssertEqual(
      try SippedV4PortablePreferencesSnapshot.capture(from: container),
      changed
    )
  }

  func testManualThemeEditUpdatesPortableRecordBeforeARefreshReappliesIt() throws {
    let defaults = InMemoryUserDefaults()
    let originalDate = Date(timeIntervalSince1970: 1_800_200_000)
    let editDate = Date(timeIntervalSince1970: 1_800_200_500)
    defaults.set(SippedAppTheme.retroCooler.rawValue, forKey: SippedAppTheme.storageKey)
    let sourcePreferences = BrandPreferencesDocument.legacySeedDocument()
    let sourceLayout = FridgeLayoutDocument.defaultDocument(preferences: sourcePreferences)
    let initial = try SippedV4PortablePreferencesSnapshot.capture(
      preferences: sourcePreferences,
      layout: sourceLayout,
      defaults: defaults,
      migrationDate: originalDate
    )
    let container = try SippedStoreConfiguration.makeV4TestContainer()
    _ = try SippedV4PortablePreferencesCopy.copy(initial, to: container)

    // The manual edit advances the same deterministic cloud record that a later import hydrates.
    try PortableAppPreferenceStore.save(
      [SippedAppTheme.storageKey: .text(SippedAppTheme.ocean.rawValue)],
      in: container,
      defaults: defaults,
      at: editDate
    )
    let snapshot = try SippedV4PortablePreferencesSnapshot.capture(from: container)
    let theme = try XCTUnwrap(
      snapshot.appPreferences.first { $0.keyRaw == SippedAppTheme.storageKey }
    )
    XCTAssertEqual(try PortablePreferenceValueDocument.decode(theme.valueData).textValue, "ocean")
    XCTAssertEqual(theme.revision, 1)
    XCTAssertEqual(theme.createdAt, originalDate)
    XCTAssertEqual(theme.updatedAt, editDate)

    let preferences = BrandPreferencesController(document: .legacySeedDocument())
    let layout = FridgeLayoutController(
      document: .defaultDocument(preferences: preferences.document)
    )
    try SippedV4PortablePreferencesHydrator.apply(
      snapshot,
      brandPreferencesController: preferences,
      fridgeLayoutController: layout,
      defaults: defaults
    )
    XCTAssertEqual(defaults.string(forKey: SippedAppTheme.storageKey), "ocean")
  }

  func testManualBrandDefaultsSurviveManagedHydration() throws {
    let defaults = InMemoryUserDefaults()
    let otherBrand = BrandID(rawValue: "another-brand")
    let otherValues = BrandDefaultValues(estimatedPrice: 3, sizeRaw: CanSize.ml500.rawValue)
    var document = BrandDefaultsDocument()
    try document.setValues(otherValues, for: otherBrand)
    defaults.set(try BrandDefaultsStore.encode(document), forKey: BrandDefaultsStore.storageKey)
    let preferences = BrandPreferencesController(document: .legacySeedDocument())
    let layout = FridgeLayoutController(document: .defaultDocument(preferences: preferences.document))
    let initial = try SippedV4PortablePreferencesSnapshot.capture(
      preferences: preferences.document,
      layout: layout.document,
      defaults: defaults
    )
    let container = try SippedStoreConfiguration.makeV4TestContainer()
    _ = try SippedV4PortablePreferencesCopy.copy(initial, to: container)

    let editionID = UUID()
    var edited = BrandDefaultValues(estimatedPrice: 2.75, sizeRaw: CanSize.ml250.rawValue)
    edited.setCanTextureDefault(false, forEditionSyncID: editionID)
    try PortableAppPreferenceStore.setBrandDefaults(edited, for: .monsterEnergy, in: container, defaults: defaults)
    let firstEdit = try SippedV4PortablePreferencesSnapshot.capture(from: container)

    // Removing the texture override must update the same row without losing price or size.
    edited.setCanTextureDefault(nil, forEditionSyncID: editionID)
    try PortableAppPreferenceStore.setBrandDefaults(edited, for: .monsterEnergy, in: container, defaults: defaults)
    let lastEdit = try SippedV4PortablePreferencesSnapshot.capture(from: container)
    let key = PortableAppPreferenceKey.brandDefault(brandIDRaw: BrandID.monsterEnergy.rawValue)
    let original = try XCTUnwrap(firstEdit.appPreferences.first { $0.keyRaw == key })
    let updated = try XCTUnwrap(lastEdit.appPreferences.first { $0.keyRaw == key })
    let firstValues = try XCTUnwrap(PortablePreferenceValueDocument.decode(original.valueData).brandDefaultValue)
    XCTAssertFalse(firstValues.canTextureDefault(forEditionSyncID: editionID, fallback: true))
    XCTAssertEqual(updated.syncID, original.syncID)
    XCTAssertEqual(updated.createdAt, original.createdAt)
    XCTAssertEqual(updated.revision, original.revision + 1)
    XCTAssertEqual(lastEdit.appPreferences.filter { $0.keyRaw != key }, initial.appPreferences)

    // Hydration replaces the stale local projection just as launch and imports do.
    try SippedV4PortablePreferencesHydrator.apply(
      lastEdit,
      brandPreferencesController: preferences,
      fridgeLayoutController: layout,
      defaults: defaults
    )
    XCTAssertEqual(BrandDefaultsStore.values(for: .monsterEnergy, defaults: defaults), edited)
    XCTAssertEqual(BrandDefaultsStore.values(for: otherBrand, defaults: defaults), otherValues)
  }

  func testPortableTogglesAndGroupedResetSurviveHydrationAndStoreReopen() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("sipped-portable-toggle-\(UUID())")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = directory.appendingPathComponent("preferences.store")
    let defaults = InMemoryUserDefaults()
    let destinationDefaults = InMemoryUserDefaults()
    let preferences = BrandPreferencesController(document: .legacySeedDocument())
    let layout = FridgeLayoutController(document: .defaultDocument(preferences: preferences.document))
    destinationDefaults.set(true, forKey: SippedBackgroundMotionPreference.storageKey)

    do {
      let container = try SippedStoreConfiguration.makeV10RecoveryContainer(at: store)
      _ = try SippedV4PortablePreferencesCopy.copy(
        SippedV4PortablePreferencesSnapshot.capture(preferences: preferences.document,
          layout: layout.document, defaults: defaults), to: container
      )
      try PortableAppPreferenceStore.save([
        SippedThemeMode.storageKey: .text(SippedThemeMode.perBrand.rawValue),
        SippedImageTintPreference.enabledStorageKey: .boolean(true),
        SippedImageTintPreference.intensityStorageKey: .decimal(0.75),
        WishlistFeaturePreference.storageKey: .boolean(!WishlistFeaturePreference.defaultValue),
        DailyAppearanceController.enabledStorageKey: .boolean(true),
      ], in: container, defaults: defaults)
      XCTAssertTrue(defaults.bool(forKey: SippedImageTintPreference.enabledStorageKey))
    }

    let reopened = try SippedStoreConfiguration.makeV10RecoveryContainer(at: store)
    func hydrate() throws -> SippedV4PortablePreferencesSnapshot {
      let snapshot = try SippedV4PortablePreferencesSnapshot.capture(from: reopened)
      try SippedV4PortablePreferencesHydrator.apply(snapshot, brandPreferencesController: preferences,
        fridgeLayoutController: layout, defaults: destinationDefaults)
      return snapshot
    }
    let beforeReset = try hydrate()
    XCTAssertEqual(destinationDefaults.string(forKey: SippedThemeMode.storageKey), SippedThemeMode.perBrand.rawValue)
    XCTAssertTrue(destinationDefaults.bool(forKey: SippedImageTintPreference.enabledStorageKey))
    XCTAssertEqual(destinationDefaults.double(forKey: SippedImageTintPreference.intensityStorageKey), 0.75)
    XCTAssertEqual(destinationDefaults.bool(forKey: WishlistFeaturePreference.storageKey), !WishlistFeaturePreference.defaultValue)
    XCTAssertTrue(DailyAppearanceController(defaults: destinationDefaults).isEnabled)

    try PortableAppPreferenceStore.save([
      SippedThemeMode.storageKey: .text(SippedThemeMode.constant.rawValue),
      SippedImageTintPreference.enabledStorageKey: .boolean(false),
      SippedImageTintPreference.intensityStorageKey: .decimal(0.25),
      WishlistFeaturePreference.storageKey: .boolean(WishlistFeaturePreference.defaultValue),
      DailyAppearanceController.enabledStorageKey: .boolean(false),
    ], in: reopened, defaults: defaults)
    let afterReset = try hydrate()
    XCTAssertEqual(afterReset.appPreferences.map(\.syncID), beforeReset.appPreferences.map(\.syncID))
    XCTAssertEqual(afterReset.appPreferences.map(\.revision), beforeReset.appPreferences.map { $0.revision + 1 })
    XCTAssertEqual(destinationDefaults.string(forKey: SippedThemeMode.storageKey), SippedThemeMode.constant.rawValue)
    XCTAssertFalse(destinationDefaults.bool(forKey: SippedImageTintPreference.enabledStorageKey))
    XCTAssertEqual(destinationDefaults.double(forKey: SippedImageTintPreference.intensityStorageKey), 0.25)
    XCTAssertEqual(destinationDefaults.bool(forKey: WishlistFeaturePreference.storageKey), WishlistFeaturePreference.defaultValue)
    XCTAssertFalse(DailyAppearanceController(defaults: destinationDefaults).isEnabled)
    XCTAssertTrue(destinationDefaults.bool(forKey: SippedBackgroundMotionPreference.storageKey))
  }

  func testPreferencesZIPRestoreStagesManagedRowsAndPublishesOnlyAfterSave() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("sipped-portable-restore-\(UUID())")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = directory.appendingPathComponent("preferences.store")
    let archive = directory.appendingPathComponent("preferences.zip")
    let preferences = BrandPreferencesController(document: .legacySeedDocument())
    let layout = FridgeLayoutController(document: .defaultDocument(preferences: preferences.document))
    let oldDefaults = InMemoryUserDefaults()
    let incomingDefaults = InMemoryUserDefaults()
    let appearanceKey = SippedAppearanceMode.storageKey
    let tintKey = SippedImageTintPreference.enabledStorageKey
    let brandKey = PortableAppPreferenceKey.brandDefault(brandIDRaw: BrandID.monsterEnergy.rawValue)
    let removedKey = FlavourTagCloudPreference.storageKey
    let futureKey = "future-preference"
    let incomingBrand = BrandDefaultValues(estimatedPrice: 3.75, sizeRaw: CanSize.ml250.rawValue)
    oldDefaults.set("dark", forKey: appearanceKey)
    oldDefaults.set(false, forKey: tintKey)
    oldDefaults.set(false, forKey: removedKey)
    incomingDefaults.set(true, forKey: tintKey)
    var incomingDefaultsDocument = BrandDefaultsDocument()
    try incomingDefaultsDocument.setValues(incomingBrand, for: .monsterEnergy)
    incomingDefaults.set(try BrandDefaultsStore.encode(incomingDefaultsDocument), forKey: BrandDefaultsStore.storageKey)

    let export = CollectionExporter.makeSnapshot(from: [], tags: [], selection: .preferencesOnly, defaults: incomingDefaults)
    try CollectionExporter.makeZipData(snapshot: export).write(to: archive)
    let analysis = try BackupRestorer.analyze(at: archive, existingCans: [])
    let personalisation = try XCTUnwrap(analysis.export.personalisation)
    let plan = try analysis.makeCommitPlan(replacingIDs: [], replacingExpeditionPackIDs: [], mode: .replace)

    do {
      let destination = try SippedStoreConfiguration.makeV10RecoveryContainer(at: store)
      _ = try SippedV4PortablePreferencesCopy.copy(
        SippedV4PortablePreferencesSnapshot.capture(preferences: preferences.document,
          layout: layout.document, defaults: oldDefaults), to: destination
      )
      // The replacement must remove known omitted keys and leave a future app's row alone.
      let future = try PortableAppPreferenceSeed(keyRaw: futureKey, value: .text("retained"))
      destination.mainContext.insert(SippedSchemaV4.PortableAppPreference(
        syncID: future.syncID, keyRaw: future.keyRaw, valueData: future.valueData
      ))
      try destination.mainContext.save()
      let original = try SippedV4PortablePreferencesSnapshot.capture(from: destination)
      let projection = try XCTUnwrap(personalisation.preparePortableAppPreferences(
        replacingMissing: true, defaults: oldDefaults
      ))

      // Interrupt at the last save guard, after the worker has staged the complete replacement.
      let abort = Mutex(false)
      do {
        _ = try await BackupRestorer.commitInBackground(plan, container: destination,
          portablePreferences: projection.changes,
          willSave: { abort.withLock { $0 = true } },
          shouldAbort: { abort.withLock { $0 } })
        XCTFail("The restore should stop before its durable save")
      } catch BackupRestorer.BackupRestoreError.dataChangedDuringAnalysis {
        XCTAssertEqual(try SippedV4PortablePreferencesSnapshot.capture(from: destination), original)
        XCTAssertFalse(oldDefaults.bool(forKey: tintKey))
        XCTAssertNotNil(oldDefaults.object(forKey: removedKey))
      }

      _ = try await BackupRestorer.commitInBackground(plan, container: destination,
        portablePreferences: projection.changes)
      XCTAssertFalse(oldDefaults.bool(forKey: tintKey), "Staging managed restore does not edit defaults")
      projection.publish(to: oldDefaults)
      XCTAssertTrue(oldDefaults.bool(forKey: tintKey))
      XCTAssertNil(oldDefaults.object(forKey: removedKey))
      XCTAssertEqual(oldDefaults.string(forKey: appearanceKey), "dark")
    }

    let reopened = try SippedStoreConfiguration.makeV10RecoveryContainer(at: store)
    let restored = try SippedV4PortablePreferencesSnapshot.capture(from: reopened)
    XCTAssertEqual(Set(restored.appPreferences.map(\.keyRaw)), [brandKey, tintKey, futureKey])
    let afterRelaunch = InMemoryUserDefaults()
    afterRelaunch.set("light", forKey: appearanceKey)
    try SippedV4PortablePreferencesHydrator.apply(restored, brandPreferencesController: preferences,
      fridgeLayoutController: layout, defaults: afterRelaunch)
    XCTAssertTrue(afterRelaunch.bool(forKey: tintKey))
    XCTAssertEqual(BrandDefaultsStore.values(for: .monsterEnergy, defaults: afterRelaunch), incomingBrand)
    XCTAssertNil(afterRelaunch.object(forKey: futureKey))
    XCTAssertEqual(afterRelaunch.string(forKey: appearanceKey), "light")
  }

  func testV4PortableCaptureRejectsInvalidHydratedLayout() throws {
    let container = try SippedStoreConfiguration.makeV4TestContainer()
    let context = container.mainContext
    context.insert(
      SippedSchemaV4.FridgeLayout(
        syncID: SippedPortablePreferenceIdentity.fridgeLayout(),
        roleRaw: "primary",
        formatVersion: FridgeLayoutDocument.currentFormatVersion,
        layoutVersion: FridgeLayoutDocument.currentLayoutVersion,
        placementsData: Data("not-json".utf8)
      )
    )
    try context.save()

    XCTAssertThrowsError(
      try SippedV4PortablePreferencesSnapshot.capture(from: container)
    )
  }

  private func uuidLessThan(_ lhs: UUID, _ rhs: UUID) -> Bool {
    lhs.uuidString.lowercased() < rhs.uuidString.lowercased()
  }
}
