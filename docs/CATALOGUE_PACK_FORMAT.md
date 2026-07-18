# Catalogue Pack Format

Sipped retains a generic, versioned catalogue contract for imported data and future optional
catalogues. Both brands supported by this release—Monster Energy and Red Bull—are user-managed:
neither ships a product catalogue, and enabling either brand never creates a `Can` record.

The optional Red Bull UK expedition checklist is a separate expedition document. It is not a
catalogue pack, does not supply Collection or Shelf rows, and cannot become user tracking state
without a person explicitly creating or importing a `Can`.

## Identity and ownership

`CataloguePack` is immutable application data. Its stable identity is the pair of its open
`BrandID` and brand-local `packID`. Each `DrinkDefinition` has a catalogue-local lowercase slug;
`DrinkKey` combines that slug with the pack's brand so equal names in different brands never merge.

A definition may describe only verified, factual product metadata:

- factual name and aliases;
- edition, flavour and availability;
- supported container sizes;
- size-specific, source-dated nutrition;
- optional source-dated barcodes; and
- neutral Sipped-owned silhouette and accessible colour tokens.

Ratings, status, dates, notes, story, photos, favourite state, tags, purchase data and other personal
fields belong only to `Can`. A matching `Can` may overlay a definition at runtime, but loading or
enabling a catalogue never creates placeholder records and never rewrites user state.

## Schema version 1

The machine-readable contract is [catalogue-v1.schema.json](schemas/catalogue-v1.schema.json), and
the complete checked-in fixture is [catalogue-v1-example.json](examples/catalogue-v1-example.json).

The top-level JSON shape is:

```json
{
  "schemaVersion": 1,
  "packID": "future-energy:gb-range",
  "brandID": "future-energy",
  "catalogueVersion": "2026.1",
  "market": "GB",
  "sourceDate": "2026-07-18",
  "drinks": [
    {
      "id": "example-drink",
      "factualName": "Example Drink",
      "aliases": [],
      "edition": null,
      "flavour": null,
      "availability": "current",
      "supportedSizesMillilitres": [250],
      "nutrition": [
        {
          "sizeMillilitres": 250,
          "caffeineMilligrams": 80,
          "taurineMilligrams": null,
          "sugarGrams": null,
          "sourceURL": "https://example.invalid/product-facts",
          "verifiedOn": "2026-07-18"
        }
      ],
      "verifiedBarcodes": [],
      "visualTokens": {
        "silhouette": "standard-can",
        "primaryAccentHex": "#3355AA",
        "secondaryAccentHex": null
      }
    }
  ]
}
```

The example uses a fictional brand and invalid example source domain deliberately. It documents the
shape only and must not be bundled as product data.

## Validation rules

`CataloguePackValidator` rejects the whole pack before it reaches a collection surface when any
contract is invalid:

- `schemaVersion` must be `1`;
- brand, pack and drink identities must be lowercase slugs, and the pack ID must begin with its
  exact brand ID followed by `:`;
- the market must be an uppercase two-letter code and dates must be real `YYYY-MM-DD` dates;
- the pack must contain at least one drink with a non-empty factual name and a unique ID;
- normalised names and aliases must be non-empty and unique across the pack;
- supported sizes must be unique positive integers and each drink must contain verified nutrition;
- nutrition values must be finite and non-negative, and a declared nutrition or barcode size must
  agree with the drink's supported sizes;
- barcode values are unique within the pack, their market matches the pack and their verification
  dates are valid;
- source URLs, when present, use HTTP or HTTPS; and
- visual silhouettes are stable slugs and colours are six-digit hexadecimal values.

Supplying a `BrandDefinition` adds exact brand and expected-pack identity checks. Structurally valid
unknown brand IDs remain round-trippable, but registry readiness and capabilities decide whether a
normal user-facing surface may load them. A display name, alias or marketing phrase is never brand
identity.

## Loading and caching

`CataloguePackLoader` decodes immutable JSON and validates it before returning a pack. A future
bundled pack must be declared by the immutable brand registry and use a resource name derived from
its pack ID. `CatalogueRepository` partitions cached results and failures by `BrandID`, coalesces
concurrent requests, and invalidates one brand without disturbing another.

The current Monster and Red Bull registry definitions use `user-managed` catalogue availability,
so a bundled-catalogue request fails explicitly. This is an intentional product boundary rather
than a missing resource fallback.

## Compatibility and release checks

Catalogue identities remain in backup v13 so explicitly imported or future catalogue-local links
can round-trip without inventing definitions. Removing a catalogue resource must never remove its
overlaid `Can` records. Search and routing preserve a definition's `DrinkKey` separately from a user
record's `(BrandID, backupID)` identity.

Automated contract tests cover round trips, unknown brands, identity mismatch, duplicate names,
barcodes, nutrition, invalid dates and unavailable resources. Final release evidence is recorded in
[Multi-brand Verification](MULTI_BRAND_VERIFICATION.md).

The schema checks local structure and scalar constraints. `CataloguePackValidator` remains
authoritative for cross-field requirements such as the exact brand prefix, pack-wide uniqueness,
nutrition-size membership, and barcode ownership. The intentionally invalid
[duplicate fixture](examples/invalid/catalogue-v1-duplicate-drink.json) is rejected by that
production validator.
