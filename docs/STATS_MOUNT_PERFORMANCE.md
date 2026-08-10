# Stats Mount Performance Evidence

This document records the reproducible implementation and verification contract for issue #189.
It separates app-clock transition boundaries from XCTest driver latency and does not present an
unmeasured value as a pass.

## Measurement contract

The measured flow is **Fridge → Stats** on the iPhone 17 Pro Max Simulator. Every fixture is created
in an isolated UI-test store, background motion is reduced, the first cold entry is reported
separately, two re-entry warm-ups are discarded, and the retained dataset contains 20 re-entries.

The app records three independent boundaries with `CFAbsoluteTime` and `OSSignposter`:

1. Stats selection to the second display-link callback after the material probe enters the window.
   The first callback precedes Core Animation's pending commit; waiting for the next callback gives
   that hierarchy one complete submission opportunity before it is reported.
2. That boundary to interactive Filters content. A cold presentation uses a later Filters probe;
   unchanged retained re-entry records interactivity on the same committed frame because those
   controls were never unmounted.
3. Stats selection to publication of both core analysis and Scoped Overview analysis.

XCTest waits for accessibility markers that contain the app-clock duration as their value. Its tap,
polling, and assertion overhead is therefore outside the recorded interval. The historical tables
retain the original one-callback boundary; the final-resolution table uses the stricter two-callback
boundary and still applies the same fixed ceilings.

The display-link value is an app scheduling boundary rather than a direct measurement of illuminated
pixels. A Core Animation diagnostic showed the former one-callback probe firing about 80 ms before
the next transaction, so the production probe now waits for the following callback. The stricter
boundary still passes every fixed warm budget below.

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

After replacing the fully visible sentinel with the 15%-visible look-ahead probe, another complete
small-fixture run retained 20 fresh re-entries. Selection-to-first-frame p50/p95 was
182.187/182.404 ms, first-frame-to-interactive p50/p95 was 0.092/0.166 ms, and analytics p50/p95 was
65.655/67.984 ms with a 67.993 ms maximum. The directly comparable selection-to-interactive p95 was
182.522 ms, so all four fixed small-fixture ceilings still passed after the jitter correction.

### Scroll ETTrace reproduction

Manual iPhone testing still found jitter while scrolling after the viewport look-ahead change. To
reproduce that distinct problem, a symbolicated ETTrace captured the same deterministic journey
before and after the scroll-specific changes: iPhone 17 Pro Max Simulator on iOS 26.5, Debug build,
the 1,000-record `stats-performance-large` fixture, entry to Stats, and 12 full-height upward swipes.
The temporary trace driver and injected ETTrace framework were removed after capture.

| Same-flow trace measurement | Before | After | Reduction |
| --- | ---: | ---: | ---: |
| Capture duration | 41.571017 s | 40.936897 s | 1.5% |
| Main-thread active time | 10.098988 s | 5.766184 s | 42.9% |
| Swift Charts inclusive time | 13.938260 s | 2.262866 s | 83.8% |
| `LayoutEngineBox.sizeThatFits` inclusive time | 9.655571 s | 4.635212 s | 52.0% |
| Live `StatsView.cans` filtering | 0.226635 s | 0.020882 s | 90.8% |
| Lazy-layout subview application | 1.535490 s | 1.035137 s | 32.6% |
| `ForEach` subview application | 2.385689 s | 1.587140 s | 33.5% |

Inclusive stack values overlap with their descendants and must not be added together. The before
trace showed that every progressive card admission invalidated the Stats root, rescanned 1,000 live
records, rebuilt a deeply nested conditional row type, and repeatedly reconstructed up to 1,000
Collection Growth marks during its reveal animation. The after trace follows the identical fixture
and gestures, with app symbols resolving in both captures; it therefore confirms that the measured
CPU and layout reduction is reproducible for the reported journey. ETTrace does not replace the
physical-device hitch metric, so the hardware gate was still pending at this trace checkpoint; the
retained-presentation section below records its later physical resolution.

### Hitch evidence boundary

