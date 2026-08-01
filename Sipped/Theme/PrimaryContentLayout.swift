import SwiftUI

// The iOS floating tab bar occupies roughly 76 points; the shared clearance includes a 20-point
// breathing gap so interactive content finishes above the glass instead of showing through it.
enum SippedScrollableChrome {
  static let floatingTabBarClearance: CGFloat = 96
}

// One geometry contract keeps card-oriented pages aligned when tabs, navigation destinations, or
// future features change. New page layouts should consume the modifiers below instead of adding a
// numeric maxWidth; docs/PRIMARY_CONTENT_LAYOUT.md records the contract and exception process.
enum SippedPrimaryContentLayout {
  static let maximumOuterWidth: CGFloat = 680
  static let horizontalPadding: CGFloat = 28
  static let sectionSpacing: CGFloat = 18

  // Settings destinations use a slightly more generous vertical rhythm than card grids. Keeping
  // these values beside the outer-lane contract makes page, heading and picker spacing change as
  // one system rather than drifting between destination files.
  static let settingsPagePadding: CGFloat = 24
  static let settingsSectionSpacing: CGFloat = 24
  static let settingsHeaderSpacing: CGFloat = 3
  static let settingsContentSpacing: CGFloat = 14
  static let settingsControlPadding: CGFloat = 14
  static let settingsControlCornerRadius: CGFloat = 10
  static let settingsActionMinimumHeight: CGFloat = 44

  // Primary cards share the established Settings treatment instead of restating these values in
  // every feature. Special-purpose surfaces such as fridge cabinets can keep their own styling.
  static let cardPadding: CGFloat = 18
  static let cardCornerRadius: CGFloat = 14
  static let cardBorderWidth: CGFloat = 1
  static let cardBorderOpacity: Double = 0.08

  // These pure helpers mirror the SwiftUI modifier and make compact and wide-window behaviour
  // directly testable without depending on a particular hosting controller or device.
  static func outerWidth(availableWidth: CGFloat) -> CGFloat {
    min(max(availableWidth, 0), maximumOuterWidth)
  }

  static func contentWidth(availableWidth: CGFloat) -> CGFloat {
    max(outerWidth(availableWidth: availableWidth) - (horizontalPadding * 2), 0)
  }

  static func horizontalMargin(availableWidth: CGFloat) -> CGFloat {
    max((availableWidth - contentWidth(availableWidth: availableWidth)) / 2, 0)
  }
}

private struct SippedPrimaryContentWidthModifier: ViewModifier {
  func body(content: Content) -> some View {
    // The first frame applies the shared readable-width cap; the second centers that lane inside
    // whatever width a phone, tablet, or resizable Mac window currently provides.
    content
      .frame(maxWidth: SippedPrimaryContentLayout.maximumOuterWidth)
      .frame(maxWidth: .infinity)
  }
}

private struct SippedPrimaryContentLayoutModifier: ViewModifier {
  let topPadding: CGFloat
  let bottomPadding: CGFloat

  func body(content: Content) -> some View {
    // Padding belongs inside the capped outer lane, matching the Settings reference geometry.
    content
      .padding(.horizontal, SippedPrimaryContentLayout.horizontalPadding)
      .padding(.top, topPadding)
      .padding(.bottom, bottomPadding)
      .sippedPrimaryContentWidth()
  }
}

private struct SippedPrimaryCardStyleModifier: ViewModifier {
  func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: SippedPrimaryContentLayout.cardCornerRadius)

    // Settings' card fill and subtle one-point outline are now the common treatment for primary
    // page sections, including Stats cards and the accessible Fridge list.
    content
      .background(SippedThemeColor.card, in: shape)
      .overlay(
        shape.stroke(
          SippedThemeColor.primaryText.opacity(SippedPrimaryContentLayout.cardBorderOpacity),
          lineWidth: SippedPrimaryContentLayout.cardBorderWidth
        )
      )
      .sippedThemeResponsive()
  }
}

extension View {
  func sippedPrimaryContentWidth() -> some View {
    modifier(SippedPrimaryContentWidthModifier())
  }

  func sippedPrimaryContentLayout(
    topPadding: CGFloat = SippedPrimaryContentLayout.horizontalPadding,
    bottomPadding: CGFloat = SippedPrimaryContentLayout.horizontalPadding
  ) -> some View {
    modifier(
      SippedPrimaryContentLayoutModifier(
        topPadding: topPadding,
        bottomPadding: bottomPadding
      )
    )
  }

  func sippedPrimaryCardStyle() -> some View {
    modifier(SippedPrimaryCardStyleModifier())
  }
}
