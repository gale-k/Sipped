# Deferred Share-image Rendering

Year Review and Silly Stats share cards are exported only after the user taps a Share control.
Destination construction stores a small, immutable `ShareImageRequest`; SwiftUI's
`DataRepresentation` asks the export repository for PNG data when the system share sheet needs it.
No `ImageRenderer` work is allowed on the navigation or scrolling path.

## Reproduced baseline

The issue #191 UI probes measured one cold entry, two warm-ups, and ten warm entries on an iPhone
17 Pro Max simulator running iOS 26.5. Before the deferred exporter was introduced:

| Destination | Cold first frame | Warm p50 | Warm p95 | Pre-frame renders |
| --- | ---: | ---: | ---: | ---: |
| Year Review | 316.101 ms | 183.297 ms | 183.461 ms | 1 |
| Silly Stats | 247.014 ms | 166.571 ms | 166.789 ms | 4 |

Year Review eagerly created its 460 by 620 point card at scale 3. Silly Stats made four eager
render calls while evaluating the Awards, Rating vs Silly Average, and scorecard share controls in
the mounted destination hierarchy. A scale-3 460 by 620 RGBA render alone has approximately
10.3 MiB of decoded pixel storage before PNG encoding.

After the fix, the same reproducibility protocol measured:

| Destination | Cold first frame | Warm p50 | Warm p95 | Pre-frame renders |
| --- | ---: | ---: | ---: | ---: |
| Year Review | 249.888 ms | 166.606 ms | 182.763 ms | 0 |
| Silly Stats | 249.227 ms | 149.407 ms | 149.576 ms | 0 |

The cold Silly Stats sample remains layout-bound rather than share-render-bound: the trace proves
that no share rasterisation started before its first material frame.

## Request identity and model lifetime

Export requests contain value-only snapshots. They never retain `Can`, `Tag`, or another SwiftData
model after the view builds the request. Cache identity includes:

- brand scope and complete displayed content, including year and selected drink;
- selected Silly Awards category;
- share-card theme and light/dark appearance;
- Dynamic Type size, locale, point geometry, and render scale.

A change to any dimension creates a different request. This makes reuse deterministic and prevents
an export from observing a deleted model or returning artwork from another scope or appearance.

## Rendering, cancellation, and cache bounds

`ShareImageExportRepository` yields once after the Share tap so the share presentation can start.
SwiftUI rasterisation stays on the main actor because `ImageRenderer` requires it; PNG compression
then runs in a user-initiated detached task through ImageIO. It checks task cancellation before and
after rasterisation and again before encoding. Identical in-flight requests coalesce; a different
request for the same export kind cancels the stale task, and a cancelled result is never cached.

The in-memory LRU retains at most six PNGs and 64 MiB. An individual PNG larger than that limit is
still returned to the share sheet but is not cached. Cache hits avoid both rasterisation and PNG
compression.

Focused iOS tests measured these first-export costs after compression was moved off the main actor:

| Export | Main-actor raster | Total PNG request | Encoded bytes |
| --- | ---: | ---: | ---: |
| Year Review | 9.065 ms | 81.901 ms | 2,908,384 |
| Silly Awards | 39.617 ms | 123.703 ms | 3,003,827 |
| Rating vs Silly Average | 16.310 ms | 83.287 ms | 2,562,445 |
| Silly scorecard | 15.725 ms | 91.275 ms | 2,929,747 |

The chart-heavy Rating vs Silly Average export previously took 557.336 ms when SwiftUI rendering
and `UIImage.pngData()` both ran on the main actor. A repeated request is served from the LRU
without rerendering; the measured cache-hit lookup was 0.005 ms.

## Performance evidence

The `Kai.Sipped` / `ShareImagePerformance` signpost category records:

- destination transition start and first material frame;
- non-cache renders that began before that frame;
- cache hit or miss, render kind, raster duration, total render duration, and encoded byte count;
- superseded, consumer-cancelled, and otherwise cancelled renders.

Debug UI tests read one-point accessibility markers named
`share-destination.<destination>.first-frame` and
`share-destination.<destination>.pre-frame-renders`. Production builds expose no markers.

`ShareImageExportTests` cover request invalidation, cache hits, in-flight coalescing, stale-render
cancellation, LRU count/byte bounds, and scale-3 PNG pixel dimensions. The destination timing tests
are:

```sh
xcodebuild -project Sipped.xcodeproj -scheme SippedUITests \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro Max' \
  -only-testing:SippedUITests/MultiBrandPerformanceUITests/testYearReviewDefersShareRenderingUntilAfterFirstFrame \
  -only-testing:SippedUITests/MultiBrandPerformanceUITests/testSillyStatsDefersShareRenderingUntilAfterFirstFrame \
  test
```

Both tests require zero pre-frame renders. They retain separate first-frame budgets for the Year
Review and Silly Stats destination layouts.