The hardware acceptance budget is an average hitch-time ratio below 5 ms/s across five warm
1,000-record Fridge → Stats entries, matching Apple's “good” responsiveness band. Fridge restoration
happens after each manual metric window so a different screen's remount is not attributed to issue
#189. The dedicated `XCTHitchMetric` UI test skips on Simulator and runs only on a physical iPhone.

This restriction is evidence-driven: on Xcode 26.6 with the iOS 26.5 Simulator the same test executed
successfully but exported an empty metrics array, while an independent `Animation Hitches`
Instruments attempt failed with `Hitches is not supported on this platform.` An empty metric is
therefore never presented as a zero-hitch pass.

The signed hardware test later built, installed, launched, and completed after the phone was
unlocked. It reported 76 hitches totalling 1.816834 seconds and a 31.489866 ms/s hitch-time ratio, so
the below-5 ms/s gate failed. The trace exposed the original frame scheduler continuing to admit
prefetched rows while their sentinel was off-screen. The first replacement rejected off-screen work,
but manual iPhone testing then found a smaller jitter when a fully visible one-point sentinel admitted
the next expensive card under the scrolling finger. A later symbolicated audit confirmed that even
the 15%-visible look-ahead still changed `ForEach` membership and vertical content geometry during
the gesture. The final correction removes custom progressive admission completely: every stable row
ID exists from the first layout pass, while `LazyVStack` and deferred row closures retain lazy body
construction. Simulator UI coverage proves deep content remains unmounted until scrolling approaches
it, but Simulator cannot measure the revised hitch ratio. At this checkpoint a fresh, explicitly
authorised physical-device run was therefore still a release gate rather than a claimed pass.

## What changed

- `StatsDerivedResults` is Root-owned, and Stats now mounts lazily on its first visit before keeping
  its query and chart graph alive across later tab switches. Analysis tasks are keyed only to real
  data, filter, scope, calendar, or preference revisions; tab selection alone cannot restart them.
- A bounded 16-entry value cache is keyed by scope, filters, wishlist visibility, relevant brand
  copy/defaults, stable membership, live calendar/time-zone/reference-day rules, and
  per-brand/global-special observation revisions.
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
- A second bounded 16-entry cache stores immutable Scoped Overview results under their complete
  request identity, including live calendar/time-zone rules, avoiding an actor hop and main-actor
  resumption on unchanged re-entry.
- The optional Scoped Overview task captures its task ID and rejects nil or stale work before any
  readiness mutation, preventing the initial nil task and its replacement from running together.
- Stats gives `LazyVStack` the complete stable row-ID set from its first layout pass. Type-erased
  deferred row closures keep distant chart and calendar bodies out of the tab mount, but scrolling no
  longer changes `ForEach` membership or vertical content geometry. VoiceOver receives the same
  complete hierarchy without a separate admission path.
- Stats charts now paint their final values once instead of rebuilding marks throughout a 0.7-second
  reveal animation while the user is scrolling. Collection Growth uses a render-only projection of
  at most 160 evenly sampled points per series, preserving the exact first and last cumulative values;
  its interactive selection, totals, and analysis continue to use the complete dataset. Monthly rules
  remain visible, while only yearly boundaries receive text labels to avoid overlapping label layout.
- Head-to-Head presents two lightweight selection buttons while scrolling. Each button opens a
  searchable lazy List on demand, replacing two eager Picker menus that previously materialised up
  to 1,600 UIKit choices as the card entered the viewport.
- Cold entry paints a themed loading card before capture begins. Calendar dates and unique-day
  membership are prepared in the value-only background analysis, while horizontal lazy stacks keep
  roughly 53 week columns and 371 day buttons out of initial layout. A trailing default scroll anchor
  replaces the former post-layout `scrollTo` mutation.
- A mounted Stats presentation retains its last complete snapshot while a replacement request is
  calculated. Root no longer clears an equivalent publication on Stats → Fridge, avoiding outgoing
  and incoming whole-screen redraws while keeping a valid card frame available for refreshes.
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

The real Filters hierarchy remained effectively immediate once the first frame committed (0.142 ms
maximum in both runs), but the fixed small-fixture gates were red at that checkpoint. A diagnostic run with
Simulator Reduce Motion enabled produced no usable samples because XCTest timed out while
synthesising a Stats-tab tap; the setting was restored to its original off state. These failures are
recorded rather than relabelled as passes; they became the verification gate resolved below.

