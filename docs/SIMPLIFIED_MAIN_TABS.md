# Simplified Main Tabs

Sipped's permanent root navigation contains exactly three destinations, in this order:

1. Fridge
2. Stats
3. Settings

Log and Random remain complete features, but they are no longer permanent tabs. Their labelled
buttons at the top of Fridge present reusable `DrinkLogView` and `RandomDrinkView` sheets. Each
sheet retains its own router, brand scope, filters, navigation path, and explicit Close action, so
dismissing it always returns to Fridge without discarding feature state.

## Compatibility

The historical `log` and `random` navigation identifiers remain decodeable solely for backwards
compatibility. They are excluded from the authoritative root-tab list and cannot become hidden tab
items.

- A saved last destination whose historical tab is Log or Random restores to Fridge without
  automatically opening a sheet.
- Existing `sipped://v1/global/log`, `sipped://v1/global/random`, and brand-scoped equivalents first
  select Fridge, then present the requested feature with its supplied scope.
- New navigation snapshots are recorded only from Fridge, Stats, or Settings.

This separation keeps old links useful while ensuring restoration is safe and idempotent.

## Accessibility and layout

The Fridge quick actions retain visible text and icons, expose descriptive VoiceOver labels and
hints, and provide at least a 44-point tap target. At accessibility Dynamic Type sizes they reflow
vertically instead of shrinking into an unusable row. The same three-tab structure is shared by
iPhone, iPad, and macOS through the common SwiftUI root.
