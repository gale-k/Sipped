# Multi-brand Performance Evidence

This document records the bounded performance gate executed for issue #54 on 18 July 2026. It
separates measured Release results from checks that were not instrumented; an unavailable value is
never presented as a passing measurement.

## Baseline disposition

No checked-in pre-fridge Release trace exists, so the planned sustained Monster-only comparison
against issue #39 cannot be reconstructed honestly. ETTrace capture was explicitly skipped at the
user's direction during the final gate. The release therefore uses:

- an isolated Debug time-to-verified-ready diagnostic on the iPhone 17 Pro Max Simulator;
- four deterministic 1,000-record algorithms measured in a Release app-hosted test build; and
- the functional simulator and code-audit evidence listed below.

This is a **pass with documented measurement limitations** for issue #54. It does not claim that an
unmeasured 15% historical-regression, scroll-hitch or steady-state-memory threshold passed. The
requested post-epic behaviour-preserving performance refactor owns the concrete broad photo-faulting,
main-actor archive work and image-decoding findings identified by the code audit.

## Environments

| Evidence | Result |
| --- | --- |
| Source | Final `issue-54-multi-brand-verification` tree, parent `a12edc6d1bea6353259e432d691cd57d46cd6d8e` |
| Toolchain | Xcode 26.5 (17F42), Swift 6.3.2 |
| Launch environment | iPhone 17 Pro Max Simulator, iOS 26.5, Debug, isolated and pre-warmed V2 store |
| Algorithm environment | Apple Silicon Mac, macOS 26.5.1 (25F80), Release with temporary `ENABLE_TESTABILITY=YES` |
| Fixtures | UI session `performance-warm-launch`; deterministic 1,000-record, two-brand unit fixtures |
| Sampling | Five launch measurements; twenty samples per algorithm; p95 uses the suite's deterministic percentile helper |

Enabling testability changed only the temporary Release module's import visibility so the hosted
test bundle could call production algorithms. It did not alter the shipped project setting or turn
the measurement into a Debug build.

## Measured results

| Scenario | Population | p50 | p95 | Gate/result |
| --- | --- | ---: | ---: | --- |
| Warm launch to verified store and mounted UI | Reused isolated V2 store | 3.822 s | 3.857 s | Debug diagnostic; not a Release-regression substitute |
| Collection overlay and filter | 1,000 records, two brands | Not retained | 32.617 ms | Pass, below 250 ms interaction ceiling |
| Post-debounce indexed search | 1,000 records, two brands | Not retained | 10.284 ms | Pass, below 250 ms p95 |
| Scoped statistics calculation | 1,000 records, two brands | Not retained | 7.356 ms | Pass, below 250 ms p95 |
| Fridge summary aggregation | 1,000 records, two brands | Not retained | 0.045 ms | Pass, below 100 ms hitch ceiling |

The launch samples were `3.857401565`, `3.812991636`, `3.822167108`, `3.838634553` and
`3.758323958` seconds (3.818-second mean). A pre-measurement launch creates and verifies the named
fixture, then each
clock sample terminates and relaunches the process and waits for `sipped.ready`. That signal appears
only after migration verification, RootView mounting and loading-overlay removal. The Debug metric
is deliberately not described as a fresh install, first-migration or Release launch result.

Retained local result bundles:

- `/private/tmp/SippedIssue54FinalFullUIB.xcresult` — isolated Debug warm time-to-ready metric
  plus four strengthened UI journeys, 5/5 passed;
- `/private/tmp/SippedIssue54ReleaseAlgorithmTestsTestable.xcresult` — four Release algorithm tests,
  4/4 passed.

## Uninstrumented checks and disposition

| Check | Disposition |
| --- | --- |
| Historical cold/warm launch regression | Not measurable because no pre-fridge Release artefact exists; no percentage is invented |
| Fridge and Collection scroll hitches | Functional journeys passed; per-frame hitch timing not instrumented after ETTrace was skipped |
| End-to-end brand-switch latency | Switching journey passed; p95 signpost timing not instrumented |
| Theme-switch recomputation | Theme architecture limits observation to semantic projections; no runtime signpost sample retained |
| Complete-backup import-preview latency | Production parser UI journey passed; end-to-end timing not instrumented |
| Memory after 20 switches | No comparable memgraph sample retained; threshold is not claimed as passed |
| Large-image decoding thread | Code audit found remaining full-image/main-actor paths; assigned to the post-epic refactor |
| Search-index lifecycle | Cancellable, versioned per-brand implementation and tests passed; no separate memory trace retained |

## Decision

The four measured Release algorithms are comfortably below their fixed interaction ceilings, the
isolated Debug launch-to-ready diagnostic completed consistently, and no measured threshold failed.
Issue #54 therefore passes the user-approved performance gate with the limitations above. ETTrace,
per-frame hitch traces and
memgraph evidence are excluded rather than represented as successes.

The consolidated release decision is recorded in
[Multi-brand Verification](MULTI_BRAND_VERIFICATION.md).

## Post-verification refactor

The subsequent behaviour-preserving refactor is complete and documented in
[Multi-brand Runtime Refactor](MULTI_BRAND_RUNTIME_REFACTOR.md). Using the same five-sample isolated
Debug simulator contract, mean time fell from 3.818 seconds to 3.035 seconds. The refactor also
passed 342/342 macOS tests, all five final simulator journeys, the generic iOS Release build and the
four Release 1,000-record gates. ETTrace remains explicitly excluded.
