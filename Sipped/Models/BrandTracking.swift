import Foundation
import SwiftData

// A tracking context is the only supported input for creating a new user record. It carries
// stable identity and optional catalogue facts, but deliberately contains no personal state.
nonisolated struct TrackingRecordContext: Hashable, Sendable {
  let brandID: BrandID
  let catalogueDrinkID: String?
  let factualName: String?
  let aliases: [String]
  let supportedSizesMillilitres: [Int]
  let verifiedNutrition: [VerifiedNutrition]

  init(
    brandID: BrandID,
    catalogueDrinkID: String? = nil,
    factualName: String? = nil,
    aliases: [String] = [],
    supportedSizesMillilitres: [Int] = [],
    verifiedNutrition: [VerifiedNutrition] = []
  ) {
    self.brandID = brandID
    self.catalogueDrinkID = catalogueDrinkID
    self.factualName = factualName
    self.aliases = aliases
    self.supportedSizesMillilitres = supportedSizesMillilitres
    self.verifiedNutrition = verifiedNutrition
  }

  static func catalogue(
    key: DrinkKey,
    definition: DrinkDefinition
  ) -> TrackingRecordContext {
    TrackingRecordContext(
      brandID: key.brandID,
      catalogueDrinkID: key.catalogueDrinkID,
      factualName: definition.factualName,
      aliases: definition.aliases,
      supportedSizesMillilitres: definition.supportedSizesMillilitres,
      verifiedNutrition: definition.nutrition
    )
  }

  // Monster remains user-managed until a separate catalogue exists, but callers still state that
  // identity explicitly instead of relying on Can's migration-compatible storage default.
  static let monsterUserManaged = TrackingRecordContext(brandID: .monsterEnergy)

  var preferredSizeMillilitres: Int? {
    supportedSizesMillilitres.sorted().first
  }

  func exactNutrition(for sizeMillilitres: Int?) -> VerifiedNutrition? {
    guard let sizeMillilitres else { return nil }
    return verifiedNutrition.first { $0.sizeMillilitres == sizeMillilitres }
  }
}

extension TrackingRecordContext {
  @MainActor
  init(can: Can) {
    self.init(
      brandID: can.resolvedBrandID,
      catalogueDrinkID: can.catalogueDrinkIDRaw,
      factualName: can.name,
      aliases: can.aliases ?? []
    )
  }
}

// These snapshots are intentionally scalar and Sendable. History, rating and shelf aggregates can
// be calculated without retaining SwiftData models or loading a brand catalogue.
nonisolated struct BrandTrackingSnapshot: Hashable, Sendable {
  let brandID: BrandID
  let backupID: UUID
  let status: CanStatus
  let rating: Double
  let isFavourite: Bool
  let dateAdded: Date
  let dateBought: Date?
  let dateDrank: Date?
  let explicitPrice: Double?
  let explicitCaffeineMilligrams: Int?
  let explicitTaurineMilligrams: Int?
  let explicitSugarGrams: Int?

  var activityDate: Date {
    switch status {
    case .drank: dateDrank ?? dateBought ?? dateAdded
    case .bought: dateBought ?? dateAdded
    case .wishlist: dateAdded
    }
  }
}

extension BrandTrackingSnapshot {
  @MainActor
  init(can: Can) {
    self.init(
      brandID: can.resolvedBrandID,
      backupID: can.backupID,
      status: can.status,
      rating: can.rating,
      isFavourite: can.isFavourite,
      dateAdded: can.dateAdded,
      dateBought: can.dateBought,
      dateDrank: can.dateDrank,
      explicitPrice: can.customPrice,
      explicitCaffeineMilligrams: can.customCaffeineMilligrams,
      explicitTaurineMilligrams: can.customTaurineMilligrams,
      explicitSugarGrams: can.customSugarGrams
    )
  }
}

nonisolated struct BrandTrackingAggregate: Equatable, Sendable {
  let recordCount: Int
  let drankCount: Int
  let boughtCount: Int
  let wishlistCount: Int
  let favouriteCount: Int
  let ratedCount: Int
  let averageRating: Double?
  // Totals contain explicit personal values only. A missing Red Bull value must not silently use
  // Monster's legacy global defaults and become misleading in an all-brand report.
  let knownSpend: Double
  let spendRecordCount: Int
  let knownCaffeineMilligrams: Int
  let caffeineRecordCount: Int
}

