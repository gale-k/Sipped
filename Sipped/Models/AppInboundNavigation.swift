import Combine
import Foundation

// Presentation events are versioned route payloads rather than durable navigation-stack entries.
// The new-drink case opens the existing form and never performs a data mutation on route receipt.
nonisolated enum AppPresentation: String, Codable, Equatable, Hashable, Sendable {
  case newDrink = "new-drink"
  case scanBarcode = "scan-barcode"
}

// An inbound request describes the complete destination selected by a URL or notification. Log
// and Random identifiers are compatibility inputs that RootView presents from Fridge, while the
// path continues to contain only lightweight AppRoute values.
nonisolated struct AppNavigationRequest: Codable, Equatable, Hashable, Sendable {
  let selectedTab: AppTab
  let scope: BrandScope
  let path: [AppRoute]
  let presentation: AppPresentation?

  init(
    selectedTab: AppTab,
    scope: BrandScope,
    path: [AppRoute] = [],
    presentation: AppPresentation? = nil
  ) {
    self.selectedTab = selectedTab
    self.scope = scope
    self.path = path
    self.presentation = presentation
  }

  static let fridge = AppNavigationRequest(selectedTab: .home, scope: .allEnabled)

  static func smartShelf(_ id: UUID) -> AppNavigationRequest {
    AppNavigationRequest(selectedTab: .home, scope: .allEnabled, path: [.smartShelf(id)])
  }

  static func collection(_ brandID: BrandID) -> AppNavigationRequest {
    AppNavigationRequest(
      selectedTab: .home,
      scope: .brand(brandID),
      path: [.brandCollection(brandID)]
    )
  }
}

// Counts, rather than a Set, preserve ambiguity. Two records with the same durable brand/backup
// identity must fail closed instead of appearing to be one valid destination.
nonisolated struct AppNavigationInventory: Equatable, Sendable {
  private let drinkCounts: [DrinkRouteIdentity: Int]
  private let expeditionPackCounts: [ExpeditionPackRouteIdentity: Int]
  let catalogueDrinks: Set<DrinkKey>

  init(
    drinks: [DrinkRouteIdentity] = [],
    catalogueDrinks: Set<DrinkKey> = [],
    expeditionPacks: [ExpeditionPackRouteIdentity] = []
  ) {
    drinkCounts = Dictionary(drinks.map { ($0, 1) }, uniquingKeysWith: +)
    expeditionPackCounts = Dictionary(expeditionPacks.map { ($0, 1) }, uniquingKeysWith: +)
    self.catalogueDrinks = catalogueDrinks
  }

  func drinkCount(for identity: DrinkRouteIdentity) -> Int {
    drinkCounts[identity, default: 0]
  }

  func expeditionPackCount(for identity: ExpeditionPackRouteIdentity) -> Int {
    expeditionPackCounts[identity, default: 0]
  }
}

// Recovery reasons stay semantic so the UI can explain disabled, unknown and missing states
// differently. None of these cases permits display-name inference or silent brand enablement.
nonisolated enum AppRouteRecoveryReason: String, Codable, Equatable, Sendable {
  case malformedRoute = "malformed-route"
  case unsupportedRouteVersion = "unsupported-route-version"
  case disabledBrand = "disabled-brand"
  case unknownBrand = "unknown-brand"
  case missingEntity = "missing-entity"
  case ambiguousEntity = "ambiguous-entity"
  case unsupportedDestination = "unsupported-destination"
}

nonisolated struct AppRouteRecovery: Identifiable, Equatable, Sendable {
  let id: UUID
  let originalRequest: AppNavigationRequest?
  let sourceDescription: String
  let reason: AppRouteRecoveryReason
  let brandID: BrandID?
  let fallback: AppNavigationRequest

  init(
    id: UUID = UUID(),
    originalRequest: AppNavigationRequest?,
    sourceDescription: String,
    reason: AppRouteRecoveryReason,
    brandID: BrandID?,
    fallback: AppNavigationRequest
  ) {
    self.id = id
    self.originalRequest = originalRequest
    self.sourceDescription = sourceDescription
    self.reason = reason
    self.brandID = brandID
    self.fallback = fallback
  }
}

nonisolated enum AppRouteValidationResult: Equatable, Sendable {
  case ready(AppNavigationRequest)
  case recovery(AppRouteRecovery)
}

nonisolated enum AppRouteValidationContext: Equatable, Sendable {
  case inbound
  case savedDestination
}

