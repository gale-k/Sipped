# Tags and Defaults settings

Sipped keeps drink taxonomy, context presets, and defaults as three deliberately separate concepts.

## Tags

`Settings → Tags` shows Drink Tags and Context Tags directly beneath their own headings, without intermediate destination cards. The Drink Tags area manages Edition, Flavour, and Special tags. Edition and Flavour tags are scoped to the selected brand; Special tags are global. SwiftData identity and `brandIDRaw` remain authoritative, so matching display names across brands never merge.

The Context Tags area manages reusable Moods and Occasions. The catalogue is stored as a versioned
preference document. Drink records continue storing `moodTags` and `occasionTags` string arrays.
Singular values preserved through the app's store migration or a compatible v13 archive remain
decodable without making older backup formats restorable.

Renaming or deleting a context preset does not rewrite historical drinks. Add/edit drink forms can select or remove catalogue values, and continue showing an assigned historical value even when its preset no longer exists.

## Defaults

`Settings → Defaults` shows the existing Overall Defaults and Edition Defaults controls directly beneath their own headings. There are no intermediate destination cards, and the layout change does not add fields or change storage.

Nutrition resolution remains deterministic:

1. A drink's custom nutrition value.
2. The selected Edition tag's configured value.
3. Sipped's overall built-in fallback.

Price and size continue using their existing AppStorage keys. Edition nutrition and completion totals remain on the Edition tag model.

## Backup compatibility

Drink-level context arrays remain in the collection backup payload. The optional context catalogue
is included with portable app settings without changing backup version 13. Earlier v13 archives
whose embedded app-settings payload predates the catalogue decode with no catalogue and restore the
original built-in choices.