nonisolated enum BrandTrackingCalculator {
  static func scopedSnapshots(
    _ snapshots: [BrandTrackingSnapshot],
    scope: BrandScope,
    preferences: BrandPreferencesDocument
  ) -> [BrandTrackingSnapshot] {
    snapshots.filter { scope.includes(brandID: $0.brandID, preferences: preferences) }
  }

  static func aggregate(_ snapshots: [BrandTrackingSnapshot]) -> BrandTrackingAggregate {
    let ratings = snapshots.map(\.rating).filter { $0 > 0 }
    let prices = snapshots.compactMap(\.explicitPrice)
    let caffeine = snapshots.compactMap(\.explicitCaffeineMilligrams)
    return BrandTrackingAggregate(
      recordCount: snapshots.count,
      drankCount: snapshots.count { $0.status == .drank },
      boughtCount: snapshots.count { $0.status == .bought },
      wishlistCount: snapshots.count { $0.status == .wishlist },
      favouriteCount: snapshots.count(where: \.isFavourite),
      ratedCount: ratings.count,
      averageRating: ratings.isEmpty ? nil : ratings.reduce(0, +) / Double(ratings.count),
      knownSpend: prices.reduce(0, +),
      spendRecordCount: prices.count,
      knownCaffeineMilligrams: caffeine.reduce(0, +),
      caffeineRecordCount: caffeine.count
    )
  }
}

nonisolated enum BrandTrackingPolicy {
  // Catalogue-backed drinks already carry a factual edition. Monster's existing user-managed flow
  // keeps its required edition tag until a Monster catalogue can replace that legacy convention.
  static func requiresEditionTag(context: TrackingRecordContext) -> Bool {
    context.brandID == .monsterEnergy && context.catalogueDrinkID == nil
  }

  static func tagBrandIDRaw(kind: TagKind, context: TrackingRecordContext) -> String? {
    kind == .special ? nil : context.brandID.rawValue
  }

  static func validatesMutation(recordBrandID: BrandID, context: TrackingRecordContext) -> Bool {
    recordBrandID == context.brandID
  }
}

// A direct in-app tap can safely distinguish malformed legacy records that share a durable ID by
// retaining SwiftData's store-local identity for the lifetime of the navigation stack. The hint is
// never encoded into URLs, notification payloads or saved startup state.
@MainActor
struct TrackingRouteSelectionHint: Equatable {
  let brandID: BrandID
  let backupID: UUID
  let persistentModelID: PersistentIdentifier

  init(can: Can) {
    brandID = can.resolvedBrandID
    backupID = can.backupID
    persistentModelID = can.persistentModelID
  }
}

// Routes without a matching in-session hint intentionally fail closed when malformed data contains
// duplicate durable IDs. Choosing `.first` would make edit/delete target an arbitrary user record.
@MainActor
func uniqueTrackingRecord(
  brandID: BrandID,
  backupID: UUID,
  selectionHint: TrackingRouteSelectionHint? = nil,
  in cans: [Can]
) -> Can? {
  let matches = cans.filter {
    $0.resolvedBrandID == brandID && $0.backupID == backupID
  }
  if matches.count == 1 { return matches[0] }
  guard matches.count > 1,
        let selectionHint,
        selectionHint.brandID == brandID,
        selectionHint.backupID == backupID else {
    return nil
  }
  return matches.first { $0.persistentModelID == selectionHint.persistentModelID }
}

// Previous/next navigation is ordered by store-local identity because UUID order cannot distinguish
// malformed legacy duplicates. The durable route still uses backupID; the selected object supplies
// the matching in-session hint when the user moves between records.
@MainActor
func uniqueTrackingRecords(
  brandID: BrandID,
  preferredPersistentIDOrder: [PersistentIdentifier],
  in cans: [Can]
) -> [Can] {
  let scopedCans = cans.filter { $0.resolvedBrandID == brandID }
  let byPersistentID = Dictionary(uniqueKeysWithValues: scopedCans.map {
    ($0.persistentModelID, $0)
  })
  let ordered = preferredPersistentIDOrder.compactMap { byPersistentID[$0] }
  if !ordered.isEmpty { return ordered }
  return scopedCans.sorted {
    if $0.dateAdded != $1.dateAdded { return $0.dateAdded < $1.dateAdded }
    if $0.backupID != $1.backupID {
      return $0.backupID.uuidString < $1.backupID.uuidString
    }
    return String(describing: $0.persistentModelID) < String(describing: $1.persistentModelID)
  }
}

nonisolated enum TrackingActivityKind: String, Codable, CaseIterable, Sendable {
  case created
  case edited
  case deleted
  case statusChanged = "status-changed"
  case ratingChanged = "rating-changed"
  case favouriteChanged = "favourite-changed"
  case noteChanged = "note-changed"

  var displayName: String {
    switch self {
    case .created: "Started tracking"
    case .edited: "Updated details"
    case .deleted: "Deleted tracking record"
    case .statusChanged: "Changed status"
    case .ratingChanged: "Changed rating"
    case .favouriteChanged: "Changed favourite"
    case .noteChanged: "Updated note"
    }
  }
}

nonisolated enum TrackingActivitySource: Equatable, Sendable {
  case user
  // Migration, import rebaseline, onboarding and preference changes use this source. Keeping it
  // explicit prevents a future bulk operation from presenting itself as fresh personal activity.
  case silentSystem
}

