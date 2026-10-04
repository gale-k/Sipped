# Brand-aware Search

Search gives every persisted user-created brand and **All Enabled Brands** one deterministic
contract while preserving the existing Collection and Shelf layouts. Brand terms come from saved
editable names; the private legacy compatibility registry never creates search choices. The first implementation
returns drink results only; `BrandSearchResultKind` leaves stable room for separately grouped brand,
expedition, achievement and settings results later.

## Scope and identity

- A selected-brand query searches only that stable `BrandID` and keeps the brand theme.
- **All Enabled Brands** combines independently indexed enabled brands, including brands hidden
  from the fridge. Disabled and unknown brands are excluded unless an explicit recovery tool asks
  for preserved data.
- Results retain catalogue `DrinkKey` or `(BrandID, backupID)` record identity. Equal names never
  merge. Duplicate backup IDs remain separately visible and non-routable rather than being guessed.
- `sipped://v1/global/search` continues to open the all-enabled collection, and results use the
  existing `.drink` or `.catalogueDrink` typed route.

## Index and privacy

`BrandSearchIndexVersion.current` is version 3. Version 3 adds validated barcode comparison keys and
retains catalogue symbology; it preserves version 2's packaging labels and distinguishing notes.
`BrandSearchIndexRepository` is an actor with one
immutable component per brand and source revision. A change to one brand rebuilds only that
component; combined search queries components without copying documents into a second global
index. Every query is structured and cancellable, and the 220 ms view debounce prevents obsolete
typing work from reaching the index.

The index is deliberately memory-only. Names, aliases, tags, manually stored barcodes, notes and
stories are copied from SwiftData into lightweight `Sendable` values at the model boundary, searched
outside the main actor, and discarded with the process. Private text is never written to another
cache, notification, analytics system or log. A new schema version or source revision replaces the
cached component, so there is no corrupt disk index to migrate or recover.

## Fields and normalisation

Search covers canonical names, recognised aliases, textual brand names and aliases, packaging
variant labels and distinguishing notes, flavour,
edition and special tags, context/occasion/mood values, status, size, catalogue availability, local
notes, stories, verified catalogue barcodes and manually stored barcodes where present. The drink
form stages aliases and manual barcodes one per line; cancelling changes nothing. New barcode rows
must pass the shared retail length/digit/checksum policy. Untouched legacy rows, including unusual
values, remain unchanged when adding a new code. Untouched nil arrays remain nil, while an explicit
clear remains an intentionally empty array for lossless backup round trips.

Variant labels are ordinary public detail terms. Distinguishing notes remain private, memory-only
terms beside Can notes and stories. Both still return the exact physical Can route; neither a label
nor a note can establish or merge family identity.

Text uses a fixed British-English normaliser. Case, width, diacritics, repeated spacing,
apostrophes, hyphens and other punctuation are handled consistently. Matching is conservative:
exact barcode, exact canonical name, exact alias, canonical prefix, alias prefix, brand term, phrase
or all-token prefix. Sipped does not use edit-distance or phonetic guessing.

## Ranking and barcode conflicts

For a non-empty query, deterministic relevance is primary: exact barcode, canonical name, alias,
prefix and then factual/private text. Collected, active-brand and favourite state provide small
documented boosts. Ties use normalised name, raw brand ID and stable entity identity. With an empty
query, the existing selected collection sort remains unchanged.

Validated UPC-A, EAN-13 and their zero-padded GTIN-14 forms share one comparison key. A nonzero
packaging indicator is retained. Known EAN-8 and UPC-E formats have distinct rules: UPC-E expands
before its checksum is checked; unlabelled eight-digit manual/legacy values stay exact-only.
Catalogue projections preserve format instead of reducing all verified codes to strings.

Barcode identity never uses the general text normaliser. Only horizontal presentation whitespace
is ignored in numeric input; punctuation, Unicode numeral folding, missing digits and invalid
checksums cannot manufacture a valid equivalent barcode. Ordinary typed search retains literal
lookup for existing unusual/invalid stored codes, without deriving aliases for them. Calls supplying
`barcodeSymbology` validate strictly and match barcode identities only, with no legacy or text
fallback. Name, alias and ordinary text search retain their existing rules.

Multiple exact owners, including equivalent UPC/EAN representations, produce an explicit textual
conflict banner and keep every candidate visible. Combined candidates include their brand names.
No result opens automatically. See [Barcode validation and identity](BARCODE_SCANNING.md#implemented-validation-and-identity)
for supported formats, ambiguous input and compatibility boundaries.

The Fridge **Barcode** action uses a separate saved-only identification result built from these same
projections and comparison keys. It validates a canonical code, never accepts text/legacy fallback,
and ignores display filters while preserving explicit enabled-brand scope. See
[Saved barcode lookup](SAVED_BARCODE_LOOKUP.md) for selection, association and stale-target handling.

## Filters and state

Search relevance and filters are separate. Existing status, buy-again, tag matching, minimum
rating, inclusive drank-before date, favourites, missing-data and sort semantics are preserved.
Variant presence filtering is independent from search, and an exact-variant filter is offered only
inside one resolved family.
Brand filters appear only in combined scope. Catalogue-only controls appear only when the current
scope actually contains catalogue definitions/availability, and unsupported stale values are
removed during reconciliation. The sheet exposes an active-filter count and a clear-all action.

Query and filter state remains local while a result opens and the user navigates back. Switching
between unrelated brand scopes clears the query; compatible filters remain and unsupported values
are reconciled. No enabled brands, no records/catalogue, filter-excluded results and ordinary no
matches have separate recovery copy and actions.

## Verification

Automated coverage checks normalisation, field precedence, stable ranking, aliases/private fields,
same-name cross-brand identity, exact and conflicting barcodes, duplicate durable IDs, hidden and
disabled brands, capability reconciliation, per-brand invalidation, cancellation and a warm
1,000-record/two-brand p95 below 250 ms. Issue #54 owns the isolated UI-test target and the complete
VoiceOver, Dynamic Type, keyboard and platform release matrix.
