import Combine
import Foundation

// Stable navigation identifiers preserve old stored and external values. Log and Random remain
// compatibility destinations only; `rootTabs` is the authoritative three-item tab-bar model.
nonisolated enum AppTab: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
  case home
  case log
  case random
  case stats
  case settings

  static let rootTabs: [AppTab] = [.home, .stats, .settings]
  static let allCases = rootTabs

  var isRootTab: Bool { Self.rootTabs.contains(self) }

  var id: String { rawValue }

  var title: String {
    switch self {
    case .home: "Fridge"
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

// Removed root destinations are presented from the Fridge. Keeping presentation separate from
// tab selection lets old deep links retain their intent without recreating hidden tab items.
nonisolated enum FridgeFeaturePresentation: String, Codable, Hashable, Sendable, Identifiable {
  case log
  case random

  var id: String { rawValue }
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
    case .alwaysFridge: "Start on the Fridge every time."
    case .lastBrand: "Open the last enabled brand at its collection."
    case .lastDestination: "Restore the last valid tab and destination."
    }
  }
}

// Every route contains only durable scalar identity. SwiftData model objects and display names
// never enter NavigationPath, persistence, notification payloads or future deep links.
nonisolated enum AppRoute: Hashable, Sendable {
  case brandCollection(BrandID)
  case wishlist(BrandID)
  case allEnabledCollection
  // Scope and criteria are resolved from the current definition after the store has hydrated.
  case smartShelf(UUID)
  case catalogueDrink(DrinkKey)
  case drink(brandID: BrandID, backupID: UUID)
  case expeditions(BrandID)
  case expeditionPack(brandID: BrandID, instanceID: UUID)
  case globalDrinkLinks(BrandID)
  case expeditionSettings
  case missingData(brandID: BrandID, categoryRaw: String)
  case missingDataSettings
  case brandManagement
  case monthlyReport(BrandScope)
  case yearInReview(BrandScope)
  case sillyStats(BrandScope)
  case achievements(BrandScope)
  case achievement(AchievementInstanceID)
  case appearanceSettings
  case tagsSettings
  case drinkTagsSettings
  case contextTagsSettings
  case defaultsSettings
  case overallDefaultsSettings
  case editionDefaultsSettings
  case notificationSettings
  // Data Management is a standalone Settings destination so its related controls share a page.
  case dataManagementSettings

  var brandID: BrandID? {
    switch self {
    case .brandCollection(let brandID), .wishlist(let brandID), .expeditions(let brandID),
      .globalDrinkLinks(let brandID):
      brandID
    case .catalogueDrink(let key):
      key.brandID
    case .drink(let brandID, _), .expeditionPack(let brandID, _):
      brandID
    case .missingData(let brandID, _):
      brandID
    case .allEnabledCollection, .smartShelf, .expeditionSettings, .missingDataSettings, .brandManagement,
      .appearanceSettings, .tagsSettings, .drinkTagsSettings, .contextTagsSettings,
      .defaultsSettings, .overallDefaultsSettings, .editionDefaultsSettings,
      .notificationSettings, .dataManagementSettings:
      nil
    case .monthlyReport(let scope), .yearInReview(let scope), .sillyStats(let scope),
      .achievements(let scope):
      scope.brandID
    case .achievement(let instanceID):
      instanceID.scope.brandID
    }
  }

  var scope: BrandScope? {
    switch self {
    case .allEnabledCollection:
      .allEnabled
    case .monthlyReport(let scope), .yearInReview(let scope), .sillyStats(let scope),
      .achievements(let scope):
      scope
    case .achievement(let instanceID):
      switch instanceID.scope {
      case .global: .allEnabled
      case .brand(let brandID): .brand(brandID)
      }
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
    case achievementID
    case achievementScope
    case shelfID
  }

  private enum Kind: String, Codable {
    case brandCollection = "brand-collection"
    case wishlist
    case allEnabledCollection = "all-enabled-collection"
    case smartShelf = "smart-shelf"
    case catalogueDrink = "catalogue-drink"
    case drink
    case expeditions
    case expeditionPack = "expedition-pack"
    case globalDrinkLinks = "global-drink-links"
    case expeditionSettings = "expedition-settings"
    case missingData = "missing-data"
    case missingDataSettings = "missing-data-settings"
    case brandManagement = "brand-management"
    case monthlyReport = "monthly-report"
    case yearInReview = "year-in-review"
    case sillyStats = "silly-stats"
    case achievements
    case achievement
    case appearanceSettings = "appearance-settings"
    case tagsSettings = "tags-settings"
    case drinkTagsSettings = "drink-tags-settings"
    case contextTagsSettings = "context-tags-settings"
    case defaultsSettings = "defaults-settings"
    case overallDefaultsSettings = "overall-defaults-settings"
    case editionDefaultsSettings = "edition-defaults-settings"
    case notificationSettings = "notification-settings"
    case dataManagementSettings = "data-management-settings"
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    switch try container.decode(Kind.self, forKey: .kind) {
    case .brandCollection:
      self = .brandCollection(try container.decode(BrandID.self, forKey: .brandID))
    case .wishlist:
      self = .wishlist(try container.decode(BrandID.self, forKey: .brandID))
    case .allEnabledCollection:
      self = .allEnabledCollection
    case .smartShelf:
      self = .smartShelf(try container.decode(UUID.self, forKey: .shelfID))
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
    case .expeditionSettings:
      self = .expeditionSettings
    case .missingData:
      self = .missingData(
        brandID: try container.decode(BrandID.self, forKey: .brandID),
        categoryRaw: try container.decode(String.self, forKey: .categoryRaw)
      )
    case .missingDataSettings:
      self = .missingDataSettings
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
    case .achievement:
      self = .achievement(
        AchievementInstanceID(
          achievementID: try container.decode(AchievementID.self, forKey: .achievementID),
          scope: try container.decode(AchievementInstanceScope.self, forKey: .achievementScope)
        )
      )
    case .appearanceSettings:
      self = .appearanceSettings
    case .tagsSettings:
      self = .tagsSettings
    case .drinkTagsSettings:
      self = .drinkTagsSettings
    case .contextTagsSettings:
      self = .contextTagsSettings
    case .defaultsSettings:
      self = .defaultsSettings
    case .overallDefaultsSettings:
      self = .overallDefaultsSettings
    case .editionDefaultsSettings:
      self = .editionDefaultsSettings
    case .notificationSettings:
      self = .notificationSettings
    case .dataManagementSettings:
      self = .dataManagementSettings
    }
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    switch self {
    case .brandCollection(let brandID):
      try container.encode(Kind.brandCollection, forKey: .kind)
      try container.encode(brandID, forKey: .brandID)
    case .wishlist(let brandID):
      try container.encode(Kind.wishlist, forKey: .kind)
      try container.encode(brandID, forKey: .brandID)
    case .allEnabledCollection:
      try container.encode(Kind.allEnabledCollection, forKey: .kind)
    case .smartShelf(let id):
      try container.encode(Kind.smartShelf, forKey: .kind)
      try container.encode(id, forKey: .shelfID)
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
    case .expeditionSettings:
      try container.encode(Kind.expeditionSettings, forKey: .kind)
    case .missingData(let brandID, let categoryRaw):
      try container.encode(Kind.missingData, forKey: .kind)
      try container.encode(brandID, forKey: .brandID)
      try container.encode(categoryRaw, forKey: .categoryRaw)
    case .missingDataSettings:
      try container.encode(Kind.missingDataSettings, forKey: .kind)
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
    case .achievement(let instanceID):
      try container.encode(Kind.achievement, forKey: .kind)
      try container.encode(instanceID.achievementID, forKey: .achievementID)
      try container.encode(instanceID.scope, forKey: .achievementScope)
    case .appearanceSettings:
      try container.encode(Kind.appearanceSettings, forKey: .kind)
    case .tagsSettings:
      try container.encode(Kind.tagsSettings, forKey: .kind)
    case .drinkTagsSettings:
      try container.encode(Kind.drinkTagsSettings, forKey: .kind)
    case .contextTagsSettings:
      try container.encode(Kind.contextTagsSettings, forKey: .kind)
    case .defaultsSettings:
      try container.encode(Kind.defaultsSettings, forKey: .kind)
    case .overallDefaultsSettings:
      try container.encode(Kind.overallDefaultsSettings, forKey: .kind)
    case .editionDefaultsSettings:
      try container.encode(Kind.editionDefaultsSettings, forKey: .kind)
    case .notificationSettings:
      try container.encode(Kind.notificationSettings, forKey: .kind)
    case .dataManagementSettings:
      try container.encode(Kind.dataManagementSettings, forKey: .kind)
    }
  }
}

// One router belongs to each tab. Independent observable paths preserve native tab history while
// the shared route type prevents tabs from inventing incompatible brand identity formats.
@MainActor
final class AppRouter: ObservableObject {
  let tab: AppTab

  // Scope and path form one navigation state. Publishing them together prevents SwiftUI's
  // NavigationStack observer from receiving two incompatible intermediate updates in one frame.
  private struct State: Equatable {
    var path: [AppRoute]
    var scope: BrandScope
  }

  @Published private var state: State

  var path: [AppRoute] {
    get { state.path }
    set { apply(scope: state.scope, path: newValue) }
  }

  var scope: BrandScope {
    get { state.scope }
    set { apply(scope: newValue, path: state.path) }
  }

  init(
    tab: AppTab,
    path: [AppRoute] = [],
    scope: BrandScope = .allEnabled
  ) {
    self.tab = tab
    state = State(path: path, scope: scope)
  }

  func apply(scope: BrandScope, path: [AppRoute]) {
    let updated = State(path: path, scope: scope)
    guard updated != state else { return }
    state = updated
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
      apply(scope: .allEnabled, path: [.allEnabledCollection])
    }
  }

  func openBrand(_ brandID: BrandID, registry: BrandRegistry = .supported) {
    guard tab == .home else {
      retargetCurrentFeature(to: .brand(brandID), registry: registry)
      return
    }

    let fallback: [AppRoute] = [.brandCollection(brandID)]
    guard let leaf = path.last else {
      apply(scope: .brand(brandID), path: fallback)
      return
    }
    let updatedPath: [AppRoute]
    switch leaf {
    case .wishlist:
      updatedPath = [.wishlist(brandID)]
    case .expeditions:
      // Every persisted user-created brand supports imported expeditions. Route validation still
      // rejects identities that are absent from preferences before this router is mutated.
      updatedPath = fallback + [.expeditions(brandID)]
    case .globalDrinkLinks:
      updatedPath = fallback + [.globalDrinkLinks(brandID)]
    default:
      // Drink and pack identity is brand-local. Never guess an equivalent from a matching name.
      updatedPath = fallback
    }
    apply(scope: .brand(brandID), path: updatedPath)
  }

  func retargetCurrentFeature(
    to scope: BrandScope,
    registry: BrandRegistry = .supported
  ) {
    guard tab != .home else {
      openCollection(scope, registry: registry)
      return
    }
    guard let leaf = path.last else {
      apply(scope: scope, path: path)
      return
    }
    var updatedPath = path
    switch leaf {
    case .monthlyReport:
      updatedPath[updatedPath.index(before: updatedPath.endIndex)] = .monthlyReport(scope)
    case .yearInReview:
      updatedPath[updatedPath.index(before: updatedPath.endIndex)] = .yearInReview(scope)
    case .sillyStats:
      updatedPath[updatedPath.index(before: updatedPath.endIndex)] = .sillyStats(scope)
    case .achievements, .achievement:
      updatedPath[updatedPath.index(before: updatedPath.endIndex)] = .achievements(scope)
    default:
      // A drink cannot be translated across brands and a root has no route to rewrite.
      updatedPath = []
    }
    apply(scope: scope, path: updatedPath)
  }
}

