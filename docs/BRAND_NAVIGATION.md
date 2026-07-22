# Brand-aware Navigation

Sipped's root tabs are Fridge, Stats and Settings. Fridge also presents Log and Random as reusable
flows, and every root or presented surface owns an independent `AppRouter` path. Switching tabs or
opening a feature preserves history, while reselecting an active root tab returns it to its root.
Routes contain only stable `BrandID`,
`backupID`, expedition `instanceID`, `BrandScope` and version-safe category values. SwiftData model
objects and display names are never persisted as navigation identity.

## Brand switching

Fridge collections, Log, Random and Stats expose the same compact textual brand control. It opens a searchable,
keyboard-accessible list derived from brand enablement rather than fridge visibility. This means an
enabled brand hidden from the fridge remains reachable, while disabled brands remain excluded from
ordinary navigation. Unknown enabled identifiers are preserved and displayed neutrally instead of
being relabelled as Monster Energy.

Log, Random and Stats also offer **All Enabled Brands** as an explicit `BrandScope`. It is not stored
as a `BrandID`, so global scope cannot collide with a real or future catalogue brand. Home remains a
single-brand destination because opening a brand pushes that brand's collection from the fridge.

When a user switches brands, supported feature destinations retain their meaning with the new
scope. Reports, silly stats and achievements retarget directly. Fridge retains expeditions only when
the new brand advertises that capability. Brand-local drinks and expedition pack records never map
by name; those paths safely fall back to the selected brand's collection or tab root.

## Startup behaviour

The staged Manage Brands disclosure inside Brand & Fridge stores one of three local choices:

- **Always Fridge** opens Fridge with no pushed route and remains the default for old documents.
- **Last Brand** opens the last enabled brand at its collection.
- **Last Destination** restores the last valid root tab, explicit scope and validated stable route
  path. Historical Log or Random root snapshots safely fall back to Fridge without opening a sheet.

The last-navigation snapshot is versioned and written through the existing verified local
preferences store. Restoration verifies current enablement, tab support, brand capability and exact
drink or expedition pack identity. Missing entities, disabled brands, cross-brand identities,
unknown route versions and unsupported destinations fail closed to the relevant enabled brand's
collection or the fridge. Cold-launch validation never enables a brand or infers one from text.

## Settings and notifications

Missing-data and drink-detail paths in Settings use `AppRoute` stable IDs. The stable brand-management
route now opens the canonical Brand & Fridge destination, whose Manage Brands control expands in
place. It does not push or present another Settings destination; **Cancel Changes** continues to
leave preferences unchanged. Issue #51 adds the versioned `sipped://v1`
codec, a process-owned cold-launch inbox and exact achievement focus around the same typed route
seam. See [Brand-aware Routing](BRAND_ROUTING.md) for the URL grammar, validation and recovery UI.

## Accessibility and verification

The selector keeps brand names textual, provides a minimum 44-point control target, marks the
current selection semantically and supports search and macOS keyboard interaction. Brand colour and
monograms are supplementary and never the sole identifier.

Issue #42 tests route coding, enabled/hidden/disabled/unknown selector behaviour, startup choices,
exact entity validation, cross-brand rejection, fallback rules and independent router histories.
Issue #51 adds malformed/versioned URL, consume-once inbox, exact notification destination,
ambiguous identity and reason-specific recovery coverage.