// Every persisted route, URL and notification passes through this one state-aware validator. It
// deliberately checks registry support separately from local enablement so unknown IDs stay
// neutral and disabled brands keep their identity available for an explicit recovery choice.
nonisolated enum AppRouteValidator {
  static func validate(
    _ request: AppNavigationRequest,
    preferences: BrandPreferencesDocument,
    inventory: AppNavigationInventory,
    registry: BrandRegistry = .supported,
    sourceDescription: String = "saved destination",
    context: AppRouteValidationContext = .inbound
  ) -> AppRouteValidationResult {
    if let scopeFailure = validateScope(
      request.scope,
      tab: request.selectedTab,
      preferences: preferences,
      registry: registry,
      context: context
    ) {
      return recovery(
        for: request,
        sourceDescription: sourceDescription,
        reason: scopeFailure,
        brandID: request.scope.brandID,
        preferences: preferences,
        registry: registry
      )
    }

    guard presentationHasValidGrammar(request) else {
      return recovery(
        for: request,
        sourceDescription: sourceDescription,
        reason: .unsupportedDestination,
        brandID: request.scope.brandID,
        preferences: preferences,
        registry: registry
      )
    }

    guard pathHasValidGrammar(request.path, tab: request.selectedTab, scope: request.scope)
    else {
      return recovery(
        for: request,
        sourceDescription: sourceDescription,
        reason: .unsupportedDestination,
        // Invalid ancestry must fall back within the selected scope. Using the malformed leaf's
        // brand here could silently switch a cross-brand route to the wrong collection.
        brandID: request.scope.brandID,
        preferences: preferences,
        registry: registry
      )
    }

    for route in request.path {
      if let brandID = route.brandID {
        if let brandFailure = validateBrand(
          brandID,
          preferences: preferences,
          registry: registry,
          allowsDisabled: context == .savedDestination
            && request.scope == .allIncludingDisabled
        ) {
          return recovery(
            for: request,
            sourceDescription: sourceDescription,
            reason: brandFailure,
            brandID: brandID,
            preferences: preferences,
            registry: registry
          )
        }
        if case .brand(let scopeBrandID) = request.scope, scopeBrandID != brandID {
          return recovery(
            for: request,
            sourceDescription: sourceDescription,
            reason: .unsupportedDestination,
            brandID: request.scope.brandID,
            preferences: preferences,
            registry: registry
          )
        }
      }

      if let routeFailure = validateRoute(
        route,
        tab: request.selectedTab,
        preferences: preferences,
        inventory: inventory,
        registry: registry
      ) {
        return recovery(
          for: request,
          sourceDescription: sourceDescription,
          reason: routeFailure,
          brandID: route.brandID ?? request.scope.brandID,
          preferences: preferences,
          registry: registry
        )
      }
    }
    return .ready(request)
  }

  private static func presentationHasValidGrammar(_ request: AppNavigationRequest) -> Bool {
    guard let presentation = request.presentation else { return true }
    switch presentation {
    case .scanBarcode:
      // Scanning has no inherited collection filter or brand parameter. The existing lookup owns
      // scope selection, manual recovery and the explicit online-lookup decision.
      return request.selectedTab == .home && request.path.isEmpty && request.scope == .allEnabled
    case .newDrink:
      // Quick Log is a Home presentation over an empty durable stack. Include-disabled can never
      // be supplied by a URL/widget because a new record requires an enabled destination brand.
      guard request.selectedTab == .home, request.path.isEmpty else { return false }
      switch request.scope {
      case .allEnabled, .brand: return true
      case .allIncludingDisabled: return false
      }
    }
  }

  static func rejectedURLRecovery(
    urlString: String,
    error: AppRouteURLCodecError,
    brandID: BrandID?,
    preferences: BrandPreferencesDocument,
    registry: BrandRegistry = .supported
  ) -> AppRouteRecovery {
    let reason: AppRouteRecoveryReason
    let originalRequest: AppNavigationRequest?
    let fallback: AppNavigationRequest
    if let brandID,
      registry.definition(for: brandID) == nil,
      preferences.preference(for: brandID)?.hasUserManagedIdentity != true
    {
      reason = .unknownBrand
      originalRequest = nil
      fallback = .fridge
    } else if let brandID,
      preferences.preference(for: brandID)?.isEnabled != true
    {
      reason = .disabledBrand
      // An unsupported leaf cannot be retried, but its proven brand collection is a safe explicit
      // destination if the user chooses Enable and Open.
      originalRequest = .collection(brandID)
      fallback = .fridge
    } else {
      switch error {
      case .unsupportedVersion:
        reason = .unsupportedRouteVersion
      case .unsupportedDestination:
        reason = .unsupportedDestination
      case .malformedURL, .unsupportedScheme, .invalidIdentifier:
        reason = .malformedRoute
      }
      originalRequest = nil
      fallback = brandID.map(AppNavigationRequest.collection) ?? .fridge
    }
    return AppRouteRecovery(
      originalRequest: originalRequest,
      sourceDescription: urlString,
      reason: reason,
      brandID: brandID,
      fallback: fallback
    )
  }

  static func rejectedNotificationRecovery(
    reason: AppRouteRecoveryReason
  ) -> AppRouteRecovery {
    AppRouteRecovery(
      originalRequest: nil,
      sourceDescription: "achievement notification",
      reason: reason,
      brandID: nil,
      fallback: .fridge
    )
  }

  private static func validateScope(
    _ scope: BrandScope,
    tab: AppTab,
    preferences: BrandPreferencesDocument,
    registry: BrandRegistry,
    context: AppRouteValidationContext
  ) -> AppRouteRecoveryReason? {
    switch scope {
    case .brand(let brandID):
      return validateBrand(
        brandID,
        preferences: preferences,
        registry: registry,
        allowsDisabled: false
      )
    case .allEnabled:
      // Settings is a global feature, so it may legitimately carry all-enabled context even
      // though its visible controls do not filter records by that scope.
      return nil
    case .allIncludingDisabled:
      // Include-disabled remains available only to the locally saved Stats maintenance scope. No
      // URL or notification grammar exposes it, so external routes cannot bypass enablement.
      return context == .savedDestination && tab == .stats
        ? nil : .unsupportedDestination
    }
  }

  private static func validateBrand(
    _ brandID: BrandID,
    preferences: BrandPreferencesDocument,
    registry: BrandRegistry,
    allowsDisabled: Bool = false
  ) -> AppRouteRecoveryReason? {
    let preference = preferences.preference(for: brandID)
    guard preference?.hasUserManagedIdentity == true || registry.definition(for: brandID) != nil
    else { return .unknownBrand }
    if let definition = registry.definition(for: brandID),
      !definition.readiness.isReadyForSelection
    {
      return .unsupportedDestination
    }
    guard allowsDisabled || preferences.preference(for: brandID)?.isEnabled == true else {
      return .disabledBrand
    }
    return nil
  }

  private static func validateRoute(
    _ route: AppRoute,
    tab: AppTab,
    preferences: BrandPreferencesDocument,
    inventory: AppNavigationInventory,
    registry: BrandRegistry
  ) -> AppRouteRecoveryReason? {
    switch route {
    case .brandCollection:
      return tab == .home ? nil : .unsupportedDestination
    case .wishlist:
      return tab == .home ? nil : .unsupportedDestination
    case .allEnabledCollection, .smartShelf:
      // Shelf availability is observed by its destination, so a cold-launch hydration gap can
      // recover in place instead of being acknowledged as a permanently missing entity.
      return tab == .home ? nil : .unsupportedDestination
    case .catalogueDrink(let key):
      return tab == .home && inventory.catalogueDrinks.contains(key)
        ? nil : .missingEntity
    case .drink(let brandID, let backupID):
      let count = inventory.drinkCount(
        for: DrinkRouteIdentity(brandID: brandID, backupID: backupID)
      )
      if count == 0 { return .missingEntity }
      if count > 1 { return .ambiguousEntity }
      return nil
    case .expeditions(let brandID), .globalDrinkLinks(let brandID):
      return (tab == .home || tab == .settings)
        && supports(.expeditions, for: brandID, preferences: preferences, registry: registry)
        ? nil : .unsupportedDestination
    case .expeditionPack(let brandID, let instanceID):
      guard tab == .home || tab == .settings,
        supports(.expeditions, for: brandID, preferences: preferences, registry: registry)
      else {
        return .unsupportedDestination
      }
      let count = inventory.expeditionPackCount(
        for: ExpeditionPackRouteIdentity(brandID: brandID, instanceID: instanceID)
      )
      if count == 0 { return .missingEntity }
      return count == 1 ? nil : .ambiguousEntity
    case .expeditionSettings:
      return tab == .settings ? nil : .unsupportedDestination
    case .missingData(let brandID, let categoryRaw):
      return tab == .settings
        && supports(.missingDataTools, for: brandID, preferences: preferences, registry: registry)
        && validMissingDataCategoryRawIDs.contains(categoryRaw)
        // Story cleanup is unavailable whenever that brand's Story feature is switched off.
        && (categoryRaw != "story" || preferences.displaySettings(for: brandID).showsStories)
        ? nil : .unsupportedDestination
    case .missingDataSettings:
      return tab == .settings ? nil : .unsupportedDestination
    case .brandManagement:
      return tab == .settings ? nil : .unsupportedDestination
    case .appearanceSettings, .tagsSettings, .drinkTagsSettings, .contextTagsSettings,
      .defaultsSettings, .overallDefaultsSettings, .editionDefaultsSettings,
      .notificationSettings, .dataManagementSettings:
      return tab == .settings ? nil : .unsupportedDestination
    case .monthlyReport(let scope), .yearInReview(let scope):
      return tab == .log && scopeIsEnabled(scope, preferences: preferences)
        ? nil : .unsupportedDestination
    case .sillyStats(let scope):
      return tab == .stats && scopeIsEnabled(scope, preferences: preferences)
        ? nil : .unsupportedDestination
    case .achievements(let scope):
      guard tab == .stats, scopeIsEnabled(scope, preferences: preferences) else {
        return .unsupportedDestination
      }
      if let brandID = scope.brandID,
        !supports(.achievements, for: brandID, preferences: preferences, registry: registry)
      {
        return .unsupportedDestination
      }
      return nil
    case .achievement(let instanceID):
      guard tab == .stats else { return .unsupportedDestination }
      switch instanceID.scope {
      case .global:
        return instanceID.achievementID.definitionScope == .global
          ? nil : .unsupportedDestination
      case .brand(let brandID):
        guard supports(
          .achievements,
          for: brandID,
          preferences: preferences,
          registry: registry
        ) else {
          return .unsupportedDestination
        }
        switch instanceID.achievementID.definitionScope {
        case .global:
          return .unsupportedDestination
        case .reusablePerBrand:
          return nil
        case .brandSpecific(let requiredBrandID):
          return requiredBrandID == brandID ? nil : .unsupportedDestination
        }
      }
    }
  }

  private static func scopeIsEnabled(
    _ scope: BrandScope,
    preferences: BrandPreferencesDocument
  ) -> Bool {
    switch scope {
    case .brand(let brandID):
      return preferences.preference(for: brandID)?.isEnabled == true
    case .allEnabled:
      return true
    case .allIncludingDisabled:
      return true
    }
  }

  private static func supports(
    _ capability: BrandCapability,
    for brandID: BrandID,
    preferences: BrandPreferencesDocument,
    registry: BrandRegistry
  ) -> Bool {
    // An explicit persisted brand uses Sipped's neutral user-managed feature set. Registry checks
    // remain authoritative only for legacy/imported IDs that have no local brand record.
    if preferences.preference(for: brandID)?.hasUserManagedIdentity == true {
      return capability != .bundledCatalogue && capability != .officialArtwork
    }
    return registry.supports(capability, for: brandID)
  }

  private static func pathHasValidGrammar(
    _ path: [AppRoute],
    tab: AppTab,
    scope: BrandScope
  ) -> Bool {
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
        return path.dropFirst().allSatisfy { route in
          switch route {
          case .drink, .catalogueDrink: return true
          default: return false
          }
        }
      case (.smartShelf, .allEnabled):
        return path.dropFirst().allSatisfy { route in
          switch route {
          case .drink, .catalogueDrink: true
          default: false
          }
        }
      case (.wishlist(let rootBrandID), .brand(let scopeBrandID))
        where rootBrandID == scopeBrandID:
        return path.dropFirst().allSatisfy { route in
          switch route {
          case .drink(let brandID, _): return brandID == rootBrandID
          default: return false
          }
        }
      default:
        return false
      }
    case .log:
      return featureThenDrinksPathIsValid(path) { route in
        if case .monthlyReport(let routeScope) = route { return routeScope == scope }
        if case .yearInReview(let routeScope) = route { return routeScope == scope }
        return false
      }
    case .random:
      return path.allSatisfy(\.isDrink)
    case .stats:
      return featureThenDrinksPathIsValid(path) { route in
        if case .sillyStats(let routeScope) = route { return routeScope == scope }
        if case .achievements(let routeScope) = route { return routeScope == scope }
        if case .achievement(let instanceID) = route {
          switch (instanceID.scope, scope) {
          case (.global, .allEnabled): return true
          case (.brand(let routeBrandID), .brand(let scopeBrandID)):
            return routeBrandID == scopeBrandID
          default: return false
          }
        }
        return false
      }
    case .settings:
      guard let first = path.first else { return true }
      switch first {
      case .brandManagement, .notificationSettings, .dataManagementSettings:
        // These are global settings surfaces and never host brand drink descendants.
        return scope == .allEnabled && path.count == 1
      case .missingDataSettings:
        // The destination page may push one brand-scoped category followed by drinks from that
        // same brand, while the settings router itself remains in its global scope.
        guard scope == .allEnabled else { return false }
        guard path.count > 1 else { return true }
        guard case .missingData(let brandID, _) = path[1] else { return false }
        return path.dropFirst(2).allSatisfy { route in
          guard case .drink(let drinkBrandID, _) = route else { return false }
          return drinkBrandID == brandID
        }
      case .expeditionSettings:
        // Settings first chooses a brand, then reuses the canonical pack, detail and link views.
        guard scope == .allEnabled else { return false }
        guard path.count > 1 else { return true }
        guard case .expeditions(let brandID) = path[1] else { return false }
        let descendants = Array(path.dropFirst(2))
        guard let firstDescendant = descendants.first else { return true }
        if descendants.count == 1 {
          switch firstDescendant {
          case .expeditionPack(let routeBrandID, _), .globalDrinkLinks(let routeBrandID):
            return routeBrandID == brandID
          default:
            return false
          }
        }
        guard descendants.count == 2,
          case .expeditionPack(let routeBrandID, _) = firstDescendant
        else {
          return false
        }
        // Only an opened pack can lead to a drink or the brand's shared link editor.
        switch descendants[1] {
        case .drink(let drinkBrandID, _), .globalDrinkLinks(let drinkBrandID):
          return routeBrandID == brandID && drinkBrandID == brandID
        default:
          return false
        }
      case .missingData(let brandID, _):
        guard scope == .brand(brandID) else { return false }
        return path.dropFirst().allSatisfy { route in
          guard case .drink(let drinkBrandID, _) = route else { return false }
          return drinkBrandID == brandID
        }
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

  private static func recovery(
    for request: AppNavigationRequest,
    sourceDescription: String,
    reason: AppRouteRecoveryReason,
    brandID: BrandID?,
    preferences: BrandPreferencesDocument,
    registry: BrandRegistry
  ) -> AppRouteValidationResult {
    .recovery(
      AppRouteRecovery(
        originalRequest: request,
        sourceDescription: sourceDescription,
        reason: reason,
        brandID: brandID,
        fallback: fallback(
          for: request,
          reason: reason,
          brandID: brandID,
          preferences: preferences,
          registry: registry
        )
      )
    )
  }

  private static func fallback(
    for request: AppNavigationRequest,
    reason: AppRouteRecoveryReason,
    brandID: BrandID?,
    preferences: BrandPreferencesDocument,
    registry: BrandRegistry
  ) -> AppNavigationRequest {
    // A disabled or unknown brand cannot be an immediately available fallback. Preserve it on the
    // recovery object for explicit enablement while directing ordinary fallback to the fridge.
    if reason == .disabledBrand || reason == .unknownBrand {
      return .fridge
    }
    if let brandID,
      (
        registry.definition(for: brandID) != nil
          || preferences.preference(for: brandID)?.hasUserManagedIdentity == true
      ),
      preferences.preference(for: brandID)?.isEnabled == true
    {
      return .collection(brandID)
    }
    if request.selectedTab == .stats {
      return AppNavigationRequest(
        selectedTab: .stats,
        scope: .allEnabled
      )
    }
    return .fridge
  }

  private static let validMissingDataCategoryRawIDs: Set<String> = [
    "image", "flavourTags", "rating", "originMarket", "contextTags", "notes", "story",
  ]
}

nonisolated enum AppRouteURLCodecError: String, Error, Equatable, Sendable {
  case malformedURL = "malformed-url"
  case unsupportedScheme = "unsupported-scheme"
  case unsupportedVersion = "unsupported-version"
  case unsupportedDestination = "unsupported-destination"
  case invalidIdentifier = "invalid-identifier"
}

// The custom-scheme grammar is strict and versioned. Parsing produces the same complete request
// as notifications; it never performs registry lookup or normalises an unknown brand identifier.
nonisolated enum AppRouteURLCodec {
  static let scheme = "sipped"
  static let currentVersionHost = "v1"

  static func request(from url: URL) throws -> AppNavigationRequest {
    guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
      throw AppRouteURLCodecError.malformedURL
    }
    guard components.scheme == scheme else { throw AppRouteURLCodecError.unsupportedScheme }
    guard let host = components.host, !host.isEmpty else {
      throw AppRouteURLCodecError.malformedURL
    }
    guard host == currentVersionHost else {
      throw AppRouteURLCodecError.unsupportedVersion
    }
    guard components.user == nil, components.password == nil, components.port == nil,
      components.query == nil, components.fragment == nil
    else { throw AppRouteURLCodecError.malformedURL }

    let encodedPath = components.percentEncodedPath
    let lowercasePath = encodedPath.lowercased()
    guard !lowercasePath.contains("%2f"), !lowercasePath.contains("%5c") else {
      throw AppRouteURLCodecError.malformedURL
    }
    let encodedComponents = encodedPath.split(separator: "/", omittingEmptySubsequences: false)
    guard encodedComponents.first == "", encodedComponents.count > 1,
      encodedComponents.dropFirst().allSatisfy({ !$0.isEmpty })
    else { throw AppRouteURLCodecError.malformedURL }
    let path = try encodedComponents.dropFirst().map { component -> String in
      guard let decoded = String(component).removingPercentEncoding,
        !decoded.isEmpty,
        !decoded.contains("/"),
        !decoded.contains("\\")
      else { throw AppRouteURLCodecError.malformedURL }
      return decoded
    }

    guard let namespace = path.first else { throw AppRouteURLCodecError.malformedURL }
    switch namespace {
    case "global":
      return try globalRequest(path)
    case "settings":
      return try settingsRequest(path)
    case "brand":
      return try brandRequest(path)
    default:
      throw AppRouteURLCodecError.unsupportedDestination
    }
  }

  static func provenBrandID(in url: URL) -> BrandID? {
    guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
      components.scheme == scheme,
      components.host == currentVersionHost,
      !components.percentEncodedPath.lowercased().contains("%2f"),
      !components.percentEncodedPath.lowercased().contains("%5c")
    else { return nil }
    let parts = components.path.split(separator: "/").map(String.init)
    guard parts.count >= 2, parts[0] == "brand", isSlug(parts[1]) else { return nil }
    return BrandID(rawValue: parts[1])
  }

  static func url(for request: AppNavigationRequest) throws -> URL {
    let path = try canonicalPath(for: request)
    guard path.allSatisfy({ isSafeComponent($0) }) else {
      throw AppRouteURLCodecError.invalidIdentifier
    }
    var components = URLComponents()
    components.scheme = scheme
    components.host = currentVersionHost
    components.percentEncodedPath = "/" + path.joined(separator: "/")
    guard let url = components.url else { throw AppRouteURLCodecError.malformedURL }
    // Positional parsing is stricter than the generic URL-safe alphabet: brand and catalogue IDs
    // are lowercase slugs, while achievement IDs intentionally retain camel case. Refuse any
    // encoder input that would not decode to the exact same authoritative request.
    guard (try? self.request(from: url)) == request else {
      throw AppRouteURLCodecError.invalidIdentifier
    }
    return url
  }

  private static func globalRequest(_ path: [String]) throws -> AppNavigationRequest {
    guard path.count >= 2 else { throw AppRouteURLCodecError.malformedURL }
    let destination = Array(path.dropFirst())
    if destination == ["home"] {
      return .fridge
    }
    if destination == ["new-drink"] {
      return AppNavigationRequest(
        selectedTab: .home,
        scope: .allEnabled,
        presentation: .newDrink
      )
    }
    if destination == ["scan-barcode"] {
      return AppNavigationRequest(selectedTab: .home, scope: .allEnabled, presentation: .scanBarcode)
    }
    if destination == ["log"] {
      return AppNavigationRequest(selectedTab: .log, scope: .allEnabled)
    }
    if destination == ["random"] {
      return AppNavigationRequest(selectedTab: .random, scope: .allEnabled)
    }
    if destination == ["stats"] {
      return AppNavigationRequest(selectedTab: .stats, scope: .allEnabled)
    }
    if destination == ["search"] {
      return AppNavigationRequest(
        selectedTab: .home,
        scope: .allEnabled,
        path: [.allEnabledCollection]
      )
    }
    if destination.count == 2, destination[0] == "smart-shelf" {
      guard let id = UUID(uuidString: destination[1]) else { throw AppRouteURLCodecError.invalidIdentifier }
      return .smartShelf(id)
    }
    if destination == ["settings"] {
      return AppNavigationRequest(selectedTab: .settings, scope: .allEnabled)
    }
    if destination == ["achievements"] {
      return AppNavigationRequest(
        selectedTab: .stats,
        scope: .allEnabled,
        path: [.achievements(.allEnabled)]
      )
    }
    if destination.count == 2, destination[0] == "achievement" {
      let achievementRaw = destination[1]
      guard let achievementID = AchievementID(rawValue: achievementRaw) else {
        throw AppRouteURLCodecError.invalidIdentifier
      }
      return AppNavigationRequest(
        selectedTab: .stats,
        scope: .allEnabled,
        path: [
          .achievement(AchievementInstanceID(achievementID: achievementID, scope: .global))
        ]
      )
    }
    throw AppRouteURLCodecError.unsupportedDestination
  }

  private static func settingsRequest(_ path: [String]) throws -> AppNavigationRequest {
    switch Array(path.dropFirst()) {
    case ["brands"]:
      return AppNavigationRequest(
        selectedTab: .settings,
        scope: .allEnabled,
        path: [.brandManagement]
      )
    case ["notifications"]:
      return AppNavigationRequest(
        selectedTab: .settings,
        scope: .allEnabled,
        path: [.notificationSettings]
      )
    default:
      throw AppRouteURLCodecError.unsupportedDestination
    }
  }

  private static func brandRequest(_ path: [String]) throws -> AppNavigationRequest {
    guard path.count >= 3, isSlug(path[1]) else {
      throw AppRouteURLCodecError.invalidIdentifier
    }
    let brandID = BrandID(rawValue: path[1])
    let scope = BrandScope.brand(brandID)
    let collectionRoot = AppRoute.brandCollection(brandID)
    let destination = Array(path.dropFirst(2))
    if destination == ["collection"] {
      return .collection(brandID)
    }
    if destination == ["new-drink"] {
      return AppNavigationRequest(
        selectedTab: .home,
        scope: scope,
        presentation: .newDrink
      )
    }
    if destination == ["wishlist"] {
      return AppNavigationRequest(
        selectedTab: .home,
        scope: scope,
        path: [.wishlist(brandID)]
      )
    }
    if destination.count == 2, destination[0] == "drink" {
      let backupIDRaw = destination[1]
      guard let backupID = UUID(uuidString: backupIDRaw) else {
        throw AppRouteURLCodecError.invalidIdentifier
      }
      return AppNavigationRequest(
        selectedTab: .home,
        scope: scope,
        path: [collectionRoot, .drink(brandID: brandID, backupID: backupID)]
      )
    }
    if destination.count == 2, destination[0] == "catalogue" {
      let drinkID = destination[1]
      guard isSlug(drinkID) else { throw AppRouteURLCodecError.invalidIdentifier }
      return AppNavigationRequest(
        selectedTab: .home,
        scope: scope,
        path: [
          collectionRoot,
          .catalogueDrink(DrinkKey(brandID: brandID, catalogueDrinkID: drinkID)),
        ]
      )
    }
    if destination == ["log"] {
      return AppNavigationRequest(selectedTab: .log, scope: scope)
    }
    if destination == ["random"] {
      return AppNavigationRequest(selectedTab: .random, scope: scope)
    }
    if destination == ["stats"] {
      return AppNavigationRequest(selectedTab: .stats, scope: scope)
    }
    if destination == ["achievements"] {
      return AppNavigationRequest(
        selectedTab: .stats,
        scope: scope,
        path: [.achievements(scope)]
      )
    }
    if destination.count == 2, destination[0] == "achievement" {
      let achievementRaw = destination[1]
      guard let achievementID = AchievementID(rawValue: achievementRaw) else {
        // The brand prefix remains proven even when this app version does not know the requested
        // definition, so recovery can offer that exact brand's collection.
        throw AppRouteURLCodecError.unsupportedDestination
      }
      return AppNavigationRequest(
        selectedTab: .stats,
        scope: scope,
        path: [
          .achievement(
            AchievementInstanceID(achievementID: achievementID, scope: .brand(brandID))
          )
        ]
      )
    }
    if destination == ["expeditions"] {
      return AppNavigationRequest(
        selectedTab: .home,
        scope: scope,
        path: [collectionRoot, .expeditions(brandID)]
      )
    }
    if destination.count == 2, destination[0] == "expedition" {
      let instanceIDRaw = destination[1]
      guard let instanceID = UUID(uuidString: instanceIDRaw) else {
        throw AppRouteURLCodecError.invalidIdentifier
      }
      return AppNavigationRequest(
        selectedTab: .home,
        scope: scope,
        path: [
          collectionRoot,
          .expeditions(brandID),
          .expeditionPack(brandID: brandID, instanceID: instanceID),
        ]
      )
    }
    if destination.count == 2, destination[0] == "missing-data" {
      let categoryRaw = destination[1]
      return AppNavigationRequest(
        selectedTab: .settings,
        scope: scope,
        path: [.missingData(brandID: brandID, categoryRaw: categoryRaw)]
      )
    }
    throw AppRouteURLCodecError.unsupportedDestination
  }

  private static func canonicalPath(for request: AppNavigationRequest) throws -> [String] {
    if request.presentation == .newDrink,
      request.selectedTab == .home,
      request.path.isEmpty
    {
      switch request.scope {
      case .allEnabled:
        return ["global", "new-drink"]
      case .brand(let brandID):
        return ["brand", brandID.rawValue, "new-drink"]
      case .allIncludingDisabled:
        throw AppRouteURLCodecError.unsupportedDestination
      }
    }
    if request.presentation == .scanBarcode, request.selectedTab == .home,
       request.scope == .allEnabled, request.path.isEmpty {
      return ["global", "scan-barcode"]
    }
    guard request.presentation == nil else {
      throw AppRouteURLCodecError.unsupportedDestination
    }

    if request.scope == .allEnabled {
      if request.selectedTab == .home, request.path.count == 1,
         case .smartShelf(let id) = request.path[0] {
        return ["global", "smart-shelf", id.uuidString.lowercased()]
      }
      if request.path.isEmpty {
        switch request.selectedTab {
        case .home: return ["global", "home"]
        case .log: return ["global", "log"]
        case .random: return ["global", "random"]
        case .stats: return ["global", "stats"]
        case .settings: return ["global", "settings"]
        }
      }
      if request.selectedTab == .home, request.path == [.allEnabledCollection] {
        return ["global", "search"]
      }
      if request.selectedTab == .stats, request.path == [.achievements(.allEnabled)] {
        return ["global", "achievements"]
      }
      if request.selectedTab == .stats, request.path.count == 1,
        case .achievement(let instanceID) = request.path[0],
        instanceID.scope == .global
      {
        return ["global", "achievement", instanceID.achievementID.rawValue]
      }
    }

    if request.selectedTab == .settings, request.scope == .allEnabled,
      request.path == [.brandManagement]
    {
      return ["settings", "brands"]
    }
    if request.selectedTab == .settings, request.scope == .allEnabled,
      request.path == [.notificationSettings]
    {
      return ["settings", "notifications"]
    }

    guard case .brand(let brandID) = request.scope else {
      throw AppRouteURLCodecError.unsupportedDestination
    }
    if request.path.isEmpty {
      switch request.selectedTab {
      case .log: return ["brand", brandID.rawValue, "log"]
      case .random: return ["brand", brandID.rawValue, "random"]
      case .stats: return ["brand", brandID.rawValue, "stats"]
      case .home, .settings: break
      }
    }
    if request.selectedTab == .home, request.path.count == 1,
      case .brandCollection(let rootBrandID) = request.path[0],
      rootBrandID == brandID
    {
      return ["brand", brandID.rawValue, "collection"]
    }
    if request.selectedTab == .home, request.path == [.wishlist(brandID)] {
      return ["brand", brandID.rawValue, "wishlist"]
    }
    if request.selectedTab == .home, request.path.count == 2,
      case .brandCollection(let rootBrandID) = request.path[0],
      rootBrandID == brandID
    {
      switch request.path[1] {
      case .drink(let routeBrandID, let backupID) where routeBrandID == brandID:
        return ["brand", brandID.rawValue, "drink", backupID.uuidString.lowercased()]
      case .catalogueDrink(let key) where key.brandID == brandID:
        return ["brand", brandID.rawValue, "catalogue", key.catalogueDrinkID]
      case .expeditions(let routeBrandID) where routeBrandID == brandID:
        return ["brand", brandID.rawValue, "expeditions"]
      default:
        break
      }
    }
    if request.selectedTab == .home, request.path.count == 3,
      case .brandCollection(let rootBrandID) = request.path[0],
      case .expeditions(let expeditionBrandID) = request.path[1],
      case .expeditionPack(let packBrandID, let instanceID) = request.path[2],
      rootBrandID == brandID,
      expeditionBrandID == brandID,
      packBrandID == brandID
    {
      return ["brand", brandID.rawValue, "expedition", instanceID.uuidString.lowercased()]
    }
    if request.selectedTab == .stats, request.path.count == 1 {
      switch request.path[0] {
      case .achievements(.brand(let routeBrandID)) where routeBrandID == brandID:
        return ["brand", brandID.rawValue, "achievements"]
      case .achievement(let instanceID) where instanceID.scope == .brand(brandID):
        return ["brand", brandID.rawValue, "achievement", instanceID.achievementID.rawValue]
      default:
        break
      }
    }
    if request.selectedTab == .settings, request.path.count == 1,
      case .missingData(let routeBrandID, let categoryRaw) = request.path[0],
      routeBrandID == brandID
    {
      return ["brand", brandID.rawValue, "missing-data", categoryRaw]
    }
    throw AppRouteURLCodecError.unsupportedDestination
  }

  private static func isSlug(_ value: String) -> Bool {
    guard !value.isEmpty, value.first != "-", value.last != "-" else { return false }
    // Route slugs intentionally use the registry's portable ASCII identity alphabet. This avoids
    // visually confusable Unicode identifiers while still preserving every valid unknown slug.
    return value.utf8.allSatisfy { byte in
      (97...122).contains(byte) || (48...57).contains(byte) || byte == 45
    } && !value.contains("--")
  }

  private static func isSafeComponent(_ value: String) -> Bool {
    !value.isEmpty && value.utf8.allSatisfy { byte in
      (65...90).contains(byte) || (97...122).contains(byte) || (48...57).contains(byte)
        || byte == 45 || byte == 46
    }
  }
}