nonisolated struct AppRouteApplicationResult: Equatable, Sendable {
  let selectedTab: AppTab
  let presentedFridgeFeature: FridgeFeaturePresentation?
  let presentation: AppPresentation?
  let replaysStatsTimeline: Bool
  let presentsExactAchievement: Bool

  init(
    selectedTab: AppTab,
    presentedFridgeFeature: FridgeFeaturePresentation? = nil,
    presentation: AppPresentation? = nil,
    replaysStatsTimeline: Bool,
    presentsExactAchievement: Bool
  ) {
    self.selectedTab = selectedTab
    self.presentedFridgeFeature = presentedFridgeFeature
    self.presentation = presentation
    self.replaysStatsTimeline = replaysStatsTimeline
    self.presentsExactAchievement = presentsExactAchievement
  }
}

// RootView delegates mutation to this coordinator so target-tab preservation, compatibility-sheet
// presentation, and repeated exact focus remain deterministic unit-testable contracts.
@MainActor
enum AppRouteApplicationCoordinator {
  static func shouldPauseInboundDrain(
    isStartupCovered: Bool,
    after source: AppInboundRouteSource,
    hasPendingPresentation: Bool
  ) -> Bool {
    guard isStartupCovered else { return false }
    // A launch URL can stage the same covered sheet as a shortcut. Let it become dismissible
    // before claiming another route that might wait for its dismissal.
    if hasPendingPresentation { return true }
    if case .appShortcut = source { return true }
    return false
  }

