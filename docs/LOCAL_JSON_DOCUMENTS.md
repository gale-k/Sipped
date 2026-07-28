# Local JSON documents

These documents are Sipped-owned persistence. Paths are inside Application Support or UserDefaults,
may change between app versions, and are not standalone import formats. Where a portable subset is
included in backup v13, the backup contract—not the local file—is authoritative.

| Document | Version | Storage | Backup v13 |
| --- | ---: | --- | --- |
| Legacy combined brand preferences | 1 | `Application Support/Sipped/Preferences/brand-preferences-v1.json` | preserved migration source; current v13 decoder compatibility |
| Portable brand preferences | 1 | `…/Preferences/portable-brand-preferences-v1.json` | complete, selected subset, preferences-only |
| Device-local startup/navigation | 1 | `…/Preferences/device-local-preferences-v1.json` | excluded from future cloud representation |
| Fridge layout | 1 / layout 1 | `…/Preferences/fridge-layout-v1.json` | complete and preferences-only |
| Tracking activity | 1 | `…/Preferences/tracking-activity-v1.json` | excluded |
| Achievement history | 3 | UserDefaults data key `achievementNotifications.history.document` | complete; selected brand subset |
| Brand overall defaults | 1 | UserDefaults data key `brandDefaults.v1` | complete and preferences-only |
| Context-tag catalogue | 1 | UserDefaults data embedded by app settings | complete and preferences-only |
| Daily appearance state | unversioned envelope | UserDefaults data embedded by app settings | complete and preferences-only |
| V1 safety manifest | 2 | `Application Support/Sipped/Recovery/sipped-v1-safety-backup-manifest.json` | excluded |
| V1 lossless recovery document | schema `1.0.0` | `recovery/v1-store.json` inside safety ZIP | excluded from ordinary backup |
| V1→V2 migration ledger | 1 | `Application Support/Sipped/Migration/sipped-v1-to-v2-ledger.json` | excluded |
| iCloud adoption ledger | 1 | `Application Support/Sipped/CloudAdoption/icloud-adoption-v1.json` | excluded |
| Managed iCloud event journal | 1 | `Application Support/Sipped/CloudAdoption/managed-cloud-events-v1.json` | excluded |
| Current v13 adoption-backup manifest | 1 | `…/CloudAdoption/SafetyBackups/sipped-v13-adoption-manifest.json` | excluded |

## Brand preferences and fridge layout

`BrandPreferencesDocument` remains the in-memory aggregate and legacy decoder. Live storage projects
its `brands` into `PortableBrandPreferencesDocument` and its optional `lastOpenedBrandIDRaw`,
`startupModeRaw`, and `lastNavigationSnapshot` into `DeviceLocalPreferencesDocument`. Each portable
brand entry contains
`brandIDRaw`, `isEnabled`, `isVisibleInFridge`, `logicalOrder`, and optional
`selectedThemeRawID`, `selectedCanDesignRawID`, and `selectedCanDesignSecondaryColourRawID`. Unknown
brand, theme, can-design, and secondary-colour raw IDs are retained. A missing can design migrates to
`classic`; a missing secondary colour migrates to `adaptive-monochrome`. Both repairs happen in
memory without changing the version-one envelope. Navigation is convenience state: if a newer route
cannot decode, only that snapshot is discarded. Existing combined files migrate to the two split
files without being deleted or rewritten.

`FridgeLayoutDocument` contains `formatVersion`, positive `layoutVersion`, and `placements`. A
placement has `brandIDRaw`, non-negative `shelf` and `slot`, plus optional positive `span`. Brand IDs
must be non-empty and unique.

All stores use sorted JSON, atomic replacement, read-back verification, and compare-and-swap
revision checks. A corrupt existing file blocks overwrite and enters explicit recovery rather than
silently replacing user choices.

## Tracking activity

`TrackingActivityDocument` contains `formatVersion: 1` and at most 500 recent `events`. Each event
has UUID `id`, `brandIDRaw`, drink `backupID`, timestamp, `kind`, `drinkNameSnapshot`, and optional
`statusRaw`. Kinds are `created`, `edited`, `deleted`, `status-changed`, `rating-changed`,
`favourite-changed`, and `note-changed`. This audit trail is device-local and deliberately excluded
from import/export so restored history does not look like new activity.

## UserDefaults JSON data

Achievement history v3 stores `version` and `handledIdentities`; each identity has
`achievementIDRaw`, `scopeRaw` (`global`, `brand`, or `legacy-unscoped`), and optional `brandIDRaw`.
Unknown achievement raw IDs survive storage. Imports merge exact scoped identities and rebaseline
notifications without replay.

The context catalogue stores `formatVersion: 1` and presets with UUID `id`, `kind` (`mood` or
`occasion`), and non-empty unique-within-kind `name`. It suggests future selections and never
rewrites strings already stored on drinks.

Brand overall defaults stores `formatVersion: 1` and unique stable-brand entries containing a
non-negative finite `estimatedPrice` and recognised `sizeRaw`. Missing Monster entries resolve
through the two historical scalar keys; missing entries for other brands use neutral starter values.

Daily appearance stores `recentBundles`. Each bundle has `dayKey`, `themeRaw`,
`detailHeaderLayoutRaw`, `collectionShelfViewEnabled`, optional
`collectionShelfFavouriteColourRaw`, and `generatedAt`. Invalid or retired options are regenerated
safely. These documents are Base64-encoded `Data` fields when included in backup app settings.

## Migration-only documents

Before opening V2 storage, Sipped writes a frozen v12 safety ZIP containing public
`collection.json`, images, and private `recovery/v1-store.json`. The recovery document records
`sourceSchemaVersion`, `collectionFormatVersion`, `capturedAt`, lossless cans/tags/expeditions/items/
associations, local record IDs, relationships, and attachment paths. Its sidecar manifest records
format/schema versions, creation time, filename, SHA-256, byte count, entity/image counts, and a
backup-ID hash. Publication occurs only after reparsing and hash verification.

The migration ledger contains version/schema IDs, state (`prepared`, `migrating`, `verified`),
attempt/timestamps, safety archive identity, before/after entity counts and independent relationship/
payload hashes, plus Base64 property-list snapshots of preserved defaults. State transitions are
atomic and verified. These forensic documents intentionally retain implementation details and must
not be treated as portable user backups.

The iCloud adoption ledger records only device-local transition evidence: random operation and
installation IDs, explicit store paths, preserved V3 hashes, current-v13 backup evidence, stable V4
identity assignments, verification hashes, a one-way account fingerprint and seed/hydration
checkpoints. Its safety-backup manifest identifies a content-hashed v13 ZIP by filename, SHA-256,
byte count, creation date and source verification hash. Both documents are atomically published and
read back before adoption advances; neither is synchronised or included in a user backup.

The bounded managed-event journal records only Core Data CloudKit setup/import/export event types,
start/end timestamps, success and error descriptions. It contains no application records. Adoption
publishes its operation checkpoint before the managed action and then matches only journalled
events that started at or after that checkpoint. The journal is atomically replaced, read back and
deduplicated so process termination cannot silently turn an unproven export or hydration into
success.

## Forward-version and corruption policy

Unsupported versions are rejected or repaired from a known-safe default according to each store's
documented role; authoritative preferences never get overwritten after an unresolved read failure.
Unknown JSON keys may decode but are not round-tripped. Unknown raw identity strings are preserved
only where explicitly stated. Public restoration must always go through `BackupRestorer`.
