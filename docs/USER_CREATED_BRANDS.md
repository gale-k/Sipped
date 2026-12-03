# User-created brands

Sipped does not seed, advertise, or require a real-world drink brand on a new installation. The
absence of `brand-preferences-v1.json` creates an empty brand document, and Home presents a neutral
message directing brand creation to **Add Brand** in Settings → Brand & Fridge.

## Identity and validation

Each new brand receives a lowercase UUID string as its stable `BrandID`. The editable name is
presentation only, so renaming never changes drink ownership, routes, statistics, fridge placement,
imported identity metadata, expeditions, themes, or backups.

Names support normal Unicode, trim leading and trailing whitespace, must not be empty, and may
contain at most 80 Swift characters. Duplicate display names are allowed because stable IDs keep
their data separate. The settings row, position, optional emoji/symbol, and colour provide visual
differentiation without relying on colour alone.

Optional saved metadata includes a six-digit display colour, SF Symbol name, emoji, description,
default fridge appearance, creation date, and last update date. Invalid or absent presentation
values use neutral Sipped-owned fallbacks.

## Management and deletion

Brand & Fridge supports add, edit, rename, enable, disable, fridge visibility, and delete actions.
Fridge ordering stays in the style-aware customisation editor rather than being duplicated in
Manage Brands.
Manage Brands opens as a dedicated page, while each brand’s settings expand in place using
theme-aware cards; only the focused Add/Edit form remains a sheet. There is no small brand-count
limit; the standard scrolling Settings page and searchable scope switcher remain usable as the
document grows.

Deleting a brand always requires confirmation. If associated records exist, the user chooses one
of three explicit outcomes:

- move branded drinks, scoped tags, expedition packs/items, drink associations, and user-created
  packaging families/variants/assignments to another saved brand, then remove the old brand;
- delete the brand and those associated records; or
- cancel without changing anything.

Disabling or hiding a brand never deletes data.

Archived and unused packaging definitions count as saved data. A move retains shared taste values,
shared stories, stable user-family and variant IDs, and the original photo/voice-note owners.
Catalogue-backed families encode their brand in an immutable identity, so moving such a brand is
rejected before any data or preferences change. Incomplete, conflicting, or unreconciled duplicate
packaging graphs also require resolution before a move.

If both brands have the same Edition name with different nutrition or completion overrides,
rename one tag in **Settings → Tags** before moving. Each drink then keeps its assigned Edition
and its defaults through backup restore and iCloud reconciliation.

Brand moves and deletions stage one private SwiftData transaction. Preference publication is
preflighted and compensated if the data save fails. An empty-brand deletion rechecks the live data
before committing so newly arrived records cannot be deleted without review. Deletion removes
owned photos/audio and leaves packaging tombstones to preserve deletion intent during sync.

## Legacy migration

Older preference documents can contain generated `monster-energy` and `red-bull` rows. Launch
retirement compares each row and fridge placement with its exact historical seed, then checks
drinks, scoped tags, expeditions, associations, live packaging definitions/assignments,
achievement-notification history, and navigation.
Only an untouched row with no footprint is removed. Any data, preference change, non-default
placement, or saved history preserves the stable ID and converts the row into the same editable,
user-managed shape as a newly created brand. The migration is idempotent and uses the existing
verified two-document preference/layout transaction.

The legacy identifiers and private compatibility metadata remain solely for frozen schema
migration, achievements, route recovery, and v13 backup restoration. They are absent from runtime
selection registries and are never inserted into a new empty document.

## Features and backups

Unknown, imported, and user-created IDs receive the neutral user-managed capability profile rather
than failing a fixed-brand allow-list. This keeps collection, logging, search, Random, statistics,
achievements, expeditions, themes, and typed navigation available for arbitrary saved brands.

Brand metadata is part of `BrandPreferencesDocument`, which complete and preferences-only v13
backups already include. Optional fields preserve compatibility with earlier v13 archives. Restore
merges entries by stable ID, so a renamed brand remains associated with its drinks and a missing
local brand can be recreated from its backed-up metadata.
