# Barcode identity correction verification

Verified locally on Kai's Mac on 2026-10-04, on `issue-298-native-barcode-camera`.
This correction accompanies the camera feature. No GitHub Actions are used.
Temporary results, profiles and DerivedData are isolated under
`/private/tmp/sipped-barcode-identity-fix-fflhOodX` and removed after verification.
Recreate that directory before replaying the commands below.

## Corrected behaviour

An explicitly selected saved can remains actionable when another can in the same brand shares
its legacy backup ID. `SavedBarcodeCandidate` requires physical and sync identity;
`BarcodeAssociationTarget` checks exactly one current physical row and exactly one sync owner,
then verifies those identities resolve to the same row with unchanged brand and backup ID.
Selection also retains the existing displayed-value, revision, scope and catalogue validation.
The ordinary editor rechecks identity on Save and conflict retry.

Portable routes without an in-session physical selection hint remain fail-closed for shared
backup IDs. No schema, migration, backup ID rewrite, record merge or alternative save path is added.
Existing packaging links and unrelated collection data are preserved.

## Unit and regression tests

```sh
env LLVM_PROFILE_FILE=/private/tmp/sipped-barcode-identity-fix-fflhOodX/mac-%p.profraw \
xcodebuild -project Sipped.xcodeproj -scheme Sipped \
-destination 'platform=macOS' \
-derivedDataPath /private/tmp/sipped-barcode-identity-fix-fflhOodX/MacDerivedData \
-resultBundlePath /private/tmp/sipped-barcode-identity-fix-fflhOodX/Unit-Final.xcresult \
-enableCodeCoverage NO -parallel-testing-enabled NO \
-disableAutomaticPackageResolution -skipPackageUpdates \
-only-testing:SippedTests/SavedBarcodeLookupTests \
-only-testing:SippedTests/BrandSearchTests \
-only-testing:SippedTests/RetailBarcodeTests \
-only-testing:SippedTests/BrandCollectionTests \
-only-testing:SippedTests/BrandTrackingTests \
-only-testing:SippedTests/SippedCanEditConflictTests \
-only-testing:SippedTests/BackupV13Tests \
-only-testing:SippedTests/AppNavigationTests \
-only-testing:SippedTests/BarcodeCaptureSessionTests \
test CODE_SIGNING_ALLOWED=NO SWIFT_EMIT_LOC_STRINGS=NO \
> /private/tmp/sipped-barcode-identity-fix-fflhOodX/unit-final.log 2>&1
```

**TEST SUCCEEDED**, exit 0: **147 tests, zero failures**. Includes 18 saved lookup checks and
existing Collection, tracking, search, retail validation, conflict, backup, navigation and capture
coverage. The new production-shaped case saves three real SwiftData rows sharing one backup ID,
with distinct sync IDs; both without packaging and with a production-created packaging assignment,
every explicit choice resolves its exact owner without writes or ID changes. The negative case
checks missing/replaced rows, duplicate selected projections, changed brand/backup ID, stale
revision, disabled brand and absent physical/sync evidence. Duplicate sync owners remain rejected.
Existing tracking/Collection tests retain ambiguous portable-route rejection and exact hint resolution.

The first run used `Unit.xcresult`/`unit.log` and failed one new assertion that duplicated an
arbitrary fetched row instead of the selected row. SwiftData fetch order is unspecified.
The corrected test explicitly duplicates the selected projection; the command above reran the
entire focused suite and passed.

## Simulator UI

```sh
env LLVM_PROFILE_FILE=/private/tmp/sipped-barcode-identity-fix-fflhOodX/ui-%p.profraw \
xcodebuild -project Sipped.xcodeproj -scheme SippedUITests \
-destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
-derivedDataPath /private/tmp/sipped-barcode-identity-fix-fflhOodX/SimulatorDerivedData \
-resultBundlePath /private/tmp/sipped-barcode-identity-fix-fflhOodX/UI.xcresult \
-enableCodeCoverage NO -parallel-testing-enabled NO \
-disableAutomaticPackageResolution -skipPackageUpdates \
-only-testing:SippedUITests/SavedBarcodeLookupUITests \
-only-testing:SippedUITests/BarcodeScannerUITests \
test SWIFT_EMIT_LOC_STRINGS=NO \
> /private/tmp/sipped-barcode-identity-fix-fflhOodX/ui.log 2>&1
```

The initial run completed all 11 cases: **10 existing cases passed**; the new case failed
only because its test looked for a drink-name navigation bar after successfully opening detail.
The corrected assertion checks the drink's actual visible name. A focused rerun then reached the
Back action and exposed the test's assumed direct Fridge route; the runtime hierarchy showed
Collection beneath detail. The final test pops that observed stack using its `BackButton` controls.
No application code changed during these UI automation corrections.

The final focused rerun used:

```sh
env LLVM_PROFILE_FILE=/private/tmp/sipped-barcode-identity-fix-fflhOodX/ui-%p.profraw \
xcodebuild -project Sipped.xcodeproj -scheme SippedUITests \
-destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
-derivedDataPath /private/tmp/sipped-barcode-identity-fix-fflhOodX/SimulatorDerivedData \
-resultBundlePath /private/tmp/sipped-barcode-identity-fix-fflhOodX/UI-SharedID-Confirmed.xcresult \
-enableCodeCoverage NO -parallel-testing-enabled NO \
-disableAutomaticPackageResolution -skipPackageUpdates \
-only-testing:SippedUITests/SavedBarcodeLookupUITests/testSharedBackupIDAssociationCancelSaveRelaunchOpenAndAddAnother \
test SWIFT_EMIT_LOC_STRINGS=NO \
> /private/tmp/sipped-barcode-identity-fix-fflhOodX/ui-shared-confirmed.log 2>&1
```

