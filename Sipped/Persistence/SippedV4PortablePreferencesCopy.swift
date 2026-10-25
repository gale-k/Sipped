import Foundation
import SwiftData

// This value-only snapshot extends the V3-to-V4 staging seam without retaining either live store.
// Device-local state is absent by construction and cannot accidentally be inserted into CloudKit.
nonisolated struct SippedV4PortablePreferencesSnapshot: Equatable, Sendable {
  struct BrandRecord: Equatable, Sendable {
    let syncID: UUID
    let createdAt: Date
    let updatedAt: Date
    let revision: Int64
    let preference: BrandPreference
  }

  struct AppPreferenceRecord: Equatable, Sendable {
    let syncID: UUID
    let keyRaw: String
    let valueData: Data
    let createdAt: Date
    let updatedAt: Date
    let revision: Int64

    init(
      seed: PortableAppPreferenceSeed,
      createdAt: Date,
      updatedAt: Date,
      revision: Int64
    ) {
      syncID = seed.syncID
      keyRaw = seed.keyRaw
      valueData = seed.valueData
      self.createdAt = createdAt
      self.updatedAt = updatedAt
      self.revision = revision
    }

    var seed: PortableAppPreferenceSeed {
      get throws {
        try PortableAppPreferenceSeed(
          syncID: syncID,
          keyRaw: keyRaw,
          valueData: valueData
        )
      }
    }
  }

  struct LayoutRecord: Equatable, Sendable {
    let syncID: UUID
    let createdAt: Date
    let updatedAt: Date
    let revision: Int64
    let roleRaw: String
    let formatVersion: Int
    let layoutVersion: Int
    let placementsData: Data
  }

  let brands: [BrandRecord]
  let appPreferences: [AppPreferenceRecord]
  let layout: LayoutRecord
  // One captured timestamp makes app-preference metadata deterministic across interrupted retries.
  let migrationDate: Date

  func hasSameUserValues(as other: Self) -> Bool {
    userValueProjection == other.userValueProjection
  }

  @MainActor
  static func capture(
    preferences: BrandPreferencesDocument,
    layout: FridgeLayoutDocument,
    defaults: UserDefaults,
    migrationDate: Date = .now
  ) throws -> Self {
    let repairedPreferences = preferences.repaired()
    let validatedLayout = try layout.validated()
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]

    let brandRecords = repairedPreferences.brands.map { preference in
      let createdAt = preference.createdAt ?? migrationDate
      let updatedAt = preference.updatedAt ?? createdAt
      var normalisedPreference = preference
      // The bridge has one authoritative copy of mutation metadata. Keeping the file projection
      // aligned prevents hydration from restoring timestamps that disagree with its V4 record.
      normalisedPreference.createdAt = createdAt
      normalisedPreference.updatedAt = updatedAt
      return BrandRecord(
        syncID: SippedPortablePreferenceIdentity.brand(preference.brandIDRaw),
        createdAt: createdAt,
        updatedAt: updatedAt,
        revision: 0,
        preference: normalisedPreference
      )
    }
    return Self(
      brands: brandRecords.sorted {
        $0.preference.brandIDRaw < $1.preference.brandIDRaw
      },
      appPreferences: try PortableAppPreferences.snapshot(defaults: defaults).map {
        AppPreferenceRecord(
          seed: $0,
          createdAt: migrationDate,
          updatedAt: migrationDate,
          revision: 0
        )
      },
      layout: LayoutRecord(
        syncID: SippedPortablePreferenceIdentity.fridgeLayout(),
        createdAt: migrationDate,
        updatedAt: migrationDate,
        revision: 0,
        roleRaw: "primary",
        formatVersion: validatedLayout.formatVersion,
        layoutVersion: validatedLayout.layoutVersion,
        placementsData: try encoder.encode(validatedLayout.placements)
      ),
      migrationDate: migrationDate
    )
  }

  // Portable files and UserDefaults remain the live local editing surface during adoption. Merge
  // their current payloads with the staged V4 metadata so retries preserve unchanged revisions and
  // changed values advance deterministically before the source is frozen for a cloud seed.
  @MainActor
  static func captureRefreshing(
    preferences: BrandPreferencesDocument,
    layout: FridgeLayoutDocument,
    defaults: UserDefaults,
    existingIn container: ModelContainer,
    migrationDate: Date,
    now: Date = .now
  ) throws -> Self {
    let incoming = try capture(
      preferences: preferences,
      layout: layout,
      defaults: defaults,
      migrationDate: migrationDate
    )
    let existing = try capture(from: container)
    var existingBrands: [UUID: BrandRecord] = [:]
    for record in existing.brands {
      guard existingBrands.updateValue(record, forKey: record.syncID) == nil else {
        throw SippedV3ToV4CopyError.duplicateDestinationSyncID(
          entityName: "portable brand preference",
          syncID: record.syncID
        )
      }
    }
    var existingAppPreferences: [UUID: AppPreferenceRecord] = [:]
    for record in existing.appPreferences {
      guard existingAppPreferences.updateValue(record, forKey: record.syncID) == nil else {
        throw SippedV3ToV4CopyError.duplicateDestinationSyncID(
          entityName: "portable app preference",
          syncID: record.syncID
        )
      }
    }

    let brands = incoming.brands.map { record in
      guard let previous = existingBrands[record.syncID] else { return record }
      let changed = brandPayload(record.preference) != brandPayload(previous.preference)
      let updatedAt = changed ? now : previous.updatedAt
      var preference = record.preference
      preference.createdAt = previous.createdAt
      preference.updatedAt = updatedAt
      return BrandRecord(
        syncID: record.syncID,
        createdAt: previous.createdAt,
        updatedAt: updatedAt,
        revision: changed ? nextRevision(after: previous.revision) : previous.revision,
        preference: preference
      )
    }
    let appPreferences = try incoming.appPreferences.map { record in
      guard let previous = existingAppPreferences[record.syncID] else { return record }
      let changed =
        record.keyRaw != previous.keyRaw || record.valueData != previous.valueData
      return AppPreferenceRecord(
        seed: try record.seed,
        createdAt: previous.createdAt,
        updatedAt: changed ? now : previous.updatedAt,
        revision: changed ? nextRevision(after: previous.revision) : previous.revision
      )
    }
    let layoutChanged =
      incoming.layout.roleRaw != existing.layout.roleRaw
      || incoming.layout.formatVersion != existing.layout.formatVersion
      || incoming.layout.layoutVersion != existing.layout.layoutVersion
      || incoming.layout.placementsData != existing.layout.placementsData
    let refreshedLayout = LayoutRecord(
      syncID: incoming.layout.syncID,
      createdAt: existing.layout.createdAt,
      updatedAt: layoutChanged ? now : existing.layout.updatedAt,
      revision:
        layoutChanged ? nextRevision(after: existing.layout.revision) : existing.layout.revision,
      roleRaw: incoming.layout.roleRaw,
      formatVersion: incoming.layout.formatVersion,
      layoutVersion: incoming.layout.layoutVersion,
      placementsData: incoming.layout.placementsData
    )
    return Self(
      brands: brands,
      appPreferences: appPreferences,
      layout: refreshedLayout,
      migrationDate: migrationDate
    )
  }

  @MainActor
  static func capture(from container: ModelContainer) throws -> Self {
    guard !container.mainContext.hasChanges else {
      throw SippedV4PortablePreferencesError.sourceHasPendingChanges
    }
    return try capture(from: ModelContext(container))
  }

  // Used by launch verification with a context created and consumed by its background worker.
  static func capture(from context: ModelContext) throws -> Self {
    let brands = try context.fetch(
      FetchDescriptor<SippedSchemaV4.PortableBrandPreference>()
    ).map { model in
      BrandRecord(
        syncID: model.syncID,
        createdAt: model.createdAt,
        updatedAt: model.updatedAt,
        revision: model.revision,
        preference: BrandPreference(
          brandIDRaw: model.brandIDRaw,
          isEnabled: model.isEnabled,
          isVisibleInFridge: model.isVisibleInFridge,
          logicalOrder: model.logicalOrder,
          selectedThemeRawID: model.selectedThemeRawID,
          selectedCanDesignRawID: model.selectedCanDesignRawID,
          selectedCanDesignSecondaryColourRawID:
            model.selectedCanDesignSecondaryColourRawID,
          showsCanTexture: model.showsCanTexture,
          showsStories: model.showsStories,
          displayName: model.displayName,
          colourHex: model.colourHex,
          symbolName: model.symbolName,
          customEmoji: model.customEmoji,
          brandDescription: model.brandDescription,
          defaultShelfStyleRaw: model.defaultShelfStyleRaw,
          createdAt: model.createdAt,
          updatedAt: model.updatedAt
        )
      )
    }.sorted { $0.preference.brandIDRaw < $1.preference.brandIDRaw }

    let appModels = try context.fetch(
      FetchDescriptor<SippedSchemaV4.PortableAppPreference>()
    )
    let appPreferences = try appModels.map { model in
      guard let valueData = model.valueData else {
        throw SippedV4PortablePreferencesError.incompleteAppPreference(
          keyRaw: model.keyRaw
        )
      }
      return AppPreferenceRecord(
        seed: try PortableAppPreferenceSeed(
          syncID: model.syncID,
          keyRaw: model.keyRaw,
          valueData: valueData
        ),
        createdAt: model.createdAt,
        updatedAt: model.updatedAt,
        revision: model.revision
      )
    }.sorted { $0.keyRaw < $1.keyRaw }

    let layouts = try context.fetch(FetchDescriptor<SippedSchemaV4.FridgeLayout>())
    guard layouts.count == 1, let layout = layouts.first,
      let placementsData = layout.placementsData
    else {
      throw SippedV4PortablePreferencesError.incompleteLayout
    }
    let placements = try JSONDecoder().decode(
      [FridgePlacement].self,
      from: placementsData
    )
    _ = try FridgeLayoutDocument(
      formatVersion: layout.formatVersion,
      layoutVersion: layout.layoutVersion,
      placements: placements
    ).validated()
    // Initial adoption writes every app-preference row at one deterministic migration date. Using
    // that persisted value makes a later local-V4-to-cloud-V4 retry byte-for-byte identical.
    let migrationDate = appModels.map(\.createdAt).min() ?? layout.createdAt
    return Self(
      brands: brands,
      appPreferences: appPreferences,
      layout: LayoutRecord(
        syncID: layout.syncID,
        createdAt: layout.createdAt,
        updatedAt: layout.updatedAt,
        revision: layout.revision,
        roleRaw: layout.roleRaw,
        formatVersion: layout.formatVersion,
        layoutVersion: layout.layoutVersion,
        placementsData: placementsData
      ),
      migrationDate: migrationDate
    )
  }

  private static func brandPayload(_ source: BrandPreference) -> BrandPreference {
    var payload = source
    payload.createdAt = nil
    payload.updatedAt = nil
    return payload
  }

  private static func nextRevision(after revision: Int64) -> Int64 {
    revision == Int64.max ? Int64.max : revision + 1
  }

  private var userValueProjection: UserValueProjection {
    UserValueProjection(
      brands: brands.map {
        BrandUserValue(
          syncID: $0.syncID,
          preference: Self.brandPayload($0.preference)
        )
      }.sorted { $0.syncID.uuidString < $1.syncID.uuidString },
      appPreferences: appPreferences.map {
        AppPreferenceUserValue(
          syncID: $0.syncID,
          keyRaw: $0.keyRaw,
          valueData: $0.valueData
        )
      }.sorted { $0.syncID.uuidString < $1.syncID.uuidString },
      layout: LayoutUserValue(
        syncID: layout.syncID,
        roleRaw: layout.roleRaw,
        formatVersion: layout.formatVersion,
        layoutVersion: layout.layoutVersion,
        placementsData: layout.placementsData
      )
    )
  }

  private struct UserValueProjection: Equatable {
    let brands: [BrandUserValue]
    let appPreferences: [AppPreferenceUserValue]
    let layout: LayoutUserValue
  }

  private struct BrandUserValue: Equatable {
    let syncID: UUID
    let preference: BrandPreference
  }

  private struct AppPreferenceUserValue: Equatable {
    let syncID: UUID
    let keyRaw: String
    let valueData: Data
  }

  private struct LayoutUserValue: Equatable {
    let syncID: UUID
    let roleRaw: String
    let formatVersion: Int
    let layoutVersion: Int
    let placementsData: Data
  }
}