nonisolated enum AppInboundRouteSource: Equatable, Sendable {
  case url(String)
  case notification
  case appShortcut(UUID)
  #if os(macOS)
  // Native application commands are macOS-only and remain distinguishable from external URLs
  // and achievement notifications while they use the same focused-window delivery queue.
  case appCommand
  #endif

  var description: String {
    switch self {
    case .url(let rawURL): rawURL
    case .notification: "achievement notification"
    case .appShortcut: "App Shortcut"
    #if os(macOS)
    case .appCommand: "application command"
    #endif
    }
  }
}

nonisolated enum AppInboundRoutePayload: Equatable, Sendable {
  case request(AppNavigationRequest)
  case rejectedURL(rawURL: String, error: AppRouteURLCodecError, brandID: BrandID?)
  case rejectedNotification(reason: AppRouteRecoveryReason)
}

nonisolated struct AppInboundRouteEnvelope: Identifiable, Equatable, Sendable {
  let id: UUID
  let source: AppInboundRouteSource
  let payload: AppInboundRoutePayload
  let targetConsumerID: UUID?
}

// A fresh opaque token distinguishes two RootView lifetimes that reuse one stable scene ID. An
// awaited task from an old root can therefore never acknowledge a newer root's reclaimed item.
nonisolated struct AppInboundRouteClaim: Equatable, Sendable {
  let token: UUID
  let consumerID: UUID
  let envelope: AppInboundRouteEnvelope
}

