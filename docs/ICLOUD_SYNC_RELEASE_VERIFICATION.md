# iCloud sync release verification

- Status: **Production schema promoted; distribution archive and TestFlight verification pending**
- GitHub issue: [#154](https://github.com/gale-k/Sipped/issues/154)
- Depends on: [#145](https://github.com/gale-k/Sipped/issues/145)–[#153](https://github.com/gale-k/Sipped/issues/153)
- Last reviewed: 31 July 2026

This is the release evidence and operator checklist for Sipped’s first managed SwiftData and
private CloudKit release. A checked box means that the named environment produced retained
evidence; automated coverage is not presented as proof of a physical-device, remote CloudKit or
TestFlight result.

CloudKit is synchronisation, not a point-in-time backup. Manual version 16 ZIP backups remain the
point-in-time recovery path, while readable version 13 archives remain merge-only and version 14
archives retain their original V4 identity contract.

## Current verification environment

| Item | Evidence |
| --- | --- |
| Source | `main` at `fa930e61fd4086df2b90e1b17aff49cdc813202d` |
| Xcode | 26.6 (`17F113`) |
| macOS test host | macOS 26.5.2, Apple silicon |
| Automated suite | 553 macOS tests passed, 0 failed, 0 skipped on 29 July 2026 |
| iPhone runtime | Signed Debug build installed and launched on a physical iPhone 17 Pro Max (iOS 26.5.2); simulator fallback also passed |
| CloudKit container | `iCloud.Kai.Sipped`, private database |
| Development schema | Inspected and exported from the private Development database on 29 July 2026 |
| Production schema | Pre- and post-promotion exports retained; promoted on 30 July 2026 |
| TestFlight | **Not uploaded or verified** |
| visionOS | Deliberately local-only and excluded from first-release iCloud sync; the Xcode platform component is not installed |

### Physical iPhone adoption incident

On 29 July 2026, the first physical-iPhone adoption attempt correctly paused before claiming the
seed lease. An initial transient `CKErrorDomain` network failure recovered when connectivity
returned. A second attempt then reproduced a safety-backup defect: the cloud verification hash was
unchanged, but v13-only device settings or achievement history had changed since the retained
archive was created. The coordinator verified the older archive’s bytes, then treated its exact
payload mismatch as fatal instead of retaining it and creating a new generation.

The issue #154 fix keeps every intact historical generation and publishes a fresh content-addressed
v13 archive when only those local-only payload values drift. Corrupt or filename-colliding archives
still fail closed. Automated regression, the complete safety-backup class and all 553 macOS tests
pass.

The corrected Debug build was then signed, installed and launched on the same physical iPhone.
Resuming at 17:52 BST created/reused a current verified archive and reached the durable
`.available` state. That state is published only after Sipped has verified the managed V4 copy,
observed a successful managed export, marked the one-time private seed lease verified and selected
the cloud V4 store. Settings displayed **iCloud sync is available** and continued to offer **Save
Verified Safety Backup**. No data or retained backup generation was deleted during recovery.

## Scenario evidence matrix

Status meanings:

- **Automated pass**: deterministic local containers or unit/integration tests cover the contract.
- **Physical iPhone pass**: a signed build reached the named durable checkpoint on the recorded
  physical device.
- **Manual pending**: the scenario needs signed hardware, CloudKit Console or TestFlight evidence.
- **Blocked**: the named prerequisite is unavailable; do not infer a pass.

### Initial adoption

| ID | Scenario | Automated evidence | Live evidence | Status |
| --- | --- | --- | --- | --- |
| ADOPT-01 | Existing V3 collection copies to V4 without reopening V3 with CloudKit | `SippedCloudAdoptionSafetyTests`, `SippedSchemaV4Tests` | Existing-user physical iPhone reached verified cloud V4 `.available` state | Automated and physical iPhone pass |
| ADOPT-02 | Verified v13 safety backup is created before the first V4 write | `SippedCloudAdoptionSafetyTests` | Stale generation was retained, refreshed generation verified and share action remained available | Automated and physical iPhone pass; independently opening exported ZIP remains pending |
| ADOPT-03 | One authoritative installation seeds the private database once | `testExplicitAuthoritySeedsExactlyOnceAfterManagedSetupAndExport` | Physical iPhone reached the post-export, verified-lease `.available` checkpoint; the Development Console exposes the content-free seed-lease type | Automated, physical iPhone and Console inspection pass |
| ADOPT-04 | Counts, identities, payloads, photos, relationships, packaging graph and portable settings match | `SippedCloudAdoptionSafetyTests`, `PackagingVariantTests` | iPhone and Mac independently showed 35 tracked, 33 logged, 2 bought and 5 favourites; the inspected can identity, payload and photo also matched | Automated and partial live cross-platform pass; a complete relationship, packaging and portable-preference ledger remains pending |
| ADOPT-05 | Interrupted adoption resumes the same operation and identities | `testVerifiedSameOperationLeaseResumesWithoutWaitingForAnotherExport`, `testSeedWrittenResumeUsesDurableExportEvidenceWithoutASecondExport` | Terminate at each displayed checkpoint and relaunch | Automated pass; manual pending |
| ADOPT-06 | Failed verification selects the preserved local V4 copy and keeps V3/ZIP evidence | `SippedCloudAdoptionControllerTests` rollback and projection tests | Force a failed verification and inspect the recovery files | Automated pass; manual pending |

### New-device hydration

| ID | Scenario | Automated evidence | Live evidence | Status |
| --- | --- | --- | --- | --- |
| HYDRATE-01 | Empty installation hydrates from the verified private seed | `testHeldVerifiedLeaseHydratesCloudBeforeReviewingIndependentLocalData` | Clean second installation using the same test account | Automated pass; manual pending |
| HYDRATE-02 | An initial empty fetch is not treated as an empty cloud | Adoption controller requires a verified lease and complete snapshot | Launch the second installation before imports complete | Automated pass; manual pending |
| HYDRATE-03 | Partial records and relationships remain non-destructive while hydrating | `testHydrationGuardMergesSafeTagsAndPreservesConflictingRecords` | Open list/detail screens during staged imports | Automated pass; manual pending |
| HYDRATE-04 | Photo metadata can render before asset bytes arrive | `SippedV4ReconcilerTests`, `DrinkDetailPhotoLoaderTests` | Open a can before its asset downloads | Automated pass; manual pending |
| HYDRATE-05 | Reinstallation hydrates without uploading an empty replacement | Adoption controller verified-lease path | Delete and reinstall only after the original seed is verified | Automated pass; manual pending |
| HYDRATE-06 | Reinstalling the seeder during an unverified lease fails closed | A foreign unverified lease remains held and cannot be overwritten | Confirm the recovery message and preserved remote partial data | Automated pass; manual pending |

### Concurrent and offline changes

| ID | Scenario | Automated evidence | Live evidence | Status |
| --- | --- | --- | --- | --- |
| CONCUR-01 | Same-can non-overlapping edits merge; overlapping edits require review | `SippedCanEditConflictTests`, including delayed-import patch coverage | Concurrent Mac title and iPhone note edits both survived delayed import; both devices converged after relaunch | Automated and live regression pass |
| CONCUR-02 | Remote deletion wins over an active local edit until explicit recreation | `testRemoteDeletionWinsUntilDraftIsExplicitlyRecreated` | Delete on one device while editing on the other | Automated pass; manual pending |
| CONCUR-03 | Equal offline tag keys reconcile to one deterministic winner | `SippedV4ReconcilerTests` | Create the same tag offline on both devices | Automated pass; manual pending |
| CONCUR-04 | Different active expeditions converge deterministically per brand | `SippedV4ReconcilerTests` active-pack repair | Activate different packs offline, then reconnect | Automated pass; manual pending |
| CONCUR-05 | Unrelated portable preferences reconcile independently | `testPortablePreferenceAndLayoutLogicalKeysReconcileIndependently` | Change different preferences on each device | Automated pass; manual pending |
| CONCUR-06 | Separate cans sharing `backupID` remain separate by immutable `syncID` | `SippedV4ReconcilerTests`, `CloudKitAwareBackupTests` | Add both cans offline, then reconnect | Automated pass; manual pending |
| CONCUR-07 | Launch and editing work from a complete cached replica while offline | `testOfflineAdoptedLaunchUsesCompleteCachedCloudReplica` | Deny network access, relaunch and edit | Automated pass; manual pending |
| CONCUR-08 | Offline edits reconcile after connectivity returns | `testOfflineFirstLaunchRetriesDiscoveryAndHoldsNewerLocalEditForReview` | Restore network and observe import/export completion | Automated pass; manual pending |

#### CONCUR-01 live regression record

On 30 July 2026, Kai reran the issue
[#168](https://github.com/gale-k/Sipped/issues/168) reproduction using the current branch on a
physical iPhone and the macOS app against the private Development database. Both devices opened
`Monster — Absolutely Zero` before either saved. The Mac changed only the title and the iPhone
changed only Notes while its original editor remained open. The iPhone save completed normally,
without an unnecessary conflict-review screen.

After managed CloudKit import and app relaunch, both devices showed the Mac title and the iPhone
note together. Restoring the original title and removing the test note on the Mac also propagated
to the iPhone, proving that the temporary test data was cleaned up. No Production schema action
was performed.

### Connectivity, account and storage states

| ID | Scenario | Automated evidence | Live evidence | Status |
| --- | --- | --- | --- | --- |
| STATE-01 | iCloud disabled or signed out restores the preserved local copy | `testConfirmedSignOutAfterCutoverRestoresLocalPortablePreferences` | Disable iCloud Drive, then sign out using a test account | Automated pass; manual pending |
| STATE-02 | Account change never merges two accounts | `testAccountFingerprintChangePausesWithoutCopyingIntoTheNewAccount` | Switch between two disposable test accounts | Automated pass; manual pending |
| STATE-03 | Network or quota export failure keeps the local edit and reports delay | `testFailedManagedExportKeepsLocalPhotoAndSurfacesDelayedSync` | Deny network, then exercise a quota-restricted account | Automated pass; manual pending |
| STATE-04 | Deleting Sipped cloud data does not silently treat a stale cache as authority | Account-bound verified-lease and complete-snapshot gates | Delete Development data in CloudKit Console and relaunch both devices | Automated pass; manual pending |

### Backup, restore and photos

| ID | Scenario | Automated evidence | Live evidence | Status |
| --- | --- | --- | --- | --- |
| BACKUP-01 | Export clearly contains data currently available on that device | `CloudKitAwareBackupTests`; Settings copy contract | Delay a remote edit, export, and inspect the preview wording | Automated pass; manual pending |
| BACKUP-02 | Older v13 backup remains readable and merge-only | `testLegacyV13ZipRemainsReadableButCannotReplace` | Merge a retained real v13 ZIP | Automated pass; manual pending |
| BACKUP-03 | V14 merge and replace preserve stable identities | `testV14RoundTripUsesSyncIDWhenBackupIDsAreSharedAcrossDevices`, `testV14ReplaceDeletesOnlyAbsentRecordsInScopeAndReusesIdentity` | Merge, then replace, while the second device is offline | Automated pass; manual pending |
| BACKUP-04 | Replace creates a verified local recovery ZIP before deletion | `testDestructiveRecoveryCheckpointIsVerifiedAndContainsNoCloudAccountMetadata` | Copy the checkpoint to Files and verify it independently | Automated pass; manual pending |
| PHOTO-01 | Large imports are bounded canonical assets | `SippedPhotoAssetPolicyTests` | Import representative large and rotated photos on iPhone and Mac | Automated pass; manual pending |
| PHOTO-02 | Delayed or missing assets show retryable placeholders | `DrinkDetailPhotoLoaderTests`, `CanPhotoViewerTests` | `Monster — Absolutely Zero` hydrated the same custom photo on iPhone and Mac; the delayed-placeholder state was not observed during this run | Automated and cross-device asset-arrival pass; delayed-placeholder manual check remains pending |
| PHOTO-03 | Thumbnails regenerate locally and never synchronise | `ThumbnailCacheTests` | Delete a thumbnail cache and reopen the can offline | Automated pass; manual pending |
| PHOTO-04 | Low-storage, network and quota failures retain the canonical local photo | Adoption controller failed-export test | Exercise low-storage and quota-restricted environments | Automated pass; manual pending |

### Release environments

| ID | Scenario | Required evidence | Status |
| --- | --- | --- | --- |
| RELEASE-01 | Development record types, fields, assets, relationships and indexes inspected | Dated CloudKit Console screenshots and [`cloudkit-development-2026-07-29.ckdb`](evidence/cloudkit-development-2026-07-29.ckdb), reviewed against `SippedSchemaV4` | Manual pass — Development only |
| RELEASE-02 | Signed iPhone and macOS use the same Development private container | Signed entitlements plus cross-device changes in both directions | Manual cross-device pass; iPhone-to-Mac and Mac-to-iPhone favourite changes converged |
| RELEASE-03 | Production promotion is additive and explicitly approved | Approval record plus before/after schema evidence | Manual pass — explicitly approved, promoted definitions only, and post-promotion export matches Development |
| RELEASE-04 | Internal TestFlight iPhone uses Production and passes the release-candidate baseline | Build number, device/OS, signed entitlements and results | Blocked pending a distribution-signed iPhone archive and internal TestFlight upload |
| RELEASE-05 | Internal TestFlight macOS uses Production and passes the release-candidate baseline | Build number, Mac/OS, signed entitlements and results | Blocked pending a distribution-signed macOS archive and internal TestFlight upload |
| RELEASE-06 | visionOS is deliberately excluded from cloud sync | `SippedVision.entitlements` is empty; platform policy selects local V4 | Automated pass |

### Additive V7 packaging schema gate

The previously recorded V4 deployment does not approve this change: the additive V7 production schema remains unpromoted.
**Blocked pending approval.** Do not select **Deploy Schema Changes** for
the three packaging record types or their V6/V7 family-profile, story and tombstone fields until Kai has reviewed the
generated Development schema and given fresh confirmation. Retain the before/after exports and
record the explicitly approved promotion before treating any Production or TestFlight packaging
sync result as evidence.

## Development-schema inspection record

The Development private database was inspected by Kai in CloudKit Console on 29 July 2026 and
compared with the checked-in `SippedSchemaV4` models and schema tests. The retained export is
[`cloudkit-development-2026-07-29.ckdb`](evidence/cloudkit-development-2026-07-29.ckdb), SHA-256
`c11410be028a81dc828012ee538931bf53f7d791491501e0cd4e4383093e1b5d`. It is a schema-only
`DEFINE SCHEMA` export: it contains no record values, photos or other private user content.

The Console and export confirm:

- [x] CloudKit Console account and environment are explicitly **Development**.
- [x] `Can`, `Tag`, `ExpeditionPack`, `ExpeditionItem`, `GlobalDrinkAssociation`,
  `PortableBrandPreference`, `PortableAppPreference` and `FridgeLayout` exist.
- [x] Generated fields match `SippedSchemaV4`; stable `CD_syncID` fields are string-backed and
  queryable/searchable/sortable, with no unsupported uniqueness constraint.
- [x] Managed relationship fields are present. `SippedSchemaV4Tests` separately verifies that every
  relationship is optional during hydration, inverse-linked and does not use deny delete.
- [x] `Can.photoData` is represented by `CD_photoData_ckAsset ASSET`.
- [x] Only the content-free `SippedInitialSeedLeaseV1` record is raw CloudKit coordination state.
- [x] The inspected schema is exported, dated, checksummed and reviewed.

`CDMR` and `Users` are CloudKit-managed metadata types rather than Sipped user-content models.
`SippedInitialSeedLeaseV1` contains only operation identity, source-verification hash, state and
creation/update timestamps. This Development inspection predates the 30 July 2026 Production
promotion; the retained before/after Production exports document the subsequent additive deployment.

## Production pre-promotion schema capture

Kai exported the private Production database schema from CloudKit Console on 30 July 2026 before
any schema promotion. The retained export is
[`cloudkit-production-before-promotion-2026-07-30.ckdb`](evidence/cloudkit-production-before-promotion-2026-07-30.ckdb),
SHA-256 `60fec48392126eab598a05dbe0f7f9557494a992df8fb62295ccd3752a7768db`. It is a schema-only
`DEFINE SCHEMA` export: it contains no record values, photos or other private user content.

The pre-promotion Production export contains only the CloudKit-managed `Users` record type. Compared
with the retained Development export, every Sipped V4 record type, field, asset definition and
stable-ID index is therefore additive. This comparison does **not** promote the schema and does not
approve the irreversible Production action; it only satisfies the retained before-promotion capture
and additive-review evidence gate.

## Production post-promotion schema capture

Kai explicitly approved promoting the Sipped CloudKit schema to Production for `iCloud.Kai.Sipped`
on 30 July 2026, immediately before using CloudKit Console's **Deploy Schema Changes** action. The
promotion created schema definitions only; no Development records were copied, and neither
environment was reset or deleted.

Kai then exported the private Production database schema again. The retained post-promotion export is
[`cloudkit-production-after-promotion-2026-07-30.ckdb`](evidence/cloudkit-production-after-promotion-2026-07-30.ckdb),
SHA-256 `c11410be028a81dc828012ee538931bf53f7d791491501e0cd4e4383093e1b5d`. It is a schema-only
`DEFINE SCHEMA` export: it contains no record values, photos or other private user content.

The post-promotion Production export matches the retained Development export byte-for-byte. It
contains `Can`, `Tag`, `ExpeditionPack`, `ExpeditionItem`, `GlobalDrinkAssociation`,
`PortableBrandPreference`, `PortableAppPreference`, `FridgeLayout`, `SippedInitialSeedLeaseV1`,
`CDMR` and `Users`, including the expected V4 stable-ID fields, asset fields and managed SwiftData
schema metadata.

## Live cross-device baseline record

On 29–30 July 2026, Kai manually verified the current Development private database using a physical
iPhone and the macOS app. The Mac already held an imported local copy, so this was deliberately not
recorded as an empty-installation test. Sipped presented **Local data needs review**, showed the
preserved local counts, restored the private iCloud copy first and held the separate local copy back
from upload. Kai selected **Keep iCloud Copy**.

After that decision:

- [x] iPhone and Mac both showed 35 tracked cans, 33 logged cans, 2 bought cans and 5 favourites.
- [x] `Monster — Absolutely Zero` showed the same identity, rating, tags, context, dates and custom
  photo on both platforms.
- [x] Marking that can as a favourite on the iPhone propagated to the Mac.
- [x] Removing the favourite on the Mac propagated back to the iPhone.
- [x] The temporary non-overlapping title and note edits from CONCUR-01 converged on both devices.
- [x] Cleanup restored the original title, removed the temporary note and returned the favourite
  count to five.

Managed imports were asynchronous during this run. Some changes were not visible while both apps
remained open and appeared after a longer wait or app relaunch. The data converged, but this evidence
does not claim foreground delivery within a fixed time bound.

## Production promotion and TestFlight gate

Production promotion is irreversible and has now been completed for the additive Sipped V4 schema.
The retained before/after exports above are the release evidence for that operation. The remaining
#154 work starts at distribution archiving and TestFlight verification.

Remaining after schema promotion:

1. Archive signed iPhone and macOS Release products and inspect their embedded entitlements.
2. Run `scripts/verify_cloudkit_distribution_archive.sh <ios|macos> <archive>` against both
   distribution archives.
3. Upload build `2` to internal TestFlight.
4. Run the release-candidate baseline using disposable Production data and retain results.
5. Leave public distribution disabled while #171 remains open.
6. Stop release if either platform does not use the Production environment.

### 30 July 2026 readiness decision

Kai deliberately split the remaining offline, account-change, quota/storage, reinstall and
cross-device backup/restore scenarios into
[#171](https://github.com/gale-k/Sipped/issues/171), labelled `needs-testing`. The split does not
claim those scenarios passed. It narrows #154 to Production promotion and internal TestFlight
verification while public release remains gated by #171.

Repository preparation for #154 is ready for review:

- The retained Development schema export exists and the live iPhone/macOS baseline converged.
- Build `2` is assigned as the deliberate TestFlight candidate.
- `Sipped.entitlements` now expands the APNs environment from `SIPPED_APS_ENVIRONMENT`: Debug uses
  `development`, while Release uses `production`. The checked-in visionOS entitlement file remains
  empty so visionOS stays explicitly local-only for this release.
- Automatic signing must still select a distribution identity and distribution provisioning profile
  during archive/export. A distribution archive must be signed and its embedded entitlements
  inspected before a TestFlight build can be claimed to use Production.
- The read-only archive verifier rejects the wrong bundle ID, build number, container, CloudKit
  service, APNs environment, development identity or `get-task-allow` value.
- An unsigned generic macOS Release build passes in the repository verification environment.
- The focused release-verification tests compile, but this environment cannot start Xcode's
  sandboxed test-runner helper. The generic iOS Release build reaches asset compilation but cannot
  finish because CoreSimulator exposes no iOS runtime to `actool`. These infrastructure limits are
  not recorded as passing test or iOS build evidence.
- A 30 July 2026 iOS Release archive attempt succeeded only after Xcode automatically selected
  `Apple Development: its.kai.gale@gmail.com (8788SZ4535)` and `iOS Team Provisioning Profile:
  Kai.Sipped`. The verifier rejected that archive with `Archive uses a development signing
  identity`, so the Distribution Build checklist remains incomplete until Xcode/App Store Connect
  produces distribution-signed iPhone and macOS archives.
- The Production schema was explicitly approved and promoted. Dated before- and post-promotion
  Production schema captures are retained, and the post-promotion export matches Development.
- No TestFlight build has been uploaded and no Production user records have been created by this
  preparation.

The readiness state is therefore **READY FOR DISTRIBUTION ARCHIVING AND INTERNAL TESTFLIGHT**, not
a claim that RELEASE-04–05 passed. Public release remains gated by #171.

## Rollback and emergency disable

CloudKit schema promotion cannot be rolled back. The operational response therefore disables the
client rollout rather than attempting to delete production fields:

1. Stop TestFlight external distribution and do not submit the affected build to App Review.
2. Preserve the Development/Production schema captures, device ledgers, managed-event journal,
   preserved V3 store and verified v13/v14 ZIP evidence.
3. Ask affected testers to stop editing on additional devices; do not delete their private
   CloudKit data.
4. Ship or reinstall the last known-good build only when its schema is compatible. The adoption
   ledger selects the preserved local V4 copy after a confirmed account loss and never reopens V3
   with CloudKit.
5. If a code emergency-disable is required, release an additive patch whose platform policy
   selects `SippedLocalV4` before mounting the cloud store. Copy verified data out through the
   existing adoption/recovery workflow; never repoint the CloudKit configuration at V3.
6. Keep manual ZIP export available so the data currently cached on each device can be recovered.
7. Diagnose using copies. Never delete Production records or reset the container as a first
   response.

## Known limitations before release

- Live baseline cross-device convergence, photo arrival and non-overlapping edit reconciliation
  passed. Offline, account-change, quota/storage, reinstall and cross-device backup/restore
  evidence remains pending in #171.
- Production promotion is complete; internal TestFlight evidence remains pending in #154.
- During the recorded Development run, some remote changes became visible only after a longer wait
  or app relaunch. No data was lost, but a foreground-delivery latency guarantee has not been
  established.
- An installation that loses its device-local ledger while it owns an **unverified** initial seed
  lease fails closed. Another device cannot take over automatically because it cannot prove
  whether the first device partially uploaded records. Recovery requires the original installation
  or an operator-led review; this prevents duplicate or destructive reseeding.
- CloudKit imports and external photo assets are asynchronous. The UI intentionally shows partial
  metadata and retryable placeholders rather than promising an arrival time.
- iPad and visionOS use explicit local V4 stores for this first cloud release.
  visionOS has no iCloud or push entitlement and is deliberately excluded from the cloud verification matrix.
- CloudKit is not a historical backup. A synced deletion propagates, so users still need manual ZIP
  backups for point-in-time recovery.
