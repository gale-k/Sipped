# Accessible Base Themes

Sipped ships ten reusable, app-owned themes. A theme changes presentation only; it never changes a
drink, brand preference, route, achievement, expedition, catalogue or tracking record.

## Stable wardrobe

| Persisted ID | Display name |
|---|---|
| `classic` | Classic Sipped |
| `citrus` | Bright Store |
| `berry` | Berry Pop |
| `ocean` | Ember |
| `grape` | Neon Grape |
| `midnight` | Midnight |
| `clean-glass` | Clean Glass |
| `monochrome` | Monochrome |
| `retro-cooler` | Retro Cooler |
| `high-contrast` | High Contrast |

The first six IDs pre-date the user-created-brand wardrobe and remain byte-for-byte compatible.
Identifiers are never reused. Unknown identifiers stay preserved in preferences and backups; retired identifiers
resolve through an explicit replacement table without rewriting the stored request.

## Semantic roles

Every theme provides independent light and dark palettes for background, grouped background, card,
elevated card, primary and secondary text, primary and secondary accent, border, divider, buttons,
selected, disabled, focus, favourite, wishlist, rating, warning, destructive, success, tag, chart,
and fridge frame/interior/glass/shelf/reflection roles. Views consume these meanings through the
environment and do not switch on a theme name.

Brand names remain textual and state always includes text or a symbol. Decorative glow, motion and
glass reflection never carry information. Increased Contrast strengthens boundaries and muted
controls, Reduce Transparency removes blurred decoration and uses opaque cooler surfaces, and
Reduce Motion stops background decoration.

## Recommendations and previews

Every persisted user-created brand can select all ten themes. A new brand inherits the global
theme until the user chooses an override; no real-world brand receives a production default.
Historical recommendations remain private compatibility metadata and never overwrite a saved choice.

The reusable Settings preview renders current palette values rather than an image. It demonstrates
primary and secondary text, selected, favourite and wishlist states, button foreground treatment,
and fridge materials. Samples reflow vertically when the available width or text size cannot fit a
single row, and the combined accessibility value describes the theme without relying on colour.

## Verification

Automated tests lock the ten IDs and order, legacy names, catalogue availability, retired fallback,
semantic role coverage, and WCAG 2.1 normal-text contrast for primary text and primary buttons in
both appearances. Release QA additionally covers light/dark, Increased Contrast, Differentiate
Without Colour, Reduce Motion, Reduce Transparency, Dynamic Type, VoiceOver and macOS keyboard
focus. The fridge and preview are checked on compact iPhone and adaptive macOS layouts.

The executed release result for each manual setting and platform is recorded in
[Multi-brand Verification](MULTI_BRAND_VERIFICATION.md). A pending matrix entry is not a pass.
