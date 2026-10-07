# iCloud sync data contract

- Status: **normative implementation contract**
- Applies to: GitHub issues [#145](https://github.com/gale-k/Sipped/issues/145),
  [#146](https://github.com/gale-k/Sipped/issues/146),
  [#150](https://github.com/gale-k/Sipped/issues/150) and
  [#233](https://github.com/gale-k/Sipped/issues/233)
- Investigation: [#144](https://github.com/gale-k/Sipped/issues/144)
- Last reviewed: 16 August 2026

## Authority and scope

This document is the source of truth for which Sipped data will use managed SwiftData
synchronisation through the user's private CloudKit database and which data must remain local to an
individual installation. Later implementation issues must update this contract before changing a
classification or user-facing policy.

In this document:

- **Synchronised source** means durable user-authored data that will be represented in the
  CloudKit-backed V4 store and converge between an iPhone and Mac using the same iCloud account.
- **Device-local** means durable data that must never be placed in the CloudKit-backed store.
- **Derived** means a value recomputed from synchronised source data rather than separately stored in
  CloudKit.
- **Reference** means app-bundled data that ships with Sipped and is not user data.
- **Recovery artefact** means a local or user-exported snapshot used for rollback or point-in-time
  recovery. CloudKit is synchronisation and is not a recovery archive.

Issues #147–#153 implement the V4 representation, preference split, explicit
capability/configuration, existing-user adoption, remote reconciliation, asset policy and
cloud-aware restore described here. Production promotion and internal TestFlight verification are
tracked by #154. The deferred offline, account-change, quota/storage, reinstall and cross-device
backup/restore matrix is tracked by #171 and remains a public-release gate.

## Product policy

### Enabling sync

Sipped must not silently enable iCloud sync for any existing installation.

1. An existing installation remains on its preserved local V3 or V4 store until the user starts the
   explicit adoption flow.
2. Adoption explains that this device will become the initial authoritative source, creates and
   verifies a safety backup, then seeds a fresh CloudKit-backed V4 store.
3. A new installation asks whether to use iCloud or keep data on that device before creating user
   content. Choosing iCloud starts initial hydration; it must not seed an apparently empty cloud
   store merely because the first import has not finished.
4. Choosing **Keep on This Device** creates or retains an explicitly local store with CloudKit
   disabled. Later adoption remains available.
5. Cancelling before verified cutover leaves the original local store authoritative and unchanged.

Once adoption succeeds, Settings must not present a lightweight switch that reopens the same store
with CloudKit disabled. Sipped's first sync release will not offer an in-place post-adoption opt-out:
disabling iCloud in system settings pauses synchronisation while the local replica remains usable. A
future **Leave iCloud** feature would require a separate, explicitly verified cloud-to-local copy and
is outside this epic.

### Account ownership

Cloud data belongs to one iCloud account. Sipped must never automatically merge data associated with
different accounts.

- The installation records only the minimum device-local account/adoption marker needed to detect a
  change. It does not export account identifiers or credentials.
- Active adoption pauses when account ownership becomes indeterminate. After verified cutover, a
  complete cached replica may remain readable and editable offline, but no different account is
  accepted until its fingerprint is confirmed.
- A confirmed sign-out, restriction or different fingerprint quarantines the mounted cloud store
  and restores the preserved local content and portable preferences before further edits.
- The user may sign back into the original account, export the locally available snapshot, or start a
  separately confirmed adoption for the new account.
- A local replica from one account is never treated as seed data for another account without an
  explicit preview and confirmation.

### Offline-first behaviour

The CloudKit-backed store remains a local persistent store. Ordinary reads and writes continue while
offline or while CloudKit is temporarily unavailable. Sipped reports that the edit is saved locally
and that synchronisation is delayed; it never discards a local edit solely because upload failed.

The app must not claim that a save has reached every device. Managed CloudKit imports and exports run
asynchronously under system control.

## Persistent data inventory

### SwiftData records

All fields of a synchronised model follow the model's classification unless a row below explicitly
states otherwise.

| Current record or value | Target classification | Reason and downstream rule |
| --- | --- | --- |
| `Can` tracking record | Synchronised source | One physical tracking entry is user data. V4 gives every record an immutable `syncID`; `backupID` is retained for backup compatibility but is not sole sync identity. |
| Can name, aliases and manually stored barcodes | Synchronised source | User-edited identity and lookup data must follow the record. |
| Can `brandIDRaw` and `catalogueDrinkIDRaw` | Synchronised source | These associate the record with stable brand/catalogue identity without collapsing separately logged cans. |
| Can status, favourite and Buy Again value | Synchronised source | These are core collection state and must converge across devices. |
| Can ratings, notes, story, Story/Texture applicability | Synchronised source | User-authored content and per-record applicability must converge. |
| Can dates and price/nutrition/size overrides | Synchronised source | They are the source for history, spend and nutrition derivations. |
| Can shelf names, context tags, occasions, moods, temperature and size | Synchronised source | These are durable user classifications attached to one record. |
| Canonical stored can photo and `photoRevision` | Synchronised source | The stored photo payload—not a thumbnail—uses external binary storage in V4. New imports use the bounded cross-platform contract in [iCloud Photo Asset Contract](ICLOUD_SYNC_PHOTO_ASSETS.md). |
| `Tag` definition and nutrition/completion values | Synchronised source | Tags are user-managed taxonomy. V4 uses stable identity plus canonical `(kind, brand, normalised name)` reconciliation. |
| Can–tag relationships | Synchronised source | Relationships are part of collection meaning. Views must tolerate them arriving after either record. |
| `ExpeditionPack` and active state | Synchronised source | Installed user expedition state follows the user. One-active-pack-per-brand is enforced by deterministic reconciliation rather than `.unique`. |
| `ExpeditionItem` | Synchronised source | Imported items and user notes are durable expedition data with immutable V4 sync identity. |
| `GlobalDrinkAssociation` | Synchronised source | Manual/automatic links and unresolved state follow the user; conflicting links remain unresolved rather than silently retargeted. |
| `DrinkFamily` | Synchronised source | Exact catalogue tuples or explicit UUIDs identify one same-brand underlying drink; mutable names, barcodes and photos never establish identity. |
| `PackagingVariant` | Synchronised source | Stable variant ID, label, optional period/year, market, note, order, archive state and mutation clock are durable collector metadata. |
| `PackagingVariantLink` | Synchronised source | A scalar Can/family/variant assignment follows the user. Partial hydration retains its IDs and renders a neutral downloading state instead of clearing intent. |
| `SmartShelfMutation` (V10) | Synchronised source | Explicitly saved private search/filter recipes, stable shelf/event UUIDs, order and deletion markers; [conflict and backup contract](SAVED_SMART_SHELVES.md). Unsaved queries and working variations stay transient. |
| SwiftData `PersistentIdentifier` | Device-local implementation identity | A local object identifier is valid only inside one store. It must not be exposed as cross-device identity. |

Drink history and consumption logs are not separate records in the current architecture. Their source
is the synchronised `Can` status and date fields. Separately logged cans remain separate even when
they share a `backupID`, catalogue drink, name, barcode or date.

V5 is additive over V4: it opens the established store in place, reuses every unchanged V4 model
type, and adds only the three packaging entities. Migrating an existing store creates no inferred
families, variants or links. Logical duplicate and ownership rules are reconciled in code because
CloudKit-backed Core Data models cannot use uniqueness constraints. See
[Packaging variants](PACKAGING_VARIANTS.md).

Initial adoption and explicitly reviewed additional-local-data recovery include the resolved V5
packaging graph in their insert-only preflight and verification hash. An incomplete or conflicting
family, variant or assignment fails before it can overwrite cloud content; unrelated cloud records
remain untouched.

V6 extends each family with its canonical shared name, aliases, overall/taste ratings and flavour
tag IDs. The V5→V6 migration is lightweight; existing V5 families begin unseeded and application
reconciliation selects the earliest linked Can deterministically before projecting that profile to
all family members. Physical status, dates and packaging/context values remain separate Can data.

V7 adds an optional shared Can Story to each family. Nil keeps stories package-specific; a value
projects to every resolved family member and newly linked package. V7 retains the frozen model
`isDeleted` fields for additive CloudKit migration, adds separate durable `isTombstoned` fields for
live deletion, and keeps v16's JSON `isDeleted` key as the portable backup contract.

### Brand preference document

The preserved `brand-preferences-v1.json` source mixed the following two classes. Issue #148 split
them without resetting either class: portable brand intent now lives in
`portable-brand-preferences-v1.json`, while startup and navigation live in the explicitly local
`device-local-preferences-v1.json`.

| `BrandPreferencesDocument` value | Target classification | Reason |
| --- | --- | --- |
| `BrandPreference.brandIDRaw` | Synchronised source | Stable user-brand identity and future portable-record key. |
| Enablement, fridge visibility and logical order | Synchronised source | Long-term collection organisation should match on iPhone and Mac. |
| Per-brand theme, can design and secondary colour | Synchronised source | User visual customisation is portable intent. |
| Per-brand Story and Texture presentation | Synchronised source | User-managed brand behaviour is expected to follow the user. |
| Display name, colour, symbol, emoji and description | Synchronised source | These define a user-created brand. |
| Retired `defaultShelfStyleRaw` | Synchronised source | Preserve downgrade and historical compatibility with its owning brand. |
| Brand `createdAt` and `updatedAt` | Synchronised source | These support deterministic identity/conflict handling. |
| `lastOpenedBrandIDRaw` | Device-local | It describes the last navigation state of one window/device. |
| `startupModeRaw` | Device-local | Startup and resume behaviour may differ between a phone and Mac. |
| `lastNavigationSnapshot` | Device-local | Routes, selections and window restoration must not move between devices. |

The current whole-file compare-and-swap protection remains valuable for local migration, but the
portable target must use independently editable records or small versioned documents so one
unrelated preference cannot overwrite another device's change.

### Fridge layout

| Value | Target classification | Reason |
| --- | --- | --- |
| `fridge-layout-v1.json` format/layout versions | Synchronised source metadata | Versioning is required to interpret the portable document. |
| Brand shelf, slot and span placements | Synchronised source | Coordinates are logical rather than pixel-based and already adapt to iPhone and Mac rendering. |
| Rendered pixel positions and current geometry | Derived and device-local | They depend on the active window, platform and accessibility environment. |

A fridge reorder is one complete, versioned layout operation. Conflicting reorders select the latest
valid complete revision; element-wise merging must not manufacture duplicate or invalid placements.

### UserDefaults and encoded preference data

This table is exhaustive for production keys found in the current repository. #148 may change their
representation but must preserve their values and target classifications.

| Storage key | Target classification | Reason |
| --- | --- | --- |
| `defaultEstimatedPrice` | Synchronised source | Long-term collection default used for derived spend. |
| `defaultCanSize` | Synchronised source | Long-term collection default. |
| `brandDefaults.v1` | Synchronised source | Per-brand price and size defaults. Split into stable per-brand values in #148. |
| `sippedAppTheme` | Synchronised source | Global visual theme is portable user intent. |
| `sippedThemeMode` | Synchronised source | Constant/per-brand theme choice is portable user intent. |
| `sippedImageTintEnabled` | Synchronised source | Theme customisation follows the user. |
| `sippedImageTintIntensity` | Synchronised source | Theme customisation follows the user. |
| `fridgeHomeStyle` | Synchronised source | The chosen fridge design is portable user intent. |
| `collectionShelfViewEnabled` | Synchronised source | Collection presentation explicitly belongs to the portable collection contract. |
| `collectionShelfFavouriteColour` | Synchronised source | Collection customisation follows the user. |
| `showFlavourTagCloud` | Synchronised source | Long-term statistics presentation choice. |
| `flavourTagCloudDisplayStyle` | Synchronised source | Long-term tag-cloud presentation choice. |
| `showWishlistFeatures` | Synchronised source | Product visibility preference follows the user without changing stored Wishlist records. |
| `expeditions.homeBaseLocationID` | Synchronised source | Home Base changes expedition meaning and should match across devices. |
| `contextTagCatalogue` | Synchronised source | User-created mood and occasion presets are portable source data. |
| `dailyAppearanceEnabled` | Synchronised source | The user's choice to enable daily appearance follows the user. |
| `sippedShareCardTheme` | Synchronised source | Persistent export-card customisation is portable user intent. |
| `sippedShareCardAppearanceMode` | Synchronised source | Persistent export-card customisation is portable user intent. |
| `sippedAppearanceMode` | Device-local | System/light/dark preference may deliberately differ by device. |
| `drinkDetailHeaderLayout` | Device-local | Header density is form-factor-specific presentation. |
| `sippedReduceBackgroundMotion` | Device-local | This is an accessibility/presentation choice for one device. System accessibility settings remain authoritative. |
| `fridgeHomePresentation` | Device-local | Fridge-versus-list presentation may differ by screen and input method. |
| `dailyAppearanceState` | Device-local | Generated recent bundles are cache/state, not the user's enablement choice. |
| `selectedSippedAppIconID` | Device-local | Alternate icons are applied by each operating system and platform support differs. |
| `achievementNotifications.normalEnabled` | Device-local | Each device owns whether it delivers ordinary achievement notifications. |
| `achievementNotifications.sillyEnabled` | Device-local | Each device owns whether it delivers Silly achievement notifications. |
| `achievementNotifications.history.document` | Device-local | Delivery suppression/history is installation-specific and must not race between devices. |
| `achievementNotifications.history.handledIDs` | Device-local legacy state | Retained only for local migration compatibility. |
| `achievementNotifications.history.version` | Device-local metadata | Versions the local notification-history document. |
| `launchLoading.estimatedDuration` | Device-local cache | It is an estimate measured from one device's launch performance. |

System notification authorisation is owned by the operating system and remains device-local. Future
CloudKit account, hydration, last-activity and adoption markers are also device-local operational
metadata and must not enter backups.

### Local files, caches and recovery artefacts

| Store or artefact | Target classification | Reason |
| --- | --- | --- |
| `tracking-activity-v1.json` | Device-local | Recent activity drives local notification/audit behaviour and is capped at 500 events. |
| `DrinkThumbnails` cache | Device-local, regenerable | Thumbnails are derived from the synchronised canonical photo and may be recreated after hydration. |
| In-memory detail, stats, achievement and snapshot caches | Device-local, regenerable | These are performance projections over source records. |
| Barcode comparison indexes and Open Food Facts response cache | Device-local, in-memory and regenerable | Canonical lookup keys and bounded provider replies are advisory; accepted facts use the existing Can fields. |
| `sipped-v1-to-v2-ledger.json` and future adoption ledgers | Device-local recovery metadata | They describe one installation's transition and may contain local store evidence. |
| `sipped-v1-safety-backup-manifest.json` | Device-local recovery metadata | It verifies the automatic local safety archive. |
| V1 safety ZIP and `recovery/v1-store.json` | Device-local recovery artefact | It preserves the pre-migration local store and is not a normal cloud record or user backup. |
| User-created v13 or later ZIP backup | User-controlled recovery artefact | Manual backups remain available and may be saved wherever the user chooses; Sipped does not automatically upload them to its CloudKit database. |
| Temporary generated export URL | Device-local and temporary | It exists only long enough to hand the file to the system share/export flow. |
| UI-test stores, fixtures, previews and migration staging stores | Explicitly local | Automated or recovery data must always use `cloudKitDatabase: .none`. |

Temporary form drafts, filters, selections, search queries, scroll positions, sheets, pending routes
and animation state remain in memory unless an existing device-local restoration contract explicitly
persists them. They must never become CloudKit records.
Barcode camera/request state, unsaved product suggestions, source attribution and calculation context
are also transient. Accepted barcode, single-can size and nutrition facts reuse existing Can fields;
see [barcode persistence](BARCODE_PERSISTENCE.md).

### Derived and reference data

| Data | Classification | Source or rationale |
| --- | --- | --- |
| Statistics, charts, counts and estimated totals | Derived; do not sync separately | Recompute from synchronised cans, tags and portable defaults. |
| Achievement completion/progress | Derived; do not sync separately | Recompute from synchronised collection source records. |
| Achievement notification delivery state | Device-local | It is delivery bookkeeping, not achievement progress. |
| Fridge stock summaries and favourite badges | Derived; do not sync separately | Recompute from cans and portable fridge/brand preferences. |
| Bundled catalogue packs and definitions | Reference; do not sync | They ship with the application and are not user-owned state. |
| Imported expedition source file | Outside Sipped after import | The resulting expedition records sync; the original Files document is not copied into CloudKit. |
| Future user-imported catalogue definitions | Synchronised source when implemented | User-added reference definitions need dedicated stable records; no such persistent provider exists today. |

## User-facing sync states

Sipped must use language that distinguishes a successful local save from observed CloudKit activity.
The following states are the minimum contract for the future Settings and hydration interfaces.

| State | Required behaviour | Suggested primary copy |
| --- | --- | --- |
| Local only | Use an explicitly local store and offer adoption without pressure. | **Saved on this device** |
| Preparing adoption | Preserve V3, create/verify the safety backup and build V4 without uploading. | **Preparing your Sipped data** |
| Confirming authority | Explain that this device will seed the first cloud copy. Require an explicit choice. | **Use this device as the starting copy?** |
| Seeding | Keep the original local store available; show cancellable/resumable progress where technically safe. | **Adding your Sipped data to iCloud** |
| Initial hydration | Do not present empty onboarding or seed defaults. Render records progressively and tolerate delayed relationships/assets. | **Restoring from iCloud** |
| Available | Continue local-first operation. Last activity is evidence, not a global-completion guarantee. | **iCloud sync is on** |
| Offline or transiently delayed | Save locally, retain edits and retry under system control. | **Saved on this device · Sync delayed** |
| Signed out or iCloud disabled | Keep the local replica usable and provide a route to system settings. Do not delete or reseed. | **iCloud sync unavailable** |
| Quota full | Preserve local edits and manual export; explain that other devices may not receive changes. | **iCloud storage is full** |
| Account changed | Pause adoption/reconciliation before any cross-account write and require explicit recovery choice. | **iCloud account changed** |
| Partial photo | Show the record and metadata immediately with a non-blocking placeholder/retry state. | **Photo is still downloading** |
| Recoverable failure | Keep the old store and verified backup; permit retry or rollback. | **Sync setup paused** |

## Settings contract

The future iCloud Settings section must show:

- whether this installation is local-only, adopting, hydrating, available, delayed, paused or failed;
- the current account availability without displaying or exporting a private account identifier;
- the last observed successful import or export activity, clearly labelled **Last iCloud activity**;
- whether local changes are waiting when that information is available;
- an adoption action for a local-only installation;
- retry, system-settings or recovery actions appropriate to the current state;
- access to manual Backup & Restore regardless of sync state; and
- concise explanations that offline edits remain saved locally.

It must not show **Sync now**, **Fully synced**, or an exact global pending-record count unless the
managed framework can truthfully prove that statement. A timestamp is observation, not a guarantee
that every peer has received every change.

## Initial hydration and partial data

- A new cloud-backed installation starts in hydration, not in empty-collection onboarding.
- The first empty fetch is not evidence that the CloudKit private database is empty.
- Base records may render before relationships. Missing tags, expedition links, packaging
  definitions or brand preferences use neutral fallbacks and update when the related record arrives.
- Can metadata may render before its photo asset. Lists and editors must not block on asset download.
- User edits made during a temporary delay remain local source changes and are exported later.
- Default-brand or catalogue seeding must not run merely because remote import has not populated the
  local replica yet.

## Conflict and deletion policy boundary

These product outcomes are implemented by issue #151 and documented in
[iCloud remote-change reconciliation and edit conflicts](ICLOUD_SYNC_RECONCILIATION.md):

- the immutable V4 `syncID`, not `backupID`, determines whether two cans are the same record;
- separately created records remain separate;
- canonical duplicate tags are rewired before a redundant tag is removed;
- expedition active-pack conflicts resolve deterministically;
- edits opened against an older revision are detected before save;
- non-overlapping field changes may merge automatically;
- overlapping edits require Review, Keep Mine or Use Remote;
- deletion wins over editing the deleted record; an active draft may be recreated as a new record;
- reconciliation is idempotent; and
- temporarily incomplete relationships do not trigger destructive repair while hydration is active.

## Backup, import and export policy boundary

Manual backups remain available after iCloud adoption. Their purpose is recovery from propagated
deletions, unwanted edits, account problems and migration failures.

Every export surface must use this exact description:

> Data currently available on this device.

It may add the export timestamp and the last observed iCloud activity. It must not claim to wait for
global synchronisation because managed CloudKit provides no reliable global-completion operation.

While sync is active:

- merge remains the safe default and always has a preview;
- stable V4 sync identity is preserved through backup round trips;
- replace is explicitly destructive because its deletions may propagate to other devices;
- replace requires a new recovery checkpoint and stronger confirmation;
- imports never include or change iCloud account credentials, adoption state or temporary sync
  metadata; and
- the current V3/v13 backup contract remains readable until a separately versioned successor is
  implemented and tested.

## Platform boundary

- iPhone and macOS are the supported devices for the first iCloud sync release and must use the same
  confirmed private CloudKit container.
- Their navigation, window restoration, app icon, accessibility and form-factor presentation remain
  independent.
- iPad shares the iOS executable and entitlement but selects an explicit local V4 configuration.
  It must not join the private database until it has its own verification matrix.
- visionOS is deliberately excluded from the first sync release. Until it has a full
  verification matrix, its application store must be explicitly local and must not discover the
  CloudKit container automatically.
- Tests, previews, fixtures, migration staging, rollback and recovery stores are local on every
  platform.

## Current implementation differences

These are expected gaps, not permission to implement later issue scope in #146:

| Current behaviour | Target contract | Owning issue |
| --- | --- | --- |
| A separate CloudKit-compatible V4 defines immutable sync IDs, optional/defaulted storage, a two-phase V3 representation seam and application-level reconciliation. The adoption ledger now selects only a verified fresh V4 store. | Keep the preserved V3 store outside the V4 migration plan and retain it for rollback. | #147 and #150 complete |
| `portable-brand-preferences-v1.json` and `device-local-preferences-v1.json` now split the preserved combined source. | Portable brand records and local navigation storage are separate; deterministic V4 records are ready for adoption. | #148 complete |
| Portable UserDefaults now have independently keyed V4 value records; `BackupAppSettings` still includes some target-local notification, appearance and layout state. | V4 capture excludes device-local values; issue #153 owns the separately versioned backup change. | #148 complete; #153 |
| The shared iOS/macOS entitlement and explicit private `SippedCloudV4` configuration exist. Verified adoption selects it only on iPhone and macOS; every nonproduction, iPad and visionOS store remains `.none`. | Promote only after an additive schema review and explicit approval; verify the signed internal TestFlight archives. | #149 and #150 complete; #154 |
| V1→V3 migration opens one local store after verifying a V1 safety ZIP. Adoption preserves that store and seeds a fresh V4 cloud replica through a resumable verified flow. | Keep the V3 evidence and current verified v13 safety ZIP after cutover and rollback. | #150 complete |
| Restore already preserves duplicate `backupID` records and previews changed records. | Reuse these semantics with V4 sync identity and cloud-aware checkpoints. | #150, #153 |
| Revision-aware, idempotent remote reconciliation observes successful managed imports; can forms three-way merge non-overlapping changes and review overlapping edits, while delete wins without reusing the deleted sync identity. | Retain live conflict evidence and finish deferred resilience verification before public release. | #151 and #168 complete; #171 |
| iOS and macOS now share bounded ImageIO normalisation; thumbnails stay local, delayed assets have placeholders/retry, and managed-export failures preserve local bytes. | Retain cross-device hydration evidence; quota-recovery remains a public-release gate. | #152 complete; #171 |
| Backup v16 preserves stable sync IDs and packaging graphs, warns when sync is active and requires verified recovery checkpoints for replacement. | Retain manual ZIP backup after sync; verify cross-device restore behaviour before public release. | #153 and #233 complete; #171 |
| The Development schema and live iPhone/macOS baseline are verified; Production remains unpromoted and no TestFlight candidate has been uploaded. | Perform additive Production promotion and signed internal TestFlight verification, while #171 remains the public-release gate. | #154 |

## Acceptance map for issue #146

- Every current durable model, JSON document, UserDefaults key, cache and recovery artefact is
  classified above.
- Every classification has a reason and an owning downstream rule.
- Opt-in, local-only and post-adoption policies are explicit.
- Offline, signed-out, quota-full and delayed behaviour is defined.
- Account changes pause before cross-account writes and never merge automatically.
- Initial hydration and partial records/assets have explicit non-empty and non-blocking behaviour.
- Source records are separated from statistics, achievement and display derivations.
- Later issues have a normative contract and explicit boundaries preventing premature model, UI or
  capability work.

## Apple platform references

- [Syncing model data across a person's devices](https://developer.apple.com/documentation/SwiftData/Syncing-model-data-across-a-persons-devices)
- [Creating a Core Data model for CloudKit](https://developer.apple.com/documentation/coredata/creating-a-core-data-model-for-cloudkit)
- [Understanding `NSPersistentCloudKitContainer` synchronisation](https://developer.apple.com/documentation/technotes/tn3163-understanding-the-synchronization-of-nspersistentcloudkitcontainer)
- [The user's private CloudKit database](https://developer.apple.com/documentation/cloudkit/ckcontainer/privateclouddatabase)
- [CloudKit quota errors](https://developer.apple.com/documentation/cloudkit/ckerror/quotaexceeded)
