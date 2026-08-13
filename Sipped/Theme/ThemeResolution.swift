import SwiftUI

// ThemeID is an open, persisted identifier. Unknown values survive preferences and backups even
// when this version of Sipped cannot render them yet.
nonisolated struct ThemeID: RawRepresentable, Codable, Hashable, Sendable, Identifiable {
  let rawValue: String

  init(rawValue: String) {
    self.rawValue = rawValue
  }

  var id: String { rawValue }

  static let classic = ThemeID(rawValue: "classic")
  static let citrus = ThemeID(rawValue: "citrus")
  static let berry = ThemeID(rawValue: "berry")
  static let ocean = ThemeID(rawValue: "ocean")
  static let grape = ThemeID(rawValue: "grape")
  static let midnight = ThemeID(rawValue: "midnight")
  static let cleanGlass = ThemeID(rawValue: "clean-glass")
  static let monochrome = ThemeID(rawValue: "monochrome")
  static let retroCooler = ThemeID(rawValue: "retro-cooler")
  static let highContrast = ThemeID(rawValue: "high-contrast")

  // This order is the stable wardrobe order used by Settings, previews, tests and backups.
  static let ordered: [ThemeID] = [
    .classic, .citrus, .berry, .ocean, .grape, .midnight,
    .cleanGlass, .monochrome, .retroCooler, .highContrast,
  ]
  static let known = Set(ordered)
}

// Availability is explicit so a future platform restriction or retirement never requires
// deleting or reusing a persisted identifier.
nonisolated enum SippedThemeAvailability: Hashable, Sendable {
  case available
  case experimental
  case platformUnavailable(reason: String)
  case retired(replacement: ThemeID)

  var isSelectable: Bool {
    switch self {
    case .available, .experimental: true
    case .platformUnavailable, .retired: false
    }
  }
}

// Decorations are small, optional accents. Essential state always uses text, symbols and semantic
// colours so Reduce Motion and Reduce Transparency can remove decoration without losing meaning.
nonisolated struct SippedThemeDecoration: Hashable, Sendable {
  let reflectionOpacity: Double
  let glowOpacity: Double
  let supportsMotion: Bool

  static let restrained = SippedThemeDecoration(
    reflectionOpacity: 0.16,
    glowOpacity: 0.12,
    supportsMotion: true
  )
}

// One immutable catalogue owns theme metadata and ordering. SippedAppTheme remains the rendering
// enum so existing stored values and call sites stay source-compatible.
nonisolated struct SippedThemeDefinition: Hashable, Sendable, Identifiable {
  let id: ThemeID
  let displayName: String
  let accessibilityDescription: String
  let availability: SippedThemeAvailability
  let decoration: SippedThemeDecoration
}

nonisolated enum SippedThemeCatalogue {
  static let definitions: [SippedThemeDefinition] = [
    definition(.classic, "Classic Sipped", "Fresh green surfaces with familiar Sipped accents."),
    definition(.citrus, "Bright Store", "Warm, bright cooler colours with a citrus accent."),
    definition(
      .berry, "Berry Pop", "Pink berry surfaces with strong blue and gold status colours."),
    definition(.ocean, "Ember", "Warm ember surfaces with cool contrasting detail colours."),
    definition(.grape, "Neon Grape", "Purple neon surfaces with vivid accessible accents."),
    definition(.midnight, "Midnight", "Deep blue surfaces with a clear sky-blue accent."),
    definition(.cleanGlass, "Clean Glass", "Cool glass surfaces with restrained teal highlights."),
    definition(.monochrome, "Monochrome", "Neutral grey surfaces with shape-led state cues."),
    definition(
      .retroCooler, "Retro Cooler", "Cream and teal colours inspired by a vintage cooler."),
    definition(.highContrast, "High Contrast", "Maximum black, white and yellow separation."),
  ]

  static let byID = Dictionary(uniqueKeysWithValues: definitions.map { ($0.id, $0) })
  static let selectableThemeIDs = definitions.filter(\.availability.isSelectable).map(\.id)

  // Retired identifiers stay decodable and receive an explicit replacement. The current release
  // has no retired public themes, but this compatibility entry exercises the forward-safe path.
  static let retiredReplacements: [ThemeID: ThemeID] = [
    ThemeID(rawValue: "sipped-original-beta"): .classic
  ]

  static func definition(for id: ThemeID) -> SippedThemeDefinition? { byID[id] }

  static func resolvedSupportedID(for id: ThemeID) -> ThemeID? {
    if let definition = byID[id], definition.availability.isSelectable { return id }
    return retiredReplacements[id]
  }

  private static func definition(
    _ id: ThemeID,
    _ displayName: String,
    _ accessibilityDescription: String
  ) -> SippedThemeDefinition {
    SippedThemeDefinition(
      id: id,
      displayName: displayName,
      accessibilityDescription: accessibilityDescription,
      availability: .available,
      decoration: .restrained
    )
  }
}

