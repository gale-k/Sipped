# Multi-Brand Architecture Audit

> Implementation status: #35 introduced the frozen V1 identity/safety boundary, #37 added the
> immutable two-brand registry and catalogue validation, and #36 implemented the V2 migration,
> external evidence ledger, recovery launch gate and minimum backup v13 fields. Sections describing
> the pre-overhaul baseline remain intentionally historical; see
> [Multi-brand data migration](MULTI_BRAND_MIGRATION.md) for the live migration contract.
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

This document freezes the pre-overhaul architecture and records every place where Sipped currently assumes one brand. It is the read-first contract for issues #35–#54. Issue #34 deliberately changes no runtime behaviour, persistence or assets.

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
| Global | Brands & Fridge settings, app icon, theme mode, import/export, notification permission and Home Base |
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
| Collection backup | `CollectionExport`, `CanExport`, importer/exporter and ZIP archive | V13 provides complete-app, selected-brand and preferences-only scopes with brand identity, preview-first conflict handling and merge-only restore. |
| Expedition documents | v1 parser, matching engine and backup payload | Add v2 identity while retaining strict v1 compatibility and evidence-based Monster migration. |
| Geography | Offline expedition location catalogue and Home Base preference | Remain global, local and offline. |
| Image storage | `photoData` external storage and `photoRevision` | Preserve bytes and revision through migration and v13 backups. |
| Persistence transactions | `saveWithRollback()` | Continue to make all multi-record mutations atomic from the caller's perspective. |

## Store opening and migration audit

`LaunchLoadingView` currently constructs `Schema([Can, Tag, ExpeditionPack, ExpeditionItem, GlobalDrinkAssociation])` and opens a normal disk-backed `ModelContainer`. There is no `VersionedSchema`, `SchemaMigrationPlan`, migration ledger or recovery-specific launch state.

Required sequence:

1. #35 declares an exact `SippedSchemaV1` matching the audited models and proves that opening it does not rewrite records.
2. The safety coordinator opens only that exact V1 container, snapshots all live models and external photo data, and writes v12 into a durable Application Support recovery directory rather than the temporary export directory.
3. It reparses the completed archive, verifies its version, counts and deterministic identity/content hashes, then atomically publishes the backup and records its URL/hash in the migration ledger. An explicit user-visible export remains available.
4. The V1 container is released before #36 opens V2 through `SippedSchemaV2` and `SippedMigrationPlan` using Apple's supported migration APIs.
5. The migration records pre/post counts and deterministic identity hashes, assigns proven legacy records and scoped tags to Monster, updates expedition and notification compatibility state, and advances the idempotent ledger by phase.
6. A failed or interrupted migration never opens `RootView`; launch presents recovery with the verified safety backup.

`MigrationLedgerDocument` is a small versioned JSON document stored atomically beside the recovery backups, outside the store being migrated. It owns the store fingerprint, source/target versions, current phase, backup URL/hash, pre/post counts and hashes, completion date and last failure. Its phase writes bracket migration operations so a relaunch can prove whether to resume, verify or recover. It is local recovery evidence, not user collection data, and is excluded from portable backups.

Data equality checks cover record counts, `backupID`, status, all dates, ratings, personal text, images, tag relationships, achievements/notification history, expeditions and Home Base. Only brand and migration metadata may be added.

High-risk facts:

- SwiftData model fields have accumulated additively without an explicit schema version.
- `photoData` uses external storage, so copying only the SQLite file is not an adequate safety backup.
- Tags have inverse relationships and no stable portable identity.
- Existing expedition brand evidence is a display string and free-form key.
- Achievement truth is computed; only handled notification IDs are stored in `UserDefaults`.
- The current launch failure view reports an error but has no backup recovery affordance.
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
| `defaultEstimatedPrice` / `defaultCanSize` | Form defaults | Preserve Monster's existing fallback without applying it to Red Bull or other brands. |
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

| Surface | Current single-brand assumption | Multi-brand owner |
| --- | --- | --- |
| `RootView` | Broad global queries; Collection is tab zero; `Int` tab IDs; whole-tab theme `.id` refresh | #40, #42 and #45 |
| Launch facts | `MonsterEnergyFact` and eight Monster-only facts appear on the global loading screen | #39/#40 must make the source capability-aware: show brand facts only in a valid brand context or use neutral Sipped copy |
| `CollectionView` | Fetches every `Can`/`Tag`; name/tag search and filters are global; expeditions are mixed into the toolbar | #43 and #52 |
| Empty collection copy | “Tap + to add your first Monster” is hard-coded | #43 makes it selected-brand-aware and keeps visible copy in British English |
| Collection shelf | One global layout preference and all records | #43; do not confuse with fridge placement |
| Add/edit form | Creates a `Can` without brand context; tag creation is global | #43 and #44 |
| Can detail/story | Receives live model arrays; collection-wide comparisons and similar drinks can cross brands | #43 and #44 |
| Mass edit/delete | Acts on selected global IDs and invalidates unscoped expedition associations | #44 and #50 |
| Drink Log | All `Drank` records in one list and path | #44 |
| Random | All eligible records and recommendation evidence in one pool | #44 |
| Stats and Silly Stats | Explicit `BrandScope`, brand-qualified category keys and scope/time/filter/revision cache partitions | #48 complete; #49 adds scoped achievement truth |
| Stats helper copy | Uses brand names in combined comparisons and neutral “drinks” wording | #48 complete |
| Context insights | Consumes the already brand-scoped Drank population; bounded summaries use drinking dates | #48 complete |
| Flavour tag cloud | Remains available within one concrete brand; combined charts use qualified labels | #48 complete; #52 owns indexed search |
| Achievements | One computed lifetime snapshot; collection/tag milestones have no brand dimension | #49 |
| Expeditions | Pack/item display-brand strings and cross-brand-capable association matching | #50 |
| Missing data | Categories inspect all cans and tags without scope | #43 and #44 |
| Settings | One theme/default set, tag management, all-data deletion and whole-app backup | #38, #45, #47 and #53 |
| Notifications | Achievement-only payload and generic destination | #49 and #51 |
| Import/export | V13 complete-app, selected-brand and preferences-only exports; exact matches skip, changed stable IDs are previewed, and local-only data is never replaced | #53 |
| Launch/loading | Opens inferred store and only supports running/error states | #35 and #36 |
| Share cards | Theme is separate but records have no brand identity | #45 and #53 |
| Sip animation | Uses model IDs for an in-process flight only | #44; no portable identity needed |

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
| Search | Collection view debounce over live objects | Replace with cancellable versioned per-brand indexes outside the main actor. |

