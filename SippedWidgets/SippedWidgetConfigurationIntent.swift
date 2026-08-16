import AppIntents
import Foundation

// The entity contains only the opaque scope ID and display metadata needed by WidgetKit's editor.
// Timeline generation always resolves that ID against the newest snapshot instead of trusting it.
struct SippedWidgetScopeEntity: AppEntity {
  static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Brand")
  static var defaultQuery = SippedWidgetScopeQuery()

  let id: String
  let name: String

  var displayRepresentation: DisplayRepresentation {
    DisplayRepresentation(title: "\(name)")
  }

  static let allEnabled = SippedWidgetScopeEntity(
    id: SippedWidgetScopeID.allEnabled,
    name: "All Enabled"
  )
}

// Suggestions are intentionally narrow: All Enabled plus enabled, available user brands. Existing
// disabled selections still resolve by identifier so their widget can explain that state safely.
struct SippedWidgetScopeQuery: EntityQuery {
  func entities(for identifiers: [SippedWidgetScopeEntity.ID]) async throws
    -> [SippedWidgetScopeEntity]
  {
    let snapshot = currentSnapshot
    return identifiers.map { identifier in
      if identifier == SippedWidgetScopeID.allEnabled { return .allEnabled }
      guard let brandIDRaw = SippedWidgetScopeID.brandIDRaw(from: identifier),
        let brand = snapshot?.brands.first(where: { $0.id == brandIDRaw })
      else {
        return SippedWidgetScopeEntity(id: identifier, name: "Unavailable brand")
      }
      return entity(for: brand)
    }
  }

  func suggestedEntities() async throws -> [SippedWidgetScopeEntity] {
    let brands = currentSnapshot?.brands
      .filter { $0.isEnabled && $0.isAvailable }
      .map(entity(for:)) ?? []
    return [.allEnabled] + brands
  }

  func defaultResult() async -> SippedWidgetScopeEntity? {
    .allEnabled
  }

  private var currentSnapshot: SippedWidgetSnapshot? {
    guard case .available(let snapshot) = SippedWidgetSnapshotStore.appGroupStore().load() else {
      return nil
    }
    return snapshot
  }

  private func entity(for brand: SippedWidgetBrandSnapshot) -> SippedWidgetScopeEntity {
    SippedWidgetScopeEntity(
      id: SippedWidgetScopeID.brand(brand.id),
      name: brand.isEnabled && brand.isAvailable
        ? brand.displayName
        : "\(brand.displayName) (Unavailable)"
    )
  }
}

// All three MVP widgets share the same one-parameter configuration contract, keeping brand
// identity and unavailable-state handling consistent across their separately persisted instances.
struct SippedWidgetConfigurationIntent: WidgetConfigurationIntent {
  static var title: LocalizedStringResource = "Sipped Scope"
  static var description = IntentDescription("Choose All Enabled or one enabled brand.")

  @Parameter(title: "Brand")
  var scope: SippedWidgetScopeEntity?
}