// Constant mode keeps one palette throughout the app. Per-brand mode applies an explicit saved
// brand choice only while a concrete enabled brand is being presented.
nonisolated enum SippedThemeMode: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
  case constant
  case perBrand = "per-brand"

  nonisolated static let storageKey = "sippedThemeMode"

  var id: String { rawValue }

  var title: String {
    switch self {
    case .constant: "Constant"
    case .perBrand: "Per Brand"
    }
  }

  var explanation: String {
    switch self {
    case .constant: "Use the global theme everywhere."
    case .perBrand: "Use saved brand themes inside each brand and the global theme elsewhere."
    }
  }
}

// All-enabled and global screens intentionally have distinct semantic contexts even though both
// resolve to the global palette. Keeping the distinction makes routing tests explicit.
nonisolated enum ThemePresentationContext: Hashable, Sendable {
  case global
  case allEnabledBrands
  case brand(BrandID)

  static func loading(preferences: BrandPreferencesDocument) -> Self {
    // Resolve through the same validator RootView uses instead of trusting the raw last-brand or
    // snapshot fields. Empty inventories conservatively turn entity routes into their validated
    // collection fallback, which retains the correct palette without opening the SwiftData store.
    let startup = AppNavigationPolicy.resolveStartup(
      preferences: preferences,
      drinks: [],
      expeditionPacks: []
    )
    return routeAware(
      tab: startup.selectedTab,
      scope: startup.scope,
      path: startup.path
    )
  }

  static func routeAware(tab: AppTab, scope: BrandScope, path: [AppRoute]) -> Self {
    if let routeScope = path.last?.scope {
      switch routeScope {
      case .brand(let brandID): return .brand(brandID)
      case .allEnabled, .allIncludingDisabled: return .allEnabledBrands
      }
    }

    // Home and Settings roots are global product surfaces. Feature roots use their selected scope.
    guard tab != .home, tab != .settings else { return .global }
    switch scope {
    case .brand(let brandID): return .brand(brandID)
    case .allEnabled, .allIncludingDisabled: return .allEnabledBrands
    }
  }
}

nonisolated enum ThemeFallbackReason: String, Codable, Hashable, Sendable {
  case none
  case unknownGlobalTheme
  case retiredGlobalTheme
  case globalContext
  case missingBrandPreference
  case disabledBrand
  case unknownBrand
  case inheritsGlobal
  case unknownBrandTheme
  case retiredBrandTheme
  case disallowedBrandTheme
}

nonisolated struct ThemeResolution: Equatable, Sendable {
  let context: ThemePresentationContext
  let requestedThemeID: ThemeID?
  let resolvedThemeID: ThemeID
  let fallbackReason: ThemeFallbackReason

  static let classicGlobal = ThemeResolution(
    context: .global,
    requestedThemeID: .classic,
    resolvedThemeID: .classic,
    fallbackReason: .none
  )

  @MainActor
  var theme: SippedAppTheme {
    SippedAppTheme(rawValue: resolvedThemeID.rawValue) ?? .classic
  }
}

nonisolated enum SippedThemeTransitionDecision: Equatable, Sendable {
  case immediate
  case animated(duration: TimeInterval)
}

nonisolated enum SippedThemeTransitionPolicy {
  // Navigation-driven palette changes and explicit wardrobe changes share this one programmed
  // duration. Data readiness remains independently measured by the transition harness.
  static let duration: TimeInterval = 0.45

  static func decision(
    from sourceThemeID: ThemeID,
    to destinationThemeID: ThemeID,
    reduceMotion: Bool
  ) -> SippedThemeTransitionDecision {
    guard !reduceMotion, sourceThemeID != destinationThemeID else { return .immediate }
    return .animated(duration: duration)
  }

  @MainActor
  static func animation(for decision: SippedThemeTransitionDecision) -> Animation? {
    switch decision {
    case .immediate:
      nil
    case .animated(let duration):
      .easeInOut(duration: duration)
    }
  }
}

