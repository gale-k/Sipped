# Multi-brand Runtime Refactor

> Historical implementation record: Issue #126 removed all runtime built-in brands. References
> below to Monster or Red Bull describe the pre-#126 tree, not current selectable behaviour.
> The permanent shell now has three root tabs, and active restore accepts only explicitly scoped
> v13 ZIP backups. References below to five-tab journeys or v1–v13 import compatibility describe
> the 18 July 2026 verification checkpoint.

This document records the behaviour-preserving refactor completed after issue #54's release gate.
It changes invalidation, scheduling and image-work boundaries without changing Sipped's screens,
stored data, backup semantics, brand rules or user-visible features.

## Refactor boundaries

### Root and achievements

- `RootView` no longer owns broad live queries for every drink, tag and expedition pack.
- Startup restoration and inbound-route validation fetch only durable route identities when they
  actually need an entity inventory. Always Fridge and Last Brand startup require no store scan.
- A zero-size achievement observer owns the Can/Tag queries and notification transition state, so
  achievement work invalidates that leaf instead of reconstructing the root navigation shell.
- Import rebaseline requests include the data revision in their task identity. An import that does
  not change unlock truth can no longer leave suppression pending for a later genuine unlock.
- Store fetch errors retain the exact queued route and expose the real persistence error. They are
  never converted into a false missing-entity or “Destination unavailable” result.

### Collection and statistics

- The established Monster Collection queries only `monster-energy` records. Red Bull continues to
  use the shared brand collection implementation and no record crosses a brand boundary.
- A stable membership leaf detects Can/Tag insertion and deletion independently from drag-frame and
  animation state. `withObservationTracking` then watches only fields copied into collection search,
  filters and sorting, publishing an integer revision after a relevant mutation.
- Legacy singular occasion and mood fields remain observed until a normal edit writes their plural
  form, preserving compatibility search results.
- Stats relationship signatures use an order-independent identity fold instead of allocating and
  sorting three temporary arrays during cache checks. Calculation semantics are unchanged.

### Images and view identity

- The add/edit form creates one bounded, memory-only photo preview off MainActor and retains it until
  the staged photo changes. Cancelling a form does not write that preview to the persistent cache.
- Thumbnail memory/disk lookup, decoding, resizing, JPEG encoding and disk writes execute on utility
  tasks. A cancelled view task cannot publish obsolete pixels after a photo replacement.
- Fixed silly-rating chips use their unique labels as stable SwiftUI identity instead of generating
  new UUIDs on every detail render.

### Launch progress

- The 30 fps cosmetic progress value lives in an Observation-backed leaf, keeping those updates out
  of the launch host and already-mounted `RootView`.
- Each loading checkpoint still receives a display turn, but the former unconditional 120 ms sleep
  is replaced by a scheduler yield and one 16 ms frame interval.
- Completion catch-up remains bounded and still paints 100% before removing the overlay.

## Deliberate exclusions

Backup/import parsing and expedition matching were not refactored in this change. Both areas have
broad data semantics, and changing them alongside rendering/scheduling work would add avoidable
regression risk. At this historical checkpoint, import/export behaviour, then-supported v1–v13
compatibility and per-brand expedition ownership remained exactly as verified by the 342-test
regression suite and final simulator journeys.

ETTrace was skipped at the user's direction. No missing trace, hitch or memory measurement is
represented as a passing result.

## Verification evidence

Evidence was captured from `issue-25-performance-refactor` on 18 July 2026.

| Gate | Result |
| --- | --- |
| Targeted refactor tests | **Pass:** 28/28 |
| Complete macOS suite | **Pass:** 342/342 |
| Generic iOS Release build | **Pass** |
| iPhone 17 Pro Max Simulator final UI suite | **Pass:** 5/5 |
| Connected iPhone build/install/launch | **Pass:** installed without uninstalling; PID 55220 remained alive beyond loading |
| Release 1,000-record collection overlay/filter | **Pass:** 18.675 ms p95 |
| Release 1,000-record all-brand search | **Pass:** 5.406 ms p95 |
| Release 1,000-record scoped statistics | **Pass:** 4.047 ms p95 |
| Release 1,000-record fridge aggregation | **Pass:** 0.030 ms p95 |
| `git diff --check` and `Info.plist` validation | **Pass** |

Retained result bundles:

- `/private/tmp/SippedIssue25RefactorTargeted2.xcresult`
- `/private/tmp/SippedIssue25RefactorFinalMac2.xcresult`
- `/private/tmp/SippedIssue25RefactorFinalUI.xcresult`
- `/private/tmp/SippedIssue25RefactorReleaseAlgorithms2.xcresult`

## Launch comparison

The comparison uses the same isolated Debug iPhone 17 Pro Max Simulator journey and the same
`sipped.ready` contract as issue #54. It is a directional diagnostic, not a Release launch trace.

| Diagnostic | Issue #54 | Refactored | Change |
| --- | ---: | ---: | ---: |
| Five-sample mean | 3.818 s | 3.035 s | 20.5% faster |
| p50 | 3.822 s | 2.996 s | 21.6% faster |
| p95 (five-sample maximum) | 3.857 s | 3.159 s | 18.1% faster |

Refactored samples: `2.995872`, `2.995772`, `2.978724`, `3.159383` and `3.047295`
seconds. The measured closure still includes process termination after readiness, matching the
existing test contract; the result is not described as pure launch-to-ready time.
