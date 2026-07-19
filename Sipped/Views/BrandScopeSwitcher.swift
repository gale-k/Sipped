import SwiftUI

// A compact toolbar control keeps frequent scope changes in place. Options come from enablement,
// not fridge visibility, and brand management remains in Settings rather than this quick picker.
struct BrandScopeSwitcher: View {
  @EnvironmentObject private var preferencesController: BrandPreferencesController
  @State private var showsSelector = false

  let scope: BrandScope
  let includesAllEnabled: Bool
  let includesAllIncludingDisabled: Bool
  let registry: BrandRegistry
  let select: (BrandScope) -> Void
  let manageBrands: () -> Void

  init(
    scope: BrandScope,
    includesAllEnabled: Bool,
    includesAllIncludingDisabled: Bool = false,
    registry: BrandRegistry = .supported,
    select: @escaping (BrandScope) -> Void,
    manageBrands: @escaping () -> Void
  ) {
    self.scope = scope
    self.includesAllEnabled = includesAllEnabled
    self.includesAllIncludingDisabled = includesAllIncludingDisabled
    self.registry = registry
    self.select = select
    self.manageBrands = manageBrands
  }

  var body: some View {
    let activeName = displayName(for: scope)
    Button {
      showsSelector = true
    } label: {
      HStack(spacing: 6) {
        Text(activeName)
          .lineLimit(1)
          // Common names such as Monster Energy retain their intrinsic width. Very long custom
          // names may scale and then truncate within the system toolbar instead of overlapping
          // Back or the trailing overflow control.
          .minimumScaleFactor(0.8)
          .fixedSize(
            horizontal: BrandToolbarLayout.preservesIntrinsicWidth(for: activeName),
            vertical: false
          )
        Image(systemName: "chevron.down")
          .font(.caption.weight(.bold))
          .fixedSize()
      }
      .font(.headline)
      .frame(minHeight: 44)
      .layoutPriority(BrandToolbarLayout.brandSelectorPriority)
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("brand-scope.switcher")
    .accessibilityLabel("Active brand: \(displayName(for: scope))")
    .accessibilityHint("Opens the brand selector.")
    .popover(isPresented: $showsSelector, arrowEdge: .top) {
      BrandScopeQuickSelector(
        selectedScope: scope,
        includesAllEnabled: includesAllEnabled,
        includesAllIncludingDisabled: includesAllIncludingDisabled,
        registry: registry,
        preferences: preferencesController.document,
        select: { selectedScope in
          select(selectedScope)
          showsSelector = false
        }
      )
    }
  }

  private func displayName(for scope: BrandScope) -> String {
    BrandScopePresentation.displayName(
      for: scope,
      preferences: preferencesController.document,
      registry: registry
    )
  }
}

// Keeping the adaptive decisions pure makes compact-width and accessibility behaviour testable
// without depending on a particular device orientation or SwiftUI toolbar implementation detail.
nonisolated enum BrandToolbarLayout {
  static let brandSelectorPriority = 2.0
  static let intrinsicNameLimit = 24

  static func usesOverflowMenu(
    hasCompactHorizontalSizeClass: Bool,
    usesAccessibilityTextSize: Bool
  ) -> Bool {
    hasCompactHorizontalSizeClass || usesAccessibilityTextSize
  }

  static func preservesIntrinsicWidth(for displayName: String) -> Bool {
    displayName.count <= intrinsicNameLimit
  }

  // Search adds visual weight, so the quick selector only exposes it once a short menu stops
  // being practical to scan at a glance.
  static func quickSelectorUsesSearch(optionCount: Int) -> Bool {
    optionCount > 8
  }
}

private struct BrandScopeQuickSelector: View {
  @State private var query = ""

  let selectedScope: BrandScope
  let includesAllEnabled: Bool
  let includesAllIncludingDisabled: Bool
  let registry: BrandRegistry
  let preferences: BrandPreferencesDocument
  let select: (BrandScope) -> Void

  private var shouldShowSearch: Bool {
    BrandToolbarLayout.quickSelectorUsesSearch(optionCount: ordinaryOptions.count)
  }

  private var ordinaryOptions: [BrandScope] {
    AppNavigationPolicy.selectorScopes(
      preferences: preferences,
      includesAllEnabled: includesAllEnabled,
      includesAllIncludingDisabled: false
    )
  }

