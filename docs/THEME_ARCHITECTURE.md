# Brand-aware Theme Architecture

Sipped resolves appearance from stable identifiers and an explicit presentation context. A theme
is visual state only: changing it never changes a collection record, brand enablement, route, tab
history, scroll position, catalogue pack, achievement, or expedition.

## Persisted contracts

- `ThemeID` is an open raw-string value. Existing IDs (`classic`, `citrus`, `berry`, `ocean`,
  `grape`, and `midnight`) remain valid; unknown values are preserved by their owning preference.
  The immutable catalogue adds `clean-glass`, `monochrome`, `retro-cooler`, and `high-contrast`.
- `SippedThemeMode.constant` uses the global theme throughout the app.
- `SippedThemeMode.perBrand` may use a brand preference only inside a concrete enabled brand.
- The global theme remains in its existing `sippedAppTheme` preference. Mode uses
  `sippedThemeMode`; each optional brand override remains in `BrandPreferencesDocument`.

Brand preferences use `nil` to mean **Use global app theme**. Enabling a brand does not copy the
current global value into that brand and changing the global theme does not rewrite brand choices.

## Resolution rules

`SippedThemeResolver` is pure and deterministic. Constant mode always resolves the global choice.
In per-brand mode, Home, Settings and explicit All Enabled Brands screens still use the global
theme. A concrete brand receives its saved theme only when the brand is known, enabled, and the
registry allows that theme. Missing preferences, disabled or unknown brands, inherited choices,
unknown IDs and disallowed IDs fall back safely to the global theme. An unknown global ID renders
Classic Sipped without erasing the stored raw value.

Every tab derives `ThemePresentationContext` from its selected `BrandScope` and final typed
`AppRoute`. The resulting `ThemeResolution` is injected at the tab feature boundary. Route-specific
brand destinations therefore render correctly even when reached from an all-brand root.

## Rendering and invalidation

Live SwiftUI surfaces consume semantic roles such as accent, card, primary text, rating, danger and
surface stroke through `SippedThemeColor`. Gradients, shadows, control tint and image tint resolve
those roles from the nearest environment scope. Share-card export retains its independent explicit
theme and appearance contract so exported media remains reproducible.

The full brand-preferences document also stores navigation, fridge order and startup choices.
Theme scopes observe a smaller projection containing only brand identity, enablement and selected
theme. Saving navigation or rearranging the fridge cannot invalidate every themed subtree.

Theme changes do not attach `.id` to a tab or navigation stack. SwiftUI updates semantic values in
place, preserving the independent router and view state owned by each tab.

## Navigation blending

Changing between two different resolved themes uses one shared 450 ms ease-in-out transaction. The
stable shell owns a frame-cadence concrete palette, and retained tab or feature scopes follow that
same frame value instead of starting independent clocks. Local decorative brand scopes and private
sheet navigation stacks own their palette only when they are genuinely separate presentation
contexts. The transaction begins after the route value changes and updates the complete semantic
palette in place, including the screen background, cards, controls, text, status colours,
gradients, image tint, shadows, strokes, decorative accents and persistent system chrome. It is
presentation-only: route ownership, tab history, scroll position, model queries, readiness caches
and transition-performance loading phases remain independent.

`SippedThemeTransitionPolicy.duration` is the authoritative programmed duration used by both the
semantic scope and the existing background crossfade. Moving between contexts that resolve to the
same `ThemeID` updates immediately, so it adds neither a redundant animation nor route latency.
Rapid navigation retargets the last rendered palette sample, while generation-checked frame
updates prevent an older blend from overwriting the newest route. A cancelled interactive pop
therefore converges back to the source theme rather than leaving a destination palette behind.

Reduce Motion changes the palette immediately and finishes any active blend at its authoritative
destination. Reduce Transparency and Increased Contrast continue to resolve every intermediate
surface through their existing semantic alternatives; neither setting changes route or loading
behaviour. The issue-specific UI harness is opt-in through
`SIPPED_TEST_THEME_TRANSITIONS=1` and `SIPPED_TEST_THEME_TRANSITION_MARKER=1`, keeping default UI
automation quiescent.

## Accessibility and compatibility

Semantic roles resolve separately for light and dark appearance. Brand identity is always
communicated with text, never colour alone. Unknown future themes fail visibly but safely to a known
palette and remain round-trippable for a newer app version. Retired IDs have an explicit replacement
path and are never reused. Increased Contrast strengthens semantic boundaries and disabled states;
Reduce Transparency removes blurred decoration and uses opaque fridge surfaces; Reduce Motion
suppresses decorative animation.

See [Accessible Base Themes](BASE_THEMES.md) for the ten-theme wardrobe, semantic role contract,
preview behaviour and verification matrix. Final platform and accessibility evidence is recorded in
[Multi-brand Verification](MULTI_BRAND_VERIFICATION.md).