Performance-sensitive broad invalidation already exists in `RootView`: changing theme raw values changes `.id` on every tab root. #45 removes this reconstruction and injects semantic theme values into the smallest relevant subtree.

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

New stable IDs are added for Clean Glass, Monochrome, Retro Cooler and High Contrast. Every theme supplies semantic roles in light/dark appearances and is verified with increased contrast and reduced transparency.

Current colour resolution reads `SippedAppTheme.current` from `UserDefaults` through static `Color.monster…` accessors. More than thirty view files depend on these names. #45 introduces an environment resolver first; compatibility names can delegate temporarily while call sites migrate without a flag day.

### Existing assets

| Asset | Current contents | Disposition |
| --- | --- | --- |
| `AppIcon.appiconset` | Default light/dark app icon PNGs | Retained as Default; add seven Sipped-owned alternate icon sets in #47. |
| `AccentColor.colorset` | One system asset colour | Keep as fallback; semantic runtime theme remains authoritative. |
| `Zemke-Hand-ITC-Std-Regular.otf` | Bundled story typography | Global asset; no brand copy or identity. |

Sipped ships no Red Bull product catalogue, brand marks or product image assets. Red Bull brand
identification is textual and uses Sipped-owned interface styling; no product visuals or remote
marketing data are bundled.

## Test inventory and gaps

| Existing suite | Tests | Current coverage | Multi-brand additions |
| --- | ---: | --- | --- |
| `AchievementMetadataTests` | 4 | Stable IDs, categories and streak boundary | Global/per-brand/brand-specific rules and no relock on disable |
| `AchievementNotificationHistoryTests` | 3 | Silent baseline, one-shot unlock and import rebaseline | Identity migration and scoped route history |
| `AchievementNotificationIntegrationTests` | 4 | Preferences, permission and delivery errors | Versioned payload and exact route validation |
| `CanStoryTests` | 10 | Story/context missing data and old backup decode | Brand-scoped missing data and v13 round trips |
| `CollectionImportValidationTests` | 3 | Rating/nutrition validation and stable IDs | Proven legacy brand rules, unknown brands and conflict preview |
| `CollectionShelfFavouriteColourTests` | 3 | Stable shelf colour IDs | No brand-specific change; regression coverage only |
| `ContextInsightsTests` | 6 | Log counting, pairs and v11 context arrays | Brand and all-enabled populations |
| `ExpeditionTests` | 24 | v1 parsing, matching, geography, persistence and backup | v1/v2 brand identity and cross-brand rejection |
| `OccasionRecommendationEngineTests` | 6 | Evidence ranking and eligibility | Scope isolation |
| `PersistenceTransactionTests` | 3 | Status preservation, association invalidation and rollback | V1/V2 migration, ledger and interrupted recovery |

Missing infrastructure to add across the epic:

- Identity and registry validation suites.
- Preference and fridge-layout round trips/conflict repair.
- Generated V1 persistent-store fixtures: empty, large Monster, images, tags, achievements, expeditions and malformed/partial states.
- V1→V2 count/hash and repeated/interrupted migration tests.
- Theme resolver/contrast tests and alternate-icon state tests.
- Typed route and notification payload parsing tests.
- Cancellable search indexing, ranking and barcode conflict tests.
- Scoped statistics, achievements and expedition compatibility tests.
- Backup v1–v13 round trips for complete-app, one-brand and preferences-only exports.
- A UI-test target with isolated stores for onboarding, fridge editing, switching, disabled routes, theme/icon selection and import previews.

## Performance baseline ownership

The integration gate immediately before #40 records the pre-fridge Release baseline, attached to the final pre-UI child PR (#39) and retained in `docs/MULTI_BRAND_PERFORMANCE_BASELINE.md`. #54 owns the final comparison; neither issue may substitute Debug timings.

The baseline records hardware, OS, build commit, fixture hash, sample count, p50/p95 and trace location for cold/warm launch, collection render/scroll, Random, Stats, search, theme switch, import and steady-state memory. It covers Monster-only, a user-created Red Bull collection and the synthetic 1,000-record/two-brand fixture. Repeated measurements use the same connected iPhone/simulator model, Release configuration and fixture. The report also records unsupported or unavailable gates rather than silently omitting them.

## Red Bull user-managed collection boundary

Red Bull has no bundled/default Collection listings. Enabling the brand starts with an empty
collection, and each visible drink is a `Can` the user creates or explicitly imports. Existing Red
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
| `Models/CollectionExportFormat.swift` | v1–v12 collection archive, validation, duplicate preview and restore | #35, #36, #53 |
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
| 15 | #48 | Scope-partitioned stats and completion presentation | #43, #44 |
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
