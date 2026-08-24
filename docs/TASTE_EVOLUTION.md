# Taste Evolution

Taste Evolution is a private Stats child page that describes how saved Main Ratings and logged
drink composition differ across time. It does not infer personality change, causation or future
preference, compare one person with another, or rewrite a rating or date.

## Eligibility, dates and ranges

Only **Drank** records with `dateDrank` contribute. Rating summaries additionally require Main
Rating greater than zero. The full experience needs at least 20 dated ratings spanning six calendar
month boundaries and every compared period needs at least five ratings. Sparse and empty periods
remain visible as unavailable; they are not plotted or interpreted as zero.

The page offers All history, 1 year, 3 years and 5 years. Each range is calculated in the existing
immutable Stats analysis and cache rather than rescanning live SwiftData from the view. Preset
ranges end on the current local reference day.

`dateDrank` is converted to a local day with the current calendar and time zone before it is assigned
to a period. If the device time zone changes later, an instant near midnight or a period boundary can
be grouped differently on recalculation; Sipped does not alter the saved instant.

## Adaptive periods

- Monthly periods are used for histories of at most 18 calendar months that average at least five
  dated ratings per month.
- Quarterly periods are used for other histories of at most 48 calendar months.
- Yearly periods are used for longer histories.

Each period stores logged and rated counts, Main Rating mean, median and canonical 0.5–5.0
distribution, Favourite rate, answered Buy Again Yes rate, and shared Taste DNA trait composition.
Traits include stable brand/tag identity, explicit size and temperature, supported explicit or
edition nutrition bands, and deduplicated mood/occasion values. Brand defaults cannot manufacture a
serving preference. Equal tag names owned by different brands remain separate in combined scope.

## What changed

The earliest and latest periods with at least five ratings are compared. Every highlight includes
both values, both counts and exact contributing store identities.

- A **rating** highlight needs at least three rated examples of the same trait in both periods and a
  mean difference of at least 0.5 stars. Overall Main Rating uses five ratings per period.
- A **composition** highlight needs at least three logged examples in both periods and a difference
  of at least 15 percentage points in the trait's share of logged drinks.

The two types never substitute for one another. “Citrus was logged more recently” does not claim it
was rated differently; “recorded ratings for citrus were higher recently” does not claim it appeared
more often. Exact ties are ordered by effect, visible label and stable trait identity.

Earlier versus Recent reuses Rating Calibration's equal-count dated cohorts, five-record cohort
minimum and 0.5-star shift threshold. An unmatched middle record is omitted. This prevents higher
logging frequency alone from making one side larger and keeps both Stats features consistent.

## Privacy, performance and accessibility

All period and range profiles are derived on device from value-only `Sendable` projections. There is
no Taste Evolution model, preference, CloudKit field, backup member, analytics event, network call or
external-model input. Source generation, scope, current calendar/time-zone identity, reference day
and Stats filters are already part of the bounded cache key. Authoritative saves invalidate that
cache, and cancellation is checked between range calculations so obsolete work cannot publish.

The documented local upper-bound budget is three seconds for deterministic analysis of the
realistic ten-year 5,000-record fixture on the development Mac. UI verification also covers the
iPhone 17 Pro Max simulator.

Chart points expose period, mean and sample through VoiceOver. Complete text rows include logged and
rated counts, availability, mean, median, intent rates and top composition. Direction is expressed
with words and symbols as well as colour. Dates, numbers and percentages are locale-aware; stable
period and trait boundaries are not localized.

## Verification contract

Deterministic tests cover date eligibility, time-zone boundary grouping, adaptive granularity,
range presets, sparse periods, rating/composition separation, cross-brand identity, context
deduplication, exact physical record identities, shared calibration cohorts, cancellation, cache
publication parity, accessible simulator navigation and 5,000-record performance.
