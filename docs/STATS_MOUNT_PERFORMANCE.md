# Stats Mount Performance Evidence

This document records the reproducible implementation and verification contract for issue #189.
It separates app-clock transition boundaries from XCTest driver latency and does not present an
unmeasured value as a pass.

## Measurement contract

The measured flow is **Fridge → Stats** on the iPhone 17 Pro Max Simulator. Every fixture is created
in an isolated UI-test store, background motion is reduced, the first cold entry is reported
separately, two re-entry warm-ups are discarded, and the retained dataset contains 20 re-entries.

The app records three independent boundaries with `CFAbsoluteTime` and `OSSignposter`:

1. Stats selection to the first display-link-confirmed material frame.
2. That first frame to the display-link-confirmed Filters card, which is the first interactive Stats
   content.
3. Stats selection to publication of both core analysis and Scoped Overview analysis.

XCTest waits for accessibility markers that contain the app-clock duration as their value. Its tap,
polling, and assertion overhead is therefore outside the recorded interval. The pre-change worktree
uses the same selection and display-link boundaries for its directly comparable
selection-to-interactive result.

## Deterministic fixtures

| Fixture | Total records | Aurora | Summit | Disabled Dormant |
| --- | ---: | ---: | ---: | ---: |
| Small | 30 | 12 | 12 | 6 |
| Medium | 300 | 120 | 120 | 60 |
| Large | 1,000 | 400 | 400 | 200 |

Every fixture deterministically covers all statuses, ratings, silly ratings, Buy Again values,
known and missing nutrition/price values, three years of dates, moods, occasions, eight flavours
per brand, four editions per brand, and four global special tags. Photos are omitted so the result
isolates Stats query, relationship, analysis, calendar, chart, and layout work.

## Environment

| Item | Value |
| --- | --- |
| Baseline source | `main` at `958d519` |
| Optimised source | `perf/issue-189-stats-mount-latency`, based on `958d519` |
| Simulator | iPhone 17 Pro Max, iOS 26.5 |
| Build | Debug, isolated UI-test persistence |
| Sampling | One cold sample, two discarded warm-ups, then 20 retained re-entries per fixture |
| Percentile | Nearest-rank p50/p95 over the 20 retained app-clock samples |

## Measured results

The directly comparable pre/post boundary is Stats selection through the first interactive material
frame. All values below are milliseconds from the app's own clock; lower is better.

| Fixture | Baseline p50 | Baseline p95 | Baseline max | Optimised p50 | Optimised p95 | Optimised max | p50 reduction | p95 reduction |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Small | 249.077 | 250.422 | 265.718 | 215.876 | 217.479 | 233.533 | 13.3% | 13.2% |
| Medium | 400.295 | 415.666 | 417.129 | 250.440 | 267.030 | 267.169 | 37.4% | 35.8% |
| Large | 798.841 | 800.684 | 806.100 | 350.302 | 365.950 | 366.035 | 56.1% | 54.3% |

The optimised boundary is split below so presentation and analytics cannot hide inside one total.

| Fixture and phase | p50 | p95 | Max |
| --- | ---: | ---: | ---: |
| Small: selection → first material frame | 215.799 | 217.425 | 233.494 |
| Small: first frame → interactive | 0.049 | 0.077 | 0.086 |
| Small: selection → analytics complete | 155.318 | 163.120 | 177.326 |
| Medium: selection → first material frame | 250.397 | 266.974 | 267.118 |
| Medium: first frame → interactive | 0.048 | 0.086 | 0.111 |
| Medium: selection → analytics complete | 185.182 | 198.089 | 200.843 |
| Large: selection → first material frame | 350.259 | 365.883 | 365.950 |
| Large: first frame → interactive | 0.047 | 0.083 | 0.085 |
| Large: selection → analytics complete | 263.714 | 267.798 | 268.987 |

On unchanged re-entry the cache is already interactive when its first material frame is presented,
which is why the second phase is below 0.12 ms in every retained sample. Analytics can publish before
that frame; its selection-relative duration is intentionally independent rather than being added to
the presentation phases.

### Cold entry and what it is loading

Cold entry deliberately paints the themed loading shell before it copies SwiftData values and starts
analysis. These one-off samples are not mixed into the warm percentiles.

| Fixture | Selection → first frame | First frame → interactive | Selection → interactive | Selection → analytics |
| --- | ---: | ---: | ---: | ---: |
| Small | 148.685 | 316.586 | 465.271 | 397.814 |
| Medium | 166.558 | 258.489 | 425.047 | 497.733 |
| Large | 214.138 | 398.820 | 612.958 | 706.240 |

The cold trace's named work intervals explain what is happening. They can overlap or be separated by
actor scheduling and rendered frames, so they must not be summed as though they were serial totals.