// Resolution is pure and side-effect free: unknown IDs are preserved by their owning document,
// while rendering receives a deterministic known fallback.
nonisolated enum SippedThemeResolver {
  static func resolve(
    mode: SippedThemeMode,
    globalThemeID: ThemeID,
    context: ThemePresentationContext,
    preferences: BrandPreferencesDocument,
    registry: BrandRegistry = .supported
  ) -> ThemeResolution {
    let resolvedGlobal = SippedThemeCatalogue.resolvedSupportedID(for: globalThemeID)
    let validGlobalID = resolvedGlobal ?? .classic
    let globalFallback: ThemeFallbackReason
    if ThemeID.known.contains(globalThemeID) {
      globalFallback = .none
    } else if resolvedGlobal != nil {
      globalFallback = .retiredGlobalTheme
    } else {
      globalFallback = .unknownGlobalTheme
    }

    guard mode == .perBrand else {
      return ThemeResolution(
        context: context,
        requestedThemeID: globalThemeID,
        resolvedThemeID: validGlobalID,
        fallbackReason: globalFallback
      )
    }

    guard case .brand(let brandID) = context else {
      return ThemeResolution(
        context: context,
        requestedThemeID: globalThemeID,
        resolvedThemeID: validGlobalID,
        fallbackReason: globalFallback == .none ? .globalContext : globalFallback
      )
    }
    guard let preference = preferences.preference(for: brandID) else {
      return fallback(context, globalThemeID, validGlobalID, .missingBrandPreference)
    }
    guard preference.isEnabled else {
      return fallback(context, globalThemeID, validGlobalID, .disabledBrand)
    }
    guard let definition = registry.definition(for: brandID)
      ?? preference.userManagedDefinition(registry: registry) else {
      return fallback(context, globalThemeID, validGlobalID, .unknownBrand)
    }
    guard let rawBrandThemeID = preference.selectedThemeRawID else {
      return fallback(context, globalThemeID, validGlobalID, .inheritsGlobal)
    }

    let brandThemeID = ThemeID(rawValue: rawBrandThemeID)
    guard let resolvedBrandThemeID = SippedThemeCatalogue.resolvedSupportedID(for: brandThemeID)
    else {
      return fallback(context, brandThemeID, validGlobalID, .unknownBrandTheme)
    }
    guard definition.themeRecommendations.availableThemeIDs.contains(resolvedBrandThemeID) else {
      return fallback(context, brandThemeID, validGlobalID, .disallowedBrandTheme)
    }
    return ThemeResolution(
      context: context,
      requestedThemeID: brandThemeID,
      resolvedThemeID: resolvedBrandThemeID,
      fallbackReason: brandThemeID == resolvedBrandThemeID ? .none : .retiredBrandTheme
    )
  }

  private static func fallback(
    _ context: ThemePresentationContext,
    _ requestedThemeID: ThemeID?,
    _ resolvedThemeID: ThemeID,
    _ reason: ThemeFallbackReason
  ) -> ThemeResolution {
    ThemeResolution(
      context: context,
      requestedThemeID: requestedThemeID,
      resolvedThemeID: resolvedThemeID,
      fallbackReason: reason
    )
  }
}

private struct SippedThemeResolutionKey: EnvironmentKey {
  static let defaultValue = ThemeResolution.classicGlobal
}

extension EnvironmentValues {
  var sippedThemeResolution: ThemeResolution {
    get { self[SippedThemeResolutionKey.self] }
    set { self[SippedThemeResolutionKey.self] = newValue }
  }
}

private struct BrandThemePreferencesProjectionKey: EnvironmentKey {
  // Unit-test hosts and isolated previews can omit the live projection and will render through
  // the deterministic global fallback instead of touching preference files.
  static let defaultValue: BrandThemePreferencesProjection? = nil
}

extension EnvironmentValues {
  var brandThemePreferencesProjection: BrandThemePreferencesProjection? {
    get { self[BrandThemePreferencesProjectionKey.self] }
    set { self[BrandThemePreferencesProjectionKey.self] = newValue }
  }
}

