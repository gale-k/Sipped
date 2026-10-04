# Saved barcode lookup verification

Local verification for [issue #297](https://github.com/gale-k/sipped/issues/297) on 2026-10-04,
on branch `issue-297-saved-barcode-lookup`. All commands ran on Kai's Mac from
`/Users/kai/Documents/Apps/Sipped`. No GitHub Actions were triggered or used as verification.
Task DerivedData, profiling output, result bundles, logs and inspected screenshots used
`/private/tmp/sipped-issue-297-wz4zh4qg`; these temporary artifacts are removed after verification.
Recreate that directory before replaying commands that redirect logs there.

## Unit and regression tests

```sh
env LLVM_PROFILE_FILE=/private/tmp/sipped-issue-297-wz4zh4qg/unit-profile-%p.profraw \
  xcodebuild -project Sipped.xcodeproj -scheme Sipped \
  -destination 'platform=macOS' \
  -derivedDataPath /private/tmp/sipped-issue-297-wz4zh4qg/DerivedData \
  -resultBundlePath /private/tmp/sipped-issue-297-wz4zh4qg/UnitTests-Complete.xcresult \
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
  test CODE_SIGNING_ALLOWED=NO SWIFT_EMIT_LOC_STRINGS=NO \
  > /private/tmp/sipped-issue-297-wz4zh4qg/unit-tests-complete.log 2>&1
```

**TEST SUCCEEDED: 141 tests, 0 failures.** Includes 16 saved-barcode tests and 125 existing
search, validation, Collection, tracking, edit-conflict, backup-preservation and navigation tests.
The saved-barcode cases cover canonical-only offline identification, hidden/disabled brands,
separate physical owners, explicit scope, catalogue owners, ambiguous identities, eight-digit and
packaging identity, unchanged model contexts, stale revisions and actual deletion, legacy-code
append/cancel, durable store reopen, new-form product values, visible association search,
UPC-E browser expansion, cancellation and warmed Collection photo-presence caches.

## iPhone 17 Pro Max simulator

```sh
env LLVM_PROFILE_FILE=/private/tmp/sipped-issue-297-wz4zh4qg/ui-profile-%p.profraw \
  xcodebuild -project Sipped.xcodeproj -scheme SippedUITests \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath /private/tmp/sipped-issue-297-wz4zh4qg/SimulatorDerivedData \
  -resultBundlePath /private/tmp/sipped-issue-297-wz4zh4qg/BarcodeUI-Complete.xcresult \
  -enableCodeCoverage NO -parallel-testing-enabled NO \
  -disableAutomaticPackageResolution -skipPackageUpdates \
  -only-testing:SippedUITests/SavedBarcodeLookupUITests \
  test SWIFT_EMIT_LOC_STRINGS=NO \
  > /private/tmp/sipped-issue-297-wz4zh4qg/ui-tests-complete.log 2>&1
```

**TEST SUCCEEDED: 5 tests, 0 failures, 161.419 seconds of test execution.** Journeys cover
multiple owners and hidden/disabled brands, scope narrowing/expansion, explicit detail opening,
association cancellation and ordinary Save followed by relaunch, Add another cancellation and
exactly one insertion, brand-management detour and cancellation, invalid input and accessibility XXXL.

Screenshot review removed the inactive Refresh results action for invalid input. The final
focused validation rerun used:

```sh
env LLVM_PROFILE_FILE=/private/tmp/sipped-issue-297-wz4zh4qg/ui-profile-%p.profraw \
  xcodebuild -project Sipped.xcodeproj -scheme SippedUITests \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath /private/tmp/sipped-issue-297-wz4zh4qg/SimulatorDerivedData \
  -resultBundlePath /private/tmp/sipped-issue-297-wz4zh4qg/BarcodeValidation-Final.xcresult \
  -enableCodeCoverage NO -parallel-testing-enabled NO \
  -disableAutomaticPackageResolution -skipPackageUpdates \
  -only-testing:SippedUITests/SavedBarcodeLookupUITests/testInvalidInputAndLargeTextRetainManualRecovery \
  test SWIFT_EMIT_LOC_STRINGS=NO \
  > /private/tmp/sipped-issue-297-wz4zh4qg/ui-validation-final.log 2>&1
```

**TEST SUCCEEDED: 1 test, 0 failures, 16.658 seconds.** Its inspected screenshot confirms
readable validation feedback, no inactive refresh action, reachable Continue manually and Cancel.
Other inspected screenshots show saved association after relaunch, exact-owner detail navigation,
multiple-owner rows and empty-brand recovery. Fridge buttons reflow by width so the fourth action
does not squeeze existing labels. Tests use opt-in isolated fixture stores; the phone deploy uses
the normal application configuration.

## Final macOS build

The validation-control adjustment changes view rendering only. The final shared view was compiled
on macOS after that change:

```sh
env LLVM_PROFILE_FILE=/private/tmp/sipped-issue-297-wz4zh4qg/mac-build-profile-%p.profraw \
  xcodebuild -project Sipped.xcodeproj -scheme Sipped \
  -destination 'platform=macOS' \
  -derivedDataPath /private/tmp/sipped-issue-297-wz4zh4qg/DerivedData \
  -disableAutomaticPackageResolution -skipPackageUpdates \
  build CODE_SIGNING_ALLOWED=NO SWIFT_EMIT_LOC_STRINGS=NO \
  > /private/tmp/sipped-issue-297-wz4zh4qg/mac-build-final.log 2>&1
```

**BUILD SUCCEEDED.**

## Physical iPhone

```sh
env LLVM_PROFILE_FILE=/private/tmp/sipped-issue-297-wz4zh4qg/device-build-profile-%p.profraw \
  SIPPED_DERIVED_DATA=/private/tmp/sipped-issue-297-wz4zh4qg/DeviceDerivedData \
  SIPPED_COREDEVICE_ID=00008150-000642141420401C \
  /Users/kai/.codex/skills/deploy-sipped-to-iphone/scripts/deploy_sipped_to_iphone.sh \
  > /private/tmp/sipped-issue-297-wz4zh4qg/device-deploy-final.log 2>&1
```

The script builds with `xcodebuild`, then separately installs the resulting bundle using
`devicectl device install app` and launches `Kai.Sipped` using `devicectl device process launch`.
Each step completed successfully:

- Build: explicit **BUILD SUCCEEDED**, exit 0.
- Install: explicit **App installed**, `bundleID: Kai.Sipped`, and an on-device installation URL.
- Launch: explicit **Launched application with Kai.Sipped bundle identifier**, exit 0.

This proves build/install/launch, not physical-camera behaviour or interaction with Kai's real
collection. Camera capture belongs to #298; integrated provider suggestions belong to #299/#300.
The browser handoff URL policy is tested locally; no live provider response was imported or tested.

## Diff and preservation

`git diff --check` passes. Existing schema, durable navigation and normal editor persistence remain
in place. Git delivery follows separate user authorization. The pre-existing untracked
`default.profraw` was preserved byte-for-byte:

```text
SHA-256 f769ce7ed25b319f9c0463a7739b045d8d83c96226278feb5022632718168f5b
```
