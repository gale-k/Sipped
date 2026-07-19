import SwiftUI

// A compact toolbar control keeps frequent scope changes in place. Options come from enablement,
// not fridge visibility, and brand management remains in Settings rather than this quick picker.
struct BrandScopeSwitcher: View {
  @EnvironmentObject private var preferencesController: BrandPreferencesController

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
    Menu {
      // The system menu stays anchored to the toolbar on iPhone instead of adapting a popover
      // into a full-height sheet. Selecting an option dismisses it automatically.
      ForEach(ordinaryOptions, id: \.self) { option in
        Button {
          select(option)
        } label: {
          scopeMenuLabel(option)
        }
      }

      if includesAllIncludingDisabled {
        Divider()
        Button {
          select(.allIncludingDisabled)
        } label: {
          scopeMenuLabel(.allIncludingDisabled)
        }
      }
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
    .accessibilityIdentifier("brand-scope.switcher")
    .accessibilityLabel("Active brand: \(displayName(for: scope))")
    .accessibilityHint("Opens the brand menu.")
  }

  private func displayName(for scope: BrandScope) -> String {
    BrandScopePresentation.displayName(
      for: scope,
      preferences: preferencesController.document,
      registry: registry
    )
  }

  private var ordinaryOptions: [BrandScope] {
    AppNavigationPolicy.selectorScopes(
      preferences: preferencesController.document,
      includesAllEnabled: includesAllEnabled,
      includesAllIncludingDisabled: false
    )
  }

  @ViewBuilder
  private func scopeMenuLabel(_ option: BrandScope) -> some View {
    let name = displayName(for: option)
    if option == scope {
      Label(name, systemImage: "checkmark")
    } else {
      Text(name)
    }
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
