import SwiftUI

// The wardrobe preview renders real palette values instead of a screenshot, so it remains sharp,
// localisable and accessible at every Dynamic Type size on iPhone and macOS.
struct SippedThemePreview: View {
  let theme: SippedAppTheme
  let colorScheme: ColorScheme
  let statusText: String

  private var palette: SippedThemePalette { theme.palette(for: colorScheme) }
  private var definition: SippedThemeDefinition? {
    SippedThemeCatalogue.definition(for: ThemeID(rawValue: theme.rawValue))
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      header
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 8) { samples }
        VStack(alignment: .leading, spacing: 8) { samples }
      }
      miniatureFridge
    }
    .padding(14)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(
      LinearGradient(
        colors: [palette.background, palette.elevatedCard, palette.accent.opacity(0.26)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
      ),
      in: RoundedRectangle(cornerRadius: 14)
    )
    .overlay(
      RoundedRectangle(cornerRadius: 14)
        .stroke(palette.border, lineWidth: theme == .highContrast ? 2 : 1)
    )
    .accessibilityElement(children: .combine)
    .accessibilityLabel("\(theme.title) theme preview")
    .accessibilityValue(definition?.accessibilityDescription ?? statusText)
  }

  private var header: some View {
    HStack(spacing: 12) {
      Image(systemName: theme.systemImage)
        .font(.title3.weight(.bold))
        .foregroundStyle(theme.accentText(for: colorScheme))
        .frame(width: 42, height: 42)
        .background(palette.accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 10))

      VStack(alignment: .leading, spacing: 3) {
        Text(theme.title)
          .font(.headline.weight(.bold))
          .foregroundStyle(palette.primaryText)
        Text(statusText)
          .font(.caption.weight(.semibold))
          .foregroundStyle(palette.accessibleSecondaryText)
      }
      Spacer(minLength: 0)
    }
  }

  @ViewBuilder private var samples: some View {
    sample(
      title: "Action", symbol: "checkmark", foreground: palette.buttonForeground,
      background: palette.selected)
    sample(
      title: "Surface", symbol: "rectangle.fill", foreground: palette.primaryText,
      background: palette.card)
    sample(
      title: "Accent", symbol: "sparkles", foreground: palette.primaryText,
      background: palette.accent.opacity(0.24))
  }

  private func sample(
    title: String,
    symbol: String,
    foreground: Color,
    background: Color
  ) -> some View {
    Label(title, systemImage: symbol)
      .font(.caption.weight(.bold))
      .foregroundStyle(foreground)
      // The horizontal preview remains compact at ordinary sizes, while ViewThatFits can measure
      // the label's real Dynamic Type width and choose its vertical alternative before clipping.
      .fixedSize(horizontal: false, vertical: true)
      .padding(.horizontal, 10)
      .frame(maxWidth: .infinity, minHeight: 32)
      .background(background, in: Capsule())
      .overlay(Capsule().stroke(palette.border, lineWidth: 1))
  }

  private var miniatureFridge: some View {
    VStack(spacing: 0) {
      HStack {
        Text("COOLER")
          .font(.caption2.weight(.black))
          .tracking(1)
        Spacer()
        Circle().fill(palette.accent).frame(width: 7, height: 7)
      }
      .foregroundStyle(palette.primaryText)
      .padding(.horizontal, 10)
      .padding(.vertical, 7)

      HStack(spacing: 8) {
        RoundedRectangle(cornerRadius: 6).fill(palette.card)
        RoundedRectangle(cornerRadius: 6).fill(palette.elevatedCard)
      }
      .frame(height: 28)
      .padding(8)
      .background(palette.fridgeGlass)
      .overlay(alignment: .bottom) {
        Rectangle().fill(palette.fridgeShelf).frame(height: 2)
      }
    }
    .background(palette.fridgeInterior)
    .overlay(RoundedRectangle(cornerRadius: 9).stroke(palette.fridgeFrame, lineWidth: 3))
    .clipShape(RoundedRectangle(cornerRadius: 9))
    .accessibilityHidden(true)
  }
}
