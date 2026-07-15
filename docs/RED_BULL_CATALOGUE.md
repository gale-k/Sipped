# Red Bull UK Catalogue

Sipped bundles red-bull:gb-current-range as an immutable, offline catalogue pack. Version
2026-07-12 contains the 25 products exposed by the official
[Red Bull UK energy drink index](https://www.redbull.com/gb-en/energydrink) on 12 July 2026.
The pack must be reviewed against that primary source again immediately before release.

## Identity and data boundary

Every definition uses the stable composite identity red-bull:<catalogueDrinkID>. Display names,
flavours and availability may be refreshed without changing that identity. A catalogue definition
contains factual metadata only and is never a collection or consumption record. Enabling Red Bull
creates no Can rows; later collection work overlays an optional user record by DrinkKey.

The version-one IDs are:

original, zero, sugarfree, summer-edition, summer-edition-sugarfree,
cherry-edition, apple-edition, apple-edition-sugarfree, peach-edition,
peach-edition-sugarfree, ice-edition, ice-edition-sugarfree,
lilac-edition-sugarfree, pink-edition-sugarfree, blue-edition,
blue-edition-sugarfree, red-edition, tropical-edition, coconut-edition,
coconut-edition-sugarfree, green-edition, green-edition-sugarfree,
apricot-edition, ruby-edition, and ruby-edition-sugarfree.

The bundled order is also versioned. Exact-ID validation rejects a missing, additional, duplicate,
or reordered definition before onboarding can enable the brand.

## Factual sources

Names, flavours, availability, explicitly listed sizes and product-level nutrition links come from
the UK index and official product pages. The official UK caffeine and sugar answers support 80 mg
of caffeine and 27 g of sugars per 250 ml for sugared products. Zero and Sugarfree definitions
retain the official “without sugars” distinction by omitting a numeric sugar value rather than
inventing 0 g.

The site contains a few inconsistent labels. Sipped stores the visible individual product page as
canonical and may retain the other official form as an alias:

- Pink Edition Sugarfree uses **Wild Berries**, with **Forest Fruits** retained as an alias.
- Green, Coconut and Apricot punctuation variants are aliases.
- Apple Sugarfree remains Apple despite an inconsistent HTML title.
- Ice uses the correctly spelt visible **Iced Vanilla Berry** label.
- Peach Sugarfree uses **White Peach**, not the typo present in one Q&A page.
- Red Edition has a verified 250 ml nutrition serving but no separately stated available-size
  list, so its supported-size array remains empty.

No third-party nutrition, barcode or availability data is bundled. Verified barcodes are empty
until a primary source supports them.

## Visual and legal boundary

The catalogue contains no remote assets, product photographs, copied logos, can artwork or
marketing copy. Each product uses an original Sipped slim-can silhouette token plus accessible
neutral accent colours. Brand identification always remains textual.

## Optional checklist

red-bull:uk-current-range is a Sipped-owned expedition checklist derived from the same 25 stable
IDs. It is not an official Red Bull expedition; no official UK collection checklist was found.
Installation is optional, creates only explicitly Red Bull-scoped expedition rows, and never creates
collection drinks. The bundled checklist uses expedition schema version 2 with the explicit
`red-bull` brand ID, so it cannot appear in or replace a Monster pack. See
[Brand-scoped Expeditions](BRAND_EXPEDITIONS.md) for activation and compatibility rules.
