# Multi-brand backups

Sipped backup version 13 is a merge-only, offline ZIP contract. The exact JSON structure is
[backup-v13.schema.json](schemas/backup-v13.schema.json); checked-in [examples](examples/) exercise
all three scopes, multiple brands, images, expeditions, conflicts, and unknown identities.

## ZIP container

Every current backup is a ZIP containing exactly one root `collection.json` plus zero or more photo
attachments under `images/`. Entries use the ZIP stored (uncompressed) method, UTF-8 paths, CRC-32,
and deterministic lexical ordering. Sipped rejects malformed paths, duplicate paths, unsupported
compression/encryption, invalid sizes or checksums, more than 10,000 entries, any entry over 64 MiB,
or an archive over 512 MiB before model mutation.

Exported photos use `images/can-<backup UUID>-<SHA-256>.bin`. The content hash distinguishes
different photos when damaged legacy data contains duplicate durable IDs and safely reuses one entry
for identical bytes. `photoFilename` must name an existing safe `images/` entry. Legacy inline
`photoBase64` remains readable; exporters prefer attachments. See the
[image JSON](examples/backup-v13-with-image.json) and matching
[Base64 fixture](examples/backup-v13-image-attachment.base64).

## Export scopes

`backupScope` has `formatVersion: 1`, a `kind`, and an optional `selectedBrandIDRaw`.

| Kind | Records and media | Expeditions/history | Personalisation |
| --- | --- | --- | --- |
| `complete-app` | Every stored brand, including disabled/unknown | All packs, associations, active selections, and exact notification identities | All brand preferences, fridge, portable app settings |
| `selected-brand` | Exact selected brand plus its scoped and referenced global tags | Selected brand packs/associations/active selection and brand-scoped history | Selected brand preference/theme only; no global app settings |
| `preferences-only` | None | None | All brand preferences, fridge, portable app settings |
| `legacy-collection` | Decoded historical collection | Historical payload only | None |

`selectedBrandIDRaw` is required and non-empty only for `selected-brand`; for other scopes it must
be absent or null. The alternate app icon, system permission state, and recent tracking activity are
device-local and excluded.

## `collection.json` envelope

| Key | Type | Required | Meaning |
| --- | --- | --- | --- |
| `version` | integer | yes | `13` for current backups. |
| `exportDate` | ISO-8601 string | yes | Backup creation timestamp. |
| `cans` | array | yes | Tracking records; empty for preferences-only. |
| `tagNutrition` | array | no | Scoped tag definitions. |
| `expeditions` | object/null | no | Installed pack state and associations. |
| `backupScope` | object/null | no | Explicit v13 scope; absent early v13 decodes as legacy collection. |
| `personalisation` | object/null | no | Portable preferences. |
| `achievementNotificationHistory` | object/null | no | Version 3 exact handled identities. |

Unknown object keys are ignored and not preserved. Missing optional keys and explicit null decode as
absent. Scope and cross-brand validation happen after decoding.

## Can records

Only `name`, `status`, and `dateAdded` are required for historical compatibility. Current exports
write the complete applicable record.

| Group | Keys and values |
| --- | --- |
| Identity | optional UUID `id`; optional raw `brandIDRaw`, `catalogueDrinkIDRaw`; optional string arrays `aliases`, `manuallyStoredBarcodes` |
| Taxonomy | arrays `flavourTags`, `editionTags`, `specialTags`; legacy `varietyTags` is accepted as edition |
| State | `status`: `Drank`, `Bought`, `Wishlist`; nullable `buyAgain`: `Would Buy Again`, `Wouldn't Buy Again`, `Unsure`; numeric `rating` 0…5 |
| Vibe ratings | nullable numbers `tasteRating`, `canDesignRating`, `chaosRating`, `emotionalAttachmentRating` |
| User content | strings `notes`, `story`; boolean `isFavourite`; arrays `shelfNames`, `contextTags`, `occasionTags`, `moodTags`; legacy nullable singular `occasionTag`, `moodTag` |
| Dates | ISO-8601 `dateAdded`; nullable `dateBought`, `dateDrank` |
| Overrides | nullable number `customPrice`; nullable integers `customCaffeineMilligrams`, `customTaurineMilligrams`, `customSugarGrams`, `customSizeMilliliters` |
| Consumption | nullable `temperature`: `Cold`, `Room Temp`, `Iced`; nullable `size`: `250ml`, `500ml`, `Mega Can` |
| Photo | nullable safe `photoFilename`; legacy nullable Base64 `photoBase64` |