nonisolated struct SippedV4PortablePreferencesCopyReport: Equatable, Sendable {
  let brandCount: Int
  let appPreferenceCount: Int
  let layoutCount: Int
}

// Adoption invokes this writer only after opening a separately named V4 staging or cloud store.
// Tests use the explicit in-memory role and therefore cannot upload their data.
@MainActor
enum SippedV4PortablePreferencesCopy {
  // As with content, initial cloud seeding accepts only absent or exact same-operation portable
  // records. The separately reviewed second-device replacement path intentionally calls `copy`
  // directly and therefore remains an explicit overwrite.
  static func preflightInitialSeed(
    _ snapshot: SippedV4PortablePreferencesSnapshot,
    in destinationContainer: ModelContainer
  ) throws {
    let context = ModelContext(destinationContainer)
    let hasBrands =
      try !context.fetch(FetchDescriptor<SippedSchemaV4.PortableBrandPreference>()).isEmpty
    let hasAppPreferences =
      try !context.fetch(FetchDescriptor<SippedSchemaV4.PortableAppPreference>()).isEmpty
    let hasLayouts =
      try !context.fetch(FetchDescriptor<SippedSchemaV4.FridgeLayout>()).isEmpty
    guard hasBrands || hasAppPreferences || hasLayouts else { return }

    let actual = try SippedV4PortablePreferencesSnapshot.capture(
      from: destinationContainer
    )
    try requireExactExisting(
      actual.brands,
      expected: snapshot.brands,
      entityName: "portable brand preference",
      syncID: \.syncID
    )
    try requireExactExisting(
      actual.appPreferences,
      expected: snapshot.appPreferences,
      entityName: "portable app preference",
      syncID: \.syncID
    )
    try requireExactExisting(
      [actual.layout],
      expected: [snapshot.layout],
      entityName: "fridge layout",
      syncID: \.syncID
    )
  }