  private var options: [BrandScope] {
    let foldedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
      .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    guard !foldedQuery.isEmpty else { return ordinaryOptions }
    return ordinaryOptions.filter {
      BrandScopePresentation.displayName(for: $0, preferences: preferences, registry: registry)
        .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        .contains(foldedQuery)
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if shouldShowSearch {
        TextField("Search enabled brands", text: $query)
          .textFieldStyle(.roundedBorder)
          .padding(12)
      }

      ScrollView {
        VStack(spacing: 2) {
          ForEach(options, id: \.self) { option in
            optionButton(option)
          }

          // Historical disabled-brand data remains reachable, but stays distinct from the
          // everyday enabled-brand choices so accidental scope changes are less likely.
          if includesAllIncludingDisabled {
            Divider().padding(.vertical, 6)
            optionButton(.allIncludingDisabled)
          }
        }
        .padding(8)
      }
    }
    .frame(width: 320, height: min(max(CGFloat(options.count) * 52 + (shouldShowSearch ? 68 : 16), 120), 430))
    .sippedScreenBackground()
    .sippedThemeTint()
  }

  private func optionButton(_ option: BrandScope) -> some View {
    Button {
      select(option)
    } label: {
      HStack(spacing: 12) {
        scopeIcon(option)
        Text(BrandScopePresentation.displayName(for: option, preferences: preferences, registry: registry))
          .foregroundStyle(SippedThemeColor.primaryText)
          .lineLimit(1)
        Spacer()
        if option == selectedScope {
          Image(systemName: "checkmark")
            .font(.body.weight(.bold))
            .foregroundStyle(SippedThemeColor.accent)
            .accessibilityHidden(true)
        }
      }
      .frame(minHeight: 44)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .padding(.horizontal, 8)
    .accessibilityAddTraits(option == selectedScope ? .isSelected : [])
  }

  @ViewBuilder
  private func scopeIcon(_ scope: BrandScope) -> some View {
    switch scope {
    case .brand(let brandID):
      let visual = preferences.fallbackVisual(for: brandID, registry: registry)
      Text(visual.monogram)
        .font(.caption.weight(.black))
        .foregroundStyle(.white)
        .frame(width: 30, height: 36)
        .background(
          Color(sippedHex: visual.accentHex) ?? .gray,
          in: RoundedRectangle(cornerRadius: 8)
        )
        .accessibilityHidden(true)
    case .allEnabled:
      Image(systemName: "square.grid.2x2.fill")
        .frame(width: 30, height: 36)
        .foregroundStyle(SippedThemeColor.accent)
        .accessibilityHidden(true)
    case .allIncludingDisabled:
      Image(systemName: "archivebox.fill")
        .frame(width: 30, height: 36)
        .foregroundStyle(SippedThemeColor.secondaryText)
        .accessibilityHidden(true)
    }
  }
}

nonisolated enum BrandScopePresentation {
  static func displayName(
    for scope: BrandScope,
    preferences: BrandPreferencesDocument? = nil,
    registry: BrandRegistry = .supported
  ) -> String {
    switch scope {
    case .brand(let brandID):
      if let preferences { return preferences.displayName(for: brandID, registry: registry) }
      if let definition = registry.definition(for: brandID) { return definition.displayName }
      return "Unknown brand"
    case .allEnabled:
      return "All Enabled Brands"
    case .allIncludingDisabled:
      return "All Brands Including Disabled"
    }
  }
}

// Invalid, stale or unsupported routes fail visibly inside the owning navigation stack. The
// startup policy normally removes them before presentation, while this view also protects live
// paths when a record is deleted or a capability changes after navigation.
struct UnsupportedAppRouteView: View {
  let fallbackMessage: String

  var body: some View {
    ContentUnavailableView(
      "Destination Unavailable",
      systemImage: "arrow.uturn.backward.circle",
      description: Text(fallbackMessage)
    )
    .navigationTitle("Unavailable")
    .sippedInlineNavigationTitle()
    .sippedScreenBackground()
  }
}

private extension BrandResolution {
  var fallbackVisualForNavigation: BrandFallbackVisual {
    switch self {
    case .known(let definition): definition.fallbackVisual
    case .unknown(let definition): definition.fallbackVisual
    }
  }
}