private struct SippedThemeScopeModifier: ViewModifier {
  @Environment(\.brandThemePreferencesProjection) private var preferencesProjection
  @Environment(\.dailyAppearance) private var dailyAppearance
  @AppStorage(SippedThemeMode.storageKey) private var modeRaw = SippedThemeMode.constant.rawValue
  @AppStorage(SippedAppTheme.storageKey) private var globalThemeRaw = SippedAppTheme.classic
    .rawValue

  let context: ThemePresentationContext
  let transitionProbeID: String?

  @ViewBuilder
  func body(content: Content) -> some View {
    if let preferencesProjection {
      SippedThemeScopeHost(
        content: content,
        preferencesProjection: preferencesProjection,
        // Daily mode is deliberately a temporary global override. Saved global/per-brand theme
        // choices remain untouched underneath and resume as soon as the mode is disabled.
        modeRaw: dailyAppearance.isEnabled ? SippedThemeMode.constant.rawValue : modeRaw,
        globalThemeRaw: dailyAppearance.effectiveThemeRaw(manual: globalThemeRaw),
        context: context,
        transitionProbeID: transitionProbeID
      )
    } else {
      // Isolated previews have no persisted brand projection. They still receive the saved global
      // theme and never crash because an environment object was omitted.
      content.environment(
        \.sippedThemeResolution,
        ThemeResolution(
          context: context,
          requestedThemeID: ThemeID(
            rawValue: dailyAppearance.effectiveThemeRaw(manual: globalThemeRaw)
          ),
          resolvedThemeID: SippedThemeCatalogue.resolvedSupportedID(
            for: ThemeID(rawValue: dailyAppearance.effectiveThemeRaw(manual: globalThemeRaw))
          ) ?? .classic,
          fallbackReason: .missingBrandPreference
        )
      )
    }
  }
}

private struct SippedThemeScopeHost<Content: View>: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.sippedAccessibilityOverride) private var accessibilityOverride
  let content: Content
  @ObservedObject var preferencesProjection: BrandThemePreferencesProjection
  let modeRaw: String
  let globalThemeRaw: String
  let context: ThemePresentationContext
  let transitionProbeID: String?
  @State private var presentedResolution: ThemeResolution?
  @State private var transitionGeneration = 0
  @State private var transitionSourceThemeID: ThemeID?
  @State private var transitionDestinationThemeID: ThemeID?
  @State private var transitionIsAnimating = false
  @State private var transitionDuration: TimeInterval = 0

  var body: some View {
    let resolution = SippedThemeResolver.resolve(
      mode: SippedThemeMode(rawValue: modeRaw) ?? .constant,
      globalThemeID: ThemeID(rawValue: globalThemeRaw),
      context: context,
      preferences: preferencesProjection.document
    )
    let effectiveReduceMotion = accessibilityOverride.reduceMotion ?? reduceMotion
    let effectiveResolution = effectiveReduceMotion ? resolution : (presentedResolution ?? resolution)

    // Only the projection's enabled/theme signature can invalidate this feature boundary.
    // Presentation state changes in place: no .id, path write, query, or scroll reconstruction is
    // involved. Updating after the route pass also keeps this 450 ms colour transaction from
    // replacing NavigationStack's own system animation.
    content
      .environment(\.sippedThemeResolution, effectiveResolution)
      .onAppear {
        guard presentedResolution == nil else { return }
        presentedResolution = resolution
        transitionSourceThemeID = resolution.resolvedThemeID
        transitionDestinationThemeID = resolution.resolvedThemeID
      }
      .onChange(of: resolution) { oldResolution, newResolution in
        present(
          newResolution,
          decision: SippedThemeTransitionPolicy.decision(
            from: oldResolution.resolvedThemeID,
            to: newResolution.resolvedThemeID,
            reduceMotion: effectiveReduceMotion
          )
        )
      }
      .onChange(of: effectiveReduceMotion) { _, isReduced in
        guard isReduced else { return }
        // If Reduce Motion is enabled during a blend, finish immediately on the authoritative
        // destination and prevent a later route update from reviving an intermediate palette.
        present(resolution, decision: .immediate)
      }
      .overlay(alignment: .topLeading) {
        themeTransitionUITestMarker
      }
  }

  private func present(
    _ resolution: ThemeResolution,
    decision: SippedThemeTransitionDecision
  ) {
    let sourceThemeID = presentedResolution?.resolvedThemeID ?? resolution.resolvedThemeID
    transitionGeneration &+= 1
    let generation = transitionGeneration
    transitionSourceThemeID = sourceThemeID
    transitionDestinationThemeID = resolution.resolvedThemeID

    if let animation = SippedThemeTransitionPolicy.animation(for: decision) {
      // SwiftUI retargets an in-flight colour interpolation from its presentation value. Rapid
      // navigation and cancelled interactive pops therefore converge without stacked timers. The
      // completion belongs to that animation transaction, so the opt-in test marker never claims
      // an arbitrary timer is equivalent to the visible blend.
      if case .animated(let duration) = decision {
        transitionDuration = duration
      }
      transitionIsAnimating = true
      withAnimation(animation, completionCriteria: .logicallyComplete) {
        presentedResolution = resolution
      } completion: {
        // A rapid route change creates a newer generation. Its state must not be overwritten by
        // the completion callback from the superseded blend.
        guard generation == transitionGeneration else { return }
        transitionIsAnimating = false
      }
    } else {
      var transaction = Transaction()
      transaction.disablesAnimations = true
      withTransaction(transaction) {
        presentedResolution = resolution
        transitionDuration = 0
        transitionIsAnimating = false
      }
    }
  }

  @ViewBuilder
  private var themeTransitionUITestMarker: some View {
    #if DEBUG || SIPPED_PERFORMANCE_VALIDATION
    if let transitionProbeID,
       ProcessInfo.processInfo.environment["SIPPED_TEST_THEME_TRANSITION_MARKER"] == "1" {
      // The one-pixel marker is explicit test transport. Normal UI-test and production
      // accessibility hierarchies stay unchanged, while opt-in journeys can prove the shared
      // scope reached its real SwiftUI animation completion and rejected stale generations.
      Text("Theme transition")
        .font(.system(size: 1))
        .frame(width: 1, height: 1)
        .opacity(0.01)
        .allowsHitTesting(false)
        .accessibilityIdentifier("sipped.theme.transition.\(transitionProbeID)")
        .accessibilityValue(themeTransitionMarkerValue)
    }
    #endif
  }

  private var themeTransitionMarkerValue: String {
    let destination = transitionDestinationThemeID?.rawValue
      ?? presentedResolution?.resolvedThemeID.rawValue
      ?? "unresolved"
    guard let source = transitionSourceThemeID?.rawValue,
          transitionDuration > 0 else {
      return "\(destination)|settled|0ms"
    }
    let state = transitionIsAnimating ? "animating" : "settled"
    return "\(source)->\(destination)|\(state)|\(Int(transitionDuration * 1_000))ms"
  }
}

