import Combine
import Foundation

// Stable tab identifiers replace integer tags at the root while retaining the familiar five-tab
// order. Raw values are persisted, so future visual reordering cannot change restored identity.
nonisolated enum AppTab: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
  case home
  case log
  case random
  case stats
  case settings

  var id: String { rawValue }

  var title: String {
    switch self {
    case .home: "Home"
    case .log: "Log"
    case .random: "Random"
    case .stats: "Stats"
    case .settings: "Settings"
    }
  }

  var systemImage: String {
    switch self {
    case .home: "refrigerator.fill"
    case .log: "calendar.badge.clock"
    case .random: "shuffle"
    case .stats: "chart.bar.xaxis"
    case .settings: "gearshape.fill"
    }
  }
}

// Startup behaviour is stored by stable raw value inside BrandPreferencesDocument. Nil or an
// unknown future value always resolves to Always Fridge rather than guessing a destination.
nonisolated enum AppStartupMode: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
  case alwaysFridge = "always-fridge"
  case lastBrand = "last-brand"
  case lastDestination = "last-destination"

  var id: String { rawValue }

  var title: String {
    switch self {
    case .alwaysFridge: "Always Fridge"
    case .lastBrand: "Last Brand"
    case .lastDestination: "Last Destination"
    }
  }

  var explanation: String {
    switch self {
    case .alwaysFridge: "Start on the Home fridge every time."
    case .lastBrand: "Open the last enabled brand at its collection."
    case .lastDestination: "Restore the last valid tab and destination."
    }
  }
}

// Every route contains only durable scalar identity. SwiftData model objects and display names
// never enter NavigationPath, persistence, notification payloads or future deep links.
nonisolated enum AppRoute: Hashable, Sendable {
  case brandCollection(BrandID)
  case allEnabledCollection
  case catalogueDrink(DrinkKey)
  case drink(brandID: BrandID, backupID: UUID)
  case expeditions(BrandID)
  case expeditionPack(brandID: BrandID, instanceID: UUID)
  case globalDrinkLinks(BrandID)
  case missingData(brandID: BrandID, categoryRaw: String)
  case brandManagement
  case monthlyReport(BrandScope)
  case yearInReview(BrandScope)
  case sillyStats(BrandScope)
  case achievements(BrandScope)

  var brandID: BrandID? {
    switch self {
    case .brandCollection(let brandID), .expeditions(let brandID),
      .globalDrinkLinks(let brandID):
      brandID
    case .catalogueDrink(let key):
      key.brandID
    case .drink(let brandID, _), .expeditionPack(let brandID, _):
      brandID
    case .missingData(let brandID, _):
      brandID
    case .allEnabledCollection, .brandManagement:
      nil
    case .monthlyReport(let scope), .yearInReview(let scope), .sillyStats(let scope),
      .achievements(let scope):
      scope.brandID
    }
  }

  var scope: BrandScope? {
    switch self {
    case .allEnabledCollection:
      .allEnabled
    case .monthlyReport(let scope), .yearInReview(let scope), .sillyStats(let scope),
      .achievements(let scope):
      scope
    default:
      brandID.map(BrandScope.brand)
    }
  }

  var isDrink: Bool {
    if case .drink = self { return true }
    return false
  }
}

// Explicit coding keys make the local route contract readable and stable across enum evolution.
// Unknown kinds fail closed so startup validation can fall back to the fridge.
extension AppRoute: Codable {
  private enum CodingKeys: String, CodingKey {
    case kind
    case brandID
    case backupID
    case instanceID
    case categoryRaw
    case catalogueDrinkID
    case scope
  }