// The inbox exists for the process lifetime, above LaunchLoadingView and RootView. Enqueue and
// acknowledgement are separate so a route survives view reconstruction and is consumed exactly
// once only after persistence and startup restoration are ready.
@MainActor
final class AppRouteInbox: ObservableObject {
  static let shared = AppRouteInbox()

  @Published private(set) var revision: UInt64 = 0
  private var queue: [AppInboundRouteEnvelope] = []
  private var consumerActivity: [UUID: Bool] = [:]
  private var activeConsumerOrder: [UUID] = []
  private var explicitlyFocusedConsumerID: UUID?
  private var claimsByEnvelopeID: [UUID: (token: UUID, consumerID: UUID)] = [:]
  // Invocation identity, rather than route equality, separates a redelivery from a new user tap.
  // Only opaque UUIDs are retained for this process lifetime; no private parameters are persisted.
  private var receivedShortcutIDs: Set<UUID> = []
  private let maximumCount: Int

  init(maximumCount: Int = 32) {
    self.maximumCount = max(maximumCount, 1)
  }

  var pendingCount: Int { queue.count }

  func receive(_ url: URL, targetConsumerID: UUID? = nil) {
    do {
      enqueue(
        .request(try AppRouteURLCodec.request(from: url)),
        source: .url(url.absoluteString),
        targetConsumerID: targetConsumerID
      )
    } catch let error as AppRouteURLCodecError {
      enqueue(
        .rejectedURL(
          rawURL: url.absoluteString,
          error: error,
          brandID: AppRouteURLCodec.provenBrandID(in: url)
        ),
        source: .url(url.absoluteString),
        targetConsumerID: targetConsumerID
      )
    } catch {
      enqueue(
        .rejectedURL(
          rawURL: url.absoluteString,
          error: .malformedURL,
          brandID: AppRouteURLCodec.provenBrandID(in: url)
        ),
        source: .url(url.absoluteString),
        targetConsumerID: targetConsumerID
      )
    }
  }

