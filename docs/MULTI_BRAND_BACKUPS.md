# Multi-brand backups

Sipped backup version 13 remains the readable legacy, merge-only ZIP contract and versions 14–18 remain
readable with their original identity rules. New exports use version 19. V16 introduced the
packaging-variant graph, v17 adds ordered photo attachments, v18 adds private voice notes, and v19 adds Saved Smart Shelves.
The exact v13 legacy JSON structure is
[backup-v13.schema.json](schemas/backup-v13.schema.json); checked-in [examples](examples/) exercise
all three scopes, multiple brands, images, expeditions, conflicts, and unknown identities.
The current structure is [backup-v19.schema.json](schemas/backup-v19.schema.json); the v17 photo
boundary remains documented by [backup-v17.schema.json](schemas/backup-v17.schema.json), and the v16
packaging boundary remains documented by [backup-v16.schema.json](schemas/backup-v16.schema.json) and its
[production-restorer example](examples/backup-v16-with-packaging-variants.json).

## ZIP container

Every current backup is a ZIP containing exactly one root `collection.json` plus zero or more photo
attachments under `images/` and voice-note attachments under `audio/`. Entries use the ZIP stored
(uncompressed) method, UTF-8 paths, CRC-32,
and deterministic lexical ordering. Sipped rejects malformed paths, duplicate paths, unsupported
compression/encryption, invalid sizes or checksums, more than 10,000 entries, any entry over 64 MiB,
or an archive over 512 MiB before model mutation.

V17 gallery photos use `images/photo-<attachment UUID>-<SHA-256>.bin`. Versions 13–16 use
`images/can-<Can UUID>-<SHA-256>.bin`. Content hashes distinguish different bytes and safely reuse
identical immutable entries. `photoFilename` must name an existing safe `images/` entry. Inline
`photoBase64` fields inside a v13 document remain readable; exporters prefer attachments. See the
[image JSON](examples/backup-v13-with-image.json) and matching
[Base64 fixture](examples/backup-v13-image-attachment.base64).

V18 active voice notes use `audio/voice-<Can UUID>-<SHA-256>.m4a`. The JSON stores duration,
revision, mutation revision and removal state. A tombstone has no filename or audio bytes.
Active notes must decode completely as AAC, stay within 8 MiB and five minutes, and have metadata
within 250 ms of the decoded duration. The tolerance accommodates recorder timing and AAC padding;
portable metadata remains capped at 300,000 ms. Header-only files, unusable streams, truncation and
misleading durations reject the whole archive. Background analysis and restore preflight validate
audio before any imported preferences, history or collection data change, and the commit worker
rechecks staged bytes and metadata. See [Private voice notes](PRIVATE_VOICE_NOTES.md).

## Export scopes

`backupScope` has `formatVersion: 1`, a `kind`, and an optional `selectedBrandIDRaw`.

| Kind | Records and media | Expeditions/history | Personalisation |
| --- | --- | --- | --- |
| `complete-app` | Every stored brand, including disabled/unknown | All packs, associations, active selections, and exact notification identities | All brand preferences, fridge, portable app settings |
| `selected-brand` | Exact selected brand plus its scoped and referenced global tags | Selected brand packs/associations/active selection and brand-scoped history | Selected brand preference/theme only; no global app settings |
| `preferences-only` | None | None | All brand preferences, fridge, portable app settings |

`selectedBrandIDRaw` is required and non-empty only for `selected-brand`; for other scopes it must
be absent or null. The alternate app icon, system permission state, and recent tracking activity are
device-local and excluded.

## `collection.json` envelope

| Key | Type | Required | Meaning |
| --- | --- | --- | --- |
| `version` | integer | yes | `19` for new backups; `13`–`18` remain readable. |
| `exportDate` | ISO-8601 string | yes | Backup creation timestamp. |
| `cans` | array | yes | Tracking records; empty for preferences-only. |
| `tagNutrition` | array | no | Scoped tag definitions. |
| `expeditions` | object/null | no | Installed pack state and associations. |
| `backupScope` | object | yes | Explicit validated backup scope. |
| `personalisation` | object/null | no | Portable preferences. |
| `achievementNotificationHistory` | object/null | no | Version 3 exact handled identities. |
| `packagingVariants` | object | v16+ | Families, variants and exact per-Can assignments. |
| `smartShelves` | array | v19 | Effective saved-view events and deletion markers. |

Unknown object keys are ignored and not preserved. Missing optional keys and explicit null decode as
absent. Scope and cross-brand validation happen after decoding.

## Smart Shelves in v19

Shelf events retain stable event/shelf UUIDs, generation, timestamp, deletion state and opaque
definition bytes. Both import modes union events; absence never deletes a shelf. Selected-brand
exports include only wholly single-brand recipes, while complete/preferences-only exports include
all shelves. Unsupported future criteria remain opaque and unavailable until supported. See
[Saved Smart Shelves](SAVED_SMART_SHELVES.md) for identity, scope, date and conflict rules.