  private enum Kind: String, Codable {
    case brandCollection = "brand-collection"
    case allEnabledCollection = "all-enabled-collection"
    case catalogueDrink = "catalogue-drink"
    case drink
    case expeditions
    case expeditionPack = "expedition-pack"
    case globalDrinkLinks = "global-drink-links"
    case missingData = "missing-data"
    case brandManagement = "brand-management"
    case monthlyReport = "monthly-report"
    case yearInReview = "year-in-review"
    case sillyStats = "silly-stats"
    case achievements
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    switch try container.decode(Kind.self, forKey: .kind) {
    case .brandCollection:
      self = .brandCollection(try container.decode(BrandID.self, forKey: .brandID))
    case .allEnabledCollection:
      self = .allEnabledCollection
    case .catalogueDrink:
      self = .catalogueDrink(
        DrinkKey(
          brandID: try container.decode(BrandID.self, forKey: .brandID),
          catalogueDrinkID: try container.decode(String.self, forKey: .catalogueDrinkID)
        )
      )
    case .drink:
      self = .drink(
        brandID: try container.decode(BrandID.self, forKey: .brandID),
        backupID: try container.decode(UUID.self, forKey: .backupID)
      )
    case .expeditions:
      self = .expeditions(try container.decode(BrandID.self, forKey: .brandID))
    case .expeditionPack:
      self = .expeditionPack(
        brandID: try container.decode(BrandID.self, forKey: .brandID),
        instanceID: try container.decode(UUID.self, forKey: .instanceID)
      )
    case .globalDrinkLinks:
      self = .globalDrinkLinks(try container.decode(BrandID.self, forKey: .brandID))
    case .missingData:
      self = .missingData(
        brandID: try container.decode(BrandID.self, forKey: .brandID),
        categoryRaw: try container.decode(String.self, forKey: .categoryRaw)
      )
    case .brandManagement:
      self = .brandManagement
    case .monthlyReport:
      self = .monthlyReport(try container.decode(BrandScope.self, forKey: .scope))
    case .yearInReview:
      self = .yearInReview(try container.decode(BrandScope.self, forKey: .scope))
    case .sillyStats:
      self = .sillyStats(try container.decode(BrandScope.self, forKey: .scope))
    case .achievements:
      self = .achievements(try container.decode(BrandScope.self, forKey: .scope))
    }
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    switch self {
    case .brandCollection(let brandID):
      try container.encode(Kind.brandCollection, forKey: .kind)
      try container.encode(brandID, forKey: .brandID)
    case .allEnabledCollection:
      try container.encode(Kind.allEnabledCollection, forKey: .kind)
    case .catalogueDrink(let key):
      try container.encode(Kind.catalogueDrink, forKey: .kind)
      try container.encode(key.brandID, forKey: .brandID)
      try container.encode(key.catalogueDrinkID, forKey: .catalogueDrinkID)
    case .drink(let brandID, let backupID):
      try container.encode(Kind.drink, forKey: .kind)
      try container.encode(brandID, forKey: .brandID)
      try container.encode(backupID, forKey: .backupID)
    case .expeditions(let brandID):
      try container.encode(Kind.expeditions, forKey: .kind)
      try container.encode(brandID, forKey: .brandID)
    case .expeditionPack(let brandID, let instanceID):
      try container.encode(Kind.expeditionPack, forKey: .kind)
      try container.encode(brandID, forKey: .brandID)
      try container.encode(instanceID, forKey: .instanceID)
    case .globalDrinkLinks(let brandID):
      try container.encode(Kind.globalDrinkLinks, forKey: .kind)
      try container.encode(brandID, forKey: .brandID)
    case .missingData(let brandID, let categoryRaw):
      try container.encode(Kind.missingData, forKey: .kind)
      try container.encode(brandID, forKey: .brandID)
      try container.encode(categoryRaw, forKey: .categoryRaw)
    case .brandManagement:
      try container.encode(Kind.brandManagement, forKey: .kind)
    case .monthlyReport(let scope):
      try container.encode(Kind.monthlyReport, forKey: .kind)
      try container.encode(scope, forKey: .scope)
    case .yearInReview(let scope):
      try container.encode(Kind.yearInReview, forKey: .kind)
      try container.encode(scope, forKey: .scope)
    case .sillyStats(let scope):
      try container.encode(Kind.sillyStats, forKey: .kind)
      try container.encode(scope, forKey: .scope)
    case .achievements(let scope):
      try container.encode(Kind.achievements, forKey: .kind)
      try container.encode(scope, forKey: .scope)
    }
  }
}

// One router belongs to each tab. Independent observable paths preserve native tab history while
// the shared route type prevents tabs from inventing incompatible brand identity formats.
@MainActor
final class AppRouter: ObservableObject {
  let tab: AppTab
  @Published var path: [AppRoute]
  @Published var scope: BrandScope

  init(
    tab: AppTab,
    path: [AppRoute] = [],
    scope: BrandScope = .brand(.monsterEnergy)
  ) {
    self.tab = tab
    self.path = path
    self.scope = scope
  }

  func reset() {
    path = []
  }

  // Home owns both a concrete brand collection and the real all-enabled scope. Keeping the latter
  // as a scope and route instead of a synthetic brand prevents persistence and filters from ever
  // treating "All brands" as catalogue identity.
  func openCollection(_ newScope: BrandScope, registry: BrandRegistry = .supported) {
    switch newScope {
    case .brand(let brandID):
      openBrand(brandID, registry: registry)
    case .allEnabled, .allIncludingDisabled:
      scope = .allEnabled
      path = [.allEnabledCollection]
    }
  }

