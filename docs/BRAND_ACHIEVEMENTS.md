# Brand-scoped achievements

Sipped keeps one audited achievement definition catalogue and instantiates each rule according to
an explicit scope. The original 61 Monster achievements remain available: 46 lifetime-global
rules, 13 reusable per-brand collection or tag rules, and two Monster-specific edition rules.

## Definition scopes

- **Lifetime global** rules aggregate every stored record, including data from disabled and known
  or unknown brands. Ratings, behaviour, nutrition, habits, tracking and stories are personal
  history rather than brand progress.
- **Reusable per brand** rules calculate collection and tag progress independently for each brand
  that declares the achievements capability. Equal drink or tag names never merge brands.
- **Brand specific** rules are instantiated only for their declared brand. `Edition Hunter` and
  `Variety Pack` remain Monster-only because no equivalent Red Bull edition model is proven.

Presentation may hide disabled brands, but the root transition snapshot always evaluates every
supported brand. Disabling or re-enabling a brand therefore cannot reduce truth, relock an
achievement or replay an unlock notification.

The root and Achievements screen cache their snapshots behind deterministic evidence revisions.
Navigation, search and theme redraws perform only the revision pass; edits to ratings, dates, notes, photos, prices,
nutrition, sizes or tag relationships invalidate and rebuild the global and per-brand contexts.

## Identity and migration

Every instance uses the composite identity `AchievementInstanceID`, containing the stable
definition ID and either the global scope or a concrete `BrandID`. SwiftUI lists, transition
tracking and pending notification identifiers all consume this value, so Monster and Red Bull can
unlock the same reusable rule independently.

Notification history version 3 canonicalises legacy unscoped IDs without guessing:

- global definitions migrate to one global identity;
- reusable definitions handled by a pre-#49 combined engine remain explicitly legacy-unscoped,
  preventing replay without inventing Monster or Red Bull provenance;
- Monster-specific definitions migrate to their one supported Monster identity;
- unknown legacy IDs remain opaque `legacy-unscoped` values;
- document-only Red Bull identities survive V2 migration;
- new V3 handles never write back into the unscoped V1 recovery array.

The document is written before its version marker. Reopening after interruption repairs the marker
idempotently without broadening identities. Imports and restores rebaseline every affected exact
instance before normal transition observation resumes.

## Values and notifications

Global nutrition, price and size achievements reuse brand-safe record snapshots. Monster retains
its established fallback hierarchy; Red Bull and unknown brands contribute only explicit or
verified brand-local facts and never inherit Monster defaults.

Notification request identifiers include the complete instance identity. Payloads carry route
version, destination, scope, brand and definition identity as property-list-safe scalar values.
Issue #51 structurally decodes that payload into the process route inbox, then centrally validates
brand capability and definition scope after startup. Current payloads focus the exact achievement;
legacy unscoped payloads open the all-enabled overview without invented provenance. See
[Brand-aware Routing](BRAND_ROUTING.md) for cold-launch and recovery behaviour.
