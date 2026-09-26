# Collection transition performance

Issue [#190](https://github.com/gale-k/Sipped/issues/190) defines the performance contract for
opening a brand from Fridge into Collection. This document records the reproducible fixture,
instrumentation, failure mechanism, implemented boundary, and regression gates.

## Contract

The measured transition starts when the Fridge brand button handles the selection and ends on the
first display-linked frame containing the calculated Collection result. Three durations are kept
separate:

- **First material frame**: selection to the committed Collection loading frame.
- **Results published**: selection to publication of the immutable overlay, filters, search result,
  and exact live-record route order.
- **Interactive frame**: selection to the first committed frame after those results are available.

The fixed warm-reentry p95 budgets are:

| Fixture | First frame | Results | Interactive |
| --- | ---: | ---: | ---: |
| 1 record | 225 ms | 300 ms | 325 ms |
| 100 records | 250 ms | 400 ms | 425 ms |
| 1,000 records | 300 ms | 700 ms | 750 ms |
| 1,000 photo-heavy records | 300 ms | 700 ms | 750 ms |

Each automated result contains one recorded cold entry, two warm-ups, and 20 warm reentries. The
test attaches every raw sample as JSON and calculates p95 with the shared percentile helper. This
distinguishes startup/setup cost from the unchanged reentry path required by the issue.

## Reproduction and confirmed failures

The deterministic UI fixtures are `collection-performance-1`, `collection-performance-100`,
`collection-performance-1000`, and `collection-performance-photo-heavy`. Every fixture uses the
same Aurora brand, stable identities, real status/tag relationships, and deterministic record
ordering. The photo-heavy fixture assigns a 1,440 x 2,560 external-storage image to all 1,000 rows.

The original entry implementation synchronously built value snapshots from every scoped `Can`,
including `can.photoData != nil`, while the pushed destination also installed its own broad
SwiftData queries. Controlled intermediate builds reproduced two first-frame failures:

| Reproduced implementation | First-frame p95 | Results p95 | Interactive p95 | Why it failed |
| --- | ---: | ---: | ---: | --- |
| 1,000 records with destination-owned duplicate queries | 319.822 ms | 452.634 ms | 499.694 ms | Destination construction repeated record, pack, and association query work before its first frame. |
| Photo-heavy with Collection-wide photo membership on entry | 365.892 ms | 502.226 ms | 549.530 ms | Establishing photo state during entry made photo-heavy storage work part of the transition. |

These were not one-off observations: both failed the same 20-sample p95 gate later used by the
passing implementation. Removing the duplicate destination record query reduced the 1,000-record
first-frame p95 by 31.8 percent. Removing entry-path photo membership work made the photo-heavy and
ordinary 1,000-record first frames effectively equal.

## Implemented boundary

Fridge now owns the already-live record, pack, and association arrays passed to Collection. It also
owns `BrandCollectionDerivedRecords`, so immutable record snapshots and their one-record observers
survive destination destruction. The boundary has these properties:

- Collection commits a material loading frame before catalogue loading or relationship snapshot
  construction starts.
- Snapshot capture runs in bounded batches of 40 and yields between batches.
- Default entry observes `photoRevision` but never reads or copies `photoData` for snapshotting.
- The Missing Data filter is the only result path that needs photo presence. After the first frame,
  a SwiftData predicate fetch resolves the IDs whose photo is non-null; image bytes do not become a
  snapshot field.
- A later model mutation rebuilds only that record's snapshot. Brand-scoped revision tokens avoid
  invalidating an unrelated brand component.
- The actor retains at most 24 complete result variants, while its component cache retains only the
  newest revision per brand. Unchanged reentry returns the cached complete result.
- The live record index still resolves exact `PersistentIdentifier` values, preserving duplicate
  rows, filtered previous/next order, catalogue routes, and scoped counts.

SwiftData stores the photo property with `@Attribute(.externalStorage)`, the platform facility for
large values that can be stored separately from their record. The implementation deliberately
keeps that value out of the entry snapshot path. See Apple's
[SwiftData attribute options](https://developer.apple.com/documentation/swiftdata/schema/attribute/option).

## Final simulator measurements

The following results were captured on the iPhone 17 Pro Max simulator running iOS 26.5 on
2026-08-10. Each p95 is from the final 20 warm samples described above.

| Fixture | Cold first / results / interactive | Warm first p95 | Warm results p95 | Warm interactive p95 | Result |
| --- | ---: | ---: | ---: | ---: | --- |
| 1 record | 311.245 / 398.735 / 462.176 ms | 136.462 ms | 165.347 ms | 182.928 ms | Pass |
| 100 records | 276.790 / 450.984 / 511.065 ms | 152.232 ms | 236.263 ms | 266.179 ms | Pass |
| 1,000 records | 376.986 / 776.599 / 867.922 ms | 218.045 ms | 346.566 ms | 366.567 ms | Pass |
| 1,000 photo-heavy records | 362.318 / 785.474 / 871.524 ms | 219.842 ms | 347.472 ms | 382.686 ms | Pass |

Here, cold interactive is `cold first + first-frame-to-interactive`; the runtime reports those two
segments separately. Cold setup is retained as diagnostic evidence but is not compared with the
warm-reentry budget.

The ordinary and photo-heavy 1,000-row first-frame p95 values differ by only 1.797 ms. That
controlled comparison is the regression proof that Collection entry is no longer proportional to
off-screen full-resolution photo storage.

## Instrumentation

The `Kai.Sipped` / `CollectionPerformance` signpost category exposes:

- `Collection transition`
- `Collection first material frame`
- `Collection results published`
- `Collection interactive frame`
- `Collection snapshot construction`
- `Collection catalogue load`
- `Collection results calculation`

Debug builds also print exact `SIPPED_COLLECTION_TIMING` and `SIPPED_COLLECTION_WORK` lines. UI-test
builds expose one-point accessibility markers for first frame, results, and interactive frame; the
markers are isolated from the Collection grid and never accept input. Apple's
[SwiftUI performance workflow](https://developer.apple.com/documentation/Xcode/understanding-and-improving-swiftui-performance)
and [`OSSignposter`](https://developer.apple.com/documentation/os/ossignposter) document the system
profiling surfaces used by this instrumentation.

Run one timing gate after building `SippedUITests` for the simulator:

```sh
xcodebuild -project Sipped.xcodeproj -scheme SippedUITests \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath /private/tmp/SippedIssue190UITests test-without-building \
  -only-testing:SippedUITests/MultiBrandPerformanceUITests/testPhotoHeavyCollectionTransitionTiming
```

The physical-device-only `testPhotoHeavyCollectionTransitionHitches` uses `XCTHitchMetric` for five
warm photo-heavy entries. It explicitly skips on Simulator because the current simulator runtime
does not export this metric; a skipped metric must not be reported as a zero-hitch pass.

The physical iPhone 17 Pro Max run on 2026-08-10 passed and recorded:

| Metric | Average | Five measured values |
| --- | ---: | --- |
| Hitch count | 1.4 | 1, 1, 1, 2, 2 |
| Total hitch duration | 13.334 ms | 8.334, 8.334, 8.334, 25.002, 16.668 ms |
| Hitch-time ratio | 1.619 ms/s | 0.729, 0.733, 0.728, 3.688, 2.218 ms/s |

This device run measured only the Collection push. Returning to Fridge happened after
`stopMeasuring()`, preventing the separate reset transition from contaminating the result.

## Thumbnail correctness and memory bound

Only lazy, visible Collection cards access their live record's `photoData`. Existing thumbnail
loading remains keyed by persistent model identity, photo revision, a digest, and presentation
variant. Reuse cannot show a different record's image. `.task(id:)` cancels obsolete view loads,
and both lookup/generation workers propagate cancellation before publishing or storing pixels.

The decoded-image `NSCache` is bounded to 64 entries and 64 MiB. Photo mutation invalidates keys for
that model, and the task clears the previous image before requesting the next key. The focused
`ThumbnailCacheTests` preserve the memory limit, invalidation, variant, and revision contracts.

## Correctness gates

`BrandCollectionTests` cover overlay reconciliation, filters (including resolved/unknown photo
presence), search, sorting, duplicates, catalogue-only rows, scope isolation, component reuse, and
complete-result cache hits. `ThumbnailCacheTests` cover image identity and cache bounds. The UI
timing fixtures exercise the production Fridge route and the same Collection card/result pipeline,
not a benchmark-only view.

## Bounded launch photo preparation

Collection results remain prepared for all enabled brands. Photo warming is separate: at most 12
candidate records from the restored collection (or the first visible Fridge brand) delay readiness.
After the opaque loading cover is removed, a structured root-owned task warms the remaining queue
sequentially. The complete plan contains at most 36 unique records across scopes, leaving space in
the shared 64-entry cache. Image payloads are read only when each request starts. Record edits discard
pending work, and replacing the root cancels its task. Unwarmed photos retain ordinary visible-card
loading; a brand's position in the preferences no longer determines restored-scope photo priority.