  func openBrand(_ brandID: BrandID, registry: BrandRegistry = .supported) {
    scope = .brand(brandID)
    guard tab == .home else {
      retargetCurrentFeature(to: .brand(brandID), registry: registry)
      return
    }

    let fallback: [AppRoute] = [.brandCollection(brandID)]
    guard let leaf = path.last else {
      path = fallback
      return
    }
    switch leaf {
    case .expeditions:
      path = registry.supports(.expeditions, for: brandID)
        ? fallback + [.expeditions(brandID)] : fallback
    case .globalDrinkLinks:
      path = registry.supports(.expeditions, for: brandID)
        ? fallback + [.globalDrinkLinks(brandID)] : fallback
    default:
      // Drink and pack identity is brand-local. Never guess an equivalent from a matching name.
      path = fallback
    }
  }

  func retargetCurrentFeature(
    to scope: BrandScope,
    registry: BrandRegistry = .supported
  ) {
    self.scope = scope
    guard tab != .home else {
      openCollection(scope, registry: registry)
      return
    }
    guard let leaf = path.last else { return }
    switch leaf {
    case .monthlyReport:
      path[path.index(before: path.endIndex)] = .monthlyReport(scope)
    case .yearInReview:
      path[path.index(before: path.endIndex)] = .yearInReview(scope)
    case .sillyStats:
      path[path.index(before: path.endIndex)] = .sillyStats(scope)
    case .achievements:
      path[path.index(before: path.endIndex)] = .achievements(scope)
    default:
      // A drink cannot be translated across brands and a root has no route to rewrite.
      path = []
    }
  }
}

extension BrandScope {
  nonisolated func includes(
    brandID: BrandID,
    preferences: BrandPreferencesDocument
  ) -> Bool {
    switch self {
    case .brand(let selectedBrandID):
      brandID == selectedBrandID
        && preferences.preference(for: selectedBrandID)?.isEnabled == true
    case .allEnabled:
      preferences.preference(for: brandID)?.isEnabled == true
    case .allIncludingDisabled:
      true
    }
  }
}

nonisolated struct DrinkRouteIdentity: Hashable, Sendable {
  let brandID: BrandID
  let backupID: UUID
}

nonisolated struct ExpeditionPackRouteIdentity: Hashable, Sendable {
  let brandID: BrandID
  let instanceID: UUID
}

// One versioned snapshot records the last active tab, explicit scope and that tab's stable route
// path. Independent in-memory histories remain owned by the five routers and are not conflated.
nonisolated struct AppNavigationSnapshot: Codable, Equatable, Sendable {
  static let currentVersion = 1

  let version: Int
  let selectedTab: AppTab
  let scope: BrandScope
  let path: [AppRoute]

  init(
    version: Int = currentVersion,
    selectedTab: AppTab,
    scope: BrandScope,
    path: [AppRoute]
  ) {
    self.version = version
    self.selectedTab = selectedTab
    self.scope = scope
    self.path = path
  }
}

nonisolated struct AppStartupResolution: Equatable, Sendable {
  let selectedTab: AppTab
  let scope: BrandScope
  let path: [AppRoute]

  static let fridge = AppStartupResolution(
    selectedTab: .home,
    scope: .brand(.monsterEnergy),
    path: []
  )
}

