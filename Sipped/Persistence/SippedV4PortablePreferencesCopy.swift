import Foundation
import SwiftData

// This value-only snapshot extends the V3-to-V4 staging seam without retaining either live store.
// Device-local state is absent by construction and cannot accidentally be inserted into CloudKit.
nonisolated struct SippedV4PortablePreferencesSnapshot: Sendable {
  struct BrandRecord: Sendable {
    let syncID: UUID
    let createdAt: Date
    let updatedAt: Date
    let preference: BrandPreference
  }

  struct LayoutRecord: Sendable {
    let syncID: UUID
    let createdAt: Date
    let updatedAt: Date
    let roleRaw: String
    let formatVersion: Int
    let layoutVersion: Int
    let placementsData: Data
  }

  let brands: [BrandRecord]
  let appPreferences: [PortableAppPreferenceSeed]
  let layout: LayoutRecord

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
      return BrandRecord(
        syncID: SippedPortablePreferenceIdentity.brand(preference.brandIDRaw),
        createdAt: createdAt,
        updatedAt: preference.updatedAt ?? createdAt,
        preference: preference
      )
    }
    return Self(
      brands: brandRecords.sorted {
        $0.preference.brandIDRaw < $1.preference.brandIDRaw
      },
      appPreferences: try PortableAppPreferences.snapshot(defaults: defaults),
      layout: LayoutRecord(
        syncID: SippedPortablePreferenceIdentity.fridgeLayout(),
        createdAt: migrationDate,
        updatedAt: migrationDate,
        roleRaw: "primary",
        formatVersion: validatedLayout.formatVersion,
        layoutVersion: validatedLayout.layoutVersion,
        placementsData: try encoder.encode(validatedLayout.placements)
      )
    )
  }
}

nonisolated struct SippedV4PortablePreferencesCopyReport: Equatable, Sendable {
  let brandCount: Int
  let appPreferenceCount: Int
  let layoutCount: Int
}

// Issue #150 will invoke this writer only after opening a fresh V4 staging or cloud store. Tests use
// the explicit in-memory role, so adding the private production factory cannot upload their data.
@MainActor
enum SippedV4PortablePreferencesCopy {
  static func copy(
    _ snapshot: SippedV4PortablePreferencesSnapshot,
    to destinationContainer: ModelContainer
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

    for record in snapshot.brands {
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
    }

    for record in snapshot.appPreferences {
      let model =
        appPreferencesBySyncID[record.syncID]
        ?? {
          let created = SippedSchemaV4.PortableAppPreference(
            syncID: record.syncID,
            keyRaw: record.keyRaw
          )
          destination.insert(created)
          appPreferencesBySyncID[record.syncID] = created
          return created
        }()
      model.keyRaw = record.keyRaw
      model.valueData = record.valueData
    }

    let layoutRecord = snapshot.layout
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

    try destination.saveWithRollback()
    completedWrite = true
    return SippedV4PortablePreferencesCopyReport(
      brandCount: snapshot.brands.count,
      appPreferenceCount: snapshot.appPreferences.count,
      layoutCount: 1
    )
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
}
