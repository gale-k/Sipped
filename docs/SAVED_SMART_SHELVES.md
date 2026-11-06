# Saved Smart Shelves

Smart Shelves are named collection recipes. Open a brand collection or All Enabled Brands, set a
search/filter/sort, then choose **Collection actions → Save as Smart Shelf**. Review the scope and
criteria, enter a non-empty name, and confirm Save. Cancelling writes nothing. Search-only and
sort-only recipes are supported. While search is focused, the results also expose Save as Smart Shelf.
On iPad, the system More menu may contain the Smart Shelves submenu.

Open **Smart Shelves** from the same menu to search the library and apply a recipe. Its name,
scope, criteria and matching count appear above the existing Collection/Shelf presentation. A
recipe always evaluates current records; it contains no result list or per-drink membership.
Opening Drink Detail and returning preserves the working view and its exact previous/next order.

Changing the active search, filter or sort creates an **Unsaved variation**. **Update Shelf** commits
it, **Save as New** creates another UUID, and **Revert** reloads the saved recipe. **Clear Current
View** exits the shelf without deleting it. Shelf actions also offer Rename, Move Up/Down, and
Delete. iPhone/iPad support native list reordering. Deletion confirmation removes only the saved
view, never drinks, brands, tags or packaging records. Equal names remain independent shelves.

## Scope and references

- Single-brand recipes use the immutable `BrandID`. A brand rename changes the displayed scope
  without changing membership. A deleted or disabled destination blocks application; repair
  requires an explicit scope choice.
- All Enabled Brands is dynamic. Newly enabled and fridge-hidden enabled brands participate;
  disabled brands do not. Explicit subsets retain their stable selected brand IDs.
- Flavour and edition references carry tag `syncID`, kind and brand. Special tags retain global
  scope. Mood and Occasion preset UUIDs/kinds remain distinct even when their labels are equal.
  Renames resolve through identity. Deleted tags never reconnect to a newly created same-name tag.
- Historical context strings without a preset identity and ambiguous user-tag selections cannot
  be saved; the confirmation flow explains the restriction. Built-in context preset IDs are
  deterministic, while already saved custom catalogue IDs remain authoritative.
- Catalogue-only flavour/edition predicates are explicitly typed, brand-qualified factual text,
  not invented entity IDs. Exact packaging selections carry brand, family and variant identity.

Missing/disabled/deleted references, temporary hydration gaps, disabled Wishlist features, unavailable
Story/Texture capabilities, and missing catalogue facts show **Needs review / Waiting for data**.
The saved recipe is retained and no broader results are shown. **Review Shelf** lists unavailable
restrictions. Explicitly accepting their removal creates an unsaved working variation; the person
must still choose Update Shelf to replace the saved definition. Waiting for original identities to
return requires no destructive repair.

## Dates and matching

Shelves use `BrandCollectionFilter` and `BrandSearchIndexRepository` through the same cancellable,
cached result pipeline as ordinary collections. Search retains its existing relevance ordering;
without a query the explicit sort controls order. Durable selections are resolved before execution
and are not intersected away merely because they currently match zero records.

Choose Any time, Custom dates, Today, This month or Last 30 days in Filter & Sort. Rolling rules
resolve from one current device calendar/time-zone snapshot per evaluation, use an exclusive end,
and match only `dateDrank`. See [Rolling dates and Fridge pins](ROLLING_PINNED_SMART_SHELVES.md)
for boundaries, clock invalidation and pin management.

Custom dates remain absolute Foundation `Date` instants encoded in the criteria payload.
After is the existing inclusive instant comparison. Before includes the full day containing that
instant in `Calendar.current` and its current time zone (comparison is strictly before the next
calendar day). Changing the device calendar/time zone can therefore change the calendar day used
for Before, consistently with ordinary collection filtering. Displayed dates use the current locale.
An After day later than the Before day is rejected before saving.

## Durable storage, sync and conflicts

The additive V10 schema retains all frozen V4–V9 models and adds `SmartShelfMutation` at the same
managed store URLs. There are no relationships, media fields, uniqueness constraints or secondary
JSON/UserDefaults shelf store. Live UI state is only a projection of the mounted local/private
CloudKit store.

Each explicit edit appends a new event UUID with immutable shelf UUID, generation, timestamp,
tombstone flag, and one encoded definition. A definition has name, deterministic numeric order and
versioned criteria bytes and optional independent `fridgePinOrder`. Independent devices' newly created shelves remain separate even when named
identically. Unrelated shelves are never replaced by a whole-library snapshot.

For each shelf, deletion wins permanently over any edit for that UUID. Otherwise the greatest
generation wins, then timestamp, then lexical event UUID. Concurrent losers remain in the managed
event history. The whole recipe is one payload, preventing mixed partial recipes. Local stale
updates fail visibly and preserve the working variation; Revert loads the latest saved recipe or
Save as New preserves the variation under a new UUID. Order ties resolve by shelf UUID.

Writes use a separate transaction context. A failure rolls back only that shelf transaction and
leaves the previous definition and unrelated pending drink edits intact. Managed adoption captures,
preflights, copies and verifies shelf events; counts and hashes participate in the adoption/seed
verification. Account rollback mounts the preserved local store, while the original cloud replica
remains separately preserved under the existing account ownership workflow. Explicitly reviewed
shelf events can import independently when overlapping drink identities prevent collection copying;
an interrupted retry retains that original approval scope.

## Backup compatibility

Backup **v19** adds a required `smartShelves` array of effective events, including tombstones. Event
and shelf UUIDs, mutation metadata and opaque definition bytes survive round trips. See the
[v19 schema](schemas/backup-v19.schema.json).

| Export scope | Shelf policy |
| --- | --- |
| Complete app | All effective shelf definitions and deletion markers. |
| Selected brand | Only single-brand recipes wholly scoped to that brand; dynamic, spanning and unsupported future recipes are omitted. Use a complete backup for these. |
| Preferences only | All shelf definitions and tombstones; referenced collection data is not included, so recipes may wait for that data on the destination. |

Both Merge and Replace backup scope union shelf events using the same conflict policy. Shelf absence
is never deletion, including during scope replacement; only explicit archived tombstones remove
definitions. The collection retains its existing merge/replacement semantics. V13–V18 remain
readable and contain no shelf intent. Criteria v1 absolute recipes remain unchanged; v2 adds an
optional rolling rule. Absent pin fields mean unpinned. The v19 envelope and V10 SwiftData schema
remain unchanged because both extensions live inside existing opaque definition bytes.
Unsupported future criteria are retained byte-for-byte, shown
as unavailable and never decoded as an unrestricted filter. Their outer names/order can still be
edited and they can be exported or deleted. Malformed identities and conflicting bytes for one
event UUID reject import before shelf mutation.

## Privacy and boundaries

Only explicit Save stores the name, query and recipe in private local/iCloud data and user-created
backups. Ordinary unsaved queries and active working variations remain transient. No public service,
analytics or network lookup receives these values. Results, counts, model objects, thumbnails,
search indexes and media are never stored in a shelf.

Shelves have no alerts, widgets, public sharing or manual membership. Pin order is independent of
brand-cabinet layout. Local integration tests prove store copy/hydration and conflict
behavior; they do not establish live two-device CloudKit transport or Production schema rollout.

See [implementation verification](SAVED_SMART_SHELVES_VERIFICATION.md) for exact local commands,
results, physical installation evidence and remaining runtime limits.
