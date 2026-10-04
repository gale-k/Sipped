# Native barcode capture verification

Issue #298, branch `issue-298-native-barcode-camera`, based on `5e541cc`. All automated checks run
locally on Kai's Mac; no GitHub Actions are triggered or used. DerivedData, result bundles and
profiles are isolated under `/private/tmp/sipped-298-kbwLjq1e` and removed after verification.

## Unit and lookup regressions

```sh
env LLVM_PROFILE_FILE=/private/tmp/sipped-298-kbwLjq1e/mac-%p.profraw \
xcodebuild -project Sipped.xcodeproj -scheme Sipped \
-destination 'platform=macOS' \
-derivedDataPath /private/tmp/sipped-298-kbwLjq1e/MacDerivedData \
-resultBundlePath /private/tmp/sipped-298-kbwLjq1e/Unit.xcresult \
-enableCodeCoverage NO -parallel-testing-enabled NO \
-disableAutomaticPackageResolution -skipPackageUpdates \
-only-testing:SippedTests/BarcodeCaptureSessionTests \
-only-testing:SippedTests/RetailBarcodeTests \
-only-testing:SippedTests/SavedBarcodeLookupTests \
-only-testing:SippedTests/BrandSearchTests \
test CODE_SIGNING_ALLOWED=NO SWIFT_EMIT_LOC_STRINGS=NO \
> /private/tmp/sipped-298-kbwLjq1e/unit.log 2>&1
```

**TEST SUCCEEDED**, exit 0: 56 tests, zero failures. This includes four new capture-gate/payload
checks, 11 existing retail-barcode checks, 16 saved-lookup checks and 25 search checks. It also
builds the macOS target, where camera capture is excluded and manual entry remains available.
The final subsequent implementation changes are confined to the iOS adapter and its UI tests.

## Simulator UI

```sh
env LLVM_PROFILE_FILE=/private/tmp/sipped-298-kbwLjq1e/ui-%p.profraw \
xcodebuild -project Sipped.xcodeproj -scheme SippedUITests \
-destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
-derivedDataPath /private/tmp/sipped-298-kbwLjq1e/SimulatorDerivedData \
-resultBundlePath /private/tmp/sipped-298-kbwLjq1e/ScannerUI-Final.xcresult \
-enableCodeCoverage NO -parallel-testing-enabled NO \
-disableAutomaticPackageResolution -skipPackageUpdates \
-only-testing:SippedUITests/BarcodeScannerUITests \
-only-testing:SippedUITests/SavedBarcodeLookupUITests \
test SWIFT_EMIT_LOC_STRINGS=NO \
> /private/tmp/sipped-298-kbwLjq1e/ui-final.log 2>&1
```

**TEST SUCCEEDED**, exit 0: 10 tests, zero failures in 296.155 seconds. Target: iPhone 17 Pro Max
Simulator, iOS 26.5. Five new scanner journeys and five existing saved-lookup journeys passed.
Injected events exercise duplicate recognition, explicit review/restart, UPC-E format preservation,
invalid reads, denied/restricted/unsupported/startup failures, delayed callbacks after Cancel,
background/resume, runtime failure/retry and typed-draft preservation. Existing journeys exercise
association Cancel/Save/relaunch, Add another, brand scope, exact detail routing and brand recovery.

The first compilation attempt exposed an explicit Combine import requirement and VisionKit's
non-open controller; the final implementation uses ordinary UIKit containment. An earlier UI run
had one ambiguous automation query for nested Cancel buttons. The corrected test selects the
scanner navigation bar specifically. That earlier run completed its test cases but stalled during
result finalization and was terminated; it is not counted as successful verification.

### Screenshot QA

Exported the final result attachments using:

```sh
xcrun xcresulttool export attachments \
--path /private/tmp/sipped-298-kbwLjq1e/ScannerUI-Final.xcresult \
--output-path /private/tmp/sipped-298-kbwLjq1e/screens-final
```

