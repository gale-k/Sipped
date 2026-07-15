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

  static let known: Set<ThemeID> = [.classic, .citrus, .berry, .ocean, .grape, .midnight]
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
  case globalContext
  case missingBrandPreference
  case disabledBrand
  case unknownBrand
  case inheritsGlobal
  case unknownBrandTheme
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
    let validGlobalID = ThemeID.known.contains(globalThemeID) ? globalThemeID : .classic
    let globalFallback: ThemeFallbackReason = ThemeID.known.contains(globalThemeID)
      ? .none : .unknownGlobalTheme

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
    guard let definition = registry.definition(for: brandID) else {
      return fallback(context, globalThemeID, validGlobalID, .unknownBrand)
    }
    guard let rawBrandThemeID = preference.selectedThemeRawID else {
      return fallback(context, globalThemeID, validGlobalID, .inheritsGlobal)
    }

    let brandThemeID = ThemeID(rawValue: rawBrandThemeID)
    guard ThemeID.known.contains(brandThemeID) else {
      return fallback(context, brandThemeID, validGlobalID, .unknownBrandTheme)
    }
    guard definition.themeRecommendations.availableThemeIDs.contains(brandThemeID) else {
      return fallback(context, brandThemeID, validGlobalID, .disallowedBrandTheme)
    }
    return ThemeResolution(
      context: context,
      requestedThemeID: brandThemeID,
      resolvedThemeID: brandThemeID,
      fallbackReason: .none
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
  @AppStorage(SippedThemeMode.storageKey) private var modeRaw = SippedThemeMode.constant.rawValue
  @AppStorage(SippedAppTheme.storageKey) private var globalThemeRaw = SippedAppTheme.classic.rawValue

  let context: ThemePresentationContext

  @ViewBuilder
  func body(content: Content) -> some View {
    if let preferencesProjection {
      SippedThemeScopeHost(
        content: content,
        preferencesProjection: preferencesProjection,
        modeRaw: modeRaw,
        globalThemeRaw: globalThemeRaw,
        context: context
      )
    } else {
      // Isolated previews have no persisted brand projection. They still receive the saved global
      // theme and never crash because an environment object was omitted.
      content.environment(
        \.sippedThemeResolution,
        ThemeResolution(
          context: context,
          requestedThemeID: ThemeID(rawValue: globalThemeRaw),
          resolvedThemeID: ThemeID.known.contains(ThemeID(rawValue: globalThemeRaw))
            ? ThemeID(rawValue: globalThemeRaw) : .classic,
          fallbackReason: .missingBrandPreference
        )
      )
    }
  }
}

private struct SippedThemeScopeHost<Content: View>: View {
  let content: Content
  @ObservedObject var preferencesProjection: BrandThemePreferencesProjection
  let modeRaw: String
  let globalThemeRaw: String
  let context: ThemePresentationContext

  var body: some View {
    let resolution = SippedThemeResolver.resolve(
      mode: SippedThemeMode(rawValue: modeRaw) ?? .constant,
      globalThemeID: ThemeID(rawValue: globalThemeRaw),
      context: context,
      preferences: preferencesProjection.document
    )
    // Only the projection's enabled/theme signature can invalidate this feature boundary;
    // NavigationStacks and scroll state keep their identity because no .id is involved.
    content.environment(\.sippedThemeResolution, resolution)
  }
}

extension View {
  func sippedThemeScope(_ context: ThemePresentationContext) -> some View {
    modifier(SippedThemeScopeModifier(context: context))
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
    case primaryText
    case inverseText
    case onAccent
    case favourite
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
    case card
    case elevatedCard
    case secondaryText
    case divider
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
    case .accent: theme.accent
    case .primaryText:
      scheme == .dark
        ? Color(red: 0.97, green: 0.98, blue: 0.99)
        : Color(red: 0.09, green: 0.11, blue: 0.10)
    case .inverseText: Color(red: 0.98, green: 0.99, blue: 1.00)
    case .onAccent:
      switch theme {
      case .classic, .citrus, .midnight: Color(red: 0.05, green: 0.07, blue: 0.08)
      case .berry, .ocean, .grape: .white
      }
    case .favourite: palette.favourite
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
    case .card: palette.card
    case .elevatedCard: palette.elevatedCard
    case .secondaryText: palette.secondaryText
    case .divider: palette.divider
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

  private func resolvedColor(
    theme: SippedAppTheme,
    palette: SippedThemePalette,
    scheme: ColorScheme,
    role: Role
  ) -> Color {
    SippedThemeColor(role).resolvedColor(theme: theme, palette: palette, scheme: scheme)
  }

  static let accent = SippedThemeColor(.accent)
  static let primaryText = SippedThemeColor(.primaryText)
  static let inverseText = SippedThemeColor(.inverseText)
  static let onAccent = SippedThemeColor(.onAccent)
  static let favourite = SippedThemeColor(.favourite)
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
  static let card = SippedThemeColor(.card)
  static let elevatedCard = SippedThemeColor(.elevatedCard)
  static let secondaryText = SippedThemeColor(.secondaryText)
  static let divider = SippedThemeColor(.divider)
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
  func sippedThemeTint(_ role: SippedThemeColor.Role = .accent) -> some View {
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
