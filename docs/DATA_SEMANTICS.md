# Sipped data semantics

## Defaults and historical totals

Blank per-drink price and nutrition fields remain linked to Settings rather than copying a value
when the drink is created. Changing a default therefore intentionally updates historical estimates.
An explicit per-drink override always wins.

Nutrition overrides and tag defaults share inclusive bounds: 0–10,000mg caffeine, 0–100,000mg
taurine, and 0–1,000g sugar. Zero is explicit; blank/missing values retain inheritance. Imports
outside these bounds fail before mutation. Already-saved unsafe values or integer overflow make
the affected total **Unavailable** and suppress its nutrition-achievement progress/unlock; other
statistics remain usable. See [Nutrition numeric contract](NUTRITION_VALUES.md).

Nutrition uses this order:

1. Per-drink override.
2. The selected edition's configured value.
3. The global fallback.

Edition nutrition is the exact per-can value configured in Settings; it is not scaled by can size.
For legacy records containing several Edition tags, Sipped selects the alphabetically first Edition
so persistence or import relationship ordering cannot change the result.

Stats label caffeine, taurine, and sugar as consumed totals and include only Drank records. Estimated
spend includes Bought and Drank records but excludes Wishlist records.

Taste DNA uses resolved metadata only when it can also retain where that value came from. A value
saved directly on a drink is explicit, an edition nutrition value is edition-derived, and a brand
default is inherited. Inherited defaults remain visible to ordinary totals but do not create a
personal Taste DNA serving or nutrition preference. This prevents a Settings change from rewriting
the meaning of historical associations.

## Context fields

Occasions and moods are multi-value fields. Older singular backup values decode into the matching
arrays, while current recommendation and insight features read the arrays exclusively.

Taste DNA counts a repeated mood or occasion at most once per drink. User-authored values retain
their exact spelling and are not inferred from a drink name, note, story, photo, barcode or audio.

## Rating calibration

Rating Calibration treats Main Rating as its own descriptive scale. Drank records with a value
greater than zero contribute to distribution statistics; zero contributes only to unrated coverage.
Buy Again and Favourite are comparison signals, never points added to or merged with Main Rating.
Early/recent change uses equal-count dated cohorts, so periods with more logging do not receive more
weight merely because they contain more records. See [Rating Calibration](RATING_CALIBRATION.md).

## Taste evolution

Taste Evolution groups `dateDrank` by the current calendar and time zone; it never substitutes
`dateAdded`. Drank rows without Main Rating can describe logged composition but cannot contribute to
rating means, medians or distributions. The feature shares Taste DNA's stable trait identities and
deduplicates repeated mood/occasion values within one record. Rating changes and frequency changes
are calculated and labelled independently. See [Taste Evolution](TASTE_EVOLUTION.md).

## Status and historical fields

Status controls where a record appears and which controls are currently shown. Moving an existing
record between Drank, Bought, and Wishlist does not erase its ratings, dates, context, temperature,
or Buy Again choice. Those values remain available if the status is corrected later.

## Product language

The app uses **drink** for the generic collected product or logging action and **can** when referring
to physical packaging, can artwork, or legacy model/type names. **Monster** is brand-specific copy
and should not be used as a generic synonym for every imported product.