  static func copy(
    _ snapshot: SippedV4PortablePreferencesSnapshot,
    to destinationContainer: ModelContainer,
    existingRecordPolicy: SippedV4ExistingRecordWritePolicy = .replace
  ) throws -> SippedV4PortablePreferencesCopyReport {
    let destination = ModelContext(destinationContainer)
    let previousAutosaveEnabled = destination.autosaveEnabled
    destination.autosaveEnabled = false
    var completedWrite = false
    defer {
      destination.autosaveEnabled = previousAutosaveEnabled
      if !completedWrite { destination.rollback() }
    }

    var brandsBySyncID = try indexedBySyncID(
      try destination.fetch(FetchDescriptor<SippedSchemaV4.PortableBrandPreference>()),
      entityName: "portable brand preference",
      syncID: \.syncID
    )
    var appPreferencesBySyncID = try indexedBySyncID(
      try destination.fetch(FetchDescriptor<SippedSchemaV4.PortableAppPreference>()),
      entityName: "portable app preference",
      syncID: \.syncID
    )
    var layoutsBySyncID = try indexedBySyncID(
      try destination.fetch(FetchDescriptor<SippedSchemaV4.FridgeLayout>()),
      entityName: "fridge layout",
      syncID: \.syncID
    )
    let existingBrandIDs = Set(brandsBySyncID.keys)
    let existingAppPreferenceIDs = Set(appPreferencesBySyncID.keys)
    let existingLayoutIDs = Set(layoutsBySyncID.keys)

    for record in snapshot.brands {
      if existingRecordPolicy == .insertOnly, existingBrandIDs.contains(record.syncID) {
        continue
      }
      let model =
        brandsBySyncID[record.syncID]
        ?? {
          let created = SippedSchemaV4.PortableBrandPreference(
            syncID: record.syncID,
            createdAt: record.createdAt,
            updatedAt: record.updatedAt
          )
          destination.insert(created)
          brandsBySyncID[record.syncID] = created
          return created
        }()
      copy(record, to: model)
      model.createdAt = record.createdAt
      model.updatedAt = record.updatedAt
      model.revision = record.revision
    }

    for record in snapshot.appPreferences {
      if existingRecordPolicy == .insertOnly,
        existingAppPreferenceIDs.contains(record.syncID)
      {
        continue
      }
      let model =
        appPreferencesBySyncID[record.syncID]
        ?? {
          let created = SippedSchemaV4.PortableAppPreference(
            syncID: record.syncID,
            createdAt: record.createdAt,
            updatedAt: record.updatedAt,
            revision: record.revision,
            keyRaw: record.keyRaw
          )
          destination.insert(created)
          appPreferencesBySyncID[record.syncID] = created
          return created
        }()
      model.keyRaw = record.keyRaw
      model.valueData = record.valueData
      model.createdAt = record.createdAt
      model.updatedAt = record.updatedAt
      model.revision = record.revision
    }

    let layoutRecord = snapshot.layout
    if existingRecordPolicy == .insertOnly,
      existingLayoutIDs.contains(layoutRecord.syncID)
    {
      try destination.saveWithRollback()
      completedWrite = true
      return SippedV4PortablePreferencesCopyReport(
        brandCount: snapshot.brands.count,
        appPreferenceCount: snapshot.appPreferences.count,
        layoutCount: 1
      )
    }
    let layout =
      layoutsBySyncID[layoutRecord.syncID]
      ?? {
        let created = SippedSchemaV4.FridgeLayout(
          syncID: layoutRecord.syncID,
          createdAt: layoutRecord.createdAt,
          updatedAt: layoutRecord.updatedAt
        )
        destination.insert(created)
        layoutsBySyncID[layoutRecord.syncID] = created
        return created
      }()
    layout.roleRaw = layoutRecord.roleRaw
    layout.formatVersion = layoutRecord.formatVersion
    layout.layoutVersion = layoutRecord.layoutVersion
    layout.placementsData = layoutRecord.placementsData
    layout.createdAt = layoutRecord.createdAt
    layout.updatedAt = layoutRecord.updatedAt
    layout.revision = layoutRecord.revision

    try destination.saveWithRollback()
    completedWrite = true
    return SippedV4PortablePreferencesCopyReport(
      brandCount: snapshot.brands.count,
      appPreferenceCount: snapshot.appPreferences.count,
      layoutCount: 1
    )
  }