  func enqueueNotification(_ request: AppNavigationRequest) {
    enqueue(.request(request), source: .notification, targetConsumerID: nil)
  }

  @discardableResult
  func enqueueShortcut(_ request: AppNavigationRequest, invocationID: UUID = UUID()) -> Bool {
    guard receivedShortcutIDs.insert(invocationID).inserted else { return false }
    enqueue(.request(request), source: .appShortcut(invocationID), targetConsumerID: nil,
      envelopeID: invocationID)
    return true
  }

  #if os(macOS)
  func enqueueAppCommand(
    _ request: AppNavigationRequest,
    targetConsumerID: UUID? = nil
  ) {
    // SwiftUI commands provide the focused scene ID explicitly. The nil fallback preserves
    // delivery when macOS invokes a command while no Sipped window currently publishes focus.
    enqueue(
      .request(request),
      source: .appCommand,
      targetConsumerID: targetConsumerID
    )
  }
  #endif

  func enqueueRejectedNotification(reason: AppRouteRecoveryReason) {
    enqueue(
      .rejectedNotification(reason: reason),
      source: .notification,
      targetConsumerID: nil
    )
  }

  func registerConsumer(_ consumerID: UUID, isActive: Bool) {
    guard consumerActivity[consumerID] == nil else {
      setConsumer(consumerID, isActive: isActive)
      return
    }
    consumerActivity[consumerID] = isActive
    updateActiveOrder(for: consumerID, isActive: isActive)
    revision &+= 1
  }

