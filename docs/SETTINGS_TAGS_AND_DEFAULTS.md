# Tags and Defaults settings

Sipped keeps drink taxonomy, context presets, and defaults as three deliberately separate concepts.

## Tags

`Settings → Tags → Drink Tags` manages Edition, Flavour, and Special tags. Edition and Flavour tags are scoped to the selected brand; Special tags are global. SwiftData identity and `brandIDRaw` remain authoritative, so matching display names across brands never merge.

`Settings → Tags → Context Tags` manages reusable Moods and Occasions. The catalogue is stored as a versioned preference document. Drink records continue storing `moodTags` and `occasionTags` string arrays, including legacy singular values imported from older backups.

Renaming or deleting a context preset does not rewrite historical drinks. Add/edit drink forms can select or remove catalogue values, and continue showing an assigned historical value even when its preset no longer exists.

## Defaults

`Settings → Defaults` contains the existing Overall Defaults and Edition Defaults controls. The move changes navigation only; it does not add fields or change storage.

Nutrition resolution remains deterministic:

1. A drink's custom nutrition value.
2. The selected Edition tag's configured value.
3. Sipped's overall built-in fallback.

Price and size continue using their existing AppStorage keys. Edition nutrition and completion totals remain on the Edition tag model.

## Backup compatibility

Drink-level context arrays remain in the collection backup payload. The optional context catalogue is included with portable app settings without changing the backup format version; older backups decode with no catalogue and restore the original built-in choices.
