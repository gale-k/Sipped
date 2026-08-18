# CloudKit-compatible V4 models

- Status: **implemented locally; not active in production**
- GitHub issue: [#147](https://github.com/gale-k/Sipped/issues/147)
- Depends on: [#146](https://github.com/gale-k/Sipped/issues/146)
- Last reviewed: 16 August 2026

## Safety boundary

V4 is a separate representation for future managed SwiftData synchronisation. It is deliberately
absent from `SippedMigrationPlan`, and the live app still opens the frozen V1 → V2 → V3 migration
chain. V1, V2 and V3 model declarations, their checksums and the production V3 type aliases remain
unchanged.

Every V4, test, preview, fixture and historical local configuration in this change explicitly used
`cloudKitDatabase: .none`. Issue #149 later added the entitlement and a separately named explicit
private-database factory without changing this representation or routing the live V3 store into it.
Issue #150 owns adoption, seeding, rollback and persistence of the identity ledger.

The V3 store must never be opened with a V4 or CloudKit configuration. The staging seam therefore
has two distinct phases:

1. Open the existing V3 store locally, allocate or recover stable V4 identities, and copy every
   value and relationship reference into an in-memory value snapshot.
2. Release the V3 container, then open a fresh local V4 staging store and write the snapshot.

This ordering avoids modifying V3 and avoids keeping same-named SwiftData entities from two schema
versions active while the destination is written. The repository's automatic migration safety ZIP
currently contains the frozen v12 collection contract, while manual backups use v13. Issue #150
must preserve that verified safety ZIP, the V3 source store and the identity ledger throughout this
operation; it must not assume that the two backup contracts have the same version.

## V4 records and identity

Every synchronised record has an immutable app-owned UUID named `syncID`. The property is writable
only by the model initializer, so edits and reconciliation cannot replace identity.

| V4 record | Stable sync identity | Deterministic logical reconciliation key |
| --- | --- | --- |
| `Can` | New UUID allocated once per V3 physical row | `syncID` only |
| `Tag` | New UUID allocated once per V3 physical row | tag kind + brand/global scope + edge-trimmed, case-insensitive name; Special tags always use global scope |
| `ExpeditionPack` | Existing V3 `instanceID` | `syncID`; active selection is per edge-trimmed brand ID |
| `ExpeditionItem` | Existing V3 `storageID` | `syncID`, then edge-trimmed `(pack syncID, itemID)` when the pack relationship is present |
| `GlobalDrinkAssociation` | New UUID allocated once per V3 physical row | edge-trimmed `globalDrinkKey`, preserving case and internal whitespace |
| `PortableBrandPreference` | Deterministic immutable UUID from the app namespace and brand ID | edge-trimmed opaque brand ID |
| `PortableAppPreference` | Deterministic immutable UUID from the app namespace and preference key | edge-trimmed preference key |
| `FridgeLayout` | Deterministic immutable UUID from the app namespace and document role | edge-trimmed document role |

`backupID` remains on `Can` for manual-backup compatibility. It is not a sync or reconciliation key:
two legitimate tracking records may share one `backupID`, and reconciliation must retain both.
Likewise, public expedition `packID` is not unique because several installed instances may coexist.

Opaque identifiers retain case, accents, punctuation and internal whitespace. Only tag names use a
documented POSIX case-insensitive comparison. This prevents future normalisation changes from
silently merging distinct user data.

## CloudKit-compatible shape

The V4 schema follows Apple's managed SwiftData/Core Data CloudKit model requirements:

- it has no `.unique` attributes or uniqueness constraints;
- every non-optional stored property has a declaration-time literal or fully qualified default;
- persisted enums use string raw values, so a future value can remain representable without
  requiring the Swift enum to decode first;
- every stored relationship is optional and has an explicit valid inverse;
- to-many accessors tolerate both `nil` and an empty collection while relationships hydrate;
- relationship delete rules are `.nullify`, except the pack-to-item ownership relationship, which
  remains `.cascade`; no relationship uses `.deny`;
- canonical can photos remain optional external binary storage; and
- optional collections preserve the difference between absent remote data and a locally known
  collection until SwiftData materialises the relationship.

`PortableBrandPreference` contains only portable brand intent. `PortableAppPreference` gives each
scalar or small versioned payload its own record, including one record per stable brand for starter
price/size defaults. Neither contains navigation, window restoration, notification, cache or
temporary UI state. `FridgeLayout` stores one complete versioned logical placement payload so an
asynchronous element-by-element merge cannot manufacture an invalid layout. Issue #148 implemented
the file split, deterministic identities, value-only staging snapshot and runtime wiring.

## Additive V5 packaging extension

Issue [#233](https://github.com/gale-k/Sipped/issues/233) adds `SippedSchemaV5` without changing any
V4 entity type or attribute. The lightweight V4→V5 stage opens the same physical production and
local store URLs, then adds scalar-only `DrinkFamily`, `PackagingVariant` and
`PackagingVariantLink` entities. Existing V4 Cans therefore retain exact identity and receive no
inferred packaging data.

The three new entities follow the same CloudKit rules above: required scalar defaults, no
uniqueness constraints and immutable app-owned stable IDs. Links deliberately use scalar Can,
family and variant IDs rather than required SwiftData relationships so an assignment can survive
out-of-order CloudKit hydration. Application reconciliation enforces same-brand ownership,
one-live-link-per-Can and stable-ID duplicate handling. The complete contract is in
[Packaging variants](PACKAGING_VARIANTS.md).

The adoption snapshot also has an additive V5 companion. It validates and hashes every resolved
family, variant and assignment before the first managed write, copies them insert-only after their
referenced Cans, and verifies the complete destination. The same preflight supports an explicitly
reviewed additional-local-data import while preserving unrelated cloud records.

V6 retains the V5 variant and link shapes and adds defaulted/optional shared-profile fields to
`DrinkFamily`. The lightweight V5→V6 stage preserves every existing stable ID. At launch,
families created by the first V5 build are seeded deterministically from their earliest linked Can,
then the canonical name, aliases, overall/taste ratings and flavour IDs are projected to every
linked physical record.

V7 adds the optional family-shared Can Story and separate durable family/variant tombstones. It
retains the frozen `isDeleted` fields because CloudKit-backed stores cannot rename properties, while
live code uses the additive `isTombstoned` fields instead of SwiftData's reserved lifecycle name.
The lightweight V6→V7 stage preserves every stable ID and package-specific story.

## V3 representation and identity ledger

The snapshot represents every V3 scalar, optional value, canonical photo, tag relationship,
expedition relationship and association. V3 `Can`, `Tag` and `GlobalDrinkAssociation` rows have no
safe unique app-owned identifier, so `SippedV4MigrationIdentityAssignments` maps their store-local
`PersistentIdentifier` plus entity kind to a UUID. Reusing the same persisted ledger makes a
restarted snapshot allocate the same identities. If SwiftData cannot encode a persistent
identifier, identity allocation aborts before changing the ledger; reflection or another
process-dependent fallback is never used.

An association's legacy target is promoted only when exactly one V3 can matches both its `backupID`
and brand evidence. No match or multiple matching cans leaves the legacy evidence intact, clears the
stable target and marks the association for resolution. It never chooses arbitrarily between cans
sharing a backup ID.

Snapshotting first rejects unsaved changes in the live V3 main context; issue #150 must quiesce,
save and verify edits before adoption. The snapshot writer is idempotent for the same ledger and
clean V4 destination. A duplicate stable ID already present in staging is reported as an error
rather than hidden by dictionary replacement. If any referenced endpoint is missing, every insert
and update staged by that attempt is rolled back before the error is returned.
Portable preferences and fridge layout are captured through the separate value-only #148 staging
bridge. Issue #150 owns invoking both snapshots within the adoption transaction.

## Application-level reconciliation

`SippedV4Reconciler` replaces unsupported store uniqueness. It has two explicit modes:

- `.hydrating` is a no-op because a missing relationship may still be in flight; and
- `.completeGraph` performs deterministic repair only after a caller has established that the
  relevant graph is complete.

Every pass uses its own `ModelContext` and transaction, so reconciliation cannot save or roll back
an editor's pending changes. For otherwise safe duplicate records, candidate order is:

1. highest `revision`;
2. latest `updatedAt`;
3. earliest `createdAt`;
4. most complete payload;
5. lexically smallest immutable `syncID`; and
6. a length-prefixed representation of all scalar payload values.

Canonical logical duplicates now use this complete ordering even when concurrent payloads differ.
When rows share a `syncID`, the same ordering resolves the duplicate deterministically. An exact top
tie remains untouched because managed SwiftData does not expose a cross-device physical CloudKit
identifier; using fetch order could make two devices delete opposite records.

Tags merge by canonical identity with can relationships rewired first. In particular, a newer
`nil` is never refilled from an older duplicate. Pack items are reparented only when one pack
revision is unambiguously newer. Orphan items, items whose pack
relationships disagree (including nil versus a parent), and pack-scoped duplicates whose drink
links disagree or are absent remain separate. Association reconciliation considers both the scalar
target ID and hydrated relationship target independently. Competing targets—including a
contradiction inside one record, or target presence versus absence—are retained in full and every
candidate is marked unresolved.

Can rows with one stable identity collapse when complete photo states agree. A metadata-only row
can also consume one hydrated payload when every candidate has the same `photoRevision`. Different
revisions or different payloads remain separate, preventing a delayed asset from resurrecting a
newer removal. The full boundary is documented in
[iCloud Photo Asset Contract](ICLOUD_SYNC_PHOTO_ASSETS.md).

Layouts are collapsed only when each candidate has an independently decoded and validated complete
document. `nil` payload means not yet hydrated, while encoded `[]` means an intentional empty
layout; partial or invalid rows remain available for recovery. More than one active pack for a brand
selects the latest `importedAt`, then the smallest `syncID`, only when that leading choice is
unambiguous. An indistinguishable leading tie deactivates every active candidate for that brand,
restoring the at-most-one-active invariant without a fetch-order-dependent winner.

Reconciliation reaches a fixed point: running it again without new records makes no changes.
Successful managed import triggering, stale-edit UI and deletion-versus-active-edit policy are
documented in [iCloud remote-change reconciliation and edit conflicts](ICLOUD_SYNC_RECONCILIATION.md).

## Verification boundary

Issue-specific tests verify:

- V4 entity membership, relationship inverses, external photo storage and absence of uniqueness;
- saving safe default records with missing relationships;
- duplicate `backupID` cans retaining separate stable identities;
- complete V3 scalar, photo and relationship representation;
- ambiguous legacy associations remaining unresolved;
- failure before ledger mutation when a V3 persistent identifier cannot be encoded;
- refusal to snapshot while the live V3 context has unsaved edits;
- identity-ledger stability across V3 source-store reopen and snapshot-write idempotence;
- hydration-safe no-op behaviour;
- deterministic safe tag, association, expedition, portable-preference and layout reconciliation;
- preservation of conflicting cans, tag metadata, association targets, item relationships,
  concurrent same-identity payloads and exact physical ties;
- pack-scoped item identity and preservation of orphan records;
- layout validation with distinct partial and intentionally empty states;
- transaction isolation from pending editor changes; and
- reconciliation fixed-point behaviour.

Issue #150 switches live feature aliases to V4 only after the separate local copy passes exact
verification, then performs the explicitly authorised managed-cloud seed described in
[Existing-user iCloud adoption and rollback](ICLOUD_SYNC_ADOPTION.md). Issues #151 and #152 add
ongoing reconciliation and the bounded photo-asset contract without changing general
backup/import semantics or promoting the production CloudKit schema.
