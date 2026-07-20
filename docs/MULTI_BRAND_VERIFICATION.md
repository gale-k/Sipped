# Multi-brand Verification

> Historical release evidence: this report describes the 18 July 2026 issue #54 release candidate.
> Issue #126 later removed runtime built-in brands, Red Bull onboarding, and its bundled expedition;
> current acceptance evidence lives in [Issue #126 iPhone QA Remediation](ISSUE_126_QA_REMEDIATION.md).

This is the release evidence report for issue #54 and the integration-to-`main` gate for the
multi-brand overhaul. Results were recorded on 18 July 2026. Unavailable or uninstrumented checks
are described explicitly and are never represented as passes.

## Release identity

| Evidence | Result |
| --- | --- |
| Integration branch | `issue-25-multi-brand-overhaul` |
| Verified source | Final `issue-54-multi-brand-verification` tree, parent `a12edc6d1bea6353259e432d691cd57d46cd6d8e`; the child PR squash commit is the immutable source after merge |
| Verification date | 18 July 2026 |
| Toolchain | Xcode 26.5 (17F42), Swift 6.3.2, macOS 26.5.1 (25F80) |
| Release decision | **Pass with documented performance/manual-QA limitations** |

Embedding the child commit's own SHA in its contents would be self-referential. The eventual GitHub
PR and squash commit are therefore the authoritative immutable identity for this exact report.

## Automated regression gates

| Gate | Result | Evidence |
| --- | --- | --- |
| Complete macOS app-hosted suite | **Pass:** 337 executed, 0 failed, 0 skipped | `/private/tmp/SippedIssue54FinalMacTests337B.xcresult` |
| Migration and V1 safety tests | **Pass** as part of the 337-test suite | Empty/1,000-record stores, every legacy field and relationship, external images, malformed state, interrupted ledger, missing/tampered safety ZIP and idempotent retry |
| Archived pre-#83 backup v1–v13 tests | **Pass** as part of the historical 337-test suite | The retired compatibility implementation remains on `archive/import-collection`; active restore is v13 ZIP only |
| Release performance algorithms | **Pass:** 4/4 | Collection 32.617 ms p95; search 10.284 ms; statistics 7.356 ms; fridge aggregation 0.045 ms |
| Final Simulator UI suite | **Pass:** 5/5 | `/private/tmp/SippedIssue54FinalFullUIB.xcresult`; four strengthened journeys plus Debug warm launch-to-verified-ready diagnostic |
| Git whitespace validation | **Pass** | `git diff --check` after final source and report edits |

The test count is XCTest's executed count, not a source-function count. The one compiler warning in
the unit suite is a test-local variable that can be immutable; it does not affect runtime behaviour
and is assigned to the subsequent behaviour-preserving refactor.

## Migration and data-preservation matrix

| Fixture or gate | Result |
| --- | --- |
| Empty V1 store | **Pass:** verified zero counts and hashes |
| Large Monster V1 store | **Pass:** 1,000 records migrated without durable-identity loss |
| External images and tag relationships | **Pass:** value archive includes image bytes, inverse tag links and deterministic ordering |
| Achievement notification history | **Pass:** scoped identity migrates silently without replay or broadening |
| Expeditions, associations and Home Base | **Pass:** structured brand evidence and links preserved; Home Base remains local/global |
| Malformed, partial and interrupted states | **Pass:** malformed dormant values are archived; corrupt/missing evidence fails closed; interrupted work resumes safely |
| Repeated/idempotent migration | **Pass:** verified V2 reopens without rewriting post-migration edits |
| Pre/post counts, durable IDs and content hashes | **Pass:** equality covers all legacy fields and relationships; only brand/migration metadata is added |
| Verified automatic v12 safety archive | **Pass:** complete ZIP, manifest/hash verification, tamper regeneration and interrupted-partial cleanup |
| User-visible pre-migration export on the physical phone | **Pass during issue #36:** a v12 copy and automatic recovery archive were verified before the first V2 launch; no V1 build has been installed since |

Destructive and interrupted cases used isolated fixtures or Simulator containers, never the
connected phone's live container. The physical migration gate's commit (`efd8333`) records matched
before/after evidence for its signed V2 launch.

## Build and platform matrix

Build, install and launch are separate results. Installing never uninstalls the existing physical
app first.

| Platform | Build | Install | Launch/interaction evidence |
| --- | --- | --- | --- |
| Generic iOS | **Pass** | Not applicable | Final Release compile gate, `/private/tmp/SippedIssue54FinalReleaseIOSB` |
| iPhone 17 Pro Max Simulator, iOS 26.5 | **Pass** | **Pass** | 5/5 final UI tests, isolated files/defaults/store, `/private/tmp/SippedIssue54FinalFullUIB.xcresult` |
| iPhone 17e Simulator, iOS 26.5 | **Pass** | **Pass** | Onboarding/fridge journey 1/1, `/private/tmp/SippedIssue54SmallPhone-1432.xcresult` |
| iPhone 17e accessibility layout | **Pass** | **Pass** | Largest Dynamic Type, dark and Increased Contrast journey 1/1, `/private/tmp/SippedIssue54SmallPhoneAccessibility-1456.xcresult` |
| iPad (A16) adaptive layout | **Pass** | **Pass** | Historical pre-#82 five-tab shell and onboarding/fridge journeys 2/2, `/private/tmp/SippedIssue54IPad-1440.xcresult` |
| macOS 26.5.1 | **Pass** | Not applicable | App launched with an isolated store; 337/337 hosted tests and deterministic narrow/wide layout policies passed |
| macOS live narrow/wide resize | Build and launch passed | Not applicable | Not manually automated: System Events lacks Assistive Access on this Mac; no visual resize pass is claimed |
| Generic visionOS | Unavailable | Not a release gate | Xcode reports the required visionOS 26.5 platform is not installed; no source compile failure was produced |
| Connected iPhone | **Pass** | **Pass** without uninstall | Launched `Kai.Sipped`; PID 53626 remained alive after the loading screen |

## Feature regression matrix

| Behaviour | Result |
| --- | --- |
| Monster Collection and Shelf retain search, filters and working stable detail routes | **Pass:** route/collection unit coverage and full regression suite |
| Red Bull enables with an empty user-managed Collection and no placeholder rows | **Pass:** resource/collection tests and onboarding journey; only the optional expedition checklist is bundled |
| Fridge normal, one-brand and no-visible-brand layouts | **Pass:** snapshot-policy tests across compact/wide widths |
| Staged fridge editing, collision repair and Done/Cancel | **Pass:** controller tests and UI Cancel journey with explicit move control |
| Per-surface brand scopes, independent history and startup routing | **Pass:** router tests plus the historical pre-#82 tab/All Enabled Brands UI journey |
| Hidden, disabled, unknown, missing and ambiguous route recovery | **Pass:** route matrix and disabled-brand recovery UI journey |
| Brand-scoped tracking, Random, statistics and achievements | **Pass:** scoped repositories/engines and cache-partition tests |
| One independently active expedition pack per brand | **Pass:** schema-v1/v2 compatibility and cross-brand rejection tests |
| Scoped search and explicit barcode conflicts | **Pass:** ranking/conflict/cancellation tests; Release search p95 10.284 ms |
| Complete, selected-brand and preferences-only backup previews | **Pass:** v13 contract tests and production-restorer preview UI journey |
| Can and expedition stable-ID conflict choices | **Pass:** exact duplicates skip; changed IDs require explicit Skip/Replace; cross-brand conflicts fail closed |
| Ten themes and eight per-device icons | **Pass:** catalogue/contrast/state tests; High Contrast and successful Classic Green adapter state exercised in UI |

## Accessibility matrix

Brand names remain textual, charts expose summaries, and every drag interaction has explicit move
controls. The fridge list alternative exposes the same primary actions as the visual fridge.

| Setting or interaction | Result |
| --- | --- |
| VoiceOver semantics | **Pass by automated contract:** textual tab/brand labels, identifiers, summaries and non-drag actions are asserted; a live spoken-output session was not recorded |
| Dynamic Type | **Pass:** smallest supported phone at `accessibility-extra-extra-extra-large`, including one-column lazy-card scrolling |
| Bold Text | Code/layout audit pass; no separate system-toggle artefact retained |
| Increased Contrast | **Pass:** enabled in the small-phone dark UI journey and covered by semantic contrast tests |
| Differentiate Without Colour | Code/theme audit pass: selection and status retain text/symbol identity; no separate system-toggle artefact retained |
| Reduce Motion | Code audit pass: decorative motion is conditional; no separate system-toggle artefact retained |
| Reduce Transparency | Code/theme audit pass: opaque semantic surfaces are available; no separate system-toggle artefact retained |
| Light and dark appearance | **Pass:** normal light journeys and dark accessibility journey |
| macOS keyboard focus and move controls | Explicit Button controls and keyboard-navigable layouts compile/run; live Assistive Access automation was unavailable |

## Performance

The gate is **pass with documented limitations**. Four Release 1,000-record algorithms passed their
measured ceilings, and the isolated Debug warm launch reached the verified store/UI consistently.
ETTrace was skipped at the user's direction; historical
regression percentage, per-frame hitches and memgraph thresholds are not claimed as measured passes.
See [Multi-brand Performance Evidence](MULTI_BRAND_PERFORMANCE_BASELINE.md) for exact samples,
artefacts and the post-epic refactor hand-off.

## Documentation, product and legal boundaries

| Check | Result |
| --- | --- |
| No bundled/default Red Bull catalogue or Collection listings | **Pass:** bundle/resource inspection and tests find no Red Bull catalogue pack; enabling creates no `Can` rows |
| Optional Red Bull expedition remains separate from catalogue data | **Pass:** `red-bull:uk-current-range` is an optional schema-v2 expedition only |
| Red Bull checklist source reviewed for release | **Pass:** the official UK product index was rechecked on 18 July 2026; the same 25 factual names are source-dated in the pack |
| No copied product artwork, logos or marketing copy | **Pass:** no Red Bull image/logo assets are bundled; the checklist stores factual identity/flavour tokens in Sipped-owned UI |
| README and architecture documents match shipped behaviour | **Pass:** Home/fridge, user-managed Red Bull, scoped features and release evidence are current |
| Catalogue, migration, theme/icon and backup contracts are current | **Pass:** dedicated documents link to this executed evidence report |

The product contracts are documented in
[Catalogue Pack Format](CATALOGUE_PACK_FORMAT.md),
[Multi-brand data migration](MULTI_BRAND_MIGRATION.md),
[Brand-aware Theme Architecture](THEME_ARCHITECTURE.md),
[Accessible Base Themes](BASE_THEMES.md),
[Alternate App Icons](ALTERNATE_APP_ICONS.md), and
[Multi-brand backups](MULTI_BRAND_BACKUPS.md).

## Final sign-off

Issue #54 added isolated UI-test infrastructure, five final journeys, Release performance evidence,
the Red Bull source refresh, the exported fridge drag UTI and documentation updates. Related fixes
made during verification ensure Release initialisation is valid, test readiness waits for the
verified store, adaptive tabs work on iPad, accessibility-sized fridge controls scroll into view and
the drag payload declares its exported type. The final whitespace check passed, and the corrected
tree built, installed and remained alive on the connected iPhone without uninstalling. The later
behaviour-preserving optimisation work and its repeated gates are recorded separately in
[Multi-brand Runtime Refactor](MULTI_BRAND_RUNTIME_REFACTOR.md), preserving this issue #54 report as
the original release-gate evidence.