  static func isAlreadyApplied(
    _ request: AppNavigationRequest,
    selectedTab: AppTab,
    presentedFridgeFeature: FridgeFeaturePresentation?,
    homeRouter: AppRouter,
    logRouter: AppRouter,
    randomRouter: AppRouter,
    statsRouter: AppRouter,
    settingsRouter: AppRouter
  ) -> Bool {
    // A presentation is an event, not durable router state. Repeated widget taps must reach Root
    // even when Home and its scope already match the requested destination exactly.
    guard request.presentation == nil else { return false }
    // Exact achievement and shelf requests are invocations as well as durable paths. They must
    // pass through when the route matches to reopen detail or reload the latest saved recipe.
    guard !request.path.contains(where: {
      if case .achievement = $0 { return true }
      if case .smartShelf = $0 { return true }
      return false
    }) else { return false }

    let targetRouter: AppRouter = switch request.selectedTab {
    case .home: homeRouter
    case .log: logRouter
    case .random: randomRouter
    case .stats: statsRouter
    case .settings: settingsRouter
    }
    let expectedFeature: FridgeFeaturePresentation? = switch request.selectedTab {
    case .log: .log
    case .random: .random
    case .home, .stats, .settings: nil
    }
    let expectedRootTab = expectedFeature == nil ? request.selectedTab : AppTab.home
    return selectedTab == expectedRootTab
      && presentedFridgeFeature == expectedFeature
      && targetRouter.scope == request.scope
      && targetRouter.path == request.path
  }