nonisolated struct TrackingActivityEvent: Codable, Equatable, Identifiable, Sendable {
  let id: UUID
  let brandIDRaw: String
  let backupID: UUID
  let timestamp: Date
  let kind: TrackingActivityKind
  let drinkNameSnapshot: String
  let statusRaw: String?

  var brandID: BrandID { BrandID(rawValue: brandIDRaw) }

  init(
    id: UUID = UUID(),
    brandID: BrandID,
    backupID: UUID,
    timestamp: Date = .now,
    kind: TrackingActivityKind,
    drinkNameSnapshot: String,
    statusRaw: String? = nil
  ) {
    self.id = id
    self.brandIDRaw = brandID.rawValue
    self.backupID = backupID
    self.timestamp = timestamp
    self.kind = kind
    self.drinkNameSnapshot = drinkNameSnapshot
    self.statusRaw = statusRaw
  }
}

nonisolated struct TrackingActivityDocument: Codable, Equatable, Sendable {
  static let currentFormatVersion = 1
  var formatVersion: Int = currentFormatVersion
  var events: [TrackingActivityEvent] = []
}

extension Notification.Name {
  static let sippedTrackingActivityDidChange = Notification.Name(
    "SippedTrackingActivityDidChange"
  )
}

// Activity is a local, versioned audit trail of successful user actions. It is separate from Can
// so re-enabling a brand or replaying a migration cannot mutate record dates or manufacture events.
actor TrackingActivityStore {
  static let shared = TrackingActivityStore()
  private static let maximumEventCount = 500

  private let fileURL: URL?
  private var document: TrackingActivityDocument
  private var loadFailureDescription: String?

  init(fileURL: URL? = TrackingActivityStore.liveFileURL()) {
    self.fileURL = fileURL
    if let fileURL, FileManager.default.fileExists(atPath: fileURL.path) {
      do {
        let decoded = try JSONDecoder().decode(
          TrackingActivityDocument.self,
          from: Data(contentsOf: fileURL)
        )
        guard decoded.formatVersion == TrackingActivityDocument.currentFormatVersion else {
          throw CocoaError(.fileReadUnknown)
        }
        document = decoded
        loadFailureDescription = nil
      } catch {
        // A corrupt or future document is recovery evidence. Keep it untouched and fail closed
        // instead of replacing it with an empty ledger on the next user action.
        document = TrackingActivityDocument()
        loadFailureDescription = error.localizedDescription
      }
    } else {
      document = TrackingActivityDocument()
      loadFailureDescription = nil
    }
  }

  func record(
    _ event: TrackingActivityEvent,
    source: TrackingActivitySource = .user
  ) throws {
    guard source == .user else { return }
    guard loadFailureDescription == nil else {
      throw CocoaError(.fileWriteUnknown)
    }
    var staged = document
    staged.events.append(event)
    staged.events.sort { lhs, rhs in
      if lhs.timestamp != rhs.timestamp { return lhs.timestamp > rhs.timestamp }
      return lhs.id.uuidString < rhs.id.uuidString
    }
    if staged.events.count > Self.maximumEventCount {
      staged.events.removeLast(staged.events.count - Self.maximumEventCount)
    }
    // Publish in-memory state only after the complete file write succeeds. A failed disk write can
    // therefore never leak an event into a later successful transaction.
    try persist(staged)
    document = staged
    Task { @MainActor in
      NotificationCenter.default.post(name: .sippedTrackingActivityDidChange, object: nil)
    }
  }

  func events(
    scope: BrandScope,
    preferences: BrandPreferencesDocument
  ) -> [TrackingActivityEvent] {
    document.events.filter {
      scope.includes(brandID: $0.brandID, preferences: preferences)
    }.sorted { $0.timestamp > $1.timestamp }
  }

  func snapshot() -> TrackingActivityDocument { document }

  private func persist(_ document: TrackingActivityDocument) throws {
    guard let fileURL else { return }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    let data = try encoder.encode(document)
    guard try JSONDecoder().decode(TrackingActivityDocument.self, from: data) == document else {
      throw CocoaError(.fileWriteUnknown)
    }
    try FileManager.default.createDirectory(
      at: fileURL.deletingLastPathComponent(),
      withIntermediateDirectories: true
    )
    try data.write(to: fileURL, options: .atomic)
  }

  private static func liveFileURL() -> URL? {
    guard let root = try? FileManager.default.url(
      for: .applicationSupportDirectory,
      in: .userDomainMask,
      appropriateFor: nil,
      create: true
    ) else { return nil }
    return root
      .appendingPathComponent("Sipped", isDirectory: true)
      .appendingPathComponent("Preferences", isDirectory: true)
      .appendingPathComponent("tracking-activity-v1.json")
  }
}
