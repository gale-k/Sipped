# Brand-scoped personal tracking

Issue #44 makes every personal tracking mutation carry explicit brand identity. This document
describes the creation, history, taxonomy, activity and import rules that protect one `Can` as one
tracking record and, when its status is **Drank**, one consumption log.

## Record creation

`TrackingRecordContext` is immutable for the lifetime of an add/edit form. It contains:

- the stable `BrandID`;
- an optional catalogue-local drink ID;
- optional factual name, aliases, supported sizes and verified nutrition.

Catalogue facts contain no personal state. Opening a Red Bull catalogue drink creates no SwiftData
row. Choosing **Track this drink** opens a staged form, and exactly one `Can` is inserted only after
the user chooses **Save**. Cancel leaves the store unchanged. Monster's user-managed add flow also
passes its brand explicitly; the model's migration-compatible default is never treated as UI
context.

Editing derives context from the existing record and rejects a mismatched brand. Brand identity is
not inferred from a drink name, display brand, alias, or navigation title. Expedition creation uses
the item's or pack's stable identity and refuses a legacy item where neither exists.

## Tags and duplicate names

Flavour and edition tags are filtered, deduplicated and created using `(brandID, kind, normalised
name)`. Special tags remain global. Consequently, an `Original` record or an `Original` flavour in
Monster and Red Bull can coexist without linking their taxonomy or history.

Catalogue-backed records do not require a duplicate edition tag because their factual edition is
already present in the immutable definition. Monster retains its existing required edition-tag
workflow until it has a finite catalogue of its own.

## Scope and safe totals

History, ratings, Wishlist, Bought and Favourites are record-backed views. **All Enabled Brands**
includes enabled brands hidden from the fridge and excludes disabled brands by default. Disabling a
brand never deletes or rewrites its records. Combined rows include the brand as text and in their
accessibility value.

Monthly reports and breakdowns consume the exact scoped array passed by Log; they do not issue an
independent global query. Detail recommendations and navigation arrays are also restricted to the
record's brand.

`BrandTrackingSnapshot` is a lightweight, Sendable record projection. Combined aggregates count
records once and use only explicitly recorded price/nutrition values. A missing Red Bull value is
reported as unavailable and never replaced by Monster's historical global defaults. Catalogue
nutrition can be displayed only after an exact supported-size match and is labelled as verified,
not personal.

## Recent activity

Successful user mutations append a neutral snapshot to
`Application Support/Sipped/Preferences/tracking-activity-v1.json`. The versioned document stores
event kind, stable brand and record IDs, timestamp, name snapshot and status snapshot. It retains
the newest 500 events and contains no image or catalogue marketing data.

Activity is written only after a SwiftData save succeeds. Failed transactions and rollbacks emit no
event. Migration, import rebaseline, onboarding, brand enable/disable, fridge visibility and theme
changes do not call the user-event path, so opening migrated data or re-enabling a brand cannot
manufacture recent activity. Deleted records keep a non-actionable deletion event while their
SwiftData row remains deleted.

The ledger stages, sorts and validates a complete replacement before an atomic write, then publishes
it in memory. A failed write therefore cannot leak a phantom event. Corrupt or future-version files
are kept untouched as recovery evidence and make new activity writes fail closed.

The activity document remains local. Complete-app backup integration is owned by issue #53 so the
backup schema can version it together with the rest of the multi-brand payload.

## Import protection

Legacy v1-v12 identity is applied only after structural validation. Duplicate matching then compares
modern stable IDs with brand identity. An incoming record whose backup ID collides with an existing
record in another brand fails analysis instead of replacing it.

Replacement and new-record imports preserve dormant ratings, drank dates, buy-again values,
temperature, context, mood and occasion data even when the current shelf is Bought or Wishlist.
Status changes remain reversible and do not destroy historical metadata.

## Accessibility and failure behaviour

- Brand names are always textual in combined history and activity.
- Tracking actions use native buttons with explicit labels and hints.
- Status actions announce their current selection.
- Unknown brands use their preserved raw identifier rather than a guessed display name.
- Catalogue or activity-file failure never changes the SwiftData record.
- Duplicate stable IDs never select an arbitrary record for navigation, edit, replacement or delete.
- Deleting a record invalidates expedition links by stable backup ID before the save commits.

## Verification

`BrandTrackingTests` covers catalogue identity, brand-scoped tags, Monster edition compatibility,
known-only aggregates, hidden/disabled brand scope, cross-brand mutation rejection, user-versus-
system activity, atomic ledger failure and activity scoping. Import validation and persistence
transaction suites cover duplicate identities, dormant-history round trips and rollback boundaries.
Full release verification remains in issue #54.
