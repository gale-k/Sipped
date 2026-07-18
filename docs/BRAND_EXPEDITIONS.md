# Brand-scoped Expeditions

The public JSON field, schema, example, validation, and legacy-v1 contract is maintained separately
in [Expedition Pack Format](EXPEDITION_PACK_FORMAT.md). This page covers runtime brand behaviour.

Expeditions are brand-specific while Home Base remains a global, local-only wording preference.
Opening Expeditions from a brand collection shows only packs whose stable `brandIDRaw` matches that
brand. The pack list, replacement candidates, active state, drink-link picker, automatic matching
and Global Drink Links screen all use the same explicit brand context.

## Independent active packs

`ExpeditionPack.isActive` remains part of the existing SwiftData model, so this change requires no
new persistent-store migration. Its uniqueness rule is now per stable brand ID:

- Monster activation changes only Monster packs.
- Red Bull activation changes only Red Bull packs.
- either brand can have one active pack at the same time;
- deactivating one brand leaves every other brand unchanged; and
- malformed duplicate active rows resolve deterministically by newest import date and then stable
  instance ID until the next user selection repairs that brand.

The Collection screen asks `ExpeditionStore` for the deterministic active pack for its own brand.
It never selects the first globally active row.

## Expedition document versions

Schema version 2 requires a non-empty `brandID`. Every `globalDrinkKey` must use the same structured
brand prefix, including unknown future raw IDs. A mismatch is rejected before any existing pack is
deleted or replaced.

Schema version 1 remains a read-only compatibility input. It has no identity field, so Sipped only
resolves it to Monster when every item key independently uses the exact `monster-energy:<drink>`
grammar. Red Bull names, aliases, titles, country fields and old display `brand` strings are not
identity evidence. Unresolved or mixed legacy documents cannot enter a brand selector.

The bundled Red Bull UK checklist is schema version 2 with `brandID: red-bull`. Its 25 structured
keys belong only to the separately versioned expedition document; they are not default Collection
listings and are not validated against a bundled product catalogue.

## Links and matching

The link picker lists only tracking records from the current expedition brand. Saved and automatic
associations already validate that the key, association and linked `Can` share the same brand; the
brand-scoped UI prevents offering an invalid cross-brand choice in the first place. Unknown or
unproven legacy items remain visible in storage but cannot silently match by display name.

## Backup compatibility

Backup v13 records `activePackInstanceIDsByBrand`, mapping each proven raw brand ID to its active
pack instance ID. The old `activePackInstanceID` scalar remains decodable and newly written files
use it only for Monster compatibility. During merge restore:

- each valid incoming selection affects only its matching pack brand;
- brands absent from the incoming map preserve healthy local selections;
- stale or contradictory IDs never clear local state; and
- a legacy scalar is applied only to the proven brand of the referenced pack.

The frozen pre-migration v12 safety archive is unchanged.