extension View {
  func sippedThemeScope(
    _ context: ThemePresentationContext,
    transitionProbeID: String? = nil
  ) -> some View {
    modifier(SippedThemeScopeModifier(
      context: context,
      transitionProbeID: transitionProbeID
    ))
  }
}

// A semantic shape style reads the nearest feature scope at render time. Unlike a static Color,
// this allows two preserved tab trees to carry different brand palettes without mutating global
// process state or reconstructing either tree.
struct SippedThemeColor: ShapeStyle, View {
  // Data and algorithms carry this lightweight semantic token instead of capturing a concrete
  // global Color before SwiftUI knows which brand-scoped environment will present the result.
  nonisolated enum Role: Hashable, Sendable {
    case accent
    case accentText
    case successText
    case warningText
    case dangerText
    case ratingText
    case flavourTagText
    case editionTagText
    case secondaryAccent
    case primaryText
    case inverseText
    case onAccent
    case favourite
    case wishlist
    case onFavourite
    case rating
    case warning
    case danger
    case success
    case flavourTag
    case flavourRating
    case editionTag
    case calendarHeatmap
    case background
    case groupedBackground
    case card
    case elevatedCard
    case secondaryText
    case divider
    case border
    case selected
    case selectedForeground
    case disabled
    case disabledBackground
    case focusIndicator
    case fridgeFrame
    case fridgeInterior
    case fridgeGlass
    case fridgeShelf
    case fridgeReflection
    case buttonBackground
    case buttonForeground
    case surfaceStroke
    case strongSurfaceStroke
    case overlaySurface
    case inverseMutedText
    case shadow
  }

  let role: Role
  private let opacityValue: Double

  init(_ role: Role, opacity: Double = 1) {
    self.role = role
    opacityValue = opacity
  }