  static func apply(
    _ request: AppNavigationRequest,
    currentSelectedTab: AppTab,
    homeRouter: AppRouter,
    logRouter: AppRouter,
    randomRouter: AppRouter,
    statsRouter: AppRouter,
    settingsRouter: AppRouter
  ) -> AppRouteApplicationResult {
    let targetRouter: AppRouter = switch request.selectedTab {
    case .home: homeRouter
    case .log: logRouter
    case .random: randomRouter
    case .stats: statsRouter
    case .settings: settingsRouter
    }
    targetRouter.apply(scope: request.scope, path: request.path)

    let presentedFeature: FridgeFeaturePresentation? = switch request.selectedTab {
    case .log: .log
    case .random: .random
    case .home, .stats, .settings: nil
    }

    return AppRouteApplicationResult(
      // Compatibility routes select Fridge before presenting their complete reusable flow.
      selectedTab: presentedFeature == nil ? request.selectedTab : .home,
      presentedFridgeFeature: presentedFeature,
      presentation: request.presentation,
      replaysStatsTimeline: request.selectedTab == .stats && currentSelectedTab != .stats,
      // This remains true even when the stable path is identical. Root converts the event into a
      // fresh nonce so a repeated notification reopens a detail sheet without duplicate pushes.
      presentsExactAchievement: request.path.contains { route in
        if case .achievement = route { return true }
        return false
      }
    )
  }
}

// Root navigation changes tab selection and NavigationStack state in separate rendered updates.
// The visible destination explicitly acknowledges its mount, avoiding arbitrary timing delays.
@MainActor
final class RootNavigationTransitionCoordinator: ObservableObject {
  private var mountedTabs: Set<AppTab> = []
  private var expectedTab: AppTab?
  private var continuation: CheckedContinuation<Void, Never>?
  private var isApplying = false
  private var queuedApplications: [CheckedContinuation<Void, Never>] = []

  func acquireApplicationTurn() async {
    guard isApplying else {
      isApplying = true
      return
    }
    await withCheckedContinuation { queuedApplications.append($0) }
  }

  func releaseApplicationTurn() {
    guard !queuedApplications.isEmpty else {
      isApplying = false
      return
    }
    queuedApplications.removeFirst().resume()
  }

  func waitForMount(of tab: AppTab) async {
    precondition(continuation == nil, "Root navigation transitions must be serialized.")
    expectedTab = tab
    await withCheckedContinuation { continuation in
      self.continuation = continuation
    }
  }

  func waitForInitialMount(of tab: AppTab) async {
    guard !mountedTabs.contains(tab) else { return }
    await waitForMount(of: tab)
  }

  func acknowledgeMounted(_ tab: AppTab) {
    mountedTabs.insert(tab)
    guard expectedTab == tab else { return }
    expectedTab = nil
    let pending = continuation
    continuation = nil
    pending?.resume()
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
    scope: .allEnabled,
    path: []
  )
}

