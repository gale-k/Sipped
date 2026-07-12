# Sipped data semantics

## Defaults and historical totals

Blank per-drink price and nutrition fields remain linked to Settings rather than copying a value
when the drink is created. Changing a default therefore intentionally updates historical estimates.
An explicit per-drink override always wins.

Nutrition uses this order:

1. Per-drink override.
2. The selected edition's configured value.
3. The global fallback.

Edition nutrition is the exact per-can value configured in Settings; it is not scaled by can size.
For legacy records containing several Edition tags, Sipped selects the alphabetically first Edition
so persistence or import relationship ordering cannot change the result.

Stats label caffeine, taurine, and sugar as consumed totals and include only Drank records. Estimated
spend includes Bought and Drank records but excludes Wishlist records.

## Context fields

Occasions and moods are multi-value fields. Older singular backup values decode into the matching
arrays, while current recommendation and insight features read the arrays exclusively.

## Status and historical fields

Status controls where a record appears and which controls are currently shown. Moving an existing
record between Drank, Bought, and Wishlist does not erase its ratings, dates, context, temperature,
or Buy Again choice. Those values remain available if the status is corrected later.

## Product language

The app uses **drink** for the generic collected product or logging action and **can** when referring
to physical packaging, can artwork, or legacy model/type names. **Monster** is brand-specific copy
and should not be used as a generic synonym for every imported product.
