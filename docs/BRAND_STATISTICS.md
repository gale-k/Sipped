# Brand-scoped statistics

Sipped statistics always receive an explicit `BrandScope`. A selected-brand scope includes only
that brand, **All Enabled Brands** includes enabled brands whether or not they are shown in the
fridge, and **All Brands Including Disabled** is an opt-in historical view. “All brands” is never
stored as a synthetic brand identifier.

## Record semantics

One persisted `Can` remains one collection and tracking record. When its status is **Drank**, that
same record contributes one consumption log; statistics do not invent a separate history entity or
count catalogue definitions as consumption.

Every live drink uses its exact SwiftData record ID plus `brandID` as its Stats identity. This is
deliberately store-local: older migrations can leave several preserved rows with the same `backupID`,
and a catalogue-backed record may expose a shared `DrinkKey`. Neither portable field is therefore a
safe discriminator for live aggregation. Value-only calculations without a store ID fall back to
`brandID` + `backupID`. Identical names, migrated UUIDs, or catalogue fallback values cannot merge
separate live records. Combined views label drinks and comparison rows with the current configured
brand name so colour is not the only distinction.

## Collection and consumption

Lifetime collection figures include tracked, Drank, Bought, Wishlist, favourite, rated and unrated
records. Consumption figures use Drank records and their drinking date for an active time range.
Default nutrition and price remain valid for legacy Monster records. Other and unknown brands use
only explicit values or verified brand-local facts; they never inherit Monster defaults.
Brand comparison cards keep tracked and logged totals visible for every brand.

## Time ranges and cache identity

Combined-brand statistics support all-time, current year, current month, current week and custom
date intervals. Calendar boundaries use the user’s current calendar and time zone. Individual-brand
pages use their existing lifetime statistics cards without a separate scoped overview or range
control; the selected combined range remains preserved while visiting an individual brand.

The value-only statistics repository partitions cached results by:

- explicit scope and concrete brand where applicable;
- resolved time interval;
- filter state;
- record and brand-preference revisions.

Brand preference revisions include enabled membership, saved order, and resolved display names.
Creating, enabling, removing, reordering, or renaming a brand therefore refreshes the affected Stats
result immediately, while unchanged per-brand numeric summaries remain reusable.

Theme identity is deliberately absent from the key, so changing appearance cannot recalculate data.
SwiftData models are converted to immutable scalar snapshots on the main actor before calculation,
allowing aggregation to run without retaining model objects or loading catalogues for
consumption-only totals.

## Disabled and unknown brands

Disabling a brand never deletes or rewrites its records. Default combined statistics omit it;
re-enabling it restores the same records without duplication. The explicit historical scope can
include disabled and unknown brands. Unknown brands use neutral textual labels, contribute valid
record-based totals and never inherit another brand's defaults.

## Accessibility

The current scope is exposed as text, and combined comparisons also expose their time range. Brand
comparisons include names and sample sizes, charts retain text summaries, and unavailable values
are distinguished from numeric zero. Layouts remain readable with Dynamic Type and macOS keyboard
navigation.
