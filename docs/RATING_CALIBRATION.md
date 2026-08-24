# Rating Calibration

Rating Calibration is a private Stats child page that describes how the current person uses
Sipped's Main Rating scale. It never labels a rating style as correct or incorrect, compares it
with another person, changes historical values, or asks someone to manufacture a balanced curve.

## Eligibility and scope

The page uses the exact brand/global/historical scope and active Stats filters. Only **Drank**
records are included. A rating greater than zero is rated; zero is retained only in rated-coverage
counts. Ten rated records unlock the full page. Every bucket and interpretation exposes its sample.

The distribution uses the canonical Stats values from 0.5 through 5.0 in half-star steps. Mean,
median, all tied modes, minimum, maximum, population standard deviation, and the interquartile
range (IQR) are calculated from Main Rating only. Quartiles use the median of the lower and upper
halves, excluding the middle value for an odd sample. The middle 50% is described as concentrated
when IQR is at most 0.5 stars and broad when IQR is at least 1.5 stars. Values between those fixed
thresholds are described without either label.

Whole-star, half-star, and other-precision counts remain separate. Threshold descriptions report
the proportion at or below 3, 4, and 5 stars; they are positions within personal data, not targets.
Fixed vibe ratings remain separate and are not pooled into this distribution.

## Equal-count change over time

Time comparison requires at least ten rated records with `dateDrank`. Records are ordered by date,
then stable backup identity, then store-local identity. The first and last equal halves become the
early and recent cohorts; an unmatched middle record is omitted. Each cohort therefore has the
same sample regardless of logging frequency and must contain at least five records.

A difference of at least 0.5 stars between cohort means is described as higher or lower; smaller
differences are described as stable. When a brand has at least two records in both cohorts, the
page also reports the equal-brand average of within-brand changes. This is a practical brand-mix
check, not a causal adjustment. This exact cohort contract is the shared foundation for the future
[Taste Evolution](TASTE_EVOLUTION.md), which reuses the cohort sizes, deterministic ordering and
0.5-star shift threshold rather than defining a conflicting drift metric.

## Rating versus intent

Buy Again Yes, No, and Unsure are three independent groups. Favourite and Not Favourite are a
second independent comparison. A group needs five rated records before mean or median appears;
sparse groups remain visibly unavailable with their count. A mismatch is described as a pattern,
never invalid data. Tapping a populated bucket, cohort, or intent group resolves its store-local
identities back to the exact live records, including duplicate durable-ID recovery fixtures.

## Architecture, privacy, and accessibility

`RatingCalibrationCalculator` receives immutable `RatingCalibrationRecord` values within the
existing cancellable Stats calculation. Its result is part of the bounded cache already keyed by
source revision, scope, range, preferences, and filters. Authoritative rating, status, ownership,
import, restore, and reconciliation changes therefore invalidate calibration with ordinary Stats;
obsolete tasks cannot publish.

The derived profile has no SwiftData model, preference, backup, CloudKit, analytics, account,
network, or external-model representation. Live records are rebound only for an explicit
drill-down tap.

Every visual bucket has a VoiceOver label containing rating, count, and percentage in that order.
Direction and availability use text in addition to colour. Cards use wrapping layouts and shared
responsive content widths for Accessibility XXXL, increased contrast, and Reduce Motion. Visible
numbers and percentages use locale-aware formatting.

## Verification

Deterministic tests protect eligibility, rated coverage, all ten buckets, mean, median, multimode,
range, IQR, population spread, scale precision, subgroup thresholds, equal cohorts, deterministic
ties, brand-mix context, separate intent meanings, exact record identity, Stats histogram parity,
cache publication parity, accessible summary text, and 5,000-record performance.
