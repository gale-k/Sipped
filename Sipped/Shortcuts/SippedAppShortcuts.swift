import AppIntents
import Foundation

// System discovery receives only these scalar entities, never models, recipes or drink content.
nonisolated struct SippedShortcutBrand: AppEntity {
  static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Brand")
  static var defaultQuery = SippedShortcutBrandQuery()
  let id: String
  let name: String
  var isAvailable = true

  static var allEnabled: Self { Self(id: "all-enabled", name: String(localized: "All Enabled")) }

  var displayRepresentation: DisplayRepresentation {
    DisplayRepresentation(title: "\(name)",
      subtitle: isAvailable ? nil : "Unavailable brand — review in Sipped")
  }

  var scope: BrandScope { id == Self.allEnabled.id ? .allEnabled : .brand(BrandID(rawValue: id)) }
}

nonisolated struct SippedShortcutBrandQuery: EntityStringQuery {
  var store = SippedShortcutCatalogStore.appStore()

  func entities(for identifiers: [String]) async throws -> [SippedShortcutBrand] {
    let catalog = store?.load()
    return identifiers.map { id in
      if id == SippedShortcutBrand.allEnabled.id { return .allEnabled }
      let brand = catalog?.brands.first { $0.id == id }
      // Retain a configured ID even when stale, disabled or missing, so execution reaches the
      // app's explicit recovery instead of silently substituting All Enabled or another brand.
      return SippedShortcutBrand(id: id, name: brand?.name ?? String(localized: "Unavailable brand"),
        isAvailable: brand?.isAvailable == true)
    }
  }

  func suggestedEntities() async throws -> [SippedShortcutBrand] {
    [.allEnabled] + (store?.load()?.brands.filter(\.isAvailable).map {
      SippedShortcutBrand(id: $0.id, name: $0.name)
    } ?? [])
  }

  func entities(matching string: String) async throws -> [SippedShortcutBrand] {
    // Return every matching identity; App Intents owns disambiguation of equal names.
    try await suggestedEntities().filter { $0.name.localizedStandardContains(string) }
  }
}

nonisolated struct SippedShortcutShelf: AppEntity {
  static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Smart Shelf")
  static var defaultQuery = SippedShortcutShelfQuery()
  let id: UUID
  let name: String
  let scopeName: String
  var isAvailable = true

  var displayRepresentation: DisplayRepresentation {
    // A short stable identity distinguishes shelves with equal names even within the same scope.
    let detail = "\(scopeName) · \(id.uuidString.prefix(8))"
    return DisplayRepresentation(title: "\(name)", subtitle: isAvailable
      ? "\(detail)" : "Unavailable — \(detail)")
  }
}

nonisolated struct SippedShortcutShelfQuery: EntityStringQuery {
  var store = SippedShortcutCatalogStore.appStore()

  func entities(for identifiers: [UUID]) async throws -> [SippedShortcutShelf] {
    let catalog = store?.load()
    return identifiers.map { id in
      let shelf = catalog?.shelves.first { $0.id == id }
      return SippedShortcutShelf(id: id, name: shelf?.name ?? String(localized: "Unavailable shelf"),
        scopeName: shelf?.scopeName ?? String(localized: "Open Sipped to review"),
        isAvailable: shelf?.isAvailable == true)
    }
  }

  func suggestedEntities() async throws -> [SippedShortcutShelf] {
    store?.load()?.shelves.filter(\.isAvailable).map {
      SippedShortcutShelf(id: $0.id, name: $0.name, scopeName: $0.scopeName)
    } ?? []
  }

  func entities(matching string: String) async throws -> [SippedShortcutShelf] {
    try await suggestedEntities().filter { $0.name.localizedStandardContains(string) }
  }
}

// These intents live exclusively in the main app bundle. Immediate foreground mode keeps all
// camera/presentation work in the app; perform only queues a value route and never saves a drink.
nonisolated struct ScanSippedBarcodeIntent: AppIntent {
  static let title: LocalizedStringResource = "Scan a Barcode"
  static let description = IntentDescription("Open Sipped's barcode scanner. Review the result or enter digits manually.")
  static let supportedModes: IntentModes = .foreground(.immediate)

  @MainActor func perform() async throws -> some IntentResult {
    AppRouteInbox.shared.enqueueShortcut(.init(selectedTab: .home, scope: .allEnabled,
      presentation: .scanBarcode))
    return .result()
  }
}

nonisolated struct LogSippedDrinkIntent: AppIntent {
  static let title: LocalizedStringResource = "Log a Drink"
  static let description = IntentDescription("Open an editable new drink in Sipped. Only Save creates a drink.")
  static let supportedModes: IntentModes = .foreground(.immediate)

  @Parameter(title: "Brand", description: "Optional enabled brand. Leave empty for All Enabled.")
  var brand: SippedShortcutBrand?

  static var parameterSummary: some ParameterSummary {
    Summary("Log a drink") { \.$brand }
  }

  @MainActor func perform() async throws -> some IntentResult {
    AppRouteInbox.shared.enqueueShortcut(.init(selectedTab: .home, scope: brand?.scope ?? .allEnabled,
      presentation: .newDrink))
    return .result()
  }
}

nonisolated struct OpenSippedSmartShelfIntent: AppIntent {
  static let title: LocalizedStringResource = "Open Smart Shelf"
  static let description = IntentDescription("Open the latest saved Smart Shelf in Sipped. Unavailable shelves keep their identity for review.")
  static let supportedModes: IntentModes = .foreground(.immediate)

  @Parameter(title: "Smart Shelf", requestValueDialog: "Which Smart Shelf would you like to open?")
  var shelf: SippedShortcutShelf

  static var parameterSummary: some ParameterSummary { Summary("Open \(\.$shelf)") }

  @MainActor func perform() async throws -> some IntentResult {
    AppRouteInbox.shared.enqueueShortcut(.smartShelf(shelf.id))
    return .result()
  }
}

nonisolated struct SippedAppShortcuts: AppShortcutsProvider {
  static var shortcutTileColor: ShortcutTileColor { .teal }

  static var appShortcuts: [AppShortcut] {
    AppShortcut(intent: ScanSippedBarcodeIntent(), phrases: [
      "Scan a barcode with \(.applicationName)", "Scan a drink in \(.applicationName)"
    ], shortTitle: "Scan a Barcode", systemImageName: "barcode.viewfinder")
    AppShortcut(intent: LogSippedDrinkIntent(), phrases: [
      "Log a drink in \(.applicationName)", "Add a drink to \(.applicationName)"
    ], shortTitle: "Log a Drink", systemImageName: "plus.circle")
    AppShortcut(intent: OpenSippedSmartShelfIntent(), phrases: [
      "Open a Smart Shelf in \(.applicationName)", "Open \(\.$shelf) in \(.applicationName)"
    ], shortTitle: "Open Smart Shelf", systemImageName: "books.vertical")
  }
}