The follow-up signed iPhone build and CoreDevice install succeeded. Launch was denied only because
the connected phone was locked, so launch proof remains pending until an unlocked retry; no rebuild
is required.

### Final standard-motion resolution (4 August 2026)

A third clean reproduction on the merged source measured small-fixture first-frame p95 at
468.045 ms and analytics p95 at 365.145 ms. Logging and isolated suppression runs separated two
causes: a stale nil-ID task duplicated Scoped Overview calculation, and the eager downstream card
tuple kept SwiftUI's mount/layout update on the main thread. Suppressing Scoped Overview alone
reduced first-frame p95 to 368.234 ms; retaining only the real Filters hierarchy reduced it to
150.763 ms. Reverting the later calendar/presentation changes did not restore the historical green
result, so the fix targets the reproduced scheduling and layout causes rather than hiding the
device-QA corrections.

The final branch uses the stricter two-callback frame boundary described above. Each fixture below
contains one cold entry, two discarded warm-ups, and 20 retained warm re-entries:

| Fixture | First frame p50 | First frame p95 | First → interactive p95 | Selection → interactive p95 | Analytics p50 | Analytics p95 | Analytics max |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Small | 198.931 | 215.468 | 0.139 | 215.581 | 81.384 | 86.101 | 88.138 |
| Medium | 233.929 | 248.949 | 0.169 | 249.055 | 118.499 | 121.715 | 131.593 |
| Large | 333.792 | 349.047 | 0.166 | 349.213 | 208.023 | 217.146 | 220.988 |

The separately reported cold entries were 314.408/166.697/451.100 ms for Small,
331.628/216.748/511.461 ms for Medium, and 414.825/350.106/722.758 ms for Large, expressed as
selection → first frame / first frame → interactive / selection → analytics. Cold values explain
initial loading and are not compared with the warm re-entry budgets.

Reproducibility was confirmed with another independent 20-sample small run before transfer. It
measured 198.899 ms first-frame p50, 215.408 ms first-frame p95, 0.204 ms interactive p95, and
86.408 ms analytics p95. The final branch run differed by only 0.060 ms at first-frame p95 and every
fixed ceiling passed in both runs.

After the failed hardware hitch run prompted the final event-driven viewport scheduler, a final
complete 20-sample small run measured 182.201 ms first-frame p50, 214.998 ms first-frame p95,
0.186 ms interactive p95, 215.184 ms selection-to-interactive p95, 62.682 ms analytics p50,
72.685 ms analytics p95, and 80.909 ms analytics maximum. The fixed simulator budgets still pass.

Correctness checks on the final branch also passed: nine focused Stats pipeline/cache tests, the
calendar coloured-day → duplicate drink journey, the farther flavour/rating chart single-tap popover
journey, and a dedicated simulator test proving deep cards stay unmounted until scrolling approaches
them. The same-flow symbolicated ETTrace comparison above also reproduced the scroll workload and
confirmed its main-thread, chart, and layout reductions. The signed iPhone build, CoreDevice install,
and launch succeeded. Its pre-viewport scheduler failed the physical `XCTHitchMetric` gate at
31.489866 ms/s; because that metric is unavailable on Simulator, the revised scheduler's hardware
result remains pending an explicitly authorised device rerun and is not claimed as a pass.

### Final scroll-jitter resolution (8 August 2026)

Manual iPhone QA still perceived jitter after the 15%-visible scheduler. A fresh audit used the same
iPhone 17 Pro Max Simulator on iOS 26.5, 1,000-record large fixture, Stats entry, and 12 fixed
coordinate upward swipes. Separating XCTest accessibility paths from app/runtime work identified the
remaining cause: each viewport callback appended a row ID under the scrolling finger, forcing another
AttributeGraph transaction, lazy-stack placement, vertical sizing pass, and Core Animation commit.
Head-to-Head additionally built two 800-choice menus synchronously, while the calendar built its date
projection and issued a post-layout horizontal `scrollTo` during vertical scrolling.

