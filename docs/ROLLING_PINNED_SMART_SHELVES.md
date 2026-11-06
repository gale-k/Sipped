# Rolling dates and Fridge pins

## Use

Open a collection, choose **Filter & Sort → Consumption dates**, and select Any time, Custom
dates, Today, This month or Last 30 days. Selecting a rolling mode clears custom bounds. Selecting
Custom dates removes the rolling rule and starts with an inclusive After bound at today's start;
both custom bounds can be adjusted independently. Save as Smart Shelf reviews the resulting scope
and criteria. Active and library summaries show the relative rule and its resolved local range.

In the Smart Shelves library, choose **Shelf actions → Pin to Fridge**. The shared **Pinned
shelves** section appears in Legacy, Stylised Brands, Mini Fridge and List, including the automatic
accessibility-sized list. Its empty state explains where to add a pin. Choose Move Up/Down or use
the accessible actions to reorder pins independently of shelves in the library and brand cabinets.
Unpin removes only the shortcut. Rename retains identity, and confirmed shelf deletion removes its
pin permanently. Equal names show scope and a short shelf-UUID label.

The compact section places a short shelf name and its scope/date metadata on one line when they
fit, wrapping longer names and accessibility text sizes while retaining 44-point tap targets.

Up to six pins can be added locally. If offline devices independently add more, reconciliation
retains and displays all surviving pins rather than dropping one; unpin before adding another.

## Date contract

All boundaries use the current device calendar and time zone, captured with the clock once per
evaluation. Rolling windows are inclusive at the start and exclusive at the end:

| Mode | Start | Exclusive end |
| --- | --- | --- |
| Today | Start of today | Start of tomorrow |
| This month | Start of the current calendar month | Start of the next calendar month |
| Last 30 days | Start of the day 29 calendar days before today | Start of tomorrow |

Last 30 days includes today. It is not a subtraction of 720 hours; DST days may contain 23 or 25
hours. Month boundaries follow the user's calendar, including non-Gregorian calendars. Only a
saved `dateDrank` can match; missing dates never fall back to `dateAdded` or purchase dates.

Custom After keeps its inclusive instant comparison. Custom Before includes its entire local
calendar day, exactly as before this feature. Old absolute recipes decode without conversion.
Relative rules and custom bounds cannot coexist in a valid recipe.

Visible collection/library surfaces refresh on foreground, local day changes, time-zone and
calendar/locale notifications, and a cancellable sleep to the next day. iOS also observes significant
time changes. No daily mutation is written. The resolved date window is part of the existing
`BrandCollectionResultsRepository` cache key; custom Before also includes its calendar context.
The same cancellable actor evaluator, record snapshots, search index and per-brand component
caches handle clock refreshes. Fridge only projects pin definitions and never calculates per-pin
results or counts.

## Identity, persistence and navigation

Pins store the shelf UUID implicitly through their owning `SmartShelfDefinition`, plus optional
finite `fridgePinOrder`. They contain no names as identity, result lists, resolved date windows,
SwiftData identifiers or second UserDefaults store. Local writes use the established private
transaction contexts. Reordering pins reads the latest definitions before appending mutations,
preserving renames and recipes. Failed writes roll back the transaction.

Pin/unpin/reorder/rename use the existing whole-definition conflict policy: greatest generation,
then timestamp, then lexical event UUID; deletion always wins. Order ties sort by shelf UUID.
Concurrent changes to different fields of the same shelf are whole-definition conflicts rather
than field merges; losing events remain in history. Stale explicit recipe/rename saves fail and
offer the existing Revert/Save as New workflow.

`AppRoute.smartShelf(UUID)` and `sipped://v1/global/smart-shelf/<UUID>` open the ordinary Collection
screen. Routing context is All Enabled until the destination resolves the authoritative shelf's
scope. The process inbox retains cold-launch deliveries through startup. Missing definitions show
an unavailable/waiting state and recover when the original UUID arrives. Unknown criteria, missing
brands/tags and deletion tombstones block results rather than opening a wider collection or
reconnecting by name. A fresh inbound invocation reloads the saved definition; opening a drink and
returning retains the current working variation and ordering.

## Compatibility and backups

Criteria v2 adds optional `rollingDateRule`; v1 absolute criteria decode unchanged. Future criteria
remain opaque and unavailable, with existing rename/order/export/delete support. The optional pin
field defaults to unpinned when absent. Existing V10 SwiftData and v19 backup envelopes already
store these definition bytes, so neither requires a version bump or a CloudKit schema change.

Complete and preferences-only backups include all effective shelf events and tombstones, with
pins intact. Selected-brand backups carry only definitions wholly scoped to that brand and their
pins. Dynamic/multi-brand and unsupported future recipes require a complete backup. Merge and
Replace union shelf events; absent pin/shelf fields in older supported backups do not delete newer
events. Supported v13–v18 archives contain no shelf intent. A v1-capable old app retains v2 criteria
as unavailable; editing an outer definition in an older app can omit pin metadata it cannot read.

No notifications, automatic drink edits, public sharing, arbitrary query language, or new
nutrition/price predicates are added. Live cross-device CloudKit transport remains a separate
verification boundary from deterministic local reconciliation tests.

See [local verification](ROLLING_PINNED_SMART_SHELVES_VERIFICATION.md) for exact build/test commands,
results and remaining runtime limits.
