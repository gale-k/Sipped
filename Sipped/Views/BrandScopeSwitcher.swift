import SwiftUI
#if os(macOS)
import AppKit
#endif

// A compact toolbar control keeps frequent scope changes in place. Options come from enablement,
// not fridge visibility, and brand management remains in Settings rather than this quick picker.
struct BrandScopeSwitcher: View {
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @EnvironmentObject private var preferencesController: BrandPreferencesController

  let scope: BrandScope
  let includesAllEnabled: Bool
  let includesAllIncludingDisabled: Bool
  let centersAggregateScopes: Bool
  let registry: BrandRegistry
  let select: (BrandScope) -> Void
  let manageBrands: () -> Void

  init(
    scope: BrandScope,
    includesAllEnabled: Bool,
    includesAllIncludingDisabled: Bool = false,
    centersAggregateScopes: Bool = false,
    registry: BrandRegistry = .supported,
    select: @escaping (BrandScope) -> Void,
    manageBrands: @escaping () -> Void
  ) {
    self.scope = scope
    self.includesAllEnabled = includesAllEnabled
    self.includesAllIncludingDisabled = includesAllIncludingDisabled
    self.centersAggregateScopes = centersAggregateScopes
    self.registry = registry
    self.select = select
    self.manageBrands = manageBrands
  }

  var body: some View {
    let activeName = displayName(for: scope)
    // A user-created brand can be much longer than the navigation bar's principal-item space.
    // Keep that full name in the accessibility value while showing a stable compact label in the
    // toolbar; built-in aggregate scopes retain their descriptive labels.
    let usesCompactVisualLabel = scope.brandID != nil
      && activeName.count > BrandToolbarLayout.intrinsicNameLimit
    #if os(macOS)
    // AppKit's native popup button supplies AXPress and menu actions that SwiftUI's toolbar-hosted
    // menu Picker omits on macOS 26. The iOS Menu below remains entirely unchanged.
    MacBrandScopePicker(
      options: macOSOptions,
      selection: scope,
      title: displayName,
      select: select
    )
    .frame(minWidth: 144)
    .frame(minHeight: 44)
    .layoutPriority(BrandToolbarLayout.brandSelectorPriority)
    #else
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
      scopeLabel(usesCompactVisualLabel ? "Brand" : activeName)
    }
    .accessibilityIdentifier("brand-scope.switcher")
    .accessibilityLabel(
      usesCompactVisualLabel ? "Active brand" : "Active brand: \(activeName)"
    )
    .accessibilityValue(usesCompactVisualLabel ? activeName : "")
    .accessibilityHint("Opens the brand menu.")
    #endif
  }

  #if os(macOS)
  private var macOSOptions: [BrandScope] {
    var options = ordinaryOptions
    if includesAllIncludingDisabled { options.append(.allIncludingDisabled) }
    return options
  }
  #endif

  private func scopeLabel(_ activeName: String) -> some View {
    // Stats uses the same headline font for every scope. Aggregate labels stay on one line,
    // scaling only when their full name exceeds the space between the surrounding actions.
    let centersAggregateLabel = centersAggregateScopes && scope.brandID == nil
    return HStack(spacing: 6) {
      Text(activeName)
        .lineLimit(centersAggregateLabel ? 1 : (dynamicTypeSize.isAccessibilitySize ? 2 : 1))
        .multilineTextAlignment(.center)
        .frame(maxWidth: centersAggregateLabel ? 220 : nil)
        // Common names such as Monster Energy retain their intrinsic width. Very long custom
        // names may scale and then truncate within the system toolbar instead of overlapping
        // Back or the trailing overflow control.
        .minimumScaleFactor(centersAggregateLabel ? 0.5 : (dynamicTypeSize.isAccessibilitySize ? 1 : 0.8))
        .fixedSize(
          horizontal: !dynamicTypeSize.isAccessibilitySize
            && BrandToolbarLayout.preservesIntrinsicWidth(for: activeName),
          vertical: dynamicTypeSize.isAccessibilitySize
        )
      Image(systemName: "chevron.down")
        .font(.caption.weight(.bold))
        .fixedSize()
    }
    .font(.headline)
    .frame(minHeight: 44)
    .layoutPriority(BrandToolbarLayout.brandSelectorPriority)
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

#if os(macOS)
// A small representable preserves native AppKit popup behaviour while adapting its index-based
// selection back to Sipped's stable BrandScope values and existing navigation callback.
private struct MacBrandScopePicker: NSViewRepresentable {
  let options: [BrandScope]
  let selection: BrandScope
  let title: (BrandScope) -> String
  let select: (BrandScope) -> Void

  func makeCoordinator() -> Coordinator {
    Coordinator(select: select)
  }

  func makeNSView(context: Context) -> NSPopUpButton {
    let button = NSPopUpButton(frame: .zero, pullsDown: false)
    button.controlSize = .large
    button.target = context.coordinator
    button.action = #selector(Coordinator.selectionChanged(_:))
    button.setAccessibilityIdentifier("brand-scope.switcher")
    button.setAccessibilityLabel("Active brand")
    button.setAccessibilityHelp("Opens the brand menu.")
    return button
  }

  func updateNSView(_ button: NSPopUpButton, context: Context) {
    context.coordinator.options = options
    context.coordinator.select = select

    let titles = options.map(title)
    if button.itemTitles != titles {
      // Rebuilding only when the enabled-brand list changes avoids closing an open native menu
      // during unrelated SwiftUI updates.
      button.removeAllItems()
      button.addItems(withTitles: titles)
    }
    if let index = options.firstIndex(of: selection), button.indexOfSelectedItem != index {
      button.selectItem(at: index)
    }
    button.setAccessibilityValue(title(selection))
  }

  final class Coordinator: NSObject {
    var options: [BrandScope] = []
    var select: (BrandScope) -> Void

    init(select: @escaping (BrandScope) -> Void) {
      self.select = select
    }

    @objc func selectionChanged(_ sender: NSPopUpButton) {
      guard options.indices.contains(sender.indexOfSelectedItem) else { return }
      select(options[sender.indexOfSelectedItem])
    }
  }
}
#endif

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
