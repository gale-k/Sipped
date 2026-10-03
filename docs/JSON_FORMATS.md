# JSON formats

This page is the authoritative index of every JSON document Sipped reads or writes. Public exchange
formats are stable interoperability contracts. Local documents are implementation-owned persistence
and must not be edited or distributed as restore or exchange files.

## Public exchange formats

| Format | Current version | Direction | Canonical contract |
| --- | ---: | --- | --- |
| App backup ZIP (`collection.json`) | 19 (v13–v18 restore compatibility) | Restore and export | [iCloud-aware backup and restore](ICLOUD_SYNC_BACKUP_RESTORE.md), [backup contract](MULTI_BRAND_BACKUPS.md), [v19 schema](schemas/backup-v19.schema.json) |
| Expedition pack | 2 (v1 compatibility) | Import | [Expedition pack format](EXPEDITION_PACK_FORMAT.md), [schema](schemas/expedition-v2.schema.json) |
| Catalogue pack | 1 | Decode/validate | [Catalogue pack format](CATALOGUE_PACK_FORMAT.md), [schema](schemas/catalogue-v1.schema.json) |

The JSON Schemas describe machine-checkable structure. Sipped's production decoders and semantic
validators remain authoritative for cross-field rules such as brand ownership, identity uniqueness,
attachment presence, and conflict classification. Documentation tests parse every checked-in example
through those same production paths.

Backup nutrition fields also share the [nutrition numeric contract](NUTRITION_VALUES.md): whole
numbers from 0–10,000mg caffeine, 0–100,000mg taurine, and 0–1,000g sugar, with absence and explicit
zero preserved. The same bounds apply to drink overrides and tag defaults in every readable version.

## Local documents

Brand preferences, fridge layout, tracking activity, context-tag presets, daily appearance state,
achievement history, the V1 safety manifest/recovery document, and the V1→V2 migration ledger are
documented in [Local JSON documents](LOCAL_JSON_DOCUMENTS.md). Only the portable subset explicitly
embedded in backup v19 is part of a public backup contract. The checked-in v13, v16 and v17 schemas
cover legacy boundaries; v18 adds private voice notes and v19 adds [Saved Smart Shelves](SAVED_SMART_SHELVES.md).

## Encoding rules shared by Sipped formats

- Keys are case-sensitive. Unknown object keys are ignored by Swift `Codable` and are not preserved
  when Sipped writes the document again. Smart Shelf criteria are an exception: their versioned
  bytes are retained opaquely inside the definition envelope for future-format safety.
- UUIDs use the standard hyphenated string representation. Stable raw identities such as brand,
  theme, catalogue, and achievement IDs are strings; supported unknown raw identities are preserved
  where the relevant validator permits them.
- Backup timestamps use ISO-8601 internet date-time strings. Expedition and catalogue source dates
  use strict Gregorian `YYYY-MM-DD` strings.
- `Data` values encoded inside JSON use standard padded Base64. Backup photos should normally be ZIP
  attachments rather than inline `photoBase64` values.
- Omitted optional properties and explicit JSON `null` both decode as absent where a field is
  optional. Exporters omit absent optionals.
- JSON object ordering and insignificant whitespace carry no meaning. Exporters sort keys and stable
  collections where deterministic output is required.

## Compatibility policy

Readers reject unsupported envelope versions rather than guessing. Backup restore accepts only an
explicitly scoped v13 through v19 ZIP containing `collection.json`; v13 is merge-only, v14 adds
stable V4 sync identity and reviewed scope replacement, and v15 separates an expedition's local
owner from the canonical source encoded in its global drink keys. V16 adds stable drink-family,
packaging-variant and per-Can assignment records, v17 adds ordered galleries, and v18 adds private
voice-note assets with tombstone metadata. V19 adds private saved-view recipes and their deletion markers. Raw JSON, scope-less archives and
versions 1–12 are unsupported. Expedition v2 still reads legacy v1 only when its Monster identity
can be proven, and catalogue v1 has no older version. Changing an existing meaning requires a
version increment; adding an optional key may be compatible because unknown keys are ignored, but
it will not round-trip through an older writer.