  // The explicitly local staging store mirrors the current files/defaults immediately before an
  // initial seed. Removing absent rows is safe only here; a managed cloud import must retain
  // records that may still be arriving asynchronously.
  static func replaceLocalSnapshot(
    _ snapshot: SippedV4PortablePreferencesSnapshot,
    in localContainer: ModelContainer
  ) throws -> SippedV4PortablePreferencesCopyReport {
    _ = try copy(snapshot, to: localContainer)
    let context = ModelContext(localContainer)
    context.autosaveEnabled = false
    let expectedBrandIDs = Set(snapshot.brands.map(\.syncID))
    let expectedAppPreferenceIDs = Set(snapshot.appPreferences.map(\.syncID))
    let expectedLayoutID = snapshot.layout.syncID

    try context.fetch(
      FetchDescriptor<SippedSchemaV4.PortableBrandPreference>()
    ).filter {
      !expectedBrandIDs.contains($0.syncID)
    }.forEach(context.delete)
    try context.fetch(
      FetchDescriptor<SippedSchemaV4.PortableAppPreference>()
    ).filter {
      !expectedAppPreferenceIDs.contains($0.syncID)
    }.forEach(context.delete)
    try context.fetch(
      FetchDescriptor<SippedSchemaV4.FridgeLayout>()
    ).filter {
      $0.syncID != expectedLayoutID
    }.forEach(context.delete)

    try context.saveWithRollback()
    return SippedV4PortablePreferencesCopyReport(
      brandCount: snapshot.brands.count,
      appPreferenceCount: snapshot.appPreferences.count,
      layoutCount: 1
    )
  }