  func setConsumer(_ consumerID: UUID, isActive: Bool) {
    guard consumerActivity[consumerID] != isActive
      || (isActive && activeConsumerOrder.last != consumerID)
    else { return }
    consumerActivity[consumerID] = isActive
    updateActiveOrder(for: consumerID, isActive: isActive)
    if !isActive {
      releaseClaims(for: consumerID)
      if explicitlyFocusedConsumerID == consumerID { explicitlyFocusedConsumerID = nil }
    }
    revision &+= 1
  }

  func unregisterConsumer(_ consumerID: UUID) {
    consumerActivity.removeValue(forKey: consumerID)
    activeConsumerOrder.removeAll { $0 == consumerID }
    releaseClaims(for: consumerID)
    if explicitlyFocusedConsumerID == consumerID { explicitlyFocusedConsumerID = nil }
    // A scene-targeted URL must survive that scene closing before its store becomes ready. It
    // becomes untargeted and can be claimed by the next active scene instead of disappearing.
    queue = queue.map { envelope in
      guard envelope.targetConsumerID == consumerID else { return envelope }
      return AppInboundRouteEnvelope(
        id: envelope.id,
        source: envelope.source,
        payload: envelope.payload,
        targetConsumerID: nil
      )
    }
    revision &+= 1
  }

