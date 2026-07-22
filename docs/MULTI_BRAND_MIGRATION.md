# Multi-brand data migration

Issue #36 moves Sipped's local SwiftData store from the original implicit Monster-only schema to
the first explicit multi-brand schema. This document is the operational contract for that move.

## Schema boundary

- `SippedSchemaV1` is frozen at version `1.0.0`. Its five nested model declarations reproduce the
  exact pre-migration entities, attributes, storage options, uniqueness constraints, relationships
  and delete rules.
- `SippedSchemaV2` is version `2.0.0`. It uses physically separate model classes with the same five
  entity names.
- V2 adds `brandIDRaw`, optional catalogue identity, user aliases and manual barcodes to `Can`.
  It adds optional stable brand identity to tags, expedition packs/items and associations.
- `backupID` remains the durable ID of one user collection/tracking record and is intentionally not
  unique. Migration never invents a catalogue entity or splits legacy records.
- The source-only container uses `SippedV1OnlyMigrationPlan`; production V2 uses
  `SippedMigrationPlan` with Apple's custom V1-to-V2 stage.

## Evidence rules

- Every `Can` in the frozen original Sipped store is Monster by store provenance, never by name.
- Flavour and edition tags become Monster-scoped. Special tags remain global.
- Expedition items and global associations become Monster only when their key exactly matches
  `monster-energy:<slug>`.
- A non-empty expedition pack receives a brand only when every attached item independently proves
  the same brand.
- Empty, mixed, orphaned and imported unknown expedition data remains unresolved. Display brand,
  title, aliases and last-known names are never identity evidence.
- No legacy catalogue drink ID, alias or barcode is fabricated.

## Launch and interruption safety

On the first V2 launch, `SippedMigrationCoordinator` performs these durable gates:

1. Open V1 through the source-only plan.
2. Force-refresh and fully verify the frozen v12 safety ZIP.
3. Reparse its lossless `recovery/v1-store.json` payload and persist before-migration counts plus
   canonical hashes covering every scalar value, identity, photo byte, and relationship in an
   external atomic ledger.
4. Mark migration started, then return from the V1 helper so no V1 model/container reference crosses
   the schema boundary.
5. Open V2 through `SippedMigrationPlan` and assign only proven brand metadata.
6. Compare the V2 store with the saved evidence and validate all migrated brand fields.
7. Verify every unrelated local preference, including exact Home Base absence/empty/unknown values,
   stayed unchanged.
8. Migrate achievement notification history silently to explicit global and Monster identities,
   preserving unknown raw IDs without creating a Red Bull wildcard.
9. Mark the external ledger verified and only then mount `RootView`.

If the process stops after the ledger says migration started, the next launch never reopens V1.
SwiftData resumes or reopens V2, then Sipped repeats the independent evidence checks. Once verified,
later launches do not compare the live store to historical hashes because legitimate edits will have
changed it.

Failure never presents a partially verified collection. The recovery screen offers Retry and a
Share action for the manifest/hash-verified safety ZIP. It does not erase, replace, uninstall or
automatically restore anything into the live store.

## Backup formats

- The pre-migration safety archive stays permanently frozen at collection format v12. It contains
  the ordinary v12 `collection.json` plus the lossless private recovery document and image bytes.
- Normal user exports advance to v13 and include Can, tag, expedition and association brand fields,
  catalogue IDs, aliases and manual barcodes.
- Normal user restore accepts only explicitly scoped v13 ZIP backups. Every Can requires a durable
  ID and non-empty brand ID; flavour/edition tags require a brand, special tags remain global, and
  explicitly scoped packs cannot contradict their item brands. Unknown explicit raw IDs round-trip.
- The frozen v12 safety archive is private migration-recovery evidence, not a user-restorable backup.
- Cross-brand association targets remain stored but unresolved; restores never silently relink them.

## Device rule

Before the first V2 device launch, save a user-visible copy of the current v12 archive and verify the
automatic recovery ZIP. After that device opens V2, never install an older V1 build and never erase
or uninstall its app container. Any defect must be fixed forward.

## Verification fixtures

Automated migration coverage includes empty data, every legacy field, external images, nil/empty
arrays, dormant status metadata, duplicate `backupID` values, duplicate/case-colliding and unused
tags, malformed multiple-active packs, mixed and unknown brand evidence, orphan items, missing
association targets, interrupted ledgers, corrupt/missing recovery state and a 1,000-record store.
The archived compatibility suite records the former v1–v13 importer coverage, while the active
restore suite accepts only explicitly scoped v13 ZIP backups. The safety suite continues to assert
the private v12 migration archive.
The app-hosted macOS unit-test process mounts an inert root, and every migration fixture uses its
own store directories and preferences suite, so automated tests can never open the user's live
store, recovery archive, migration ledger or app preferences.

Final executed fixture counts, pre/post evidence, simulator results and the physical-device safety
gate are recorded in [Multi-brand Verification](MULTI_BRAND_VERIFICATION.md). The contract above does
not by itself prove a release gate whose report entry remains pending.