  func opacity(_ value: Double) -> SippedThemeColor {
    SippedThemeColor(role, opacity: opacityValue * value)
  }

  // Charts and badges previously used Color.gradient. This environment-resolved equivalent
  // keeps that depth while ensuring both stops follow the active brand-aware semantic theme.
  var gradient: SippedLinearGradient {
    SippedLinearGradient(
      colors: [opacity(0.72), self],
      startPoint: .topLeading,
      endPoint: .bottomTrailing
    )
  }

  func resolve(in environment: EnvironmentValues) -> Color {
    let theme = environment.sippedThemeResolution.theme
    let scheme = environment.colorScheme
    let palette = theme.palette(for: scheme)
    if environment.sippedEffectiveColorSchemeContrast == .increased,
      let override = increasedContrastColor(palette: palette, scheme: scheme)
    {
      return override.opacity(opacityValue)
    }
    return resolvedColor(theme: theme, palette: palette, scheme: scheme)
      .opacity(opacityValue)
  }

  var body: some View {
    // Color itself is both a ShapeStyle and a View. Matching that behaviour keeps semantic
    // placeholder surfaces composable while their actual colour still comes from the environment.
    Rectangle().fill(self)
  }

  func resolvedColor(theme: SippedAppTheme, scheme: ColorScheme) -> Color {
    resolvedColor(theme: theme, palette: theme.palette(for: scheme), scheme: scheme)
      .opacity(opacityValue)
  }

  private func resolvedColor(
    theme: SippedAppTheme,
    palette: SippedThemePalette,
    scheme: ColorScheme
  ) -> Color {
    switch role {
    case .accent: palette.accent
    case .accentText: theme.accentText(for: scheme)
    case .successText:
      scheme == .dark
        ? Color(red: 0.45, green: 0.92, blue: 0.58)
        : Color(red: 0.00, green: 0.30, blue: 0.12)
    case .warningText:
      scheme == .dark
        ? Color(red: 0.98, green: 0.76, blue: 0.35)
        : Color(red: 0.38, green: 0.20, blue: 0.00)
    case .dangerText:
      scheme == .dark
        ? Color(red: 1.00, green: 0.55, blue: 0.60)
        : Color(red: 0.48, green: 0.02, blue: 0.06)
    case .ratingText:
      scheme == .dark
        ? Color(red: 1.00, green: 0.78, blue: 0.32)
        : Color(red: 0.36, green: 0.18, blue: 0.00)
    case .flavourTagText:
      scheme == .dark
        ? Color(red: 0.45, green: 0.78, blue: 1.00)
        : Color(red: 0.00, green: 0.23, blue: 0.48)
    case .editionTagText:
      scheme == .dark
        ? Color(red: 0.88, green: 0.65, blue: 1.00)
        : Color(red: 0.34, green: 0.08, blue: 0.45)
    case .secondaryAccent: palette.secondaryAccent
    case .primaryText: palette.primaryText
    case .inverseText: Color(red: 0.98, green: 0.99, blue: 1.00)
    case .onAccent: palette.accentForeground
    case .favourite: palette.favourite
    case .wishlist: palette.wishlist
    case .onFavourite: Color(red: 0.12, green: 0.09, blue: 0.04)
    case .rating: palette.rating
    case .warning: palette.warning
    case .danger: palette.danger
    case .success: palette.success
    case .flavourTag: palette.flavourTag
    case .flavourRating: palette.flavourRating
    case .editionTag: palette.editionTag
    case .calendarHeatmap: theme.calendarHeatmapColor
    case .background: palette.background
    case .groupedBackground: palette.groupedBackground
    case .card: palette.card
    case .elevatedCard: palette.elevatedCard
    case .secondaryText: palette.accessibleSecondaryText
    case .divider: palette.divider
    case .border: palette.border
    case .selected: palette.selected
    case .selectedForeground: palette.buttonForeground
    case .disabled: palette.disabled
    case .disabledBackground: palette.elevatedCard.opacity(0.62)
    case .focusIndicator: palette.accent
    case .fridgeFrame: palette.fridgeFrame
    case .fridgeInterior: palette.fridgeInterior
    case .fridgeGlass: palette.fridgeGlass
    case .fridgeShelf: palette.fridgeShelf
    case .fridgeReflection: Color.white.opacity(scheme == .dark ? 0.13 : 0.24)
    case .buttonBackground: palette.buttonBackground
    case .buttonForeground: palette.buttonForeground
    case .surfaceStroke:
      resolvedColor(theme: theme, palette: palette, scheme: scheme, role: .primaryText)
        .opacity(0.10)
    case .strongSurfaceStroke:
      resolvedColor(theme: theme, palette: palette, scheme: scheme, role: .primaryText)
        .opacity(0.18)
    case .overlaySurface:
      resolvedColor(theme: theme, palette: palette, scheme: scheme, role: .inverseText)
        .opacity(0.08)
    case .inverseMutedText:
      resolvedColor(theme: theme, palette: palette, scheme: scheme, role: .inverseText)
        .opacity(0.72)
    case .shadow: .black
    }
  }

