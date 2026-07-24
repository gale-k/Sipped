# Multi-Brand Architecture Audit

> Historical design record: Issue #126 supersedes every current-product reference below to a
> built-in Monster or Red Bull brand, catalogue, onboarding flow, or expedition. Production now
> starts with no brands or content; those stable IDs survive only in private compatibility paths.

> Historical implementation status: issues #34–#53 delivered the multi-brand architecture on the
> integration branch, and issue #54 owned its migration, regression, performance, accessibility and
> platform evidence. Sections describing the pre-overhaul baseline and adjacent delivered-state
> notes are point-in-time records, not the current UI inventory. The current app subsequently moved
> to three root tabs, nine icon choices and user-created brands with no bundled drink or expedition
> content. See
> [Multi-brand Verification](MULTI_BRAND_VERIFICATION.md) for the final release decision.
>
> Product amendment, 15 July 2026: Red Bull is user-managed and ships without a bundled product
> catalogue. The optional 25-item Red Bull UK expedition checklist remains a separate, Sipped-owned
> checklist and never creates Collection records. This amendment supersedes the catalogue plan in
> the original issue while preserving generic catalogue-compatible identities for imported data and
> future formats.

Issue: [#34](https://github.com/gale-k/Sipped/issues/34)  
Epic: [#25](https://github.com/gale-k/Sipped/issues/25)  
Audit date: 12 July 2026  
Audited baseline: `7eb8ed6` on clean `main`

## Purpose

This document freezes the pre-overhaul architecture and records every place where its audited
baseline assumed one brand. It remains the read-first contract for issues #35–#54; delivered-state
notes prevent the historical inventory from being mistaken for current behaviour. Issue #34 itself
deliberately changed no runtime behaviour, persistence or assets.

The audited baseline has:

- 66 passing macOS tests.
- Passing generic iOS and macOS builds.
- A successful signed build, install and launch on the connected iPhone.
- A SwiftData store opened from an unversioned inferred schema.
- Collection backup format version 12 and expedition document schema version 1.
- One implicit brand: all existing Sipped collection data is Monster Energy data.

## Fixed product and data contracts

These decisions are not left for individual child issues to reinterpret:

1. One `Can` remains one collection/tracking record. When its status is `Drank`, that same record is also one consumption log. Legacy data must not be split into speculative catalogue and history entities.
2. `backupID` remains the durable identity of a user record. SwiftData's `persistentModelID` remains store-local and must not appear in portable routes, catalogues or backups.
3. `BrandID` is an open raw-string identifier. `monster-energy` and `red-bull` are known constants, but unknown values must round-trip without being collapsed or reassigned.
4. `DrinkKey` is a composite of a `BrandID` and a catalogue-local drink identifier retained for
   imported-data compatibility and future optional catalogues. A display name is never identity.
5. `BrandScope` has real scope cases: one brand, all enabled brands, and an explicit include-disabled scope. “All brands” is never represented by a fake `BrandID`.
6. The immutable brand registry contains supported definitions, aliases, readiness, catalogue availability, recommendations and capabilities. User enablement, visibility, ordering and selected themes live in local preference documents instead.
7. Monster and Red Bull are user-managed. Enabling Red Bull creates no default or placeholder `Can`
   rows; its collection contains only records the user creates or explicitly imports.
8. Unknown imported brands are not inferred from names and are not assigned to Monster. Legacy data is Monster only when its origin is structurally proven.
9. Preferences and fridge placements remain local and versioned. No account, CloudKit, server, analytics or location system is introduced.
10. Onboarding and fridge editing stage changes until Done. Cancel or interruption persists nothing.
11. Internal routes and notification routes are versioned, validated and consumed once. Every brand-specific route carries a stable brand and entity identity.
12. Theme IDs remain stable, semantic values are environment-injected, and changing a theme must not rebuild entire tabs or recompute unrelated data.
13. Red Bull uses textual brand identity and Sipped-owned interface styling. Sipped bundles no Red
    Bull product images, logos, can artwork or marketing copy.
14. Alternate icon selection is per-device, independent of brands and themes, and excluded from portable backups.
15. The phone's V1 store must never be reopened by an older build after it has opened V2. Migration failures stay on a recovery screen with the safety backup available.
16. User records route by `(BrandID, backupID)`. Catalogue-definition route identity remains a
    compatibility contract for imported or future optional packs, but Red Bull ships no definition
    routes or definition-only cards.
17. A reusable per-brand achievement instance uses a composite key containing the stable `AchievementID` and its global/brand scope. Notification history cannot use `AchievementID` alone once reusable milestones ship.

## Feature scope contract

| Scope | Features |
| --- | --- |
| Global | Brand & Fridge settings, app icon, theme mode, import/export, notification permission and Home Base |
| Brand-specific | User-managed collections, edition/flavour tags, expeditions, missing-data tools and per-brand theme selection |
| Both brand and all-enabled scopes | History/logging, random selection, statistics, ratings, wishlist/bought/favourite state, achievements, search and notification destinations |

Hidden brands remain queryable through direct routes and explicit include-disabled scopes. Disabled brands preserve all data. Default “all” views include enabled brands only.

## Persistent model inventory

### `Can`

Current role: the complete user-owned drink record and, for `Drank`, the consumption log.

| Field group | Current persisted values | Multi-brand work |
| --- | --- | --- |
| Identity | `backupID`, `name` | Add `brandIDRaw`, optional `catalogueDrinkIDRaw`, aliases and manually stored barcodes. Do not replace `backupID`. |
| Tracking | `status`, `buyAgain`, `isFavourite`, `dateAdded`, `dateBought`, `dateDrank` | Require explicit brand context for every create/edit/delete/status transition. |
| Personal content | `notes`, `story`, `photoData`, `photoRevision`, shelves and context tags | Preserve losslessly; notes become searchable only inside the record's brand scope. |
| Ratings | Main, taste, design, chaos and attachment ratings | Aggregate by `BrandScope`; lifetime/global achievement rules remain explicit. |
| Nutrition and price | Per-record overrides plus edition/global defaults | Red Bull uses only its user-record values; Monster compatibility defaults must never cross brands. |
| Size and context | Size, custom millilitres, temperature, occasion and mood values | Preserve legacy singular context fields and current arrays. |
| Relationships | Flavour, edition and special `Tag` arrays | Enforce brand-compatible flavour/edition relationships; special tags remain global. |

Risks:

- `backupID` is durable but not currently declared unique in SwiftData. Import validation rejects duplicate incoming IDs, while corrupted local duplicates are tolerated by choosing the first record.
- Many UI values and cache keys use `persistentModelID`; these are valid only within the current store and must not become route or catalogue identity.
- Nutrition currently falls back through the alphabetically first edition tag, then global defaults. Multi-brand work must not apply Monster defaults to Red Bull records.
- Status correction intentionally preserves historical dates and metadata. Brand work must not make these transitions destructive.

Owners: #35, #36, #43, #44, #48, #49, #52 and #53.

### `Tag`

Current fields: name, kind, optional nutrition, optional completion total, and inverse arrays for flavour, edition and special relationships.

Current identity is effectively `(kind, name)` and is not persisted as a stable key. Flavour and edition names can collide across brands, so both receive optional brand scope. Special tags remain global. Legacy flavour and edition tags migrate to Monster only when the enclosing store is proven to be the legacy Sipped store.

Owners: #35, #36, #43, #49 and #53.

### `ExpeditionPack`

Current fields: unique `instanceID`, public `packID`, type, title, optional geography, dates, notes, custom icon, active state and cascade-owned items.

The current persisted model has no brand identity. Schema v2 adds stable brand identity. Home Base is a separate global local preference and is not moved into a pack.

Owners: #35, #36, #50 and #53.

### `ExpeditionItem`

Current fields: unique `storageID`, item ID, free-form global drink key, canonical name, display `brand` string, aliases, availability, rarity, priority, stores, notes, source order and optional pack.

The display `brand` string is not safe identity. V2 adds explicit `BrandID`; v1 display-brand decoding remains compatibility-only. Matching must compare brand before aliases or names.

Owners: #35, #36, #50 and #53.

### `GlobalDrinkAssociation`

Current fields: unique free-form `globalDrinkKey`, optional target `backupID`, last-known name, source, resolution state and updated date.

The current key has no separately validated brand component. V2 validates that a global key, expedition item and linked `Can` all belong to the same brand. Missing/deleted records remain resolvable rather than creating records.

Owners: #35, #36, #50 and #53.

## Non-persisted model and service inventory

| Area | Current types and behaviour | Required boundary |
| --- | --- | --- |
| Status and metadata | `CanStatus`, `BuyAgain`, `CanSize`, `DrinkTemperature`, `CanOccasion`, `CanMood` | Continue to describe a user record; never imply a brand. |
| Collection filter | `CollectionFilter`, sort field and direction | Accept already scoped inputs or an explicit scope; never filter a global array accidentally. |
| Recommendations | `OccasionRecommendationEngine` | Eligibility starts from an explicit brand scope; repeated-pick state cannot cross scopes. |
| Achievements | `AchievementID`, `AchievementEngine`, computed snapshots | Introduce global, reusable per-brand and brand-specific definitions without changing stable existing IDs. Persist/compare a composite achievement-instance key. |
| Notifications | Notification service, delegate, history and unlock tracker | Replace achievement-only payload and generic tap event with a versioned exact route. Migrate handled `AchievementID` values to global/Monster-compatible instance keys without replaying unlocks. |
| Collection backup | `CollectionExport`, `CanExport`, `BackupRestorer`, exporter and ZIP archive | V13 provides complete-app, selected-brand and preferences-only scopes with brand identity, preview-first conflict handling and merge-only restore. |
| Expedition documents | v1 parser, matching engine and backup payload | Add v2 identity while retaining strict v1 compatibility and evidence-based Monster migration. |
| Geography | Offline expedition location catalogue and Home Base preference | Remain global, local and offline. |
| Image storage | `photoData` external storage and `photoRevision` | Preserve bytes and revision through migration and v13 backups. |
| Persistence transactions | `saveWithRollback()` | Continue to make all multi-record mutations atomic from the caller's perspective. |

## Store opening and migration audit

The pre-overhaul `LaunchLoadingView` constructed an inferred schema and opened a normal disk-backed
`ModelContainer`. It had no `VersionedSchema`, `SchemaMigrationPlan`, migration ledger or
recovery-specific launch state. That historical boundary is now replaced by explicit V1/V2 schemas,
an external evidence ledger and a recovery launch gate.

Delivered sequence:

1. #35 declares an exact `SippedSchemaV1` matching the audited models and proves that opening it does not rewrite records.
2. The safety coordinator opens only that exact V1 container, snapshots all live models and external photo data, and writes v12 into a durable Application Support recovery directory rather than the temporary export directory.
3. It reparses the completed archive, verifies its version, counts and deterministic identity/content hashes, then atomically publishes the backup and records its URL/hash in the migration ledger. An explicit user-visible export remains available.
4. The V1 container is released before #36 opens V2 through `SippedSchemaV2` and `SippedMigrationPlan` using Apple's supported migration APIs.
5. The migration records pre/post counts and deterministic identity hashes, assigns proven legacy records and scoped tags to Monster, updates expedition and notification compatibility state, and advances the idempotent ledger by phase.
6. A failed or interrupted migration never opens `RootView`; launch presents recovery with the verified safety backup.

`MigrationLedgerDocument` is a small versioned JSON document stored atomically beside the recovery backups, outside the store being migrated. It owns the store fingerprint, source/target versions, current phase, backup URL/hash, pre/post counts and hashes, completion date and last failure. Its phase writes bracket migration operations so a relaunch can prove whether to resume, verify or recover. It is local recovery evidence, not user collection data, and is excluded from portable backups.

Data equality checks cover record counts, `backupID`, status, all dates, ratings, personal text, images, tag relationships, achievements/notification history, expeditions and Home Base. Only brand and migration metadata may be added.

Historical risks and delivered dispositions:

- The formerly inferred store is frozen as `SippedSchemaV1`; production opens
  `SippedSchemaV2` through `SippedMigrationPlan`.
- Because `photoData` uses external storage, the verified safety ZIP snapshots model values,
  relationships and image bytes rather than copying only SQLite.
- Tags retain their SwiftData relationships while backup v13 gives them deterministic portable
  `(kind, brand, normalised name)` identity.
- Expedition schema v2 carries stable brand identity; v1 compatibility uses structured keys only
  and never trusts display text.
- Achievement truth remains computed, while handled notification history stores explicit
  global/brand identities and migrates silently.
- Migration failure keeps `RootView` unmounted and presents Retry plus a shareable verified safety
  archive.
- Destructive/interrupted tests must use generated fixtures or simulator containers, never the connected phone's live container.

## Local preference inventory

| Current key | Current owner | Multi-brand disposition |
| --- | --- | --- |
| `sippedAppearanceMode` | Appearance mode | Global; preserve raw values. |
| `sippedAppTheme` | Six current app themes | Preserve as the constant-mode/global theme and migrate per-brand choices into the preferences document. |
| `sippedShareCardTheme` | Share-card theme | Global export presentation setting. |
| `sippedShareCardAppearanceMode` | Share-card light/dark mode | Global. |
| `sippedReduceBackgroundMotion` | Background animation preference | Global. |
| `sippedImageTintEnabled` / `sippedImageTintIntensity` | Drink-image tinting | Global unless later product scope explicitly changes it. |
| `defaultEstimatedPrice` / `defaultCanSize` | Legacy Monster form defaults | Preserve as Monster's fallback until an explicit `brandDefaults.v1` entry exists; other brands use their own entries or neutral starter values. |
| `brandDefaults.v1` | Brand overall defaults | Versioned stable-brand price and size entries; portable in complete and preferences-only backups. |
| `drinkDetailHeaderLayout` | Detail presentation | Global UI preference. |
| `collectionShelfViewEnabled` / `collectionShelfFavouriteColour` | Collection presentation | Preserve as the collection presentation default; fridge layout is a separate document and must not reuse these keys. |
| `showFlavourTagCloud` / `flavourTagCloudDisplayStyle` | Statistics | Global presentation preference, data scoped at calculation time. |
| `achievementNotifications.normalEnabled` / `.sillyEnabled` | Notification preferences | Global permission/category preference. |
| `achievementNotifications.history.version` / `.handledIDs` | Notification history | Migrate silently without replaying unlocks. |
| `expeditions.homeBaseLocationID` | Home Base | Global and local. |
| `launchLoading.estimatedDuration` | Launch progress estimate | Global implementation detail; excluded from backups. |

New versioned stores:

- `BrandPreferencesDocument`: enabled, visible, logical order, theme and last-opened/startup state.
- `FridgeLayoutDocument`: brand ID, shelf, slot, optional span and layout version. It never stores pixels.
- `MigrationLedgerDocument`: local migration phase/evidence and the verified recovery-backup reference; excluded from user exports.
- App icon selection: separate per-device setting and never part of the portable documents.

Both documents require validated decoding, unknown-field tolerance appropriate to their version, atomic writes and deterministic default repair. UI editors work on draft copies until Done.

Owners: #38, #39, #41, #42, #45, #47 and #53.

## Navigation and routing audit

The pre-overhaul navigation audit found four root paths plus a private Settings path containing
live SwiftData objects. Issues #42 and #51 replace that legacy state with five independent typed
routers and one inbound request contract.

| Tab/surface | Current path | Problems | Target |
| --- | --- | --- | --- |
| Collection | `[CollectionDestination]`; cases carry `Can` and `ExpeditionPack` | Implicit brand, store-bound objects, no cold route validation | Home tab plus stable user-record `AppRoute` values |
| Log | `[Can]` | Store-bound and unscoped | Brand-aware record routes |
| Random | `[Can]` | Store-bound and unscoped | Scope plus stable record route |
| Stats | `[Can]` plus a separate achievements Boolean | Cannot express all-enabled scope or exact achievement destination | Scoped stats and achievement routes |
| Settings | Private path with `MissingDataCategory` or `Can` | Missing-data scope is implicit | Global settings routes and brand-specific missing-data routes |
| Notification tap | Former transient `achievementNotificationTapped` process event | Cold launch could lose the event and exact focus | Exact payload enters the process route inbox directly |

`AppTab` and one router per tab preserve independent history. Reselecting the active tab still pops that tab to its root. Routes use lightweight values and resolve models only at the destination boundary.

Internal URL examples:

- `sipped://v1/brand/red-bull/drink/<backupID>`
- `sipped://v1/global/stats`

The brand URL resolves a user record by `(BrandID, backupID)`. Red Bull has no bundled definition
route; its collection routes only to user-created records.

#51 registers the `sipped` URL scheme in `Info.plist`. `SippedApp`/`LaunchLoadingView` owns a single
route inbox above store startup and receives both warm and cold `.onOpenURL` values plus exact
notification requests. Structural parsing preserves raw identity; the central state-aware
validator runs after the store and preferences are ready. URL requests target the receiving scene,
notification requests target the focused active scene, and `RootView` uses opaque claim tokens to
acknowledge each per-scene FIFO item once before applying it to one tab router. Hidden, disabled,
unknown, missing and ambiguous states remain distinct, and unsupported brand entities fall back to
the selected brand’s collection.

Owners: #42 and #51, with consumers in #43, #44, #48, #49 and #50.

## Feature and screen inventory

| Surface | Audited pre-overhaul state | Delivered multi-brand state |
| --- | --- | --- |
| `RootView` | Broad global queries, Collection tab zero, integer tab IDs and whole-tab theme reconstruction | Five typed tabs, independent routers, Home fridge and scoped theme projections |
| Launch facts | Monster-only facts on a global loading screen | Neutral/capability-safe loading work that does not infer a selected brand |
| Collection | Global records, filters and routes | Record-backed `BrandScope`, identical Collection/Shelf layouts and stable drink routes |
| Empty collection copy | Monster-specific instruction | Selected-brand British-English copy; Red Bull starts genuinely empty |
| Add/edit/detail | Implicit brand and cross-collection comparisons | Explicit brand context for every mutation, route and comparison population |
| Mass edit/delete | Global IDs and unscoped association invalidation | Scoped selections and brand-safe expedition-link invalidation |
| Log and Random | One global record population | Concrete-brand or explicit all-enabled populations with textual brand identity |
| Statistics | Global totals and caches | Scope/time/filter/revision cache partitions and record-based per-brand totals |
| Context insights and flavour cloud | Unqualified global aggregation | Already-scoped consumed populations and brand-qualified combined labels |
| Achievements | One lifetime snapshot with no reusable brand dimension | Lifetime-global, reusable per-brand and Monster-specific instances |
| Expeditions | Display-brand identity and global active selection | Schema v2 identity, brand-safe matching and one independently active pack per brand |
| Missing data | Global categories | Explicit concrete-brand tools and tags |
| Settings | One theme/default set and whole-app backup | Versioned brand/fridge preferences, ten themes, eight icons and three v13 export scopes |
| Notifications | Achievement-only generic destination | Versioned exact route payloads and scoped history |
| Import/export | Collection-only merge | Preview-first v13 complete, selected-brand and preferences-only merges with conflict choices |
| Launch/loading | Inferred store and running/error states | V1 safety archive, V2 migration ledger, verified mount and recovery screen |
| Share cards | Independent theme and implicit record brand | Stable record brand while reproducible share-card appearance remains independent |
| Sip animation | Store-local model IDs for an in-process flight | Unchanged; no portable identity is required |

## Cache and derived-data inventory

| Cache/calculator | Current key/input | Multi-brand risk and required partition |
| --- | --- | --- |
| `ThumbnailCache` | Store-local model ID, photo revision and visual variant | Safe for one store session, but every visual variant must include theme/tint where relevant; no main-thread large-image decoding. |
| `LaunchWarmup` | All cans; warms Collection, Random and Log | Warm only the initial visible scope. |
| `CollectionDerivedResults` | Monster's mature grid/shelf derives scoped value snapshots | #52 projects versioned ranked stable identities back into the existing UI; private fields remain memory-only. |
| `CanDetailCache` | Selected record, visible cans and all cans | Both visible context and comparison population require explicit scope/brand. |
| `StatsDerivedResults` | Global arrays and UI filters | Partition by scope, time, filter and data revision; never reuse one brand's result for another. |
| `AchievementEngine` | All cans/tags on every root signature change | Partition rules by achievement scope while retaining lifetime truth. |
| `FlavourTagCloudCalculator` | All cans and tag display names | Scope before counting; same names in different brands remain distinct. |
| `ContextInsightsBuilder` | All `Drank` cans | Scope population explicitly and preserve one-Can/one-log semantics. |
| `OccasionRecommendationEngine` | Caller-provided eligible records | Caller must pass a scoped set and scope the previous-pick state. |
| Expedition matching | Global keys, associations, aliases and names | Brand equality is a prerequisite for every match. |
| Search | Collection view debounce over live objects | Cancellable versioned per-brand indexes build off the main actor and return stable identities. |

The former whole-tab `.id` theme reconstruction has been removed. Semantic theme values are injected
at the smallest relevant feature boundary, and brand preference observation projects only the values
that can affect the local palette.

## Theme and asset audit

### Existing theme identities

Raw IDs are public local compatibility values and must continue to decode:

| Existing raw ID | Existing display name | Release display name |
| --- | --- | --- |
| `classic` | Classic | Classic Sipped |
| `citrus` | Citrus | Bright Store |
| `berry` | Berry | Berry Pop |
| `ocean` | Ember | Ember |
| `grape` | Grape | Neon Grape |
| `midnight` | Midnight | Midnight |

Stable IDs were added for Clean Glass, Monochrome, Retro Cooler and High Contrast. Every theme
supplies semantic roles in light/dark appearances; automated contrast checks and the final manual
accessibility outcome are recorded in the linked theme and verification documents.

Current colour resolution uses an environment-injected semantic resolver. Compatibility colour
names delegate to semantic roles where older call sites still require source stability; they no
longer make a brand name the source of theme truth.

### Existing assets

| Asset | Current contents | Disposition |
| --- | --- | --- |
| `AppIcon.appiconset` | Default light/dark app icon PNGs | Retained as Default alongside seven Sipped-owned alternate icon sets. |
| `AccentColor.colorset` | One system asset colour | Keep as fallback; semantic runtime theme remains authoritative. |
| `Zemke-Hand-ITC-Std-Regular.otf` | Bundled story typography | Global asset; no brand copy or identity. |

Sipped ships no Red Bull product catalogue, brand marks or product image assets. Red Bull brand
identification is textual and uses Sipped-owned interface styling; no product visuals or remote
marketing data are bundled.

## Test inventory and final gate

Issues #35–#53 added unit coverage for identity, registry validation, catalogue validation,
preferences, fridge-layout repair, migration, themes, icons, typed routes, notifications, search,
scoped statistics, achievements, expeditions and explicitly scoped backup v13 restore. Migration tests use
isolated stores and cover external images, relationships, malformed states and interrupted ledgers.

The final macOS app-hosted gate executed 337 tests with zero failures and zero skips. Platform,
fixture and UI evidence is recorded in [Multi-brand Verification](MULTI_BRAND_VERIFICATION.md).

The final gate must also record UI evidence for onboarding, fridge editing, switching, disabled
routes, theme/icon selection and restore previews. If an isolated UI-test target is not delivered,
that gap must remain explicit in the verification report rather than being represented as automated
coverage.

## Performance baseline ownership

Issue #54 owns the bounded Release evidence in
[Multi-brand Performance Evidence](MULTI_BRAND_PERFORMANCE_BASELINE.md). No checked-in pre-fridge
measurement artefact was present, so the report does not invent a historical comparison. It records
the isolated Debug launch-to-verified-ready diagnostic and measured Release 1,000-record algorithms
separately from ETTrace-dependent hitch and memory checks skipped at the user's direction.

The evidence report records hardware, OS, source tree, fixture identity, samples and p50/p95 where a
measurement was actually executed. Cold launch, scroll hitch, brand-switch signpost and steady-state
memory thresholds remain explicit uninstrumented limitations instead of fabricated passes.

## Red Bull user-managed collection boundary

Red Bull has no bundled/default Collection listings. Enabling the brand starts with an empty
collection, and each visible drink is a `Can` the user creates or restores from a Sipped backup. Existing Red
Bull records and optional catalogue-local IDs already stored on them are preserved losslessly.

The separately versioned `red-bull:uk-current-range` expedition may retain its 25 checklist items.
Those entries are Sipped-owned expedition metadata, not catalogue definitions. Installing the
optional pack creates no `Can` rows and does not make its item names appear on Collection or Shelf.

## Source ownership appendix

This appendix makes the audit exhaustive at file level. A later issue may split a large file, but it must retain the responsibilities recorded here.

### Models and services

| Current file | Responsibility | Primary issue owners |
| --- | --- | --- |
| `Models/Can.swift` | User record/log, relationships, defaults, ratings and status transitions | #35, #36, #43, #44, #48, #52, #53 |
| `Models/Tag.swift` | Tag kinds, edition nutrition/completion and inverse relationships | #35, #36, #43, #49, #53 |
| `Models/CanStatus.swift` | Drank/Bought/Wishlist identity and presentation | #44 |
| `Models/BuyAgain.swift` | Buy-again identity, labels and ranking tie-break | #44, #48 |
| `Models/CanMetadata.swift` | Occasion and mood preset contracts | #44, #48, #52 |
| `Models/DrinkTemperature.swift` | Temperature and size contracts | #39, #44, #53 |
| `Models/CollectionFilter.swift` | Collection sort/filter value state | #43, #52 |
| `Models/CollectionExportFormat.swift` | v13 ZIP backup export, validation, conflict preview and restore | #35, #36, #53, #83 |
| `Models/StoredZipArchive.swift` | Local ZIP read/write and CRC implementation | #35, #53 |
| `Models/ModelContextPersistence.swift` | Save-with-rollback transaction boundary | #35, #36, #44, #50, #53 |
| `Models/Achievement.swift` | Stable achievement IDs, scopes-to-add and computed truth | #36, #48, #49 |
| `Models/AchievementNotificationHistory.swift` | Versioned handled-ID history and silent rebasing | #36, #49, #51, #53 |
| `Models/AchievementNotificationService.swift` | Permission, scheduling and current achievement payload | #49, #51 |
| `Models/AchievementNotificationDelegate.swift` | Foreground policy and exact process-inbox notification route | #51 |
| `Models/OccasionRecommendationEngine.swift` | Contextual random ranking | #44, #52 |
| `Models/ExpeditionLocation.swift` | Offline geography, Home Base and presentation relationships | #50, #53 |
| `Models/ExpeditionModels.swift` | Persistent packs/items/associations, v1 documents, matching and backup DTOs | #35, #36, #50, #53 |
| `Models/ExpeditionStore.swift` | Pack mutations, links, invalidation, activation and backup restore | #36, #44, #50, #53 |

### Theme, platform and asset plumbing

| Current file | Responsibility | Primary issue owners |
| --- | --- | --- |
| `Theme/Theme.swift` | Theme IDs/palettes, semantic compatibility colours, backgrounds, cards, controls and haptics | #45, #46 |
| `Theme/PlatformImage.swift` | Cross-platform bitmap type | #39, #47, #53 |
| `Theme/PlatformModifiers.swift` | Navigation styling and UserDefaults-backed image tint | #45, #46 |
| `Theme/StoryTypography.swift` | Bundled story font styles | Regression coverage only |
| `Assets.xcassets` | Current accent and default app icon | #39, #47 |
| `Info.plist` | App metadata and platform declarations | #47, #51 |

### App and view surfaces

| Surface group | Current files | Primary issue owners |
| --- | --- | --- |
| Bootstrap and shell | `SippedApp.swift`, `LaunchLoadingView.swift`, `LaunchWarmup.swift`, `RootView.swift` | #35, #36, #40, #42, #45, #51 |
| Collection | `CollectionView.swift`, `CollectionDerivedResults.swift`, `CollectionShelfPreference.swift`, `CollectionShelfView.swift`, `CanGridItem.swift`, `FilterSortSheet.swift`, `MassEditSheet.swift` | #40, #41, #43, #44, #52 |
| Record creation/detail | `CanFormView.swift`, `CanDetailView.swift`, `CanDetailCache.swift`, `CanStoryEditorView.swift`, `DrinkDetailHeaderViews.swift`, `TagPickerView.swift`, `ThumbnailCache.swift` | #43, #44, #45, #52 |
| Tracking | `DrinkLogView.swift`, `RandomDrinkView.swift`, `SipLoggingAnimation.swift` | #42, #44, #48 |
| Statistics | `StatsView.swift`, `StatsView+Cards.swift`, `StatsView+ChartHelpers.swift`, `StatsView+DerivedData.swift`, `StatsView+SillyData.swift`, `StatsView+SillyStats.swift`, `StatsComponents.swift`, `StatsDerivedResults.swift`, `StatsModels.swift`, `StarRatingView.swift`, `RecordHighlightViews.swift`, `ContextInsights.swift` | #42, #44, #48, #49 |
| Achievements | `AchievementsView.swift` | #49, #51 |
| Flavour cloud | `FlavourTagCloudModel.swift`, `FlavourTagCloudPreference.swift`, `FlavourTagCloudView.swift` | #43, #48, #52 |
| Expeditions | `ExpeditionViews.swift`, `HomeBaseSettingsView.swift` | #42, #43, #50, #51 |
| Settings and backup UI | `SettingsView.swift`, `SettingsView+Appearance.swift`, `SettingsView+DetailHeaderLayout.swift`, `SettingsView+Nutrition.swift`, `SettingsComponents.swift` | #38, #43, #45, #46, #47, #53 |
| Sharing and common layout | `ShareImageHelpers.swift`, `FlowLayout.swift`, `SaveToastView.swift` | #45, #53 and regression coverage |

## Issue ownership and dependency map

| Order | Issue | Architectural responsibility | Depends on |
| ---: | ---: | --- | --- |
| 1 | #34 | This audit and fixed boundaries | Clean post-#55 baseline |
| 2 | #35 | Identity values, exact V1 schema, compatibility adapters and safety backup coordinator | #34 |
| 3 | #37 | Immutable registry, stable capabilities and compatibility catalogue-pack validation | #35 |
| 4 | #36 | V2 schema, lossless Monster migration and ledger/recovery | #35, #37 |
| 5 | #38 | Versioned brand/fridge preferences and settings | #36 |
| 6 | #39 | User-managed Red Bull staged onboarding and optional UK expedition choice | #37, #38 |
| 7 | #40 | Fridge Home and accessible list alternative | #38, #39 |
| 8 | #41 | Staged adaptive fridge editing | #40 |
| 9 | #42 | `AppTab`, per-tab routers, `AppRoute` and startup choices | #38, #40 |
| 10 | #43 | Record-backed brand-scoped collection/filter/detail/missing data | #39, #42 |
| 11 | #44 | Brand-scoped log, ratings and personal tracking mutations | #42, #43 |
| 12 | #45 | Stable theme IDs, global/per-brand modes and environment resolver | #38, #42 |
| 13 | #46 | Ten accessible semantic themes | #45 |
| 14 | #47 | Eight per-device alternate icons | #38, #46 |
| 15 | #48 | Scope-partitioned stats and per-brand comparison presentation | #43, #44 |
| 16 | #49 | Global/reusable-per-brand/brand-specific achievements with composite notification identity | #43, #44, #48 |
| 17 | #50 | Expedition schema v2, branded matching and Red Bull UK pack | #36, #39, #43 |
| 18 | #51 | Central URL/notification route parsing and exact destinations | #42, #49, #50 |
| 19 | #52 | Versioned per-brand record search index and explicit barcode conflicts delivered | #39, #43, #51 |
| 20 | #53 | Backup v13 scopes, conflicts, preferences and complete brand identity | All persisted/preference work |
| 21 | #54 | Release matrix, related fixes and final documentation | #34–#53 |

## Release risks and gates

Release is blocked by any of the following:

- A pre/post migration mismatch outside added brand/migration metadata.
- A migration path that can expose a partially migrated store.
- A phone downgrade after the live container opens V2.
- Cross-brand tag, association, route or search matches.
- Placeholder `Can` creation when enabling Red Bull.
- Disabled-brand data deletion, relocking achievements or leaking into default all-enabled totals.
- A Monster-only sustained performance regression above 15%.
- Brand switching or post-debounce search above 250 ms p95.
- Scroll hitches above 100 ms, main-thread large-image decoding, or memory failing to return within 10% of steady state after repeated switches.
- Missing VoiceOver move actions/list parity, non-textual brand identification, inaccessible charts, or theme contrast failures.
- Missing iPhone 17 Pro Max, smallest supported iPhone, iPad, macOS narrow/wide/keyboard and visionOS compile gates described by #54.

The final release review verifies that no default Red Bull listings are bundled, then refreshes the
architecture and collection documents, migration evidence, theme/icon documentation, backup schema
and verification report before the integration branch can target `main`.