// Startup validation is pure and fixture-friendly. It never enables a brand or guesses identity
// from a title; unsupported and missing destinations fall back to a collection or the fridge.
nonisolated enum AppNavigationPolicy {
  static func resolveStartup(
    preferences: BrandPreferencesDocument,
    drinks: [DrinkRouteIdentity],
    catalogueDrinks: Set<DrinkKey> = [],
    expeditionPacks: [ExpeditionPackRouteIdentity],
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
    for tab: AppTab,
    preferences: BrandPreferencesDocument
  ) -> BrandScope {
    switch scope {
    case .brand(let brandID):
      guard !isEnabled(brandID, in: preferences) else { return scope }
      // An empty installation has no concrete brand identity. The real all-enabled scope remains
      // empty without manufacturing a legacy Monster destination.
      return preferences.orderedBrands.first(where: \.isEnabled).map { .brand($0.id) }
        ?? .allEnabled
    case .allEnabled:
      return .allEnabled
    case .allIncludingDisabled:
      // Stats deliberately exposes this historical maintenance scope. Other tabs do not.
      return tab == .stats ? .allIncludingDisabled : .allEnabled
    }
  }

  static func settingsBrandID(
    for scope: BrandScope,
    lastSelectedBrandID: BrandID?,
    preferences: BrandPreferencesDocument
  ) -> BrandID? {
    if let scopedBrandID = scope.brandID,
      preferences.preference(for: scopedBrandID)?.isEnabled == true
    {
      return scopedBrandID
    }
    if let lastSelectedBrandID,
      preferences.preference(for: lastSelectedBrandID)?.isEnabled == true
    {
      return lastSelectedBrandID
    }
    // No enabled brand is a real recovery state. Returning nil prevents per-brand maintenance
    // tools from exposing preserved disabled records through a Monster placeholder.
    return preferences.orderedBrands.first(where: \.isEnabled)?.id
  }

  private static func validate(
    _ snapshot: AppNavigationSnapshot,
    preferences: BrandPreferencesDocument,
    drinks: [DrinkRouteIdentity],
    catalogueDrinks: Set<DrinkKey>,
    expeditionPacks: [ExpeditionPackRouteIdentity],
    registry: BrandRegistry
  ) -> AppStartupResolution {
    // Log and Random used to be persisted root tabs. Restoration must migrate those values to the
    // Fridge without unexpectedly opening a sheet merely because the previous app was closed there.
    guard snapshot.selectedTab.isRootTab else {
      return fridgeResolution(preferences: preferences)
    }
    let request = AppNavigationRequest(
      selectedTab: snapshot.selectedTab,
      scope: snapshot.scope,
      path: snapshot.path
    )
    let inventory = AppNavigationInventory(
      drinks: drinks,
      catalogueDrinks: catalogueDrinks,
      expeditionPacks: expeditionPacks
    )
    switch AppRouteValidator.validate(
      request,
      preferences: preferences,
      inventory: inventory,
      registry: registry,
      sourceDescription: "saved destination",
      context: .savedDestination
    ) {
    case .ready(let accepted):
      return AppStartupResolution(
        selectedTab: accepted.selectedTab,
        scope: accepted.scope,
        path: accepted.path
      )
    case .recovery(let recovery):
      if recovery.fallback == .fridge {
        return fridgeResolution(preferences: preferences)
      }
      return AppStartupResolution(
        selectedTab: recovery.fallback.selectedTab,
        scope: recovery.fallback.scope,
        path: recovery.fallback.path
      )
    }
  }

  private static func enabledLastBrand(in preferences: BrandPreferencesDocument) -> BrandID? {
    guard let rawID = preferences.lastOpenedBrandIDRaw else { return nil }
    let brandID = BrandID(rawValue: rawID)
    return isEnabled(brandID, in: preferences) ? brandID : nil
  }

  private static func fridgeResolution(
    preferences: BrandPreferencesDocument
  ) -> AppStartupResolution {
    // Home can still render an empty-fridge recovery when no brand is enabled. When at least one
    // is enabled, keeping that real ID avoids inventing Monster scope after Monster is disabled.
    let scope = preferences.orderedBrands.first(where: \.isEnabled).map { BrandScope.brand($0.id) }
      ?? .allEnabled
    return AppStartupResolution(selectedTab: .home, scope: scope, path: [])
  }

  private static func isEnabled(
    _ brandID: BrandID,
    in preferences: BrandPreferencesDocument
  ) -> Bool {
    preferences.preference(for: brandID)?.isEnabled == true
  }
}
