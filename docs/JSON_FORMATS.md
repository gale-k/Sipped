# JSON formats

This page is the authoritative index of every JSON document Sipped reads or writes. Public exchange
formats are stable interoperability contracts. Local documents are implementation-owned persistence
and must not be edited or distributed as import files. The source audit is pinned to runtime commit
`8ebaa5a`.

## Public exchange formats

| Format | Current version | Direction | Canonical contract |
| --- | ---: | --- | --- |
| App backup ZIP (`collection.json`) | 13 | Import and export | [Multi-brand backups](MULTI_BRAND_BACKUPS.md), [schema](schemas/backup-v13.schema.json), [examples](examples/) |
| Legacy collection JSON/ZIP | 1–12 | Import only; v12 safety export | [Legacy backup compatibility](MULTI_BRAND_BACKUPS.md#legacy-versions-1-12) |
| Expedition pack | 2 (v1 compatibility) | Import | [Expedition pack format](EXPEDITION_PACK_FORMAT.md), [schema](schemas/expedition-v2.schema.json) |
| Catalogue pack | 1 | Decode/validate | [Catalogue pack format](CATALOGUE_PACK_FORMAT.md), [schema](schemas/catalogue-v1.schema.json) |

The JSON Schemas describe machine-checkable structure. Sipped's production decoders and semantic
validators remain authoritative for cross-field rules such as brand ownership, identity uniqueness,
attachment presence, and conflict classification. Documentation tests parse every checked-in example
through those same production paths.

## Local documents

Brand preferences, fridge layout, tracking activity, context-tag presets, daily appearance state,
achievement history, the V1 safety manifest/recovery document, and the V1→V2 migration ledger are
documented in [Local JSON documents](LOCAL_JSON_DOCUMENTS.md). Only the portable subset explicitly
embedded in backup v13 is part of a public backup contract.

## Encoding rules shared by Sipped formats

- Keys are case-sensitive. Unknown object keys are ignored by Swift `Codable` and are not preserved
  when Sipped writes the document again.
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

Readers reject unsupported future envelope versions rather than guessing. Backward compatibility is
explicit per format: backup v13 reads structurally proven v1–v12 collections, expedition v2 reads
legacy v1 only when its Monster identity can be proven, and catalogue v1 has no older version.
Changing an existing meaning requires a version increment; adding an optional key may be compatible
because unknown keys are ignored, but it will not round-trip through an older writer.