| Work interval | Small | Medium | Large | Work performed |
| --- | ---: | ---: | ---: | --- |
| Observer installation | 3.063 | 9.304 | 23.467 | Arms per-brand/global SwiftData observation chunks before a result may be published. |
| Source capture | 1.173 | 9.591 | 34.788 | Copies required scalar values, relationship IDs and tag values into immutable records in yielding 50-record chunks. |
| Pure analysis | 1.006 | 5.941 | 19.763 | Calculates filters, totals, nutrition, spend, tags, calendar/timeline, histograms, achievements and context insight inputs off the main actor. |
| Scoped Overview | 85.751 | 139.699 | 186.535 | Builds all-brand/selected-brand comparison cards from the shared immutable record projection. |

### Fixed regression budgets

The UI tests fail when a retained p95 reaches these fixed ceilings; they are not calculated from the
machine currently running the test.

| Fixture | First material frame | First → interactive | Selection → interactive | Analytics complete |
| --- | ---: | ---: | ---: | ---: |
| Small | < 240 | < 5 | < 240 | < 225 |
| Medium | < 300 | < 5 | < 300 | < 275 |
| Large | < 400 | < 5 | < 400 | < 350 |

### Reproducibility check

Two independent reruns of the complete small-fixture protocol each retained a fresh set of 20
samples. Their first-frame p50/p95 results were 215.753/217.118 ms and 201.663/217.103 ms;
first-to-interactive p50/p95 results were 0.050/0.090 ms and 0.041/0.075 ms; analytics p50/p95
results were 155.198/161.697 ms and 154.715/159.396 ms. The first-frame p95 values differed from the
definitive run by only 0.307 ms and 0.322 ms, and all three runs passed the same fixed budgets. This
confirms the recorded improvement is repeatable rather than a single favourable sample.

### Hitch evidence boundary

The hardware acceptance budget is a hitch-time ratio below 5 ms/s across five warm 1,000-record
entries and their Fridge resets, matching Apple's “good” responsiveness band. The dedicated
`XCTHitchMetric` UI test skips on Simulator and runs only on a physical iPhone.

This restriction is evidence-driven: on Xcode 26.6 with the iOS 26.5 Simulator the same test executed
successfully but exported an empty metrics array, while an independent `Animation Hitches`
Instruments attempt failed with `Hitches is not supported on this platform.` An empty metric is
therefore never presented as a zero-hitch pass. The signed hardware test runner built, but Xcode's
device preflight remained at `Unlock Kai’s iPhone to Continue`; the waiting run was stopped without a
measurement. The physical hitch result remains a release gate rather than a claimed pass.

## What changed

- `StatsDerivedResults` is Root-owned, so immutable results survive while the inactive Stats
  NavigationStack and live presentation snapshot remain unmounted.
- A bounded 16-entry value cache is keyed by scope, filters, wishlist visibility, relevant brand
  copy/defaults, stable membership, and per-brand/global-special observation revisions.
- Unchanged activation performs scalar membership validation and persistent-ID rebinding only. It
  does not recapture relationships or rerun analysis.
- SwiftData values and relationships are copied on the main actor in yielding 50-record chunks;
  canonical value-only analysis then runs in a cancellable structured child task.
- Per-brand observation chunks retain exact fields needed by Stats. Old chunks remain active until a
  replacement membership set is completely armed, then the new set is swapped atomically.
- Can chunks observe relationship identities; Tag chunks observe Tag values once, avoiding a shared
  tag edit fanning out through every referencing Can.
- Scoped Overview reuses the core immutable record projection rather than walking every SwiftData
  relationship a second time.
- Cold entry paints a themed loading card before capture begins. The calendar uses horizontal lazy
  stacks so roughly 53 week columns and 371 day buttons are not constructed during initial layout.
- A mounted Stats presentation retains its last complete snapshot while Root releases the shared
  live arrays or a replacement request is calculated. This keeps a valid card frame visible during
  Stats → Fridge and in-place refreshes instead of reintroducing the cold-loading card.
- The lazy calendar's month row is constrained to 14 points and its seven-row cell grid to 108
  points. The weekday key and horizontal content therefore share exact cross-axis geometry without
  eagerly constructing the offscreen day buttons.

## Invalidation contract

| Change | Expected result |
| --- | --- |
| Unchanged re-entry | Cache hit; zero additional capture, analysis, or observer installation |
| Theme-only change | Same analysis request; cached values remain reusable |
| Edit to another brand | Only that brand revision advances; an individual active brand reuses its cache |
| Active-brand record or owned Tag edit | Active brand revision advances; canonical analysis reruns |
| Global special Tag edit | Shared special revision advances; affected scopes rerun |
| Insert, delete, row replacement, or brand ownership move | Sync and persistent membership changes; observers reconcile before publication |
| Active-brand default edit | Effective-default request changes and analysis reruns |
| Unrelated-brand default edit | Active individual-brand request remains unchanged |

## Reproduction

Run the focused canonical and invalidation suite:

```sh
xcodebuild -project Sipped.xcodeproj -scheme Sipped \
  -destination 'platform=macOS' \
  -derivedDataPath /private/tmp/SippedIssue189Tests \
  test -only-testing:SippedTests/StatsAnalysisPipelineTests \
  CODE_SIGNING_ALLOWED=NO
```

