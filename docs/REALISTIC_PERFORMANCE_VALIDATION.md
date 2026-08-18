# Realistic performance validation

Issue [#198](https://github.com/gale-k/Sipped/issues/198) extends the transition harness from its
small route fixture to deterministic collections that exercise real scaling behaviour. It keeps
all generated data local, disposable and independent of a personal or CloudKit store.

## Fixture contract

`SippedRealisticPerformanceFixture` uses seed `0x0198_2026` (`26746918`) and supports exactly 1,
100, 1,000 and 5,000 tracked drinks. Five thousand is the justified upper bound because the
Expedition planner already used that scale, while the app remains practical to exercise repeatedly
on current supported hardware.

Every size has:

- four synthetic brands covering enabled and visible, enabled and hidden, and disabled states;
- 168 Edition, Flavour and Special tags plus 48 context presets;
- stable sync, backup, photo, tag, Expedition item and association identities;
- long drink, brand, tag, note, story and Expedition values;
- Drank, Bought and Wishlist records spread across ten years of history;
- three flavour, two edition and two special relationships per drink;
- 10% realistic large photos, 20% thumbnail photos and 70% no-photo records at 100+ scale;
- one, four or five Expedition Packs, one item per drink and associations for half the drinks.

The fixture is compiled only in Debug or with the explicit
`SIPPED_PERFORMANCE_VALIDATION` condition. Ordinary Release builds contain neither the generator nor
its launch hooks. Each UI run names a unique test session, which redirects SwiftData, preferences
and fixture documents into disposable test storage.

## Measurement boundaries and budgets

App-clock markers remain the source of truth. XCTest tap completion and hierarchy polling are
retained only when labelled as automation observations; they are not transition timings.

Existing accepted budgets from issues #189–#197 were fixed before these results were judged:

| Metric | Statistic | 1/100/1,000 ceiling | 5,000 ceiling |
| --- | ---: | ---: | ---: |
| Warm launch to verified ready | median | 5,000 ms | 5,000 ms |
| Warm launch severe tail | maximum | 7,500 ms | 7,500 ms |
| Stats first material frame | p95 | scale budget, at most 400 ms | 400 ms |
| Stats interactive | p95 | scale budget, at most 400 ms | 400 ms |
| Stats analytics | p95 | scale budget, at most 350 ms | 350 ms |
| Collection first material frame | p95 | 300 ms at 1,000 | 850 ms |
| Collection interactive | p95 | 750 ms at 1,000 | 1,400 ms |
| Collection results | p95 | 700 ms at 1,000 | 1,800 ms |
| Can Detail core / photo / secondary / decoration | individual | 900 / 2,000 / 2,000 / 1,800 ms | same |
| Warm decoded-memory photo readiness | p95 / maximum | 1,500 / 2,000 ms | same |

New backup phase baselines were collected before their approximately three-times shared-host
ceilings were added: 2,500 ms snapshot, 4,000 ms ZIP creation, 15,000 ms analysis and 25,000 ms
atomic commit at 5,000 records.

## Results from 12–13 August 2026

The local audit used an iPhone 17 Pro Max Simulator and iPhone 17e Simulator on iOS 26.5, and an
Apple-silicon Mac on macOS 26.5.2. It began from `main` commit `ba5b66c`; measurements were produced
from the issue working tree and therefore deliberately report `working-tree` in retained JSON.
Release and Debug results are never combined.

### Debug simulator scale baseline

Five retained warm samples followed one unretained warm-up. Values are milliseconds; transition
columns are p95 (the five-sample maximum).

| Drinks | Launch median | Stats interactive | Stats analytics | Collection interactive | Collection results |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 1,654 | 101 | 36 | 133 | 118 |
| 100 | 1,618 | 116 | 37 | 183 | 173 |
| 1,000 | 2,750 | 116 | 40 | 350 | 307 |
| 5,000, before launch fix | 7,809 | 133 | 54 | 1,116 | 947 |

The 5,000-record launch failed its pre-agreed 5,000 ms median budget. A symbolicated Release
ETTrace measured 5.858 seconds of active work and attributed 2.847 seconds (48.6%) to
`AchievementNotificationObserver.body`, including 1.623 seconds in achievement snapshot creation.
Both notification categories were disabled, so that complete scan had no user-visible purpose.

The observer now remains dormant when both independently configurable categories are disabled. It
rebaselines once before resuming so achievements earned while dormant cannot replay as new
notifications. The existing verification, Cloud adoption and legacy-brand safety work remains
unchanged.

### Optimised Release simulator

The final 5,000-record iPhone 17 Pro Max run used the corrected ten-year history and passed every
explicit gate:

- launch median 3,850 ms, p95/maximum 4,032 ms, range 261 ms, MAD 64 ms and CV 0.0245;
- warm Stats first/interactive p95 116 ms and analytics p95 50 ms;
- warm Collection first p95 417 ms, interactive p95 766 ms and results p95 737 ms.

Compared with the first optimised Release baseline of 6,748 ms, the final median improved 43.0%.
An earlier post-fix sample set reached 3,725 ms, a 44.8% improvement. The compact iPhone 17e
1,000-record Release result also passed: launch median 1,840 ms (15 ms range), Stats interactive p95
83 ms, and Collection interactive/results p95 267/246 ms.

The process-cold derived-cache entry is recorded separately rather than mixed into the five warm
samples. At 5,000 records, Stats reached first frame in 649 ms, interactive content in 1,548 ms and
analytics in 1,531 ms. Collection reached first frame in 713 ms, interactive content in 1,527 ms
and final results in 1,398 ms.

At 5,000 records, Settings navigation remained bounded:

- Missing Data first/interactive p95 50/50 ms and back p95 867 ms;
- Tags first/interactive p95 50/50 ms and back p95 855 ms.

The duplicate-record Stats journeys also passed after the calendar heatmap moved from one popover
presenter per lazy cell to one stable card presenter. This preserves the exact tapped persistent
record while preventing lazy-cell recycling from dropping the presentation on both compact and
large iPhones.

### Detail photos, cancellation and memory

The settled Collection-to-detail Release transition measured 442 ms core metadata, 412 ms
thumbnail, 748 ms secondary content and 1,559 ms real final-star animation completion. Twenty
alternating routes then verified exact persistent identity, rejected stale titles and required a
decoded-memory photo source on every destination. Memory-ready was 155 ms p95 and 237 ms maximum.

Two memgraphs were captured from the same Release simulator process, before and after those 20
routes. Both reported exactly 54 CoreFoundation `CFString` leaks totalling 1,728 bytes, with no
app-owned leaked type. Physical footprint fell from 84.3 MB to 78.7 MB; peak footprint remained
270.8 MB. Memgraph file size is intentionally not used as the leak verdict.

### Backup and Expedition

Seven realistic fixture tests independently proved exact counts, stable identities, relationship
roles, photo proportions, portable determinism, a non-future ten-year history and production Stats
totals at all four scales.
Generated v13, v14, v15 and v16 archives restored the complete 100-record graph. The current v16
5,000-record graph restored exactly 5,000 drinks, 168 tags, five packs, 5,000 items and 2,500
associations:

| Phase | Time |
| --- | ---: |
| Responsive model snapshot | 1,384 ms |
| ZIP creation (16.75 MB) | 2,206 ms |
| Analysis and validation | 10,251 ms |
| One atomic restore commit | 17,033 ms |

The complete existing backup/Expedition contract suite passed 32/32. Representative measurements
were backup analysis 67 ms and commit 254 ms at 1,000 records, and Expedition file/paste analysis
65/63 ms at 5,000 items with 0.007 ms maximum MainActor delivery latency. Indexed planning for
5,000 items against 10,000 cans remained linear at 133 ms and 10,000 candidate lookups.

### Accessibility configurations

The iPhone 17e Release build passed with Accessibility XXXL text: Stats first/interactive 66 ms,
analytics 26 ms, and Collection first/interactive/results 150/250/233 ms. A separate run enabled
the simulator's actual system Reduce Motion setting; an in-app SwiftUI marker verified the setting
was active before reporting Stats 64 ms and Collection 151/266/242 ms. The simulator preference was
restored afterwards.

## Reproduction and retained artefacts

The source of each machine-readable artefact is linked below:

- fixture, Stats and archive parity: `RealisticPerformanceFixtureTests`;
- launch/Stats/Collection/Settings/accessibility distributions:
  `MultiBrandPerformanceUITests`;
- repeated detail/photo cancellation and memory-source proof:
  `CanDetailPhotoNavigationUITests`;
- responsiveness, rollback and atomicity: `BackupRestoreResponsivenessTests` and
  `ExpeditionImportResponsivenessTests`;
- manually dispatched hosted validation and uploaded JSON summaries:
  `.github/workflows/transition-performance.yml` and
  `scripts/export_transition_performance_artifacts.sh`.

The hosted job runs only after an explicit manual dispatch; pull requests do not start it. It runs
all realistic unit/import contracts and the 1,000-record transition distribution. Five thousand
remains the local/device upper-bound audit so shared-host contention does not redefine accepted
transition budgets.

An optimised simulator command is:

```sh
xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Release \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro Max,OS=26.5' \
  -derivedDataPath /private/tmp/SippedRealisticRelease \
  OTHER_SWIFT_FLAGS='$(inherited) -DSIPPED_PERFORMANCE_VALIDATION' \
  SWIFT_OPTIMIZATION_LEVEL=-O SWIFT_COMPILATION_MODE=wholemodule \
  test -only-testing:SippedUITests/MultiBrandPerformanceUITests/testRealisticUpperBoundTransitionAndLaunchBaseline
```

Use the exporter script on the resulting xcresult to retain its JSON, manifest and test summary.
Delete all temporary fixture stores, DerivedData, traces and result bundles after recording the
report.

## Explicit exclusions

No test reads a personal collection or private CloudKit database. Production schema promotion,
cross-device cloud reconciliation and destructive restoration of personal data are not safe
performance simulations and remain deferred to their dedicated release gates. Simulator hitch
metrics are also not reported: Xcode 26.6 exports none for the iOS 26.5 Simulator, so Collection and
Stats `XCTHitchMetric` evidence is physical-device-only.

At the time this document was first written, CoreDevice listed Kai's iPhone as `unavailable`.
Signed Release build, install, launch and physical hitch proof therefore remained pending and were
not inferred from simulator success.