Opened and visually inspected five final screenshots: the captured digits/format/Use barcode/
Scan again/manual review screen, and denied/restricted/unsupported/startup-failure recovery at
accessibility XXXL after scrolling to the fallback actions. Text and controls wrap within the
screen and remain reachable; no concrete visual defects were found in those inspected controls.
These screenshots contain injected capture/fallback states, not a native optical preview.

## Physical iPhone

Deployment uses the separately invoked deploy-sipped-to-iphone skill. Its exact command is:

```sh
env LLVM_PROFILE_FILE=/private/tmp/sipped-298-kbwLjq1e/device-%p.profraw \
SIPPED_DERIVED_DATA=/private/tmp/sipped-298-kbwLjq1e/DeviceDerivedData \
SIPPED_COREDEVICE_ID=00008150-000642141420401C \
/Users/kai/.codex/skills/deploy-sipped-to-iphone/scripts/deploy_sipped_to_iphone.sh \
> /private/tmp/sipped-298-kbwLjq1e/device-final.log 2>&1
```

Early native deployment: exit 0, separately evidenced **BUILD SUCCEEDED**, **App installed**
with `bundleID: Kai.Sipped` and an on-device installation URL, then **Launched application with
Kai.Sipped bundle identifier**. The built bundle contains the camera usage description.
Final deployment after the final local checks: exit 0, **BUILD SUCCEEDED**, **App installed**
with `bundleID: Kai.Sipped` and installation URL
`file:///private/var/containers/Bundle/Application/F7659914-2807-40A2-8932-1FAEC92FE122/Sipped.app/`,
then **Launched application with Kai.Sipped bundle identifier**. The implementation code is
unchanged after this final deployment; subsequent edits only finish this verification record.

Read-only `xcrun devicectl device info details --device 00008150-000642141420401C` identifies the
connected phone as **iPhone 17 Pro Max, iOS 27.0.1 (24A446)**. Build/install/launch do not establish
optical accuracy, camera permission interaction or live VoiceOver behavior.

### Physical-can trial

The initial camera approach is VisionKit, using native guidance, highlights, tap-to-focus and
pinch-to-zoom. No custom torch or AVFoundation capture session is introduced without physical
trial evidence demonstrating a need.

On 2026-10-04, after the successful device deployment and association correction, the user
reported the workflow was working. Asked whether they used camera scanning in normal light,
low light/glare or typed digits, they answered "all of the abovr". This is recorded as a user report
of successful camera scanning across those lighting conditions and successful manual entry.
The trial concerns Monster Original with printed barcode `5060166690007`; the supplied screenshots
show Review association available for its January record and that code staged in the ordinary editor.
See [identity verification](BARCODE_IDENTITY_FIX_VERIFICATION.md) for the screenshot evidence.

VisionKit remains the selected camera approach. No focus/retry issue requiring custom AVFoundation
control was reported. The user did not provide per-condition recognition logs, timing, sample counts
or separate captured-format screenshots. These observations establish a small user-reported trial,
not a general accuracy measurement. Live VoiceOver behavior remains unverified; automated
large-text and accessible-control journeys are recorded above.

## Diff and preservation

`git diff --check` passes. No persistence schema or stored drink data changes are introduced by capture. Scanning provides
only a transient, validated code to the existing read-only saved lookup. Ordinary result selection
and editor Save retain ownership of navigation and persistence. Task-created temporary artifacts
are removed after verification. The pre-existing untracked `default.profraw` is preserved with
SHA-256 `f769ce7ed25b319f9c0463a7739b045d8d83c96226278feb5022632718168f5b`.


## Final delivery verification

Before committing/pushing the combined camera feature and shared-backup-ID correction on
2026-10-04, reran the relevant local suite using `/private/tmp/sipped-298-delivery-x5fKMlCq`.
Recreate this directory before replaying these commands. No GitHub Actions were used.