Run one simulator fixture through the dedicated UI-test scheme:

```sh
xcodebuild -project Sipped.xcodeproj -scheme SippedUITests \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro Max,OS=26.5' \
  -derivedDataPath /private/tmp/SippedIssue189UITests \
  test \
  -only-testing:SippedUITests/MultiBrandPerformanceUITests/testLargeStatsTransitionTiming
```

The test attaches all 20 raw samples as JSON and prints p50, p95, maximum, and the separately timed
cold entry. Signposts use subsystem `Kai.Sipped` and category `StatsPerformance`; named intervals
cover observer installation, source capture, pure analysis, Scoped Overview, and the complete Stats
transition.

Run the hitch gate on a connected iPhone running iOS 26 or later:

```sh
xcodebuild -project Sipped.xcodeproj -scheme SippedUITests \
  -destination 'platform=iOS,id=00008150-000642141420401C' \
  -derivedDataPath /private/tmp/SippedIssue189DeviceHitches \
  test \
  -only-testing:SippedUITests/MultiBrandPerformanceUITests/testLargeStatsTransitionHitches
```

## Correctness evidence

`StatsAnalysisPipelineTests` compares every cached snapshot projection with the canonical calculator,
including scopes, combined filters, counts, nutrition, spend, tag lists, context insights, timelines,
histograms, edition completion, and Scoped Overview input records. It also proves:

- an unchanged request performs one calculation and one source capture in total;
- a Summit edit does not change or recalculate an Aurora request;
- two immediate edits are both observed, proving one-shot chunks rearm without a gap; and
- a recovered row with the same sync UUID but a new persistent identity cannot reuse stale IDs;
  and
- releasing or replacing the shared snapshot cannot hide the last complete frame owned by the
  currently mounted Stats presentation.

## Verification result (3 August 2026)

- `StatsAnalysisPipelineTests`: 4/4 passed.
- Final generic iOS compile: passed.
- Original final small-fixture UI timing run: 20/20 retained samples completed and every fixed p95
  budget passed.
- Full macOS suite: 598 tests executed; 596 passed and two existing release-gate tests produced six
  assertion failures. A detached clean `main` worktree at `958d519` reproduced the identical two
  tests and six messages: two stale literal-APNs expectations and four obsolete “schema remains
  unpromoted” phrases. They are not introduced by #189 and no CloudKit/release documentation was
  changed to conceal them.
- Physical-iPhone hitch gate: pending because UI automation required the connected phone to be
  unlocked. The original normal signed app build, CoreDevice install and launch all succeeded;
  Simulator correctly skips rather than publishing an empty metric as a pass.

### Follow-up device-QA verification

The later device report exposed two presentation defects that the raw transition percentiles did
not cover. A temporary isolated UI journey reproduced the calendar on the iPhone 17 Pro Max
Simulator: before the fix, the first cell row aligned with the fourth weekday label and the lower
rows were clipped; after the fixed cross-axis frames, all seven labels and rows aligned one-for-one
and remained visible. The same journey kept fully rendered Stats content visible for 20 seconds
without the loading card returning. Its temporary source and screenshots were removed after the
comparison.

The focused four-test pipeline suite and generic iOS compile both pass with the follow-up changes.
Two fresh standard-motion small-fixture runs also completed all 20 retained transitions, but did
**not** meet the earlier fixed first-frame or analytics ceilings:

| Follow-up run | First frame p50 | First frame p95 | First frame max | First → interactive p95 | Analytics p95 |
| --- | ---: | ---: | ---: | ---: | ---: |
| 1 | 434.540 | 451.546 | 451.975 | 0.129 | 345.901 |
| 2, after Simulator reboot | 438.808 | 467.134 | 483.986 | 0.124 | 375.234 |

The real Filters hierarchy remains effectively immediate once the first frame commits (0.142 ms
maximum in both runs), but the fixed small-fixture gates are currently red. A diagnostic run with
Simulator Reduce Motion enabled produced no usable samples because XCTest timed out while
synthesising a Stats-tab tap; the setting was restored to its original off state. These failures are
recorded rather than relabelled as passes, and the discrepancy with the earlier three reproducible
runs remains an open verification gate.

The follow-up signed iPhone build and CoreDevice install succeeded. Launch was denied only because
the connected phone was locked, so launch proof remains pending until an unlocked retry; no rebuild
is required.

[Apple's SwiftUI performance guidance](https://developer.apple.com/documentation/xcode/understanding-and-improving-swiftui-performance)
recommends identifying slow updates before reducing their frequency and cost, while
[Apple's performance logging guidance](https://developer.apple.com/documentation/os/recording-performance-data)
supports signposted intervals for correlating work with Instruments. Apple introduced
[`XCTHitchMetric`](https://developer.apple.com/documentation/xctest/xcthitchmetric) for UI-test hitch
regression measurements in Xcode 26. Signposts remain available in app builds; raw millisecond console
lines compile only in Debug, and timing accessibility markers exist only in the active Debug UI-test
harness. The contract can therefore be rerun without exposing diagnostic text to production users.
