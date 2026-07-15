# Brand-scoped statistics

Sipped statistics always receive an explicit `BrandScope`. A selected-brand scope includes only
that brand, **All Enabled Brands** includes enabled brands whether or not they are shown in the
fridge, and **All Brands Including Disabled** is an opt-in historical view. “All brands” is never
stored as a synthetic brand identifier.

## Record semantics

One persisted `Can` remains one collection and tracking record. When its status is **Drank**, that
same record contributes one consumption log; statistics do not invent a separate history entity or
count catalogue definitions as consumption.

User-managed drinks use `backupID` as their unique record identity. A catalogue-backed record may
also expose a `DrinkKey`, but identical names in different brands are never merged. Combined views
label drinks and comparison rows with the brand name so colour is not the only distinction.

## Collection and consumption

Lifetime collection figures include tracked, Drank, Bought, Wishlist, favourite, rated and unrated
records. Consumption figures use Drank records and their drinking date for an active time range.
Default nutrition and price remain valid for legacy Monster records. Other and unknown brands use
only explicit values or verified brand-local facts; they never inherit Monster defaults.

Catalogue completion is available only for a finite, validated catalogue. Monster Energy and Red
Bull are currently user-managed, so Sipped presents their tracked and Drank totals without an
invented denominator. Combined scope presents per-brand availability instead of one blended
completion percentage.

## Time ranges and cache identity

Statistics support all-time, current year, current month, current week and custom date intervals.
Calendar boundaries use the user’s current calendar and time zone. The selected range is preserved
when switching brand scope.

The value-only statistics repository partitions cached results by:

- explicit scope and concrete brand where applicable;
- resolved time interval;
- filter state;
- data revision.

Theme identity is deliberately absent from the key, so changing appearance cannot recalculate data.
SwiftData models are converted to immutable scalar snapshots on the main actor before calculation,
allowing aggregation to run without retaining model objects or loading catalogues for
consumption-only totals.

## Disabled and unknown brands

Disabling a brand never deletes or rewrites its records. Default combined statistics omit it;
re-enabling it restores the same records without duplication. The explicit historical scope can
include disabled and unknown brands. Unknown brands use neutral textual labels, contribute valid
record-based totals and never receive a catalogue-completion percentage.

## Accessibility

The current scope and time range are exposed as text. Brand comparisons include names and sample
sizes, charts retain text summaries, and unavailable values are distinguished from numeric zero.
Layouts remain readable with Dynamic Type and macOS keyboard navigation.

