# Tags and Defaults settings

Sipped keeps drink taxonomy, context presets, and defaults as three deliberately separate concepts.

## Tags

`Settings → Tags` shows Drink Tags and Context Tags directly beneath their own shared headings,
without intermediate destination cards. The Drink Tags area manages Edition, Flavour, and Special
tags. Its labelled Brand picker uses the same heading and elevated control surface as Defaults and
Missing Data. Edition and Flavour tags are scoped to the selected brand; a labelled visual rule
separates them from the global Special tags shared across every brand. SwiftData identity and
`brandIDRaw` remain authoritative, so matching display names across brands never merge.

The Context Tags area manages reusable Moods and Occasions. The catalogue is stored as a versioned
preference document. Drink records continue storing `moodTags` and `occasionTags` string arrays.
Singular values preserved through the app's store migration or a compatible v13 archive remain
decodable without making older backup formats restorable.

Renaming or deleting a context preset does not rewrite historical drinks. Add/edit drink forms can select or remove catalogue values, and continue showing an assigned historical value even when its preset no longer exists.

Random's occasion picker uses names saved on drinks in the selected brand scope, including custom
and historical names whose presets no longer exist. Matching ignores letter case and surrounding
whitespace, so current `Gaming` and legacy `gaming` logs contribute to the same occasion. Distinct
renamed values keep separate histories. At least two rated logs are needed for a contextual
recommendation; otherwise Random keeps the chosen occasion and explains its ordinary fallback.
Selecting or clearing an occasion never changes the saved tags.

## Defaults

`Settings → Defaults` requires an explicit enabled-brand choice before showing either group. Overall
Defaults stores starter price and can size in the versioned `brandDefaults.v1` document. Existing
Monster installations fall back to the historical `defaultEstimatedPrice` and `defaultCanSize`
values until Monster receives an explicit brand entry; other brands start at neutral £2 and 500ml
values without inheriting Monster's personalised choices.

The Brand picker, Overall Defaults and Edition Defaults are direct shared Settings sections. Their
presentation is centralised, but the optional brand binding and brand-change clearing of the local
Edition selection remain unchanged.

Edition Defaults lists only Edition tags owned by the chosen brand. Equal Edition names in different
brands remain separate SwiftData identities. Texture-enabled brands can set a portable per-Edition
starting texture value, keyed by the Edition tag's stable sync identity; individual cans can override
it. Nutrition resolution remains deterministic:

1. A drink's custom nutrition value.
2. The selected Edition tag's configured value.
3. Exact verified catalogue nutrition when available.
4. Monster's historical built-in fallback, retained only for legacy Monster records.

Price uses the drink's brand-scoped overall default when no personal value exists. The chosen
brand's size is the starter preset for a new user-managed drink; a saved drink continues retaining
its own size. Edition nutrition and completion totals remain on the Edition tag model.

Drink nutrition entry, Edition controls, and backup restore share inclusive numeric bounds:
0–10,000mg caffeine, 0–100,000mg taurine, and 0–1,000g sugar. Unsafe saved Edition values produce a
warning and a bounded control display without changing the stored default until it is edited or
reset. See [Nutrition numeric contract](NUTRITION_VALUES.md).

## Backup compatibility

Drink-level context arrays remain in the collection backup payload. The optional context catalogue
and per-brand overall-defaults document are included with portable app settings without changing
backup version 13. Earlier v13 archives whose embedded app-settings payload predates either field
decode without it and retain the compatible legacy defaults.