  private func increasedContrastColor(
    palette: SippedThemePalette,
    scheme: ColorScheme
  ) -> Color? {
    // Increased Contrast strengthens boundaries and muted controls while leaving intentional
    // status hues intact. High Contrast itself already provides the maximum separation.
    switch role {
    case .divider, .border, .surfaceStroke, .strongSurfaceStroke, .fridgeShelf, .focusIndicator:
      palette.primaryText.opacity(0.88)
    case .secondaryText, .disabled:
      palette.primaryText.opacity(0.82)
    case .disabledBackground:
      palette.elevatedCard
    case .fridgeGlass:
      palette.primaryText.opacity(scheme == .dark ? 0.18 : 0.10)
    default:
      nil
    }
  }

  private func resolvedColor(
    theme: SippedAppTheme,
    palette: SippedThemePalette,
    scheme: ColorScheme,
    role: Role
  ) -> Color {
    SippedThemeColor(role).resolvedColor(theme: theme, palette: palette, scheme: scheme)
  }

  static func text(for decorativeRole: Role) -> SippedThemeColor {
    // Status and tag roles are intentionally vivid because they also draw fills, charts, and
    // strokes. Text asks for a related contrast-safe role so decoration never determines copy.
    switch decorativeRole {
    case .accent, .secondaryAccent, .selected:
      SippedThemeColor(.accentText)
    case .success:
      SippedThemeColor(.successText)
    case .warning:
      SippedThemeColor(.warningText)
    case .danger:
      SippedThemeColor(.dangerText)
    case .rating, .favourite, .wishlist:
      SippedThemeColor(.ratingText)
    case .flavourTag:
      SippedThemeColor(.flavourTagText)
    case .flavourRating, .editionTag:
      SippedThemeColor(.editionTagText)
    default:
      SippedThemeColor(decorativeRole)
    }
  }

  static let accent = SippedThemeColor(.accent)
  static let accentText = SippedThemeColor(.accentText)
  static let successText = SippedThemeColor(.successText)
  static let warningText = SippedThemeColor(.warningText)
  static let dangerText = SippedThemeColor(.dangerText)
  static let ratingText = SippedThemeColor(.ratingText)
  static let flavourTagText = SippedThemeColor(.flavourTagText)
  static let editionTagText = SippedThemeColor(.editionTagText)
  static let secondaryAccent = SippedThemeColor(.secondaryAccent)
  static let primaryText = SippedThemeColor(.primaryText)
  static let inverseText = SippedThemeColor(.inverseText)
  static let onAccent = SippedThemeColor(.onAccent)
  static let favourite = SippedThemeColor(.favourite)
  static let wishlist = SippedThemeColor(.wishlist)
  static let onFavourite = SippedThemeColor(.onFavourite)
  static let rating = SippedThemeColor(.rating)
  static let warning = SippedThemeColor(.warning)
  static let danger = SippedThemeColor(.danger)
  static let success = SippedThemeColor(.success)
  static let flavourTag = SippedThemeColor(.flavourTag)
  static let flavourRating = SippedThemeColor(.flavourRating)
  static let editionTag = SippedThemeColor(.editionTag)
  static let calendarHeatmap = SippedThemeColor(.calendarHeatmap)
  static let background = SippedThemeColor(.background)
  static let groupedBackground = SippedThemeColor(.groupedBackground)
  static let card = SippedThemeColor(.card)
  static let elevatedCard = SippedThemeColor(.elevatedCard)
  static let secondaryText = SippedThemeColor(.secondaryText)
  static let divider = SippedThemeColor(.divider)
  static let border = SippedThemeColor(.border)
  static let selected = SippedThemeColor(.selected)
  static let selectedForeground = SippedThemeColor(.selectedForeground)
  static let disabled = SippedThemeColor(.disabled)
  static let disabledBackground = SippedThemeColor(.disabledBackground)
  static let focusIndicator = SippedThemeColor(.focusIndicator)
  static let fridgeFrame = SippedThemeColor(.fridgeFrame)
  static let fridgeInterior = SippedThemeColor(.fridgeInterior)
  static let fridgeGlass = SippedThemeColor(.fridgeGlass)
  static let fridgeShelf = SippedThemeColor(.fridgeShelf)
  static let fridgeReflection = SippedThemeColor(.fridgeReflection)
  static let buttonBackground = SippedThemeColor(.buttonBackground)
  static let buttonForeground = SippedThemeColor(.buttonForeground)
  static let surfaceStroke = SippedThemeColor(.surfaceStroke)
  static let strongSurfaceStroke = SippedThemeColor(.strongSurfaceStroke)
  static let overlaySurface = SippedThemeColor(.overlaySurface)
  static let inverseMutedText = SippedThemeColor(.inverseMutedText)
  static let shadow = SippedThemeColor(.shadow)
}