```sh
env LLVM_PROFILE_FILE=/private/tmp/sipped-298-delivery-x5fKMlCq/mac-%p.profraw \
xcodebuild -project Sipped.xcodeproj -scheme Sipped \
-destination 'platform=macOS' \
-derivedDataPath /private/tmp/sipped-298-delivery-x5fKMlCq/MacDerivedData \
-resultBundlePath /private/tmp/sipped-298-delivery-x5fKMlCq/Unit.xcresult \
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
> /private/tmp/sipped-298-delivery-x5fKMlCq/unit.log 2>&1
```

**TEST SUCCEEDED**, exit 0: **147 tests, zero failures**. Includes the final shared-ID positive
and negative regressions, capture gate, exact lookup, edit conflict, backup and navigation coverage.

```sh
env LLVM_PROFILE_FILE=/private/tmp/sipped-298-delivery-x5fKMlCq/ui-%p.profraw \
xcodebuild -project Sipped.xcodeproj -scheme SippedUITests \
-destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
-derivedDataPath /private/tmp/sipped-298-delivery-x5fKMlCq/SimulatorDerivedData \
-resultBundlePath /private/tmp/sipped-298-delivery-x5fKMlCq/UI.xcresult \
-enableCodeCoverage NO -parallel-testing-enabled NO \
-disableAutomaticPackageResolution -skipPackageUpdates \
-only-testing:SippedUITests/SavedBarcodeLookupUITests \
-only-testing:SippedUITests/BarcodeScannerUITests \
test SWIFT_EMIT_LOC_STRINGS=NO \
> /private/tmp/sipped-298-delivery-x5fKMlCq/ui.log 2>&1
```

**TEST SUCCEEDED**, exit 0: **11 tests, zero failures**, 353.425 seconds, in one complete run.
Target: iPhone 17 Pro Max Simulator, iOS 26.5. The final shared-ID journey covers association
Cancel/Save/relaunch, exact owner detail, retained packaging and Add another cancellation.
The five camera and five remaining saved-lookup journeys also passed.

### Regression review

Review scope: the complete camera/identity working-tree implementation relative to `5e541cc`.
**No additional confirmed regressions found.** Capture remains transient and read-only;
manual entry and recovery remain available; dismissal, queued callbacks, permission changes and
backgrounding retain the capture gate; exact actions and ordinary Save continue to validate live
physical/sync identity. Portable duplicate routes still require their existing in-session hint.
No schema, identity rewrite, record merge, provider integration or alternate persistence path is added.
The review made no source-code changes. Documentation records the final checks and user trial report.
Live VoiceOver and measured optical accuracy remain unverified; no unrelated failing check was found.


### Final iPhone deployment before commit

After the fresh local unit/UI checks completed, ran:

```sh
env LLVM_PROFILE_FILE=/private/tmp/sipped-298-delivery-x5fKMlCq/device-%p.profraw \
SIPPED_DERIVED_DATA=/private/tmp/sipped-298-delivery-x5fKMlCq/DeviceDerivedData \
SIPPED_COREDEVICE_ID=00008150-000642141420401C \
/Users/kai/.codex/skills/deploy-sipped-to-iphone/scripts/deploy_sipped_to_iphone.sh \
> /private/tmp/sipped-298-delivery-x5fKMlCq/device.log 2>&1
```

**Exit 0**, with separate successful evidence for each stage:

- Build: **BUILD SUCCEEDED**.
- Install: **App installed**, `bundleID: Kai.Sipped`, on-device installation URL
  `file:///private/var/containers/Bundle/Application/C8F8E4E8-4C92-4409-A437-1A28E3C94758/Sipped.app/`.
- Launch: **Launched application with Kai.Sipped bundle identifier**.

Only documentation was edited after the final tested/deployed application code.
The existing `default.profraw` retained its recorded SHA-256. The task's temporary build, test,
log, profile and PR-body artifacts are isolated and removed after delivery.