  // Stage only brands actually changed by this local edit. A remote-only row may have arrived
  // since the file projection was read and must never be deleted by a whole-snapshot replacement.
  static func stageBrandChanges(
    from source: BrandPreferencesDocument,
    to updated: BrandPreferencesDocument,
    in context: ModelContext,
    now: Date = .now
  ) throws {
    let models = try context.fetch(FetchDescriptor<SippedSchemaV4.PortableBrandPreference>())
    var bySyncID = try indexedBySyncID(
      models, entityName: "portable brand preference", syncID: \.syncID
    )
    let retainedIDs = Set(updated.brands.map(\.id))
    for removed in source.brands where !retainedIDs.contains(removed.id) {
      if let model = bySyncID[SippedPortablePreferenceIdentity.brand(removed.brandIDRaw)] {
        context.delete(model)
      }
    }
    for preference in updated.brands where source.preference(for: preference.id) != preference {
      let syncID = SippedPortablePreferenceIdentity.brand(preference.brandIDRaw)
      let model: SippedSchemaV4.PortableBrandPreference
      if let existing = bySyncID[syncID] {
        model = existing
        // Preserve immutable identity and creation time while advancing the reconciliation clock.
        model.revision = model.revision == Int64.max ? Int64.max : model.revision + 1
        model.updatedAt = now
      } else {
        model = SippedSchemaV4.PortableBrandPreference(
          syncID: syncID, createdAt: preference.createdAt ?? now,
          updatedAt: preference.updatedAt ?? now
        )
        context.insert(model)
        bySyncID[syncID] = model
      }
      copy(
        .init(syncID: syncID, createdAt: model.createdAt, updatedAt: model.updatedAt,
              revision: model.revision, preference: preference),
        to: model
      )
    }
  }

