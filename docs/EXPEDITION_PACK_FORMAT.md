# Expedition pack format

Expedition packs are offline JSON checklists. Importing one creates or replaces an expedition pack;
it never creates collection records. The current public format is schema version 2. Version 1 remains
readable only for historical Monster packs whose identity can be proven from every drink key.

## Version 2 document

The exact machine-readable shape is [expedition-v2.schema.json](schemas/expedition-v2.schema.json),
with a complete [v2 example](examples/expedition-v2-example.json).

| Top-level key | Type | Required | Contract |
| --- | --- | --- | --- |
| `schemaVersion` | integer | yes | Exactly `2`. |
| `brandID` | string | yes | Non-empty stable raw brand ID. |
| `packID` | string | yes | Non-empty stable ID beginning with `brandID + ":"`. |
| `packType` | string | yes | `country`, `region`, `seasonal`, `limitedEdition`, `discontinued`, or `custom`. |
| `title` | string | yes | Non-empty display title. |
| `countryOrRegion` | string/null | no | Optional non-empty location label. |
| `lastUpdated` | string | yes | Real `YYYY-MM-DD` date. |
| `sourceNotes` | string | yes | May be empty. |
| `customIcon` | string/null | no | Optional display token. |
| `items` | array | yes | At least one item. |

Each item requires `itemID`, `globalDrinkKey`, `canonicalName`, `brand`, `aliases`, `availability`,
`rarity`, `priority`, `bestStores`, and `notes`. IDs, canonical names, brand labels, availability,
and rarity must be non-empty after trimming. `priority` is an integer from 1 through 5. Aliases and
stores are string arrays. Every `itemID` and `globalDrinkKey` must be unique; every global key must
begin with the exact pack `brandID` followed by `:`. Availability and rarity are intentionally open
text, not closed enums.

Sipped normalises no identity from display text. A title or item `brand` label cannot establish
source identity or local ownership. An explicit unknown `brandID` is retained, subject to the same
structural validation.

## Version 1 compatibility

[The v1 example](examples/expedition-v1-example.json) omits `brandID` and uses
`schemaVersion: 1`. Sipped accepts it only when every `globalDrinkKey` uses the app-owned current
`monster-energy:` prefix or its exact historical `monster:` predecessor. The importer then assigns
the stable Monster brand ID. Any mixed, empty, or
non-Monster identity fails closed. New files must use version 2.

## Import behaviour

Import Preview treats the document `brandID` as portable source provenance and names the selected
local destination separately. The first source-to-owner assignment requires explicit confirmation;
an established source/owner conflict fails before mutation. The stable `packID`, complete item body,
local owner and canonical source must all agree before replacement. One active pack is stored
independently per local owner. Associations retain canonical `globalDrinkKey` values, link them only
to collection records with the same local owner, and never manufacture a drink.

The invalid [mixed-brand example](examples/invalid/expedition-v2-mixed-brand.json) demonstrates a
document rejected by the production semantic validator even though JSON Schema cannot express every
brand-prefix relationship.

## Backup representation

Backup v15 embeds installed expeditions in `collection.json`. That representation additionally has
an `instanceID`, `importedAt`, `originalOrder`, local-owner `brandIDRaw`, active-pack mapping, and
association records; canonical source provenance remains in `globalDrinkKey`. It is not itself an
importable public expedition-pack file. Backups v13 and v14 remain readable with their original
identity rules. See
[Multi-brand backups](MULTI_BRAND_BACKUPS.md#expeditions-in-backups).
