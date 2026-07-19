# User-created brands

Sipped does not seed, advertise, or require a real-world drink brand on a new installation. The
absence of `brand-preferences-v1.json` creates an empty brand document, and Home presents a neutral
**Create First Brand** action.

## Identity and validation

Each new brand receives a lowercase UUID string as its stable `BrandID`. The editable name is
presentation only, so renaming never changes drink ownership, routes, statistics, fridge placement,
catalogue identity, expeditions, themes, or backups.

Names support normal Unicode, trim leading and trailing whitespace, must not be empty, and may
contain at most 80 Swift characters. Duplicate display names are allowed because stable IDs keep
their data separate. The settings row, position, optional emoji/symbol, and colour provide visual
differentiation without relying on colour alone.

Optional saved metadata includes a six-digit display colour, SF Symbol name, emoji, description,
default fridge appearance, creation date, and last update date. Invalid or absent presentation
values use neutral Sipped-owned fallbacks.

## Management and deletion

Brands & Fridge supports add, edit, rename, enable, disable, reorder, fridge visibility, and delete
actions. There is no small brand-count limit; the standard scrolling list and searchable scope
switcher remain usable as the document grows.

Deleting a brand always requires confirmation. If associated records exist, the user chooses one
of three explicit outcomes:

- move branded drinks, scoped tags, expedition packs/items, and drink associations to another
  saved brand, then remove the old brand;
- delete the brand and those associated records; or
- cancel without changing anything.

Disabling or hiding a brand never deletes data.

## Legacy migration

Older preference documents contain stable `monster-energy` and `red-bull` IDs but no editable
presentation fields. Repair copies their historical registry names and fallback colours into those
existing entries. It does not replace IDs, create duplicate entries, or rewrite collection data.
Afterward they use the same edit, order, enablement, navigation, statistics, and deletion paths as
any brand the user creates.

The legacy identifiers and compatibility metadata remain solely so existing records and older v13
backups can be decoded without loss. They are not inserted into a new empty document.

## Features and backups

Unknown, imported, and user-created IDs receive the neutral user-managed capability profile rather
than failing a fixed-brand allow-list. This keeps collection, logging, search, Random, statistics,
achievements, expeditions, themes, and typed navigation available for arbitrary saved brands.

Brand metadata is part of `BrandPreferencesDocument`, which complete and preferences-only v13
backups already include. Optional fields preserve compatibility with earlier v13 archives. Restore
merges entries by stable ID, so a renamed brand remains associated with its drinks and a missing
local brand can be recreated from its backed-up metadata.
