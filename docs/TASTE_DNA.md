# Taste DNA

Taste DNA is a private Stats child page that describes associations in the current user's saved
rating history. It does not assign a personality, predict a future rating, claim that any trait
caused a rating, or compare one person with another.

## Eligibility and scope

The profile uses the exact brand scope selected in Stats: one brand, All Enabled Brands, or the
explicit historical All Brands Including Disabled scope. Active Stats tag/status filters also flow
through the existing immutable snapshot request. A primary rating is eligible only when the record
is **Drank** and Main Rating is greater than zero. `dateDrank` is the event date for future
time-based work; a missing date remains valid timeless evidence in this release.

Ten eligible ratings unlock the profile. An individual trait needs at least three containing
records and an absolute difference of 0.25 stars from the scoped average. Numeric ties within
0.0001 stars are ordered by sample size, locale-aware display label, then stable identity. These
thresholds are intentionally fixed and documented rather than tuned to make a result appear.

Main Rating is the sole primary score. Favourite and Buy Again are displayed as separate supporting
rates and never add points. Taste, Can Design, Chaos and Emotional Attachment remain separate
descriptive averages.

[Rating Calibration](RATING_CALIBRATION.md) separately describes the scoped Main Rating
distribution, scale usage and equal-count change over time. It reuses the same immutable Stats
capture and cache but does not alter Taste DNA association scores or combine vibe ratings.

[Taste Evolution](TASTE_EVOLUTION.md) uses the same stable trait projection to compare dated
periods. Taste DNA remains the whole-scope association view; Evolution separately distinguishes a
trait's rating change from a change in how often that trait was logged.

## Included associations

- Flavour, edition and special tags use stable tag identity. Equal names from separate brands stay
  separate, and combined scopes show the owner brand.
- Brand associations appear only in combined scopes.
- Size and temperature require an explicit saved value.
- Price requires an explicit per-drink value.
- Caffeine, sugar and taurine use fixed buckets and include explicit drink or edition values. Each
  card reports how many values came from the drink or its edition.
- Mood and occasion values retain the user's text and are deduplicated within each record.

Brand-default price, size or nutrition can still contribute to ordinary Stats totals, but cannot
manufacture a Taste DNA preference. Notes, stories, photos, barcodes, audio, drink-name tokens and
custom categories are never analysed.

The numeric buckets are fixed and lower-bound inclusive: price is under £1.50, £1.50–£2.49, or
£2.50 and above; caffeine is under 100 mg, 100–199 mg, or 200 mg and above; sugar is 0 g, 1–19 g,
20–39 g, or 40 g and above; and taurine is 0 mg, 1–999 mg, 1,000–1,999 mg, or 2,000 mg and above.
Size keeps its exact millilitre value instead of being placed into a range.

Every displayed association includes its containing sample, group average, current scoped baseline,
difference, Favourite rate, available Buy Again rate and metadata provenance. Wording consistently
describes an association rather than causation.

## Architecture and privacy

`StatsAnalysisRecord` copies only the required scalar values and stable identities on the main
actor. `TasteDNACalculator` consumes `Sendable` values off the main actor and publishes an immutable
`TasteDNAProfile` through the existing bounded Stats cache. The page does not broadly observe
SwiftData and does not recalculate during layout.

The existing Stats source revision covers insertions, deletions, ownership changes, imports,
restores and reconciliation. Field observers include ratings, supporting choices, contexts,
serving fields, nutrition and tag relationships, so an authoritative change invalidates only the
affected cached scope. Rapid scope/filter changes cancel obsolete calculations before publication.

The profile is derived every time and has no model, preference, backup, CloudKit, network, model
service or analytics representation. It is not health or medical guidance.

## Accessibility and localisation

Direction is expressed with text, arrows and signed values rather than colour alone. Each signal is
a contained VoiceOver group, and every chart bar has a textual rating/count equivalent. Layout uses
wrapping text and the shared responsive content lane for accessibility sizes. Number and percentage
values use locale-aware formatting; user-authored names are shown verbatim and may wrap.

## Verification

Unit coverage protects eligibility, minimum samples, effect thresholds, same-name cross-brand
identity, context deduplication, deterministic ordering, provenance, supporting rates, descriptive
dimensions and deterministic 1/100/1,000/5,000-record calculation parity. Stats pipeline tests
compare the profile on cold calculation and cache reactivation. UI verification covers insufficient
and populated profiles, VoiceOver structure and accessibility text size on iPhone Simulator.