private struct SippedThemeShadowModifier: ViewModifier {
  @Environment(\.sippedThemeResolution) private var resolution
  @Environment(\.colorScheme) private var colorScheme

  let style: SippedThemeColor
  let radius: CGFloat
  let x: CGFloat
  let y: CGFloat

  func body(content: Content) -> some View {
    content.shadow(
      color: style.resolvedColor(theme: resolution.theme, scheme: colorScheme),
      radius: radius,
      x: x,
      y: y
    )
  }
}

private struct SippedThemeTintModifier: ViewModifier {
  @Environment(\.sippedThemeResolution) private var resolution
  @Environment(\.colorScheme) private var colorScheme
  let role: SippedThemeColor.Role

  func body(content: Content) -> some View {
    // SwiftUI's tint API currently requires a concrete Color. Resolving it in a small modifier
    // lets controls update with their local brand scope without observing global theme storage.
    content.tint(
      SippedThemeColor(role).resolvedColor(theme: resolution.theme, scheme: colorScheme)
    )
  }
}

extension View {
  func sippedThemeTint(_ role: SippedThemeColor.Role = .accentText) -> some View {
    // Default control tint is also rendered as bordered-button text, so it uses the readable
    // accent role. Callers can still request a decorative role for charts or progress explicitly.
    modifier(SippedThemeTintModifier(role: role))
  }

  func shadow(
    color: SippedThemeColor,
    radius: CGFloat,
    x: CGFloat = 0,
    y: CGFloat = 0
  ) -> some View {
    modifier(SippedThemeShadowModifier(style: color, radius: radius, x: x, y: y))
  }
}

struct SippedLinearGradient: ShapeStyle, View {
  let colors: [SippedThemeColor]
  let startPoint: UnitPoint
  let endPoint: UnitPoint

  var body: some View {
    Rectangle().fill(self)
  }

  func resolve(in environment: EnvironmentValues) -> LinearGradient {
    // Gradients require concrete Color values, so this adapter resolves every semantic stop
    // against one subtree environment before constructing the native SwiftUI gradient.
    LinearGradient(
      colors: colors.map {
        $0.resolvedColor(
          theme: environment.sippedThemeResolution.theme,
          scheme: environment.colorScheme
        )
      },
      startPoint: startPoint,
      endPoint: endPoint
    )
  }
}

enum SippedGradientStop {
  case semantic(SippedThemeColor)
  case fixed(Color)
}

struct SippedAdaptiveLinearGradient: ShapeStyle, View {
  let stops: [SippedGradientStop]
  let startPoint: UnitPoint
  let endPoint: UnitPoint

  var body: some View {
    Rectangle().fill(self)
  }

  func resolve(in environment: EnvironmentValues) -> LinearGradient {
    LinearGradient(
      colors: stops.map { stop in
        switch stop {
        case .semantic(let style):
          style.resolvedColor(
            theme: environment.sippedThemeResolution.theme,
            scheme: environment.colorScheme
          )
        case .fixed(let color):
          color
        }
      },
      startPoint: startPoint,
      endPoint: endPoint
    )
  }
}
