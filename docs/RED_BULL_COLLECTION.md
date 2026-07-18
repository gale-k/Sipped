# Red Bull Collection

Red Bull is a user-managed brand in Sipped. It has no bundled product catalogue and enabling it
does not add default, suggested or placeholder drinks. Its Collection and Shelf contain only `Can`
records the user creates or explicitly imports.

## Record boundary

One Red Bull `Can` is one collection and tracking record and, when its status is **Drank**, one
consumption log. A new record receives the stable `red-bull` brand identity at creation. Its name,
aliases, barcode, nutrition, size, image, notes, tags and tracking state are user-owned data rather
than facts overlaid from a bundled definition.

Removing the former default listings does not delete or rewrite existing Red Bull records. Any
record that a user already created, tracked or imported remains available with its stable backup ID,
brand identity and personal metadata. Enabling, disabling or re-enabling the brand never fabricates
or removes a record.

## Collection behaviour

Red Bull uses the same searchable Collection and Shelf layouts as Monster Energy. Because both
brands are user-managed, completion is expressed as finite tracked and Drank counts rather than a
percentage against an invented current-range denominator. Duplicate visible names remain distinct
records and brand identity is never inferred from a name or image.

## Optional expedition checklist

Sipped may bundle `red-bull:uk-current-range` as an optional, Sipped-owned 25-item UK expedition
checklist. It is not a product catalogue and it never creates collection records. Installing it
creates only Red Bull-scoped expedition rows; finding a checklist item still requires the user to
create or explicitly link their own Red Bull record.

The checklist uses expedition schema version 2 with the explicit `red-bull` brand ID, so it cannot
appear in or replace a Monster pack. Its separately versioned item keys support stable progress and
links without becoming default Collection listings. See
[Brand-scoped Expeditions](BRAND_EXPEDITIONS.md) for activation and compatibility rules.

Because the checklist is labelled as a current-range snapshot, issue #54 records its primary-source
review date and release disposition in [Multi-brand Verification](MULTI_BRAND_VERIFICATION.md).

## Visual and legal boundary

Sipped bundles no Red Bull product photographs, logos, can artwork or marketing copy. Brand
identification remains textual and uses Sipped-owned interface styling.