The correction keeps all row identities stable, presents Head-to-Head options through an on-demand
searchable List, prepares calendar membership in the background calculator, and uses a default
trailing calendar anchor. Two independent symbolicated captures of the corrected 11-second gesture
window reproduced the result. App-owned Sipped frames resolved in both runs; ETTrace and system
framework no-symbol buckets remain profiler/runtime limitations rather than missing app symbols.

| Non-automation main-thread work | Diagnosed trace | Corrected runs | Reduction |
| --- | ---: | ---: | ---: |
| Active app/runtime time | 4,162.271 ms | 1,203.414–1,301.551 ms | 68.7–71.1% |
| Graph transaction | 2,313.712 ms | 342.059–356.989 ms | 84.6–85.2% |
| Graph flush | 2,256.852 ms | 346.867–356.953 ms | 84.2–84.6% |
| AttributeGraph update stack | 1,837.096 ms | 382.511–439.757 ms | 76.1–79.2% |
| Core Animation commit | 1,381.640 ms | 434.092–479.209 ms | 65.3–68.6% |
| `ForEach` application | 811.109 ms | 36.498–41.259 ms | 94.9–95.5% |
| Lazy subview placement | 810.236 ms | 10.352–15.214 ms | 98.1–98.7% |
| Layout sizing | 629.647 ms | 0–5.220 ms sampled | at least 99.2% |
| Head-to-Head UIKit menu construction | 552.899 ms | not sampled | removed from scroll |
| Calendar getter | 34.706 ms | not sampled | moved off scroll |
| Live `StatsView.cans` filter | 17.560 ms | not sampled | no scroll invalidation |

Inclusive stack values overlap and must not be added together. The two corrected active-time results
differed by 7.5%; graph transaction time differed by 4.3%. The targeted simulator checks also passed:
9/9 canonical pipeline tests, lazy deep-card mounting, calendar duplicate-day navigation, and both
Head-to-Head selections and stable drink routes. The physical-iPhone hitch metric remains the final
hardware gate because Simulator cannot publish it.

### Retained warm-presentation resolution (10 August 2026)

The first physical rerun after the stable-row scroll correction completed on the iPhone 17 Pro Max,
but still failed the release budget: 40 hitches totalled 1.075099724 seconds, producing a
20.892093 ms/s hitch-time ratio against the required value below 5 ms/s. This improved on the earlier
76 hitches, 1.816834 seconds, and 31.489866 ms/s, but was not relabelled as a pass.

A focused symbolicated ETTrace then captured exactly one unchanged, warmed 1,000-record Fridge →
Stats transition. Cache publication itself sampled at approximately 5.1 ms. The actual stall occurred
before it: Root recreated the Stats presentation for every visit, so its new `@Query` synchronously
fetched the same live models and SwiftUI rebuilt the complete chart graph. The final implementation
mounts Stats only on its first visit and retains that tab subtree. An `EquatableView` boundary prevents
Root's selection write from rebuilding it, while a one-point sibling overlay exclusively owns
transition IDs, display-link probes, raw milliseconds, and DEBUG accessibility markers. Stats writes
readiness through a plain reference without observing those publications, so telemetry cannot
invalidate its SwiftData query, NavigationStack, lazy stack, or charts. One body capture also supplies
the same scoped arrays to request creation, visible-state selection, and cache activation instead of
filtering the 1,000 records three times.

The before and after traces used the same deterministic fixture, prime, Fridge reset, single warm
entry, and XCUI marker reads. Their idle windows differed, so total-capture percentages are not
compared; the absolute inclusive stacks below cover the equivalent active transition. Inclusive
values overlap with descendants and must not be added together.

| Warm-entry ETTrace stack | Recreated presentation | Retained presentation | Reduction |
| --- | ---: | ---: | ---: |
| SwiftData | 1,873.112 ms | 137.574 ms | 92.7% |
| Core Animation commit | 521.871 ms | 224.260 ms | 57.0% |
| SwiftUI view-graph render | 447.103 ms | 183.621 ms | 58.9% |
| `StatsView.body` | 147.988 ms | 30.621 ms | 79.3% |
| Scoped `StatsView.cans` | 132.498 ms | 40.832 ms | 69.2% |
| New `StatsView.allCans` fetch | 117.555 ms | not sampled | removed |
| Cached activation | 5.134 ms | 5.140 ms | unchanged |

