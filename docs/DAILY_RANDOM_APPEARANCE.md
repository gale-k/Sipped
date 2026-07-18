# Daily Random Appearance

Sipped can select a compatible appearance bundle once per local calendar day. The feature is
optional and lives at **Settings → Appearance → Random Appearance Each Day**.

## Bundle contents

Each bundle stores stable raw identifiers for:

- one selectable app theme;
- one can-detail header layout;
- Collection Grid or Collection Shelf; and
- a Shelf favourite colour only when Shelf is selected.

App icon, Light/System/Dark appearance, background motion and image tint are deliberately excluded.
Those settings stay explicitly controlled by the user and app-icon changes retain their existing
platform confirmation behaviour.

## Lifecycle and persistence

The app derives a key from the active calendar, timezone and local era/year/month/day. It generates
at most one bundle for that key, saves it in `UserDefaults`, and reapplies it at launch and whenever
the app becomes active. No background timer or midnight task is required.

The seven most recent local-day bundles are retained. If a timezone change revisits one of those
dates, Sipped reuses its prior bundle. A newly generated day avoids the preceding bundle when a
compatible alternative exists. **Shuffle Today’s Appearance** replaces only today's bundle and
persists the replacement immediately.

Unknown, retired or structurally incompatible identifiers fail validation and are regenerated from
the current catalogue. The safe fallback is Classic Sipped, Full Hero and Collection Grid.

## Manual preferences

Daily mode is an effective presentation layer. It never overwrites the persisted manual theme,
can-header layout, Collection layout or favourite colour. Disabling daily mode therefore restores
the user's exact manual choices immediately. Manual controls are visibly disabled while the daily
bundle is active to make this ownership clear.

## Accessibility

With Increased Contrast enabled, generation is restricted to the audited High Contrast theme.
Collection Shelf continues to use its existing opaque-surface substitutions for Reduce
Transparency and Differentiate Without Colour. Grid bundles never carry a hidden Shelf favourite
colour.

## Backup contract

Portable app-settings backup format version 2 includes the enabled flag and encoded recent-bundle
state. Version 1 settings remain importable and default daily mode to disabled. Import reloads the
root controller after settings are applied; rollback does the same. Per-device app icons remain
outside the portable backup contract.