// Startup validation is pure and fixture-friendly. It never enables a brand or guesses identity
// from a title; unsupported and missing destinations fall back to a collection or the fridge.
nonisolated enum AppNavigationPolicy {
  static func resolveStartup(
    preferences: BrandPreferencesDocument,
    drinks: Set<DrinkRouteIdentity>,
    catalogueDrinks: Set<DrinkKey> = [],
    expeditionPacks: Set<ExpeditionPackRouteIdentity>,
    registry: BrandRegistry = .supported
  ) -> AppStartupResolution {
    switch preferences.startupMode {
    case .alwaysFridge:
      return fridgeResolution(preferences: preferences)
    case .lastBrand:
      guard let brandID = enabledLastBrand(in: preferences) else {
        return fridgeResolution(preferences: preferences)
      }
      return AppStartupResolution(
        selectedTab: .home,
        scope: .brand(brandID),
        path: [.brandCollection(brandID)]
      )
    case .lastDestination:
      guard
        let snapshot = preferences.lastNavigationSnapshot,
        snapshot.version == AppNavigationSnapshot.currentVersion
      else { return fridgeResolution(preferences: preferences) }
      return validate(
        snapshot,
        preferences: preferences,
        drinks: drinks,
        catalogueDrinks: catalogueDrinks,
        expeditionPacks: expeditionPacks,
        registry: registry
      )
    }
  }

  static func selectorScopes(
    preferences: BrandPreferencesDocument,
    includesAllEnabled: Bool,
    includesAllIncludingDisabled: Bool = false
  ) -> [BrandScope] {
    var scopes = preferences.orderedBrands
      .filter(\.isEnabled)
      .map { BrandScope.brand($0.id) }
    if includesAllEnabled { scopes.insert(.allEnabled, at: 0) }
    if includesAllIncludingDisabled { scopes.insert(.allIncludingDisabled, at: 0) }
    return scopes
  }

  static func reconciledLiveScope(
    _ scope: BrandScope,
    preferences: BrandPreferencesDocument
  ) -> BrandScope {
    switch scope {
    case .brand(let brandID):
      guard !isEnabled(brandID, in: preferences) else { return scope }
      // Returning a non-enabled placeholder only represents the no-enabled recovery state; data
      // filters also verify enablement, so it cannot expose disabled records.
      return .brand(preferences.orderedBrands.first(where: \.isEnabled)?.id ?? .monsterEnergy)
    case .allEnabled:
      return .allEnabled
    case .allIncludingDisabled:
      // Ordinary app chrome never exposes include-disabled scope.
      return .allEnabled
    }
  }

  private static func validate(
    _ snapshot: AppNavigationSnapshot,
    preferences: BrandPreferencesDocument,
    drinks: Set<DrinkRouteIdentity>,
    catalogueDrinks: Set<DrinkKey>,
    expeditionPacks: Set<ExpeditionPackRouteIdentity>,
    registry: BrandRegistry
  ) -> AppStartupResolution {
    guard scopeIsAvailable(snapshot.scope, for: snapshot.selectedTab, preferences: preferences)
    else { return fridgeResolution(preferences: preferences) }
    guard pathHasValidGrammar(snapshot.path, tab: snapshot.selectedTab, scope: snapshot.scope)
    else {
      if case .brand(let brandID) = snapshot.scope,
        isEnabled(brandID, in: preferences)
      {
        return AppStartupResolution(
          selectedTab: .home,
          scope: .brand(brandID),
          path: [.brandCollection(brandID)]
        )
      }
      return fridgeResolution(preferences: preferences)
    }

    var accepted: [AppRoute] = []
    for route in snapshot.path {
      guard routeIsAvailable(
        route,
        tab: snapshot.selectedTab,
        preferences: preferences,
        drinks: drinks,
        catalogueDrinks: catalogueDrinks,
        expeditionPacks: expeditionPacks,
        registry: registry
      ) else {
        if let brandID = route.brandID, isEnabled(brandID, in: preferences) {
          return AppStartupResolution(
            selectedTab: .home,
            scope: .brand(brandID),
            path: [.brandCollection(brandID)]
          )
        }
        return fridgeResolution(preferences: preferences)
      }
      // A stable entity may exist while belonging to a different selected brand. Validate the
      // relationship as well as existence so restoration never opens cross-brand content.
      if let brandID = route.brandID,
        !snapshot.scope.includes(brandID: brandID, preferences: preferences)
      {
        return fridgeResolution(preferences: preferences)
      }
      accepted.append(route)
    }
    return AppStartupResolution(
      selectedTab: snapshot.selectedTab,
      scope: snapshot.scope,
      path: accepted
    )
  }

  private static func scopeIsAvailable(
    _ scope: BrandScope,
    for tab: AppTab,
    preferences: BrandPreferencesDocument
  ) -> Bool {
    switch scope {
    case .brand(let brandID):
      return isEnabled(brandID, in: preferences)
    case .allEnabled:
      return tab == .home || tab == .log || tab == .random || tab == .stats
    case .allIncludingDisabled:
      return false
    }
  }

  private static func routeIsAvailable(
    _ route: AppRoute,
    tab: AppTab,
    preferences: BrandPreferencesDocument,
    drinks: Set<DrinkRouteIdentity>,
    catalogueDrinks: Set<DrinkKey>,
    expeditionPacks: Set<ExpeditionPackRouteIdentity>,
    registry: BrandRegistry
  ) -> Bool {
    if let brandID = route.brandID, !isEnabled(brandID, in: preferences) { return false }
    switch route {
    case .brandCollection:
      return tab == .home
    case .allEnabledCollection:
      return tab == .home
    case .catalogueDrink(let key):
      return tab == .home && catalogueDrinks.contains(key)
    case .drink(let brandID, let backupID):
      return drinks.contains(DrinkRouteIdentity(brandID: brandID, backupID: backupID))
    case .expeditions(let brandID), .globalDrinkLinks(let brandID):
      return tab == .home && registry.supports(.expeditions, for: brandID)
    case .expeditionPack(let brandID, let instanceID):
      return tab == .home && registry.supports(.expeditions, for: brandID)
        && expeditionPacks.contains(
          ExpeditionPackRouteIdentity(brandID: brandID, instanceID: instanceID)
        )
    case .missingData(_, let categoryRaw):
      return tab == .settings && validMissingDataCategoryRawIDs.contains(categoryRaw)
    case .brandManagement:
      return tab == .settings
    case .monthlyReport(let scope), .yearInReview(let scope):
      return tab == .log && scopeIsAvailable(scope, for: tab, preferences: preferences)
    case .sillyStats(let scope), .achievements(let scope):
      return tab == .stats && scopeIsAvailable(scope, for: tab, preferences: preferences)
    }
  }

  private static func enabledLastBrand(in preferences: BrandPreferencesDocument) -> BrandID? {
    guard let rawID = preferences.lastOpenedBrandIDRaw else { return nil }
    let brandID = BrandID(rawValue: rawID)
    return isEnabled(brandID, in: preferences) ? brandID : nil
  }

  private static let validMissingDataCategoryRawIDs: Set<String> = [
    "image", "flavourTags", "rating", "originMarket", "contextTags", "notes", "story",
  ]

  private static func pathHasValidGrammar(
    _ path: [AppRoute],
    tab: AppTab,
    scope: BrandScope
  ) -> Bool {
    // The persisted path is a stack, not an unordered bag of individually valid destinations.
    // Checking ancestry prevents a typed but impossible stack from being restored after launch.
    switch tab {
    case .home:
      guard !path.isEmpty else { return true }
      switch (path[0], scope) {
      case (.brandCollection(let rootBrandID), .brand(let scopeBrandID))
        where rootBrandID == scopeBrandID:
        return path.dropFirst().allSatisfy { route in
          switch route {
          case .drink(let brandID, _), .expeditionPack(let brandID, _):
            return brandID == rootBrandID
          case .catalogueDrink(let key):
            return key.brandID == rootBrandID
          case .expeditions(let brandID), .globalDrinkLinks(let brandID):
            return brandID == rootBrandID
          default:
            return false
          }
        }
      case (.allEnabledCollection, .allEnabled):
        // The combined collection may open concrete record and definition details from any enabled
        // brand, but it cannot host brand-specific expedition or settings stacks.
        return path.dropFirst().allSatisfy { route in
          switch route {
          case .drink, .catalogueDrink:
            return true
          default:
            return false
          }
        }
      default:
        return false
      }
    case .log:
      return featureThenDrinksPathIsValid(
        path,
        allowedFeature: { route in
          if case .monthlyReport(let routeScope) = route { return routeScope == scope }
          if case .yearInReview(let routeScope) = route { return routeScope == scope }
          return false
        }
      )
    case .random:
      return path.allSatisfy(\.isDrink)
    case .stats:
      return featureThenDrinksPathIsValid(
        path,
        allowedFeature: { route in
          if case .sillyStats(let routeScope) = route { return routeScope == scope }
          if case .achievements(let routeScope) = route { return routeScope == scope }
          return false
        }
      )
    case .settings:
      guard let first = path.first else { return true }
      switch first {
      case .missingData, .brandManagement:
        return path.dropFirst().allSatisfy(\.isDrink)
      default:
        return false
      }
    }
  }

  private static func featureThenDrinksPathIsValid(
    _ path: [AppRoute],
    allowedFeature: (AppRoute) -> Bool
  ) -> Bool {
    guard let first = path.first else { return true }
    if first.isDrink { return path.allSatisfy(\.isDrink) }
    guard allowedFeature(first) else { return false }
    return path.dropFirst().allSatisfy(\.isDrink)
  }

  private static func fridgeResolution(
    preferences: BrandPreferencesDocument
  ) -> AppStartupResolution {
    // Home can still render an empty-fridge recovery when no brand is enabled. When at least one
    // is enabled, keeping that real ID avoids inventing Monster scope after Monster is disabled.
    let brandID = preferences.orderedBrands.first(where: \.isEnabled)?.id ?? .monsterEnergy
    return AppStartupResolution(selectedTab: .home, scope: .brand(brandID), path: [])
  }

  private static func isEnabled(
    _ brandID: BrandID,
    in preferences: BrandPreferencesDocument
  ) -> Bool {
    preferences.preference(for: brandID)?.isEnabled == true
  }
}
