import SwiftUI

// A compact toolbar control opens a searchable presentation instead of trying to keep every brand
// visible in a narrow row. Options come from enablement, not fridge visibility.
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
    .accessibilityHint("Opens the searchable brand switcher.")
    .sheet(isPresented: $showsSelector) {
      BrandScopeSelectorSheet(
        selectedScope: scope,
        includesAllEnabled: includesAllEnabled,
        includesAllIncludingDisabled: includesAllIncludingDisabled,
        registry: registry,
        preferences: preferencesController.document,
        select: { selectedScope in
          select(selectedScope)
          showsSelector = false
        },
        manageBrands: {
          showsSelector = false
          manageBrands()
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
}

private struct BrandScopeSelectorSheet: View {
  @Environment(\.dismiss) private var dismiss
  @State private var query = ""

  let selectedScope: BrandScope
  let includesAllEnabled: Bool
  let includesAllIncludingDisabled: Bool
  let registry: BrandRegistry
  let preferences: BrandPreferencesDocument
  let select: (BrandScope) -> Void
  let manageBrands: () -> Void

  private var options: [BrandScope] {
    let allOptions = AppNavigationPolicy.selectorScopes(
      preferences: preferences,
      includesAllEnabled: includesAllEnabled,
      includesAllIncludingDisabled: includesAllIncludingDisabled
    )
    let foldedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
      .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    guard !foldedQuery.isEmpty else { return allOptions }
    return allOptions.filter {
      BrandScopePresentation.displayName(for: $0, preferences: preferences, registry: registry)
        .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        .contains(foldedQuery)
    }
  }

  var body: some View {
    NavigationStack {
      List {
        Section {
          ForEach(options, id: \.self) { option in
            Button {
              select(option)
            } label: {
              HStack(spacing: 12) {
                scopeIcon(option)
                Text(
                  BrandScopePresentation.displayName(
                    for: option,
                    preferences: preferences,
                    registry: registry
                  )
                )
                  .foregroundStyle(SippedThemeColor.primaryText)
                Spacer()
                if option == selectedScope {
                  Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(SippedThemeColor.accent)
                    .accessibilityHidden(true)
                }
              }
              .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(option == selectedScope ? .isSelected : [])
          }
        } footer: {
          Text(includesAllIncludingDisabled
            ? "Use All Brands Including Disabled only when you deliberately need preserved tracking data. It returns to All Enabled Brands after relaunch."
            : "Enabled brands hidden from the fridge are included. Disabled brands stay out of ordinary navigation.")
        }

        Section {
          Button {
            manageBrands()
          } label: {
            Label("Manage Brands & Fridge", systemImage: "slider.horizontal.3")
              .frame(minHeight: 44)
          }
        }
      }
      .navigationTitle("Switch Brand")
      .sippedInlineNavigationTitle()
      .searchable(text: $query, prompt: "Search enabled brands")
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
      }
      .sippedNavBarStyle()
    }
    .frame(minWidth: 340, idealWidth: 460, minHeight: 440, idealHeight: 620)
    .sippedScreenBackground()
    .sippedThemeTint()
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