  // The fridge is one complete logical arrangement. Update only its deterministic record, leaving
  // brand/app preferences alone and preserving hidden or unknown placements in the document.
  static func stageLayoutChange(
    _ document: FridgeLayoutDocument,
    in context: ModelContext,
    now: Date = .now
  ) throws {
    let validated = try document.validated()
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let placementsData = try encoder.encode(validated.placements)
    let bySyncID = try indexedBySyncID(
      context.fetch(FetchDescriptor<SippedSchemaV4.FridgeLayout>()),
      entityName: "fridge layout", syncID: \.syncID
    )
    let syncID = SippedPortablePreferenceIdentity.fridgeLayout()
    let model: SippedSchemaV4.FridgeLayout
    if let existing = bySyncID[syncID] {
      // Identical values do not advance the reconciliation clock, including repeated saves.
      guard existing.roleRaw != "primary"
        || existing.formatVersion != validated.formatVersion
        || existing.layoutVersion != validated.layoutVersion
        || existing.placementsData != placementsData
      else { return }
      model = existing
      model.revision = model.revision == Int64.max ? Int64.max : model.revision + 1
      model.updatedAt = now
    } else {
      model = SippedSchemaV4.FridgeLayout(syncID: syncID, createdAt: now, updatedAt: now)
      context.insert(model)
    }
    model.roleRaw = "primary"
    model.formatVersion = validated.formatVersion
    model.layoutVersion = validated.layoutVersion
    model.placementsData = placementsData
  }

  private static func copy(
    _ record: SippedV4PortablePreferencesSnapshot.BrandRecord,
    to model: SippedSchemaV4.PortableBrandPreference
  ) {
    let preference = record.preference
    model.brandIDRaw = preference.brandIDRaw
    model.isEnabled = preference.isEnabled
    model.isVisibleInFridge = preference.isVisibleInFridge
    model.logicalOrder = preference.logicalOrder
    model.selectedThemeRawID = preference.selectedThemeRawID
    model.selectedCanDesignRawID = preference.selectedCanDesignRawID
    model.selectedCanDesignSecondaryColourRawID =
      preference.selectedCanDesignSecondaryColourRawID
    model.showsCanTexture = preference.showsCanTexture
    model.showsStories = preference.showsStories
    model.displayName = preference.displayName
    model.colourHex = preference.colourHex
    model.symbolName = preference.symbolName
    model.customEmoji = preference.customEmoji
    model.brandDescription = preference.brandDescription
    model.defaultShelfStyleRaw = preference.defaultShelfStyleRaw
  }

  private static func indexedBySyncID<Model>(
    _ models: [Model],
    entityName: String,
    syncID: KeyPath<Model, UUID>
  ) throws -> [UUID: Model] {
    var result: [UUID: Model] = [:]
    for model in models {
      let value = model[keyPath: syncID]
      guard result[value] == nil else {
        throw SippedV3ToV4CopyError.duplicateDestinationSyncID(
          entityName: entityName,
          syncID: value
        )
      }
      result[value] = model
    }
    return result
  }

  private static func requireExactExisting<Record: Equatable>(
    _ actual: [Record],
    expected: [Record],
    entityName: String,
    syncID: KeyPath<Record, UUID>
  ) throws {
    var expectedBySyncID: [UUID: Record] = [:]
    for record in expected {
      let value = record[keyPath: syncID]
      guard expectedBySyncID.updateValue(record, forKey: value) == nil else {
        throw SippedV3ToV4CopyError.duplicateDestinationSyncID(
          entityName: "source \(entityName)",
          syncID: value
        )
      }
    }
    var observed: Set<UUID> = []
    for record in actual {
      let value = record[keyPath: syncID]
      guard observed.insert(value).inserted else {
        throw SippedV3ToV4CopyError.duplicateDestinationSyncID(
          entityName: entityName,
          syncID: value
        )
      }
      guard expectedBySyncID[value] == record else {
        throw SippedV3ToV4CopyError.conflictingDestinationRecord(
          entityName: entityName,
          syncID: value
        )
      }
    }
  }
}

nonisolated enum SippedV4PortablePreferencesError: LocalizedError, Equatable {
  case sourceHasPendingChanges
  case incompleteAppPreference(keyRaw: String)
  case incompleteLayout

  var errorDescription: String? {
    switch self {
    case .sourceHasPendingChanges:
      "The V4 store has unsaved portable-preference changes."
    case .incompleteAppPreference(let keyRaw):
      "The portable preference \(keyRaw) has not finished arriving from iCloud."
    case .incompleteLayout:
      "The portable fridge layout has not finished arriving from iCloud."
    }
  }
}
