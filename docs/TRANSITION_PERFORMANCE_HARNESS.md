# Transition performance regression harness

Issue [#197](https://github.com/gale-k/Sipped/issues/197) defines Sipped's permanent transition
regression contract. The harness reports what the app rendered and when it became useful; it never
uses `XCUIElement.tap()` completion or XCTest's idle wait as application time.

## Timing boundaries

Every run starts from an app-owned monotonic timestamp immediately before the route, tab, sheet or
viewer state changes. Durations are concurrent milestones from that same zero and must not be
added together:

| Field | Exact boundary |
| --- | --- |
| `actionDispatch` | The source action's state-dispatch point. This is always measured as 0 ms. |
| `firstMaterialFrame` | The second display-link callback after the destination's material probe enters a window. This proves a committed frame rather than SwiftUI tree construction. |
| `materialMotionEnd` | UIKit's active transition-coordinator completion for pushes, pops, sheets and the photo viewer. Root-tab changes have no system presentation coordinator, so their first material frame is explicitly the motion boundary. |
| `interactiveReady` | The screen-specific semantic point at which the destination's primary controls/content are usable. |
| `asyncContentComplete` | Completion of required secondary work such as Stats analytics, Collection results, Can Detail secondary content plus thumbnail, or the full-resolution viewer image. |
| `decorativeAnimationComplete` | Completion of programmed non-essential motion. For the rated Can Detail fixture, SwiftUI reports removal of the final staggered star spring rather than an estimated timer. |

Phases that do not exist for a scenario encode `{ "status": "not_applicable", "milliseconds":
null }`; a required phase that never arrives prevents the report from completing and fails the UI
test. No missing phase is converted to zero.

XCTest waits for each completed report through a compact monotonically increasing accessibility
token, then reads the full JSON once. A missing transport publication invalidates the whole partial
round: the harness recreates the fixture in a fresh app process, records the rejected attempt in
the suite summary and fails closed after two rejected rounds.

While a run is active, one `CADisplayLink` records the actual target duration, callback timestamp,
callback delay and whether system material motion is active. The analyser derives median, p95 and
maximum frame intervals, long-frame count, estimated missed refresh opportunities, material-motion
frame count and observed material-motion duration from that device's cadence. Simulator cadence is
a reproducible main-run-loop regression signal, not a claim about physical compositor hitches.
Existing physical-only `XCTHitchMetric` Collection and Stats tests remain the device proof.

## Covered scenarios

The focused journey uses the deterministic `photo-navigation` fixture and covers:

- root tabs: Fridge to Stats, Stats to Settings, and Settings to Fridge;
- Fridge to Collection push and Collection to Fridge pop;
- Collection to Can Detail push and Can Detail to Collection pop;
- Timeline sheet presentation and dismissal;
- photo-viewer presentation and dismissal; and
- warm launch through removal of the blocking launch overlay.

Stats, Collection and Can Detail reuse their existing semantic readiness seams. Small isolated
destination probes add only frame and transition-coordinator boundaries, and the recorder is a
complete no-op unless both `SIPPED_UI_TESTING=1` and
`SIPPED_TEST_TRANSITION_PERFORMANCE=1` are present. This keeps ordinary accessibility, screenshot
and user-journey tests free of display-link work or timing accessibility nodes.

## Reproducible configuration

CI runs serially on GitHub's `macos-26` image with an iPhone 17 Pro Max iOS 26.5 simulator. The
workflow records the exact Xcode, macOS, simulator, fixture, build configuration and Git commit in
the job output and each run's JSON environment. CI inserts its sample count, hosted-runner mode,
configuration and exact SHA into Xcode's generated `.xctestrun` environment before
`test-without-building`; this guarantees every scenario discards two warm-ups and retains 20
samples even though Xcode does not forward arbitrary shell variables into XCTest. A local focused
run retains five. Warm launch uses five explicit iterations after priming the same test store once,
and CI runs it in a separate fresh XCTest invocation before the longer representative journey so
accumulated runner state cannot inflate the launch population.

Each warm iteration injects the UI-test process's monotonic uptime immediately before
`XCUIApplication.launch`. The app records elapsed time at the instant it publishes `sipped.ready`;
simulator processes share that clock, so the gated value includes launch dispatch, process/pre-main
work, store opening and interface preparation, but excludes the later delay before Accessibility
and XCTest happen to observe readiness. That automation-observed duration is retained as a separate
diagnostic distribution and is never substituted for app launch time.

The issue #197 acceptance run on 11 August 2026 used Debug, the `photo-navigation` fixture, an
iPhone 17 Pro Max simulator on iOS 26.5 (23F77), two discarded warm-ups and five retained samples.
These are app-clock medians in milliseconds; `—` means the phase is explicitly not applicable.
The attached JSON also records each minimum, p95, maximum, range, median absolute deviation and
coefficient of variation rather than reducing the evidence to this baseline table.

| Scenario | First frame | Motion end | Interactive | Async | Decoration | Median run max frame gap | Median missed refreshes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Stats tab | 99.3 | 99.3 | 99.3 | 34.2 | — | 61.8 | 3 |
| Settings tab | 116.1 | 116.1 | 116.1 | — | — | 75.9 | 4 |
| Fridge tab | 49.2 | 49.2 | 49.2 | — | — | 17.9 | 0 |
| Collection push | 82.8 | 534.6 | 116.5 | 93.0 | — | 17.6 | 0 |
| Collection pop | 60.2 | 535.5 | 60.2 | — | — | 19.4 | 0 |
| Can Detail push | 101.3 | 570.6 | 101.3 | 115.7 | 868.0 | 38.4 | 2 |
| Can Detail pop | 60.2 | 534.3 | 60.2 | — | — | 16.7 | 0 |
| Photo viewer present | 49.5 | 925.8 | 49.5 | 7.7 | — | 16.7 | 0 |
| Photo viewer dismiss | 49.8 | 846.1 | 49.8 | — | — | 16.7 | 0 |
| Timeline present | 150.1 | 623.2 | 150.1 | — | — | 19.4 | 0 |
| Timeline dismiss | 101.4 | 588.9 | 101.4 | — | — | 20.9 | 0 |

The separate `photo-navigation` warm-launch acceptance sample on 12 August 2026 measured
1.521–1.605 seconds across five retained iterations, with a 1.555-second median, 28.699 ms median
absolute deviation and 2.060% coefficient of variation. XCTest observed the same ready markers at
2.989–3.033 seconds, with a 2.993-second median; that diagnostic gap is deliberately excluded from
the launch metric because the app had already published readiness. One explicit priming launch is
excluded from those retained values. Its distribution gate requires a median at or below five
seconds and permits at most 20% severe tail runs above 1.5 times that budget. XCTest launch and
process launch and pre-main setup are part of that clock boundary (monotonic dispatch immediately
before `XCUIApplication.launch` to in-app publication of `sipped.ready`); post-readiness XCTest
polling is not. App-owned transition values above deliberately use different source actions, so the
two datasets must not be compared as if they shared a boundary.

Run the analyser unit tests locally:

```sh
xcodebuild -project Sipped.xcodeproj -scheme Sipped \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro Max,OS=26.5' \
  -derivedDataPath /private/tmp/SippedTransitionUnit \
  test -only-testing:SippedTests/TransitionPerformanceHarnessTests
```

Run the warm-launch and representative journeys in separate invocations with five retained samples:

```sh
xcodebuild -project Sipped.xcodeproj -scheme SippedUITests \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro Max,OS=26.5' \
  -derivedDataPath /private/tmp/SippedTransitionUI \
  -resultBundlePath /private/tmp/SippedTransitionUI.xcresult \
  -parallel-testing-enabled NO test \
  -only-testing:SippedUITests/TransitionPerformanceHarnessUITests/testWarmLaunchMetricsUseFiveExplicitIterations

xcodebuild -project Sipped.xcodeproj -scheme SippedUITests \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro Max,OS=26.5' \
  -derivedDataPath /private/tmp/SippedTransitionUI \
  -resultBundlePath /private/tmp/SippedTransitionRepresentative.xcresult \
  -parallel-testing-enabled NO test \
  -only-testing:SippedUITests/TransitionPerformanceHarnessUITests/testRepresentativeFrameBasedTransitions
```

Export its raw samples and summary without writing generated files into the repository:

```sh
scripts/export_transition_performance_artifacts.sh \
  /private/tmp/SippedTransitionUI.xcresult \
  /private/tmp/SippedTransitionEvidence/warm-launch

scripts/export_transition_performance_artifacts.sh \
  /private/tmp/SippedTransitionRepresentative.xcresult \
  /private/tmp/SippedTransitionEvidence/representative-transitions
```

## Distribution and gate contract

Each scenario attaches all retained run reports plus one suite summary. A report includes schema
version, UUID, scenario, environment, every phase, every frame callback and derived frame analysis.
The summary includes sample count, discarded warm-up count, configured budgets, minimum, median,
p95, maximum, range, median absolute deviation and coefficient of variation.

Gates use a fixed median limit plus a severe-tail limit at 1.5 times that budget. One noisy retained
sample remains visible in raw, maximum and p95 evidence but cannot fail an otherwise stable
distribution. A median beyond the normal budget, or more than 20 percent of samples beyond the
severe-tail limit, fails. This keeps hosted-runner scheduling jitter observable without allowing
repeated stalls to pass. System-motion scenarios additionally fail when no material-motion
display-link frames were observed.

| Scenario | First frame | Motion end | Interactive | Async | Decoration | Median of run max frame gap |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Stats tab | 750 ms | 750 ms | 900 ms | 1,500 ms | n/a | 180 ms local / 500 ms hosted |
| Collection push | 850 ms | 1,100 ms | 1,400 ms | 1,800 ms | n/a | 180 ms local / 500 ms hosted |
| Can Detail push | 900 ms | 1,200 ms | 1,000 ms | 2,000 ms | 1,800 ms | 180 ms local / 500 ms hosted |
| Timeline sheet present | 1,100 ms | 1,400 ms | 1,250 ms | n/a | n/a | 180 ms local / 500 ms hosted |
| Photo viewer present | 650 ms | 1,000 ms | 750 ms | 1,500 ms | n/a | 180 ms local / 500 ms hosted |
| Other covered transitions | 750 ms | 1,100 ms | 900 ms | n/a | n/a | 180 ms local / 500 ms hosted |

Warm launch retains its 5,000 ms local ceiling and uses a documented 6,500 ms ceiling on the
shared GitHub runner. The hosted cadence/launch allowances reflect its first clean population,
while the same 20 percent severe-tail rule still rejects repeated 1.5-times-budget stalls rather
than one noisy sample. The app-owned phase budgets remain identical on local and hosted simulators.

`TransitionPerformanceHarnessTests` proves the production analyser counts missed refresh
opportunities from observed cadence, retains one noisy sample, rejects a population-wide readiness
delay, rejects prolonged visible motion even when readiness is unchanged, and fails closed when
readiness or system-motion evidence is missing. These synthetic regressions prevent a readiness-only
test from accepting a newly prolonged animation, or a visually smooth transition from hiding
delayed usable content.

## Artefact lifecycle

Derived Data, result bundles, raw JSON and any recordings belong under `/private/tmp` for local work
and `$RUNNER_TEMP` in CI. CI uploads the JSON-only attachment manifest, raw per-scenario JSON,
distribution summary and XCTest summary for 14 days. Failure videos and multi-gigabyte result
bundles remain ephemeral because the exported evidence contains every frame/phase sample needed for
comparison. `.gitignore` also rejects `DerivedData`, `xcresult`, Instruments trace and MP4 output as
a final repository-safety boundary.