Tag definitions contain required `name` and `kind` (`flavour`, `edition`, legacy `variety`, or
`special`), optional nutrition/completion integers, and optional `brandIDRaw`. Identity is stable
`(kind, brand, normalised name)`; special tags may be global.

## Expeditions in backups

`expeditions.packs` stores each stable UUID `instanceID`, `packID`, `packType`, title/location,
timestamps, notes/icon, optional `brandIDRaw`, and complete items. Each item stores item/global keys,
canonical/display brand text, aliases, availability, rarity, priority 1…5, stores, notes, order, and
optional brand raw ID. `activePackInstanceIDsByBrand` maps raw brand IDs to instance UUIDs; legacy
`activePackInstanceID` remains readable. Associations contain global key, optional target backup UUID,
last known name, `source` (`automatic`, `manual`, `restored`), resolution flag, timestamp, and brand.

This embedded representation is distinct from the public
[expedition pack import format](EXPEDITION_PACK_FORMAT.md).

Current v13 backups may contain expedition rows preserved from the original single-brand store.
When their brand fields are absent, Sipped recognises only the exact historical `monster:<slug>` or
current `monster-energy:<slug>` structural key prefixes as Monster evidence. Mixed or unproven rows
still fail closed; titles and display-brand strings are never used.

## Personalisation and history

`personalisation` version 1 may contain:

- brand preferences v1: ordered enablement/visibility/theme entries plus optional startup and
  navigation convenience state;
- fridge layout v1: logical non-negative shelf/slot placements and optional positive span; and
- app settings v1 or v2: defaults, global theme/mode/appearance/header raw values, motion/tint,
  Collection layout/favourite colour, tag-cloud and notification toggles, Home Base, and in v2 daily
  appearance/context catalogue data.

Portable app settings use required explicit fields. Embedded `dailyAppearanceStateData` and
`contextTagCatalogueData` are Base64 JSON data. History uses version 3 with exact raw achievement,
scope (`global`, `brand`, `legacy-unscoped`), and optional brand identity. See
[Local JSON documents](LOCAL_JSON_DOCUMENTS.md) for the nested contracts.

## Import preview and conflict rules

Every valid archive is analysed before changes:

1. A stable ID with equivalent complete user data and photo content is an exact match and skips.
2. Duplicate same-brand IDs are matched one-to-one against exact local records. Unmatched incoming
   records are additions. If a same-brand duplicate ID has changed data but no unambiguous exact
   counterpart, import requires recovery instead of choosing an arbitrary row.
3. A changed unique same-brand ID is a conflict; Skip is default and Replace is explicit complete-
   record replacement. The preview exposes changed field categories and before/after values.
4. A stable ID owned by another brand fails closed. Local-only records are never deleted.
5. Equivalent expedition packs skip; changed packs conflict independently; cross-brand or ambiguous
   pack identity fails. Active selection applies only to a same-brand imported pack.
6. Personalisation is opt-in for collection backups and necessary for preferences-only. Unknown or
   disabled brands remain stored and are never silently enabled.

All model changes save together. Preference stores use verified compare-and-swap writes; failure
restores and rereads exact pre-import documents. If compensation cannot be proven, writes are blocked
in an explicit recovery state. Notification history merges exact identities and is rebaselined so an
import never replays old achievements.

## Legacy versions 1–12

Historical documents are accepted only after both their version and characteristic Sipped structure
prove the legacy Monster collection; filenames or display names never establish identity.

| Version | Contract evolution |
| ---: | --- |
| 1–3 | Earliest collection envelope. The repository does not retain a finer public distinction; required historical can fields are decoded conservatively. |
| 4 | Tag nutrition, buy-again, custom price, shelves, context, temperature, and size. |
| 5 | Four optional vibe ratings. |
| 6 | Sugar nutrition; special tags also appeared during the v6 era. |
| 7 | Custom caffeine/taurine/size and favourite state. |
| 8 | Singular occasion and mood context. |
| 9 | Stable can UUID identity. |
| 10 | Expedition state and associations. |
| 11 | Story text. |
| 12 | Multi-value occasion and mood arrays. |

Missing newer fields receive documented safe defaults; the importer does not infer a brand for a
non-Sipped JSON object. The automatic pre-migration safety archive deliberately freezes the portable
document at v12 and additionally includes a private lossless recovery document. It is not a normal
v13 export and remains independent of this evolving contract.

## Examples and verification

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
