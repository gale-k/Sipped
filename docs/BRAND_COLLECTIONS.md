# Brand-scoped Collections

Issue #43 makes collection identity explicit without replacing Sipped's established rule that one
`Can` is one tracking record and, when Drank, one consumption log.

## Scopes

- A selected-brand collection includes only records whose stable `brandIDRaw` matches that brand.
- **All Enabled Brands** includes every enabled brand, including brands hidden from the Home fridge.
- Disabled brands are excluded from ordinary collection scopes while their stored data remains intact.
- Include-disabled scope is reserved for recovery and import tooling and is not exposed as normal UI.

Monster Energy remains user-managed and uses the complete legacy collection screen, now filtered by
stable brand identity. Red Bull loads the bundled UK catalogue only when its collection (or the
combined collection) requests it. No catalogue failure falls back to a different brand.

## Catalogue overlay identity

`DrinkKey` combines `BrandID` with a catalogue-local drink identifier. Definitions are matched to
records only by that exact key; names and aliases are never used to infer identity. This means two
brands can contain the same visible name safely.

Every persisted `Can` remains a separate card. Normal rows use `brandIDRaw` plus `backupID`; if a
malformed legacy store contains a duplicate durable ID, each row receives a temporary display-only
occurrence identity and remains visible, but no tap guesses which record should open. When two
records share one `DrinkKey`, both cards remain visible and attach the same immutable factual
definition. A definition-only card appears only when no record matches it. Custom records, dangling
catalogue references and unknown brands remain visible intentionally.

## Completion

Catalogue completion is calculated independently for each brand:

- denominator: installed catalogue definitions not marked discontinued;
- numerator: distinct exact `DrinkKey` values with at least one Drank record;
- duplicate tracking records cannot increase the numerator;
- custom and dangling records do not change the denominator.

User-managed or unavailable catalogues show finite tracked and Drank counts instead of a misleading
percentage. The combined screen presents separate per-brand progress rather than one blended number.

## Search and filters

The catalogue collection can search factual names, aliases, local tags and manually stored barcodes.
Filters cover brand (combined scope only), tracking status, untracked definitions, availability,
buy-again choice, minimum rating, drank dates, flavour, edition, special tags, favourites and missing
personal data. Flavour and edition selections are qualified by brand, while special tags remain
global. Filters reconcile against the current scope so a disabled brand or removed tag cannot remain
as an invisible condition. A Before date includes that whole calendar day. Sorting is deterministic,
using brand and stable entry identity to break duplicate-name ties.

## Routes and failures

Tracking details use `AppRoute.drink(brandID:backupID:)`. Definition-only details use
`AppRoute.catalogueDrink(DrinkKey)`. Combined collection uses a real `.allEnabled` scope and
`.allEnabledCollection` route; it is never represented as a fake brand.

Startup restoration validates record IDs and catalogue keys before opening them. A missing entity,
disabled brand, unavailable capability or invalid stack falls back to the appropriate enabled brand
collection or Home fridge. Failed, absent and imported-but-not-installed catalogues show an explicit
state while preserving any matching user records.

Home owns a single route resolver and checks each destination against the active enabled scope. The
Monster detail path retains the filtered/sorted record order. Embedded collection routes use
ordinary typed navigation rather than a cross-route zoom transition, preventing an orphaned hero
source when a brand collection is itself pushed from Home. Detail order groups legacy durable IDs
and omits ambiguous duplicates instead of constructing a duplicate-key dictionary. Non-Monster tracked
details never use Monster's size, price or nutrition defaults: personal values win, followed by
verified catalogue nutrition for an exact selected size, otherwise the value is shown as unavailable.

## Visual and accessibility contract

Definition-only cards use original Sipped silhouettes, factual text and accessible colour tokens.
They contain no copied product imagery, logos, marketing copy or remote images. Combined cards and
VoiceOver labels always state the brand, status and relevant rating/tag information.

Every supported brand exposes the same searchable collection surface and reads the same global
**Collection** or **Shelf** preference as Monster. Catalogue shelves match Monster's adaptive card
dimensions, tried/untried treatment, rating state, favourite-colour wash, factual badges and press
feedback. Catalogue definitions remain immutable, so selection and mass editing apply only to real
tracking records rather than placeholder rows.

## Performance

Validated catalogue packs are cached per brand. Collection overlay components are cached by brand,
pack/version and record revision, so one brand changing in All Enabled does not rebuild other brands.
SwiftData is copied into lightweight snapshots on the main actor; grouping, completion, filtering and
sorting run through a cancellable actor pipeline. Search is debounced by 220 ms. Automated coverage
measures 20 runs of a synthetic 1,000-record overlay/search and enforces the 250 ms p95 gate.
