import SwiftUI

// A rejected inbound route remains visible as a recoverable state instead of disappearing into a
// generic unavailable screen. Actions are explicit: disabled brands are never enabled merely by
// opening a link, and unknown identities are never presented as Monster.
struct AppRouteRecoveryView: View {
  @Environment(\.dismiss) private var dismiss
  @EnvironmentObject private var brandPreferencesController: BrandPreferencesController

  let recovery: AppRouteRecovery
  let errorMessage: String?
  let enableAndOpen: (() -> Void)?
  let retryOriginal: (() -> Void)?
  let openFallback: () -> Void
  let manageBrands: (() -> Void)?

  private var brandName: String? {
    guard let brandID = recovery.brandID else { return nil }
    return brandPreferencesController.document.preference(for: brandID)?.resolvedDisplayName()
      ?? "Unknown brand"
  }

  private var title: String {
    switch recovery.reason {
    case .disabledBrand: "Brand is disabled"
    case .unknownBrand: "Brand is not supported"
    case .missingEntity: "Destination is no longer available"
    case .ambiguousEntity: "Destination is ambiguous"
    case .unsupportedDestination: "Destination is unavailable"
    case .unsupportedRouteVersion: "Destination needs a newer Sipped version"
    case .malformedRoute: "Destination could not be opened"
    }
  }

  private var explanation: String {
    switch recovery.reason {
    case .disabledBrand:
      return "\(brandName ?? "This brand") is still stored safely, but it is disabled. You can enable it explicitly and continue to the requested destination."
    case .unknownBrand:
      return "Sipped preserved the brand identifier without guessing a replacement. This version cannot open brand-specific features for it."
    case .missingEntity:
      return "The brand is available, but the exact drink, catalogue entry, expedition pack or achievement could not be found. Sipped did not guess from its name."
    case .ambiguousEntity:
      return "More than one stored record uses the same durable identity, so Sipped cannot choose one safely."
    case .unsupportedDestination:
      return "The destination does not belong to this tab, brand, scope or supported brand capability."
    case .unsupportedRouteVersion:
      return "This destination uses an unsupported route version. Update Sipped before trying it again."
    case .malformedRoute:
      return "The destination was incomplete or malformed, so no navigation state was changed."
    }
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(spacing: 20) {
          Image(systemName: symbolName)
            .font(.system(size: 48, weight: .bold))
            .foregroundStyle(SippedThemeColor.accentText)
            .accessibilityHidden(true)

          VStack(spacing: 8) {
            Text(title)
              .font(.title2.weight(.bold))
              .foregroundStyle(SippedThemeColor.primaryText)
              .multilineTextAlignment(.center)
            Text(explanation)
              .font(.body)
              .foregroundStyle(SippedThemeColor.secondaryText)
              .multilineTextAlignment(.center)
          }

          if let errorMessage {
            Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
              .font(.subheadline)
              .foregroundStyle(SippedThemeColor.dangerText)
              .padding(14)
              .frame(maxWidth: .infinity, alignment: .leading)
              .background(
                SippedThemeColor.danger.opacity(0.1),
                in: RoundedRectangle(cornerRadius: 14)
              )
          }

          VStack(spacing: 12) {
            if let retryOriginal {
              Button(action: retryOriginal) {
                Label("Try Again", systemImage: "arrow.clockwise.circle.fill")
                  .frame(maxWidth: .infinity)
              }
              .buttonStyle(.borderedProminent)
            }

            if let enableAndOpen {
              Button(action: enableAndOpen) {
                Label("Enable and Open", systemImage: "checkmark.circle.fill")
                  .frame(maxWidth: .infinity)
              }
              .buttonStyle(.borderedProminent)
            }

            Button(action: openFallback) {
              Label(fallbackTitle, systemImage: "arrow.uturn.backward.circle.fill")
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)

            if let manageBrands {
              Button(action: manageBrands) {
                Label("Manage Brands", systemImage: "slider.horizontal.3")
                  .frame(maxWidth: .infinity)
              }
              .buttonStyle(.bordered)
            }
          }
        }
        .padding(24)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
      }
      .sippedScreenBackground()
      .navigationTitle("Route recovery")
      .sippedInlineNavigationTitle()
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Close") { dismiss() }
        }
      }
    }
    .presentationDetents([.medium, .large])
    .accessibilityIdentifier("route.recovery.\(recovery.reason.rawValue)")
    .sippedThemeTint()
    .sippedThemeResponsive()
  }

  private var symbolName: String {
    switch recovery.reason {
    case .disabledBrand: "pause.circle.fill"
    case .unknownBrand: "questionmark.diamond.fill"
    case .missingEntity: "magnifyingglass.circle.fill"
    case .ambiguousEntity: "square.on.square.dashed"
    case .unsupportedDestination: "arrow.triangle.branch"
    case .unsupportedRouteVersion: "arrow.down.app.fill"
    case .malformedRoute: "link.badge.plus"
    }
  }

  private var fallbackTitle: String {
    if case .brand(let brandID) = recovery.fallback.scope,
      recovery.fallback.path == [.brandCollection(brandID)]
    {
      let name = brandPreferencesController.document.preference(for: brandID)?.resolvedDisplayName()
        ?? "Brand"
      return "Open \(name) Collection"
    }
    if recovery.fallback.path == [.achievements(.allEnabled)] {
      return "Open Achievements"
    }
    if recovery.fallback.selectedTab == .stats { return "Open Stats" }
    return "Return to Home"
  }
}