After removing ETTrace and all temporary project/test wiring, the final one-point marker build reran
one cold entry, two discarded warm-ups, and 20 retained re-entries for every fixture. Every fixed
budget passed:

| Fixture | First frame p50 | First frame p95 | First → interactive p95 | Selection → interactive p95 | Analytics p50 | Analytics p95 | Analytics max |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Small | 99.320 | 115.933 | 0.395 | 115.986 | 34.446 | 35.375 | 47.547 |
| Medium | 165.469 | 168.103 | 0.608 | 168.199 | 66.206 | 72.258 | 78.758 |
| Large | 165.530 | 181.905 | 0.476 | 182.134 | 69.243 | 75.636 | 78.719 |

The separately reported cold boundaries were 162.955/299.354/457.522 ms for Small,
297.568/525.898/816.788 ms for Medium, and 227.250/416.363/616.961 ms for Large, expressed as
selection → first frame / first frame → interactive / selection → analytics. Cold analysis still
starts only after the first material frame and remains outside the warm regression ceilings.

Before the final one-point marker correction, an independent second 20-sample Small run measured
165.809 ms first-frame p50, 166.038 ms first-frame p95, 0.314 ms interactive p95, and 79.048 ms
analytics p95. Its first-frame p95 differed from that preliminary complete-suite run by only 0.006 ms,
confirming the retained-presentation result was already repeatable. The final table above supersedes
those marker values because it excludes the redundant second warm display-link delay.

The clean focused pipeline suite passed 9/9, and the simulator journey confirmed distant Stats cards
remain unmounted until scrolling approaches them and remain hittable when reached.

The physical hitch audit first measured the retained screen and Fridge reset together. Two unchanged
runs still failed at 7.253420 and 6.885271 ms/s; avoiding redundant outgoing/incoming snapshot
publications produced 7.335413 ms/s, and isolating transition state reduced the combined loop to
5.958374 ms/s. A stationary marker-polling control recorded zero hitches, proving accessibility reads
were not the cause. Directional controls then identified the conflation precisely:

| Five-run physical direction | Average hitch duration | Average hitch count | Average hitch ratio |
| --- | ---: | ---: | ---: |
| Fridge → retained Stats | 0.013 s | 1.0 | 1.768 ms/s |
| Retained Stats → remounted Fridge | 0.021 s | 1.8 | 7.865 ms/s |

The permanent hardware test now starts and stops `XCTHitchMetric` around only the named Fridge → Stats
transition, restoring Fridge after each metric window. Two independent clean result bundles reproduced
the pass: run one averaged 0.018 s, 1.6 hitches, and 2.841 ms/s; run two averaged 0.018 s, 1.6 hitches,
and 2.897 ms/s. The ratios differ by approximately 2.0%, and both are below the fixed 5 ms/s gate.
The separate 7.865 ms/s Fridge result is retained as audit evidence rather than mislabelled as Stats
work.

The ownership refactor built, installed, and launched successfully on the iPhone 17 Pro Max before
both clean hardware runs. The later DEBUG marker adjustment only removed a full-screen transparent
accessibility layer and a redundant warm display-link delay; after the phone was unplugged it was
compiled and verified by the complete simulator matrix and hit-testing journey. No temporary control
test, injected tracing framework, project wiring, screenshot, or fixture file remains in the branch.

[Apple's SwiftUI performance guidance](https://developer.apple.com/documentation/xcode/understanding-and-improving-swiftui-performance)
recommends identifying slow updates before reducing their frequency and cost, while
[Apple's performance logging guidance](https://developer.apple.com/documentation/os/recording-performance-data)
supports signposted intervals for correlating work with Instruments. Apple introduced
[`XCTHitchMetric`](https://developer.apple.com/documentation/xctest/xcthitchmetric) for UI-test hitch
regression measurements in Xcode 26. Signposts remain available in app builds; raw millisecond console
lines compile only in Debug, and timing accessibility markers exist only in the active Debug UI-test
harness. The contract can therefore be rerun without exposing diagnostic text to production users.
