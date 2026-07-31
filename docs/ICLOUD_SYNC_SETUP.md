# iCloud and CloudKit setup

- Status: **development capability and existing-user adoption implemented; production promotion prohibited**
- GitHub issues: [#149](https://github.com/gale-k/Sipped/issues/149) and
  [#150](https://github.com/gale-k/Sipped/issues/150)
- Depends on: [#147](https://github.com/gale-k/Sipped/issues/147) and
  [#148](https://github.com/gale-k/Sipped/issues/148)
- Last reviewed: 28 July 2026

This document is the operational runbook for Sipped’s managed SwiftData private CloudKit store.
CloudKit is synchronisation, not a point-in-time backup; manual ZIP backups remain a separate
recovery mechanism.

## Confirmed identifiers and platforms

| Item | Value |
| --- | --- |
| App identifier | `Kai.Sipped` |
| Apple development team | `YL2NUZBA69` |
| Private CloudKit container | `iCloud.Kai.Sipped` |
| Fresh V4 SwiftData configuration | `SippedCloudV4` |
| First-release cloud platforms | iPhone and macOS |
| First-release local-only platforms | iPad and visionOS |

`iCloud.Kai.Sipped` is repeated deliberately in `Sipped.entitlements`,
`SippedCloudContainer.identifier`, the development-schema utility, and configuration tests. iPhone
and macOS therefore select the same private database explicitly rather than using the first
entitlement SwiftData discovers. `SippedVision.entitlements` contains no iCloud or push entitlement,
and both device and simulator visionOS SDKs select that file.
`makeV4ProductionContainer()` selects a named local V4 configuration on iPad and visionOS.

The adoption coordinator reads V3 only through its explicitly local configuration, closes it,
verifies the separately named local V4 copy and retains V3 as recovery evidence. It never reopens
V3 with CloudKit enabled. The private `SippedCloudV4` store is selected only after explicit
authority, account, seed and managed-export checks.

## Apple Developer configuration

An Account Holder or Admin performs these steps for the `Kai.Sipped` App ID:

1. In Certificates, Identifiers & Profiles, register the iCloud container
   `iCloud.Kai.Sipped` if it does not already exist. Do not substitute a similarly named container.
2. Edit `Kai.Sipped`, enable iCloud with CloudKit support, and assign exactly
   `iCloud.Kai.Sipped`.
3. Enable Push Notifications for the same App ID. Managed SwiftData consumes silent pushes; Sipped
   does not need an APNs provider server or a provider TLS certificate for this client-only use.
4. Regenerate development and distribution provisioning profiles invalidated by the App ID change.
   Automatic signing may do this when the project is first built with provisioning updates allowed.
5. Confirm the signed iPhone and macOS products both contain the same container identifier. Confirm
   the visionOS product contains neither iCloud container nor APNs entitlement.

The project also enables Background Modes with `remote-notification`. The macOS sandbox enables
outgoing network connections so the shared container is reachable.

Apple references:

- [Syncing model data across a person’s devices](https://developer.apple.com/documentation/swiftdata/syncing-model-data-across-a-persons-devices)
- [Enable app capabilities](https://developer.apple.com/help/account/identifiers/enable-app-capabilities/)
- [Create an iCloud container](https://developer.apple.com/help/account/identifiers/create-an-icloud-container/)

## Explicit persistence configurations

| Factory or role | CloudKit | Storage | Intended caller |
| --- | --- | --- | --- |
| `makeV4ProductionCloudContainer()` | `.private("iCloud.Kai.Sipped")` | Named on-disk `SippedCloudV4` | Adopted iPhone/macOS app |
| `makeV4ProductionContainer()` on iPad/visionOS | `.none` | Named on-disk `SippedLocalV4` | Local-only app |
| `makeV4LocalApplicationContainer()` | `.none` | Named on-disk | Supported explicit local mode |
| `makeV4TestContainer()` | `.none` | Memory | Unit and integration tests |
| `makeV4PreviewContainer()` | `.none` | Memory | SwiftUI previews |
| `makeV4FixtureContainer(at:)` | `.none` | Explicit URL | Reusable fixtures |
| `makeV4MigrationStagingContainer(at:)` | `.none` | Explicit URL | V3-to-V4 adoption staging |
| `makeV4RecoveryContainer(at:)` | `.none` | Explicit URL | Rollback and recovery |

The preview factory and live behavioural aliases now use explicitly local V4. Frozen V1/V2/V3,
UI-test and migration coordinator factories also specify `.none`; no factory relies on
`.automatic`.

## Initialise and inspect the development schema

The checked-in utility follows Apple’s SwiftData procedure: it derives an `NSManagedObjectModel`
from the V4 schema, opens the same empty V4 store synchronously with
`NSPersistentCloudKitContainer`, and initialises the development schema. It retains the empty Core
Data coordinator for that process lifetime because CloudKit can finish bookkeeping after the
synchronous initialisation call returns. Normal adoption uses the separately named local and cloud
V4 stores while preserving V3. This narrowly scoped Core Data bridge exists only because SwiftData
does not expose schema initialisation directly. It does not use `CKRecord` or `CKSyncEngine`.

1. Complete the App ID, container and development provisioning setup above.
2. Use a signed **Debug** iPhone or macOS build while signed into a test iCloud account.
3. Set the launch environment value `SIPPED_INITIALIZE_CLOUDKIT_SCHEMA=1` and launch once.
4. Require the console message
   `Initialised the development schema for iCloud.Kai.Sipped`.
5. Remove the environment value immediately; Release builds and test/UI-test hosts cannot enter
   this path.
6. Open CloudKit Console, choose `iCloud.Kai.Sipped` and the **Development** environment, then
   inspect the private database schema.

The development schema must contain managed representations for:

- `Can`
- `Tag`
- `ExpeditionPack`
- `ExpeditionItem`
- `GlobalDrinkAssociation`
- `PortableBrandPreference`
- `PortableAppPreference`
- `FridgeLayout`

Compare every generated attribute and relationship with `SippedSchemaV4`; confirm no uniqueness
constraints, required relationships or deny delete rules appear. Confirm external photo storage is
represented as an asset-backed field and all relationships have their inverse. Record the console
inspection date, Xcode version and development container environment in the release verification
log before any production promotion.

Development schema initialisation creates and deletes temporary framework-owned records solely to
materialise record types. It never opens V3, captures preferences or invokes the V3-to-V4 copy, so
no existing-user data is uploaded.

The runtime’s only raw CloudKit record is the content-free `SippedInitialSeedLeaseV1` coordination
record documented in [Existing-user iCloud adoption and rollback](ICLOUD_SYNC_ADOPTION.md). It
atomically selects one initial seeder; all user records remain managed SwiftData records.

### Development verification record

On 27 July 2026, a signed Debug macOS build produced by Xcode 26.5 authenticated with
`iCloud.Kai.Sipped`, set up its private CloudKit integration, saved and deleted the framework’s
schema-creation records, and remained running without a persistence-coordinator crash. The checked
in configuration test also converts V4 to an `NSManagedObjectModel` and inspects its entity,
attribute and relationship shape before any remote operation.

Apple’s `cktool export-schema` was also checked, but this machine has no CloudKit management token
stored for the tool. Remote record-type inspection therefore uses the authenticated CloudKit
Console procedure above; creating or saving a management token is an account operation and is not
performed by the app or its test suite.

## Production promotion gate

Do **not** select Deploy Schema Changes while implementing the persistence stack. Issues #150–#153
completed adoption, reconciliation, assets and cloud-aware backup work. The Development schema and
live iPhone/macOS convergence baseline are retained in
[iCloud sync release verification](ICLOUD_SYNC_RELEASE_VERIFICATION.md).

Issue [#154](https://github.com/gale-k/Sipped/issues/154) owns the explicitly approved Production
promotion and internal TestFlight candidate. Issue
[#171](https://github.com/gale-k/Sipped/issues/171) owns the deferred offline, account-change,
quota/storage, reinstall and cross-device backup/restore matrix. That split does not claim those
scenarios passed: public release remains gated by #171 while it is open.

Before promotion:

1. Review every pending record type, field and index in CloudKit Console.
2. Capture the current Production schema and compare it with the retained Development export. The
   30 July 2026 pre-promotion capture is retained as
   [`cloudkit-production-before-promotion-2026-07-30.ckdb`](evidence/cloudkit-production-before-promotion-2026-07-30.ckdb);
   repeat this check if the Console shows newer unsaved schema changes before promotion.
3. Confirm the change is additive to any existing Production schema. CloudKit Production record
   types and fields cannot be deleted or changed after deployment.
4. Obtain explicit release approval immediately before promotion.

Then an Account Holder or Admin may use CloudKit Console’s **Deploy Schema Changes** action. Schema
deployment copies types, fields and indexes, not Development records. After promotion, archive both
platforms with distribution signing and run
`scripts/verify_cloudkit_distribution_archive.sh <ios|macos> <archive>` before uploading build `2`
to internal TestFlight.

The first Production schema promotion for `iCloud.Kai.Sipped` was explicitly approved and completed
on 30 July 2026. The retained post-promotion export is
[`cloudkit-production-after-promotion-2026-07-30.ckdb`](evidence/cloudkit-production-after-promotion-2026-07-30.ckdb)
and matches the retained Development schema export byte-for-byte. Future schema promotions must
repeat the same before/after export, additive comparison and explicit approval process.

Release signing must also keep the runtime environment explicit: `Sipped.entitlements` expands the
APNs value from `SIPPED_APS_ENVIRONMENT`, with Debug set to `development` and Release set to
`production`. The archive verifier must still inspect the final signed product because the
provisioning profile and signing identity decide whether the archive is TestFlight-ready.

Apple reference:
[Deploying an iCloud container’s schema](https://developer.apple.com/documentation/cloudkit/deploying-an-icloud-container-s-schema).
