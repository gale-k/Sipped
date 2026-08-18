# Brand-scoped Collections

Issues #43 and #103 make collection identity explicit while keeping one shared collection and
detail presentation. One `Can` remains one tracking record and, when Drank, one consumption log.

## Scopes

- A selected-brand collection includes only records whose stable `brandIDRaw` matches that brand.
- **All Enabled Brands** includes every enabled brand, including brands hidden from the Home fridge.
- Disabled brands are excluded from ordinary collection scopes while their stored data remains intact.
- Include-disabled scope is reserved for recovery and import tooling and is not exposed as normal UI.

Every persisted user-created brand enters `UnifiedBrandCollectionView`; the host never checks for a
real-world brand name. The same screen can overlay tracked records onto an explicitly imported
catalogue, but Sipped ships no catalogue definitions and adding a brand creates no collection rows.

## Record identity

Every record is identified by stable brand identity plus its durable `backupID`; names and aliases
are never used to infer identity. This means two brands can contain the same visible name safely.
Optional catalogue-local IDs already stored on records remain preserved for backup compatibility,
but Sipped never uses them to create listings implicitly.

Every persisted `Can` remains a separate card. Rows use `brandIDRaw` plus `backupID`; if a
malformed legacy store contains a duplicate durable ID, each row receives a temporary display-only
occurrence identity and remains visible, but no tap guesses which record should open. When two
records share one optional catalogue identity, both cards remain visible. Custom records, dangling
legacy catalogue references and unknown brands remain visible intentionally.

Collection headers show each brand's tracked and Drank record totals. Combined scope keeps those
totals separate by brand so the source of every count remains clear. Packaging-variant totals are
an additional labelled measure and never replace or alter those physical-record counts.

## Search and filters

Collections use the versioned per-brand index for names, aliases, brand terms, local notes/stories,
packaging labels/notes, context and taxonomy tags, sizes, availability and verified/manual barcodes. Exact names, aliases
and barcodes rank above loose text; an exact barcode with several owners shows every branded result
and never guesses. Filters cover brand (combined scope only), tracking status, buy-again choice,
minimum rating, drank dates, flavour, edition, special tags, favourites and missing personal data.
Packaging filters provide **Any**, **Has variant** and **Not specified**. An exact variant choice is
available only when the visible records resolve to one stable drink family, preventing an equal
label in another family or brand from being treated as the same variant.
Catalogue-only controls are hidden when no loaded definition supports them. Flavour and edition
selections are qualified by brand, while special tags remain global. Filters reconcile against the
current scope so a disabled brand, removed tag or unavailable capability cannot remain as an
invisible condition. A Before date includes that whole calendar day. See
[Brand-aware Search](BRAND_SEARCH.md) for index, privacy, ranking and conflict rules.

## Routes and failures

Tracking details use `AppRoute.drink(brandID:backupID:)`. Combined collection uses a real
`.allEnabled` scope and `.allEnabledCollection` route; it is never represented as a fake brand.

Startup restoration validates record IDs before opening them. A missing entity, disabled brand,
unavailable capability or invalid stack falls back to the appropriate enabled brand collection or
Home fridge. No missing bundled data can prevent a user-managed collection from opening.

Home owns a single route resolver and checks each destination against the active enabled scope. Each
brand's detail path retains the filtered/sorted record order. Embedded collection routes use
ordinary typed navigation rather than a cross-route zoom transition, preventing an orphaned hero
source when a brand collection is itself pushed from Home. Detail order groups legacy durable IDs
and omits ambiguous duplicates instead of constructing a duplicate-key dictionary.

Every tracked route from Collection, search, Log, Random, Stats and Missing Data opens
`CanDetailView`. The shared shell preserves photo, previous/next, rating, favourite, sharing,
status, edit, tag, context, date, story and notes behaviour. Exact catalogue facts appear as an
additional section. Retained legacy records preserve their compatible saved values; current records
use personal values first, then explicitly imported exact-size catalogue nutrition, and otherwise
show the value as unavailable. Missing display metadata uses `Unknown brand` without exposing raw IDs.

Tracked cards show a resolved packaging label as secondary metadata. A live assignment whose
definition is still hydrating remains present with neutral downloading copy rather than being
reported as **Not specified**. See [Packaging variants](PACKAGING_VARIANTS.md) for the complete
identity and partial-data contract.

## Visual and accessibility contract

Every saved brand exposes the same searchable collection surface and reads the same global
**Collection** or **Shelf** preference. Every shelf uses the same adaptive card dimensions,
tried/untried treatment, rating state, favourite-colour wash, badges and press feedback.
Tracked rows retain photographs and record actions. Selection and mass editing apply only to real
user records; catalogue-only rows remain visible but cannot be selected for personal mutations.
On compact-width iPhones and at accessibility text sizes, secondary collection actions move into
one 44-point overflow menu so the centred brand selector can keep ordinary user-entered names
intact. Wider iPad and Mac layouts retain individually visible toolbar actions;
very long custom names scale modestly before truncating and never hide the dropdown chevron.

## Performance

Collection components are cached by brand and record revision, so one brand changing in All Enabled
does not rebuild other brands. SwiftData is copied into lightweight snapshots on the main actor;
grouping, filtering, indexing and ranking run through cancellable actor/value pipelines. Search is
debounced by 220 ms. Automated coverage measures a synthetic 1,000-record/two-brand warm search and
enforces the 250 ms p95 gate.