  func markConsumerFocused(_ consumerID: UUID) {
    // Keep a key-window report that arrives before SwiftUI's scene task registers the consumer.
    // Later background-window registration cannot overwrite this explicit focus identity.
    if let previousConsumerID = explicitlyFocusedConsumerID,
      previousConsumerID != consumerID
    {
      // An untargeted notification belongs to whichever window is focused when validation
      // completes. A focus transfer invalidates only those claims; scene-targeted URLs stay put.
      let untargetedClaimIDs = claimsByEnvelopeID.compactMap { element -> UUID? in
        let (envelopeID, claim) = element
        guard claim.consumerID == previousConsumerID,
          queue.first(where: { $0.id == envelopeID })?.targetConsumerID == nil
        else { return nil }
        return envelopeID
      }
      for envelopeID in untargetedClaimIDs {
        claimsByEnvelopeID.removeValue(forKey: envelopeID)
      }
    }
    explicitlyFocusedConsumerID = consumerID
    if consumerActivity[consumerID] == true {
      updateActiveOrder(for: consumerID, isActive: true)
    }
    revision &+= 1
  }

  func wakeConsumer(_ consumerID: UUID) {
    guard consumerActivity[consumerID] == true else { return }
    revision &+= 1
  }

  func claimNext(for consumerID: UUID) -> AppInboundRouteClaim? {
    guard consumerActivity[consumerID] == true else { return nil }
    let envelope = queue.first { candidate in
      if let targetConsumerID = candidate.targetConsumerID {
        return targetConsumerID == consumerID
      }
      // Notifications without a scene target go to the most recently focused active scene. A
      // slow URL in another scene cannot block this independent queue candidate.
      let focusedConsumerID = explicitlyFocusedConsumerID.flatMap { focusedID in
        consumerActivity[focusedID] == true ? focusedID : nil
      } ?? activeConsumerOrder.last
      return focusedConsumerID == consumerID
    }
    guard let envelope else { return nil }
    // Preserve FIFO within one scene even when its first item is awaiting catalogue validation.
    // Other scenes may still claim their own earlier eligible item independently.
    guard claimsByEnvelopeID[envelope.id] == nil else { return nil }
    let claim = AppInboundRouteClaim(
      token: UUID(),
      consumerID: consumerID,
      envelope: envelope
    )
    claimsByEnvelopeID[envelope.id] = (claim.token, consumerID)
    return claim
  }