Rolling date criteria (v2) and optional `fridgePinOrder` live in the existing opaque definition
payload. No new backup or SwiftData schema version is required. V1 absolute recipes retain their
semantics; absent pin metadata is unpinned. Scope projection carries pins with their selected shelf
definitions, with the same effective-event/tombstone policy. Older apps retain future criteria as
unavailable; an older app that edits a definition can omit pin metadata it does not understand.
See [Rolling dates and Fridge pins](ROLLING_PINNED_SMART_SHELVES.md).

## Can records

Every restorable record requires a durable UUID `id`, non-empty `brandIDRaw`, `name`, `status`, and
`dateAdded`. Current exports write the complete applicable record.

| Group | Keys and values |
| --- | --- |
| Identity | UUID `id`; raw `brandIDRaw`; optional `catalogueDrinkIDRaw`; optional string arrays `aliases`, `manuallyStoredBarcodes` |
| Taxonomy | arrays `flavourTags`, `editionTags`, `specialTags` |
| State | `status`: `Drank`, `Bought`, `Wishlist`; nullable `buyAgain`: `Would Buy Again`, `Wouldn't Buy Again`, `Unsure`; numeric `rating` 0…5 |
| Vibe ratings | nullable numbers `tasteRating`, `canDesignRating`, `chaosRating`, `emotionalAttachmentRating` |
| User content | strings `notes`, `story`; boolean `isFavourite`; arrays `shelfNames`, `contextTags`, `occasionTags`, `moodTags`; legacy nullable singular `occasionTag`, `moodTag` |
| Dates | ISO-8601 `dateAdded`; nullable `dateBought`, `dateDrank` |
| Overrides | nullable number `customPrice`; nullable integers `customCaffeineMilligrams`, `customTaurineMilligrams`, `customSugarGrams`, `customSizeMilliliters` |
| Consumption | nullable `temperature`: `Cold`, `Room Temp`, `Iced`; nullable `size`: `250ml`, `500ml`, `Mega Can` |
| Photos | v17 ordered `photos` array with sync/revision/order/primary/timestamps and safe filename; v13–v16 nullable `photoFilename` or Base64 `photoBase64` |
| Voice note | v18 optional `voiceNote` with revision, mutation revision, duration, tombstone state and safe M4A filename |

Tag definitions contain required `name` and `kind` (`flavour`, `edition`, or
`special`), optional nutrition/completion integers, and optional `brandIDRaw`. Identity is stable
`(kind, brand, normalised name)`; special tags may be global.

## Packaging variants in v16

`packagingVariants` has `families`, `variants` and `links` arrays. Definitions carry immutable IDs,
same-brand ownership, editable metadata, archive state and complete mutation clocks. A live link
stores the target Can `syncID`, family ID, variant ID and brand; its resolution flag must be false
in an export.

Complete backups include all active or archived non-deleted definitions. Selected-brand backups
include only definitions reachable from Cans in that archive, and preferences-only backups use
empty arrays. V13–v15 omit the key and restore physical records without assigning a variant.

Production validation rejects duplicate family identities, duplicate definition/link sync IDs,
more than one live assignment per Can, missing definitions or Cans, invalid user/catalogue family
identities, deleted or unresolved records and every brand/family mismatch before mutation. Mutable
names, barcodes and images are never identity evidence. See
[Packaging variants](PACKAGING_VARIANTS.md) for editor, CloudKit and deletion behaviour.

## Expeditions in backups

`expeditions.packs` stores each stable UUID `instanceID`, `packID`, `packType`, title/location,
timestamps, notes/icon, `brandIDRaw`, and complete items. Each item stores item/global keys,
canonical/display brand text, aliases, availability, rarity, priority 1…5, stores, notes, order, and
`brandIDRaw`. `activePackInstanceIDsByBrand` maps local owner IDs to instance UUIDs; legacy
`activePackInstanceID` remains readable. Associations contain global key, optional target backup UUID,
last known name, `source` (`automatic`, `manual`, `restored`), resolution flag, timestamp, and owner.

In v15, pack, item, and association `brandIDRaw` is the local owner ID, which may be a user-created
UUID. The exact prefix of each `globalDrinkKey` is the portable source ID, such as `red-bull`.
Every pack must contain one proven source, every item must share its pack's local owner, and source ↔
owner assignments are one-to-one across packs and associations. `monster:` is accepted only as the
historical equivalent of the `monster-energy` source. Display names and aliases never establish
either identity. A resolved association must belong to the same local owner as its target Can.

