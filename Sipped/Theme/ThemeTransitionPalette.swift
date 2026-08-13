import SwiftUI

// A render palette contains only concrete colours. Capturing the currently displayed value lets a
// rapid retarget continue from the visible intermediate palette instead of jumping back to either
// persisted theme endpoint.
struct SippedThemeRenderPalette {
  let light: SippedThemePalette
  let dark: SippedThemePalette
  let lightAccentText: Color
  let darkAccentText: Color
  let calendarHeatmap: Color

  static func resolved(theme: SippedAppTheme) -> Self {
    Self(
      light: theme.lightPalette,
      dark: theme.darkPalette,
      lightAccentText: theme.accentText(for: .light),
      darkAccentText: theme.accentText(for: .dark),
      calendarHeatmap: theme.calendarHeatmapColor
    )
  }

  func mixed(with destination: Self, by progress: Double) -> Self {
    let fraction = min(max(progress, 0), 1)
    return Self(
      light: light.mixed(with: destination.light, by: fraction),
      dark: dark.mixed(with: destination.dark, by: fraction),
      lightAccentText: lightAccentText.mix(
        with: destination.lightAccentText,
        by: fraction,
        in: .perceptual
      ),
      darkAccentText: darkAccentText.mix(
        with: destination.darkAccentText,
        by: fraction,
        in: .perceptual
      ),
      calendarHeatmap: calendarHeatmap.mix(
        with: destination.calendarHeatmap,
        by: fraction,
        in: .perceptual
      )
    )
  }
}

// Theme identity remains discrete for routing, persistence, and image-cache keys. Presentation
// colours travel separately so every live navigation tree receives the same frame value while
// NavigationStack, TabView, or a sheet moves between two destinations.
struct SippedThemePresentationPalette {
  var sourceThemeID: ThemeID
  var themeID: ThemeID
  var source: SippedThemeRenderPalette
  var destination: SippedThemeRenderPalette
  var progress: Double
  var duration: TimeInterval
  var intermediateFrameCount: Int
  var startedAt: TimeInterval?
  var isSettled: Bool

  static func resolved(theme: SippedAppTheme) -> Self {
    let resolved = SippedThemeRenderPalette.resolved(theme: theme)
    return Self(
      sourceThemeID: ThemeID(rawValue: theme.rawValue),
      themeID: ThemeID(rawValue: theme.rawValue),
      source: resolved,
      destination: resolved,
      progress: 1,
      duration: 0,
      intermediateFrameCount: 0,
      startedAt: nil,
      isSettled: true
    )
  }

  static func transition(
    from source: SippedThemeRenderPalette,
    sourceThemeID: ThemeID,
    to destinationTheme: SippedAppTheme,
    duration: TimeInterval,
    progress: Double = 0,
    startedAt: TimeInterval? = nil
  ) -> Self {
    Self(
      sourceThemeID: sourceThemeID,
      themeID: ThemeID(rawValue: destinationTheme.rawValue),
      source: source,
      destination: .resolved(theme: destinationTheme),
      progress: progress,
      duration: duration,
      intermediateFrameCount: 0,
      startedAt: startedAt,
      isSettled: false
    )
  }

  var rendered: SippedThemeRenderPalette {
    source.mixed(with: destination, by: progress)
  }

  func palette(for scheme: ColorScheme) -> SippedThemePalette {
    scheme == .dark ? rendered.dark : rendered.light
  }

  func accentText(for scheme: ColorScheme) -> Color {
    scheme == .dark ? rendered.darkAccentText : rendered.lightAccentText
  }

  func calendarHeatmap(for scheme: ColorScheme) -> Color {
    rendered.calendarHeatmap
  }

  var isAnimating: Bool {
    duration > 0 && !isSettled
  }

  func sampled(at time: TimeInterval) -> Self {
    guard let startedAt, duration > 0, !isSettled else { return self }
    var sample = self
    let linearProgress = min(max((time - startedAt) / duration, 0), 1)
    sample.progress = UnitCurve.easeInOut.value(at: linearProgress)
    return sample
  }

  mutating func settle() {
    progress = 1
    isSettled = true
    startedAt = nil
  }
}

private struct SippedThemePresentationPaletteKey: EnvironmentKey {
  static let defaultValue = SippedThemePresentationPalette.resolved(theme: .classic)
}

extension EnvironmentValues {
  var sippedThemePresentationPalette: SippedThemePresentationPalette {
    get { self[SippedThemePresentationPaletteKey.self] }
    set { self[SippedThemePresentationPaletteKey.self] = newValue }
  }
}