  @discardableResult
  func acknowledge(_ claim: AppInboundRouteClaim) -> Bool {
    guard let storedClaim = claimsByEnvelopeID[claim.envelope.id],
      storedClaim.token == claim.token,
      storedClaim.consumerID == claim.consumerID,
      consumerActivity[claim.consumerID] == true,
      let index = queue.firstIndex(where: { $0.id == claim.envelope.id })
    else { return false }
    queue.remove(at: index)
    claimsByEnvelopeID.removeValue(forKey: claim.envelope.id)
    return true
  }

  func releaseClaim(_ claim: AppInboundRouteClaim) {
    guard let storedClaim = claimsByEnvelopeID[claim.envelope.id],
      storedClaim.token == claim.token,
      storedClaim.consumerID == claim.consumerID
    else { return }
    claimsByEnvelopeID.removeValue(forKey: claim.envelope.id)
    revision &+= 1
  }

  private func enqueue(
    _ payload: AppInboundRoutePayload,
    source: AppInboundRouteSource,
    targetConsumerID: UUID?,
    envelopeID: UUID = UUID()
  ) {
    if queue.count >= maximumCount {
      // Active claims are never invalidated merely to enforce the bound. If every retained item is
      // in flight, allow one temporary overflow; the next enqueue replaces that unclaimed overflow
      // so the newest user action still wins and growth remains bounded.
      if let discardIndex = queue.firstIndex(where: {
        claimsByEnvelopeID[$0.id] == nil
      }) {
        queue.remove(at: discardIndex)
      }
    }
    queue.append(
      AppInboundRouteEnvelope(
        id: envelopeID,
        source: source,
        payload: payload,
        targetConsumerID: targetConsumerID
      )
    )
    revision &+= 1
  }

  private func updateActiveOrder(for consumerID: UUID, isActive: Bool) {
    activeConsumerOrder.removeAll { $0 == consumerID }
    if isActive { activeConsumerOrder.append(consumerID) }
  }

  private func releaseClaims(for consumerID: UUID) {
    claimsByEnvelopeID = claimsByEnvelopeID.filter { $0.value.consumerID != consumerID }
  }
}
