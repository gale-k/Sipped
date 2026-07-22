import Foundation

// Built-in can artwork is identified by stable, portable raw values. Brand preferences store only
// one of these identifiers, so any number of brands can reuse a preset without duplicating artwork
// or coupling a visual choice to an individual drink record.
nonisolated enum CanDesignPreset: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
  case classic
  case split
  case stripe
  case wave
  case label
  case minimal
  case outlined
  case gradient
  case chevron
  case burst
  case orbit
  case bolt

  static let defaultValue = CanDesignPreset.classic

  var id: String { rawValue }

  var title: String {
    switch self {
    case .classic: "Classic"
    case .split: "Split"
    case .stripe: "Stripe"
    case .wave: "Wave"
    case .label: "Label"
    case .minimal: "Minimal"
    case .outlined: "Outlined"
    case .gradient: "Gradient"
    case .chevron: "Chevron"
    case .burst: "Burst"
    case .orbit: "Orbit"
    case .bolt: "Bolt"
    }
  }

  var explanation: String {
    switch self {
    case .classic: "A full-colour can with a simple centred mark."
    case .split: "A bold two-panel design with a contrasting centre badge."
    case .stripe: "A bright diagonal stripe across the brand colour."
    case .wave: "A flowing highlight that wraps around the can."
    case .label: "A high-contrast label framed by the brand colour."
    case .minimal: "A neutral can with restrained brand-colour details."
    case .outlined: "A clean neutral body with a strong coloured outline."
    case .gradient: "A deep tonal fade built from the brand colour."
    case .chevron: "Layered chevrons that point through the brand colour."
    case .burst: "A radial burst with energetic contrasting rays."
    case .orbit: "Sweeping rings that circle a clean coloured body."
    case .bolt: "A sharp lightning mark across the brand colour."
    }
  }

  // Older builds and malformed or future identifiers must never make a brand disappear. The raw
  // value remains untouched in persistence, while rendering deterministically uses Classic.
  static func resolve(_ rawValue: String?) -> CanDesignPreset {
    rawValue.flatMap(CanDesignPreset.init(rawValue:)) ?? defaultValue
  }
}

// The secondary artwork channel is stored separately from both the preset and the brand colour.
// This lets one design be reused by unlimited brands while each brand independently chooses either
// appearance-aware monochrome decoration or the accent from its currently resolved Sipped theme.
nonisolated enum CanDesignSecondaryColour: String, Codable, CaseIterable, Hashable, Sendable,
  Identifiable
{
  case adaptiveMonochrome = "adaptive-monochrome"
  case themeAccent = "theme-accent"

  static let defaultValue = CanDesignSecondaryColour.adaptiveMonochrome

  var id: String { rawValue }

  var title: String {
    switch self {
    case .adaptiveMonochrome: "White / Black"
    case .themeAccent: "Theme Accent"
    }
  }

  var explanation: String {
    switch self {
    case .adaptiveMonochrome:
      "Uses black artwork in Light Mode and white artwork in Dark Mode."
    case .themeAccent:
      "Uses the accent colour from the current Sipped theme in artwork and can gradients."
    }
  }

  // Unknown values stay untouched in persistence and render through the deterministic adaptive
  // fallback until the user explicitly chooses one of the options supported by this build.
  static func resolve(_ rawValue: String?) -> CanDesignSecondaryColour {
    rawValue.flatMap(CanDesignSecondaryColour.init(rawValue:)) ?? defaultValue
  }
}
