# Brand-scoped Expeditions

The public JSON field, schema, example, validation, and legacy-v1 contract is maintained separately
in [Expedition Pack Format](EXPEDITION_PACK_FORMAT.md). This page covers runtime brand behaviour.

Expeditions are brand-specific while Home Base remains a global, local-only wording preference.
Opening Expeditions from a brand collection shows only packs whose local-owner `brandIDRaw` matches
that brand. The pack list, replacement candidates, active state, drink-link picker, automatic
matching and Global Drink Links screen all use the same explicit owner context.

## Source identity and local ownership

An imported pack has two deliberately separate brand identities:

- `ExpeditionPackDocument.brandID` and each `globalDrinkKey` prefix identify the portable pack
  source, such as `red-bull`;
- persisted pack, item and association `brandIDRaw` values identify the selected local brand that
  owns the imported data, which may be a user-created UUID; and
- the saved brand's editable display name is presentation only and never establishes either
  identity.

When a source is first imported into a UUID-backed brand, Import Preview names both identities and
the user explicitly confirms the assignment. Sipped then permits only that source/owner pairing
while a related pack or saved association exists. A source cannot silently move to another owner,
and one owner cannot silently accept a different source. Removing every related pack and Global
Drink Link releases the assignment so a later import can establish a new one explicitly.

## Independent active packs

`ExpeditionPack.isActive` remains part of the existing SwiftData model, so this change requires no
new persistent-store migration. Its uniqueness rule is now per stable brand ID:

- activation changes only packs belonging to that persisted brand;
- every saved brand can have one active pack at the same time;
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
grammar. Display names, aliases, titles, country fields and old display `brand` strings are not
identity evidence. Unresolved or mixed legacy documents cannot enter a brand selector. Sipped now
bundles no expedition documents; every current pack is explicitly imported by the user.

## Links and matching

The link picker lists only tracking records owned by the current local brand. Saved and automatic
associations keep the canonical `globalDrinkKey` unchanged while storing the local owner in
`brandIDRaw`; a usable link therefore requires the association and linked `Can` to share an owner,
not for the canonical key prefix to equal a local UUID. The brand-scoped UI prevents offering an
invalid cross-owner choice in the first place. Unknown or unproven legacy items remain visible in
storage but cannot silently match by display name.

## Backup compatibility

Backup v15 records each expedition `brandIDRaw` as its local owner while retaining canonical source
provenance in the existing `globalDrinkKey`. No additional JSON field is required. Backups v13 and
v14 remain readable under their original rule that owner and source were the same value.

`activePackInstanceIDsByBrand` maps each local owner ID to its active pack instance ID. The old
`activePackInstanceID` scalar remains decodable for v13 compatibility. During merge restore:

- each valid incoming selection affects only its matching pack brand;
- brands absent from the incoming map preserve healthy local selections;
- stale or contradictory IDs never clear local state; and
- a legacy scalar is applied only to the proven brand of the referenced pack.

The frozen pre-migration v12 safety archive and existing v13/v14 files are unchanged.