**TEST SUCCEEDED**, exit 0: **1 test, zero failures**, 61.722 seconds. Target: iPhone 17 Pro Max,
iOS 26.5. Combined evidence: all **11 UI cases passed across the runs**, rather than claiming the
initial full run succeeded. The new journey selects one of two rows sharing a backup ID,
cancels without attaching, saves through the normal editor, relaunches, sees only the selected
owner matched, verifies its detail name, and opens/cancels Add another with the reviewed code.
Existing journeys cover scope, disabled/hidden brands, ordinary association and Add another,
manual recovery, camera review/cancellation and capture fallback.

The intermediate focused rerun used `UI-SharedID-Final.xcresult`/`ui-shared-final.log`; all other
arguments were identical to the final command above. Its failure was the Back-label assumption.

Exported the final attachment using:

```sh
xcrun xcresulttool export attachments \
--path /private/tmp/sipped-barcode-identity-fix-fflhOodX/UI-SharedID-Confirmed.xcresult \
--output-path /private/tmp/sipped-barcode-identity-fix-fflhOodX/screens-confirmed
```

Visually inspected the shared-ID selected-owner screenshot: the correct name and packaging
label appear, Open saved drink and Add another are reachable, and the recovery warning is absent.

## Physical iPhone

```sh
env LLVM_PROFILE_FILE=/private/tmp/sipped-barcode-identity-fix-fflhOodX/device-%p.profraw \
SIPPED_DERIVED_DATA=/private/tmp/sipped-barcode-identity-fix-fflhOodX/DeviceDerivedData \
SIPPED_COREDEVICE_ID=00008150-000642141420401C \
/Users/kai/.codex/skills/deploy-sipped-to-iphone/scripts/deploy_sipped_to_iphone.sh \
> /private/tmp/sipped-barcode-identity-fix-fflhOodX/device.log 2>&1
```

Build: **BUILD SUCCEEDED**. Install: **App installed**, `bundleID: Kai.Sipped`, installation URL
`file:///private/var/containers/Bundle/Application/1775BA69-BA80-4975-AAAA-FA2AF47D7185/Sipped.app/`.
Launch: **blocked**, `FBSOpenApplicationErrorDomain` code 7, because the device was locked.
The user was asked to unlock the phone. A final read-only check still reported `passcodeRequired: true`:

```sh
xcrun devicectl device info lockState --device 00008150-000642141420401C --timeout 20
```

When unlocked, the installed app can be launched without rebuilding:

```sh
xcrun devicectl device process launch --device 00008150-000642141420401C Kai.Sipped
```

This first deployment did not establish launch success. The subsequent successful deployment is
recorded below. The application implementation matches the final tested code; later edits only
corrected UI automation and completed documentation.

### Successful redeployment

At the user's subsequent deployment request on 2026-10-04, ran locally:

```sh
env LLVM_PROFILE_FILE=/private/tmp/sipped-iphone-deploy-SUKiKfcO/device-%p.profraw \
SIPPED_DERIVED_DATA=/private/tmp/sipped-iphone-deploy-SUKiKfcO/DerivedData \
SIPPED_COREDEVICE_ID=00008150-000642141420401C \
/Users/kai/.codex/skills/deploy-sipped-to-iphone/scripts/deploy_sipped_to_iphone.sh \
> /private/tmp/sipped-iphone-deploy-SUKiKfcO/deploy.log 2>&1
```

**Exit 0**, with separate proof for every stage:

- Build: **BUILD SUCCEEDED**.
- Install: **App installed**, `bundleID: Kai.Sipped`, on-device installation URL
  `file:///private/var/containers/Bundle/Application/7F8A9037-6DC0-43F0-B5F8-C2F932CB5177/Sipped.app/`.
- Launch: **Launched application with Kai.Sipped bundle identifier**.

The temporary deployment directory was removed afterward. This establishes launch success.
The subsequent user screenshots below verify the January Original selection/editor handoff.

### User verification on iPhone

On 2026-10-04, the user reported that the flow was working and supplied `IMG_2773.heic` and
`IMG_2774.heic`. Both screenshots were inspected. The selected Monster Original, Original
packaging, dated 24 January 2026 now offers **Review association** without the recovery warning.
The following screenshot shows the ordinary Edit Can form with barcode draft `5060166690007`
and Save available. This confirms the formerly blocked selection/editor handoff on the user's
actual record. The screenshots do not show a completed Save, subsequent lookup/relaunch, or
native optical recognition, so those outcomes are not inferred from the screenshots. The user
later separately reported successful camera use in normal light, low light and glare and successful
manual entry; that report is recorded in [camera verification](BARCODE_CAMERA_VERIFICATION.md).
Temporary PNG conversions were deleted; the original attachments were left unchanged.

## Remaining boundaries

Automated UI uses an opt-in isolated fixture with two physical records sharing a backup ID and
one production packaging link. No private phone database is used in these tests. Successful
Save/relaunch on the phone and native optical accuracy are not established by the supplied screenshots.
The separate user-reported physical trial and final delivery are recorded in camera verification.
Existing camera work and the unrelated `default.profraw` remain intact.


## Final review and cleanup

`git diff --check` passes. All affected handoffs still re-fetch and validate before acting;
the ordinary editor remains the only association persistence path. Task temporary files,
build products, results, profiles and screenshots were removed after verification.
The pre-existing untracked `default.profraw` remains byte-for-byte unchanged:
`f769ce7ed25b319f9c0463a7739b045d8d83c96226278feb5022632718168f5b` (SHA-256).