This embedded representation is distinct from the public
[expedition pack import format](EXPEDITION_PACK_FORMAT.md).

V13 and v14 backups retain their original rule that `brandIDRaw` must match the structured-key source.
V13 backups may contain expedition rows preserved from the original single-brand store.
When their brand fields are absent, Sipped recognises only the exact historical `monster:<slug>` or
current `monster-energy:<slug>` structural key prefixes as Monster evidence. Mixed or unproven rows
still fail closed; titles and display-brand strings are never used.

## Personalisation and history

`personalisation` version 1 may contain:

- brand preferences v1: ordered enablement/visibility/theme entries plus optional startup and
  navigation convenience state;
- fridge layout v1: logical non-negative shelf/slot placements and optional positive span; and
- app settings v1 or v2: legacy defaults, optional versioned per-brand overall defaults, global
  theme/mode/appearance/header/fridge-style raw values,
  motion/tint,
  Collection layout/favourite colour, tag-cloud and notification toggles, Home Base, and in v2 daily
  appearance/context catalogue data.

Fridge style stores `legacy`, `display`, or `all-brands`. The existing `display` token remains the
one-cabinet-per-brand choice, so backups created before the third option keep their selected style.

Portable app settings use required explicit fields. Embedded `dailyAppearanceStateData`,
`contextTagCatalogueData`, and `brandDefaultsData` are Base64 JSON data. History uses version 3 with
exact raw achievement, scope (`global`, `brand`, `legacy-unscoped`), and optional brand identity. See
[Local JSON documents](LOCAL_JSON_DOCUMENTS.md) for the nested contracts.

## Restore preview and conflict rules

Every readable v13–v18 archive must keep drink nutrition overrides and tag defaults within
0–10,000mg caffeine, 0–100,000mg taurine, and 0–1,000g sugar, inclusive. Missing values and explicit
zero retain their meanings. Unsafe values reject the whole archive during analysis and are checked
again before restore mutations or imported preference publication. Valid existing versions remain
compatible. Existing unsafe saved values are handled as unavailable totals without rewriting them;
see [Nutrition numeric contract](NUTRITION_VALUES.md).

Every valid archive is analysed before changes:

1. A stable ID with equivalent complete user data and photo content is an exact match and skips.
2. Duplicate same-brand IDs are matched one-to-one against exact local records. Unmatched incoming
   records are additions. If a same-brand duplicate ID has changed data but no unambiguous exact
   counterpart, restore requires recovery instead of choosing an arbitrary row.
3. A changed unique same-brand ID is a conflict; Skip is default and Replace is explicit complete-
   record replacement. The preview exposes changed field categories and before/after values.
4. A stable ID owned by another brand fails closed. Local-only records are never deleted.
5. Equivalent expedition packs skip; changed packs conflict independently; cross-owner, mixed-source,
   or ambiguous identity fails. Active selection applies only to a pack owned by that map key.
6. V15 rejects any source assigned to multiple local owners, any owner assigned to multiple sources,
   and any known association target owned by another local brand.
7. Personalisation is opt-in for data-bearing backups and necessary for preferences-only. Unknown or
   disabled brands remain stored and are never silently enabled.
8. Changed family metadata, variant metadata and physical-record assignments conflict
   independently; each defaults to Skip and exposes an explicit Replace choice.

All model changes save together. Preference stores use verified compare-and-swap writes; failure
restores and rereads exact pre-restore documents. If compensation cannot be proven, writes are blocked
in an explicit recovery state. Notification history merges exact identities and is rebaselined so a
restore never replays old achievements.

## Unsupported historical formats

Normal restore accepts only ZIP files whose `collection.json` is version 13, 14, 15, or 16 and contains
an explicit valid scope. Raw JSON, versions 1–12, future versions, and scope-less early v13 archives
fail safely before model or preference mutation. The automatic pre-migration safety archive remains
a private recovery artefact; it is not a normal user backup and is handled only by the migration
recovery system.

## Examples and verification

- [Current v16 packaging graph](examples/backup-v16-with-packaging-variants.json)
- [Minimal v13](examples/backup-v13-minimal.json)
- [Complete two-brand](examples/backup-v13-complete-two-brand.json)
- [Selected brand](examples/backup-v13-selected-brand.json)
- [Preferences-only](examples/backup-v13-preferences-only.json)
- [Expeditions](examples/backup-v13-with-expeditions.json)
- [Unknown identities](examples/backup-v13-unknown-identities.json)
- [Changed-ID conflict fixture](examples/backup-v13-changed-record-conflict.json)

Automated documentation tests parse every example with production decoders, assemble and validate
the image ZIP, reject the invalid semantic fixtures, and validate current exporter output against the
checked-in schema. Release evidence is recorded in
[Multi-brand Verification](MULTI_BRAND_VERIFICATION.md).
