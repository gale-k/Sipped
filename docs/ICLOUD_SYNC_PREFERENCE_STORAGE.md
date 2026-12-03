# Portable and device-local preference storage

- Status: **implemented and used by explicit V4 adoption**
- GitHub issue: [#148](https://github.com/gale-k/Sipped/issues/148)
- Depends on: [#146](https://github.com/gale-k/Sipped/issues/146) and
  [#147](https://github.com/gale-k/Sipped/issues/147)
- Last reviewed: 26 July 2026

## Runtime split and migration

`BrandPreferencesDocument` remains the in-memory façade used by existing views and the backward
decoder used by v13 backups. Its live storage is now projected into two versioned files:

| File | Classification | Contents |
| --- | --- | --- |
| `portable-brand-preferences-v1.json` | Portable source | User brand identity, enablement, logical order, fridge visibility, theme/design/colour choices, Story/Texture choices, display metadata and historical compatibility fields |
| `device-local-preferences-v1.json` | Device-local | Last-opened brand, startup mode and typed navigation restoration snapshot |
| `brand-preferences-v1.json` | Preserved migration source | The former combined V1 document; never reopened as live portable state, deleted or rewritten by the split |

The first load of an existing combined document decodes and repairs it before atomically publishing
the two projections. Both staged files are decoded and verified. If either publish fails, the new
files are restored to their previous exact bytes and the original combined document remains
untouched. A later launch can therefore retry the migration without resetting data. Once both split
files exist, they are authoritative and the preserved source cannot overwrite newer edits.

The store uses one compare-and-swap token covering both active files. A portable edit writes only
the portable file; a navigation or startup edit writes only the device-local file. A transaction
that legitimately changes both projections rolls both back if either publish fails.

## V4 portable records

V4 stores each brand as a `PortableBrandPreference`, each independently editable scalar or small
payload as a `PortableAppPreference`, and the complete logical fridge arrangement as one
`FridgeLayout`. These records use deterministic immutable UUIDs derived from an app-owned namespace
and their opaque logical key. Two devices migrating the same legacy preference therefore allocate
the same sync identity.

`PortableAppPreference.valueData` contains a validated version-one typed value document. Nil is
reserved for delayed/partial hydration. Per-brand values from the legacy `brandDefaults.v1`
document become separate records keyed by brand ID, so updating one brand’s starting price or size
does not overwrite another brand’s setting.

Settings saves price, size, and Edition texture changes to the selected brand’s record in the
mounted SwiftData store before publishing `brandDefaults.v1` to UserDefaults. Cloud launch and
managed imports rebuild the local defaults from those records.

The same write order applies to portable appearance changes, fridge style, the Stats flavour
cloud, Home Base and the context-tag catalogue. A grouped appearance reset saves its portable
defaults together before applying local appearance settings or clearing the generated daily cache.
Daily appearance enablement is portable and the generated daily choices stay on each device.

With personalisation selected, a Preferences or complete backup restore stages its portable
app-preference records in the collection restore transaction. Merge applies the included keys.
Whole-scope Replace also clears known keys omitted from the backup and retains unrecognised rows
already in the store. The local projection updates only after the managed save succeeds, so a
cancelled or failed restore leaves the previous portable values intact. A legacy backup’s local
settings remain local to the restoring device.

The preference capture and V4 writer are value-only and idempotent. They deliberately omit all
device-local fields. Issue #150 invokes this bridge first for the verified local V4 copy and then
for the explicitly authorised private-cloud seed. Tests and staging continue to use role-specific
`cloudKitDatabase: .none` factories.

After a runtime store is mounted, ordinary brand saves also stage changed brand records in that
store. Save succeeds only after both the verified file write and the managed save complete. A
managed save failure restores the previous file projection and keeps the editor open. Updates
preserve record identities and advance mutation metadata; deletion removes only explicitly removed
brands, preserving unrelated records that may have arrived from another device. Adoption rebinds
the write target when the mounted store changes. Cloud hydration updates the file projection
without echoing those values back as local mutations, and preserves device-local navigation and
startup preferences. A later import or relaunch therefore retains successfully saved new brands.

Fridge layout saves use the same mounted-store contract. Done writes the complete validated shelf,
slot and span arrangement to both `fridge-layout-v1.json` and the existing primary `FridgeLayout`
record, preserving its identity and creation time while advancing its revision. Dragging and
Cancel remain draft-only. Failed file or managed saves retain the previous visible layout; a
failed compensating file write blocks further edits until reload/relaunch. The editor compensates
a provisional layout if its accompanying brand-preference save fails. Hydration applies layouts
without echoing them into the managed store, and backup restore exempts its own layout save from
the concurrent-change guard. Unrelated saves still invalidate the restore preview.

## Exhaustive classification

The normative classification remains
[the iCloud sync data contract](ICLOUD_SYNC_DATA_CONTRACT.md). The runtime representation is:

| Preference or state | Classification | Representation |
| --- | --- | --- |
| User brands, display metadata, order, enablement, fridge visibility, per-brand themes/designs/Story/Texture | Portable | Split brand file; one V4 record per brand |
| Fridge shelf layout | Portable | Versioned local layout document; one complete V4 layout record |
| Default price and size | Portable | One V4 app-preference record per scalar |
| `brandDefaults.v1` | Portable | One V4 app-preference record per stable brand ID |
| Global theme and theme mode | Portable | Independent V4 app-preference records |
| Image tint enabled/intensity | Portable | Independent V4 app-preference records |
| Fridge visual style | Portable | Independent V4 app-preference record |
| Collection shelf enabled/favourite colour | Portable | Independent V4 app-preference records |
| Flavour cloud enabled/display style | Portable | Independent V4 app-preference records |
| Wishlist feature visibility | Portable | Independent V4 app-preference record |
| Expedition Home Base | Portable | Independent V4 app-preference record |
| Context-tag catalogue | Portable small document | Independent V4 app-preference record |
| Daily appearance enabled | Portable | Independent V4 app-preference record |
| Share-card theme/appearance | Portable | Independent V4 app-preference records |
| App appearance, detail-header density, reduced motion | Device-local | Existing UserDefaults keys; excluded from V4 capture |
| Fridge/List presentation | Device-local form-factor state | Existing UserDefaults key; excluded from V4 capture |
| Last screen, brand, startup mode and navigation restoration | Device-local navigation | Split device-local JSON file; no SwiftData model |
| App icon | Device-local OS state | Existing UserDefaults key/controller; excluded from V4 capture |
| Notification settings, permission and delivery history | Device-local | Existing UserDefaults/local notification stores; excluded from V4 capture |
| Daily generated appearance state | Device-local cache | Existing UserDefaults data; excluded from V4 capture |
| Launch estimate, filters, drafts, caches and hydration state | Device-local or temporary | Existing local/in-memory owners; excluded from V4 capture |

## Compatibility boundary

The combined `BrandPreferencesDocument` Codable shape remains readable so older local files and
current v13 backups still decode. Backup v13 continues to use its existing format until issue #153
changes backup semantics; this issue does not silently change or remove manual backups.

Unknown future app-preference keys remain stored in V4 but are ignored by an older runtime rather
than being applied to another local key. Malformed, future-version and nil payloads are retained by
reconciliation for later hydration, recovery or a newer app.
