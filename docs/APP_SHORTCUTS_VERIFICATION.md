# App Shortcuts local verification

Issue #320, 6 November 2026. Xcode 27.0 (27A266a), SDK 27.0, local Mac only.
The iPhone simulator is an iPhone 17 Pro Max on iOS 26.5. No GitHub Actions were
triggered or used. All Xcode products, result bundles and profiling output were isolated under
`/private/tmp/sipped-issue-320`; task artifacts are removed after review.

## Unit and build checks

The first macOS compilation caught a missing Combine import and an actor-isolated test-fixture
property used by a nonisolated catalog reader. Both were corrected before testing.

The standalone macOS build succeeded:

```sh
LLVM_PROFILE_FILE=/private/tmp/sipped-issue-320/%p.profraw \
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=macOS' \
  -derivedDataPath /private/tmp/sipped-issue-320/mac \
  build CODE_SIGNING_ALLOWED=NO
```

The focused suite succeeded: **66 tests, zero failures** (10 new shortcut tests plus existing
inbound-navigation, widget-snapshot and Smart Shelf tests):

```sh
LLVM_PROFILE_FILE=/private/tmp/sipped-issue-320/%p.profraw \
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=macOS' \
  -derivedDataPath /private/tmp/sipped-issue-320/mac \
  -resultBundlePath /private/tmp/sipped-issue-320/focused.xcresult \
  -only-testing:SippedTests/AppShortcutTests \
  -only-testing:SippedTests/AppInboundNavigationTests \
  -only-testing:SippedTests/SippedWidgetSnapshotTests \
  -only-testing:SippedTests/SmartShelfTests test CODE_SIGNING_ALLOWED=NO
```

The full suite succeeded: **1,108 tests, one intentional opt-in live-provider skip, zero failures**.
It includes existing URL/notification/restoration, widget, persistence, brand and shelf checks.

```sh
LLVM_PROFILE_FILE=/private/tmp/sipped-issue-320/%p.profraw \
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=macOS' \
  -derivedDataPath /private/tmp/sipped-issue-320/mac \
  -resultBundlePath /private/tmp/sipped-issue-320/mac-full-final.xcresult \
  test CODE_SIGNING_ALLOWED=NO
```

The final large-text layout change is also checked with the same full-suite command using
`mac-reviewed.xcresult` as its result bundle. It also succeeded: **1,108 tests, one intentional
skip, zero failures** (exit 0).
The final barcode handoff guard uses the same full-suite command with
`mac-handoff-final.xcresult`. It succeeded: **1,108 tests, one intentional skip, zero failures**,
exit 0.

The extracted app metadata (`Sipped.app/Metadata.appintents/extract.actionsdata`) was inspected:
three actions/automatic shortcuts, two entity types, foreground execution and no entity
properties exposing private drink content. The widget bundle retains its existing independent
configuration metadata; no shortcut implementation or SwiftData access was added to it.

## Simulator interaction and screenshots

Passing shortcut journeys exercise default and configured-brand forms, explicit Save and Cancel,
FIFO delivery with duplicate invocation IDs, scanner denied/restricted/unsupported/start-failure
recovery, manual/offline entry, stable shelf IDs after rename, and unavailable-shelf recovery at
accessibility XXXL. A real system Shortcuts UI check finds all three Sipped actions.

The final navigation regression command is:

```sh
LLVM_PROFILE_FILE=/private/tmp/sipped-issue-320/%p.profraw \
xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath /private/tmp/sipped-issue-320/ios-current \
  -resultBundlePath /private/tmp/sipped-issue-320/ui-final.xcresult \
  -parallel-testing-enabled NO -collect-test-diagnostics never \
  -only-testing:SippedUITests/AppShortcutsUITests \
  -skip-testing:SippedUITests/AppShortcutsUITests/testSystemShortcutWaitsForExistingDraftAndPreservesCancel \
  -only-testing:SippedUITests/MultiBrandUserJourneysUITests/testThreeTabShellAndFridgeFeatureSheets \
  -only-testing:SippedUITests/SmartShelfUITests/testSaveCancelApplyUpdateRevertAndDetailReturn \
  -only-testing:SippedUITests/SmartShelfUITests/testPortablePinsRenameReorderAndOpenInEveryFridgePresentation \
  test CODE_SIGNING_ALLOWED=NO
```

Result: **10 tests, zero failures**, `TEST SUCCEEDED`, exit 0. This covers seven shortcut journeys,
the existing three-tab/Fridge feature-sheet journey, and two shelf save/pin/back/restoration journeys.

The final recovery-button correction and existing large-text shelf route are checked separately:

```sh
LLVM_PROFILE_FILE=/private/tmp/sipped-issue-320/%p.profraw \
xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath /private/tmp/sipped-issue-320/ios-current \
  -resultBundlePath /private/tmp/sipped-issue-320/ui-large-text-reviewed.xcresult \
  -parallel-testing-enabled NO -collect-test-diagnostics never \
  -only-testing:SippedUITests/AppShortcutsUITests/testUnknownShelfShortcutRemainsUnavailableAtAccessibilityXXXL \
  -only-testing:SippedUITests/AppShortcutsUITests/testSystemShortcutWaitsForExistingDraftAndPreservesCancel \
  -only-testing:SippedUITests/SmartShelfUITests/testUnknownShelfRouteStaysUnavailableAtLargeText \
  test CODE_SIGNING_ALLOWED=NO
```

Result: **two tests passed, one explicit signed-device-only skip, zero failures**, exit 0.

The final queued scanner-to-form handoff was then checked alongside large-text recovery:

```sh
LLVM_PROFILE_FILE=/private/tmp/sipped-issue-320/%p.profraw \
xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath /private/tmp/sipped-issue-320/ios-current \
  -resultBundlePath /private/tmp/sipped-issue-320/ui-handoff-final.xcresult \
  -parallel-testing-enabled NO -collect-test-diagnostics never \
  -only-testing:SippedUITests/AppShortcutsUITests/testMultipleColdRequestsRemainFIFOAcrossSheetDismissals \
  -only-testing:SippedUITests/AppShortcutsUITests/testUnknownShelfShortcutRemainsUnavailableAtAccessibilityXXXL \
  test CODE_SIGNING_ALLOWED=NO
```

Result: **two tests passed, zero failures**, exit 0. The next request waits while the manual
follow-on form is visible and continues only after Cancel. The invocation remains pending across
the lookup's dismissal, staged handoff and any recovery alert.

Screenshots were opened and visually inspected for the editable All Enabled form, denied-camera
manual recovery, the renamed shelf with its matching record, unavailable-shelf recovery, and the
three action tiles in Apple's Shortcuts app. Accessibility XXXL inspection identified an existing
recovery-button label overflowing its background; the label now requests its full wrapped height.
The corrected label was visually rechecked inside its background at accessibility XXXL, and the
test successfully taps it to clear the unavailable shelf.

Earlier UI runs exposed startup timing, a UI-fixture CloudKit account lookup and test-driver
assumptions. The cold shortcut now resolves under the existing startup cover and waits for Home's
committed frame; synthetic UI sessions use a no-account provider. `XCUIApplication.open(URL)`
relaunches this test app, so URL-injection tests prove value delivery and persisted identity rather
than warm draft preservation. They are not presented as actual Siri/Action button execution.

## Real system execution boundary

The system-execution test was attempted on Simulator. Seven other shortcut journeys passed, but
running the real Scan action failed before intent execution. `linkd` logged that it could not get
Sipped's team ID and consequently could not load its App Shortcuts provider. The usual simulator
signature is ad hoc; merely requesting the development identity still produced “Sign to Run
Locally.” Temporary development-signature probes did not yield a testable process: test launches
failed with simulator spawn error 163. These experiments do not establish a product failure or a
successful system handoff.

The real-system draft-preservation test therefore explicitly requires a development-signed
physical device. Simulator tests continue to cover discovery, the intent `perform()` methods and
the production router independently.

The physical-device attempt used:

```sh
LLVM_PROFILE_FILE=/private/tmp/sipped-issue-320/%p.profraw \
xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=iOS,id=00008150-000642141420401C' \
  -derivedDataPath /private/tmp/sipped-issue-320/phone-ui \
  -resultBundlePath /private/tmp/sipped-issue-320/phone-shortcuts.xcresult \
  -parallel-testing-enabled NO -collect-test-diagnostics never \
  -only-testing:SippedUITests/AppShortcutsUITests/testSystemShortcutWaitsForExistingDraftAndPreservesCancel \
  test
```

The signed app and test runner built and installed. **Zero tests executed**: iOS timed out while
enabling automation mode (`XCTFuture` code 1000), so this command exited 65. Warm draft preservation
through the actual system action still needs this device journey; the test is retained for retry.

## Physical installation and launch

The normal signed app was subsequently built, installed with `devicectl` and launched without
synthetic UI-test environment variables:

```sh
LLVM_PROFILE_FILE=/private/tmp/sipped-issue-320/%p.profraw \
SIPPED_DERIVED_DATA=/private/tmp/sipped-issue-320/phone-ui \
SIPPED_COREDEVICE_ID=00008150-000642141420401C \
/Users/kai/.codex/skills/deploy-sipped-to-iphone/scripts/deploy_sipped_to_iphone.sh
```

**Build succeeded; installation succeeded; launch succeeded.** The script runs these commands:

```sh
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=iOS,id=00008150-000642141420401C' \
  -derivedDataPath /private/tmp/sipped-issue-320/phone-ui build
xcrun devicectl device install app --device 00008150-000642141420401C \
  /private/tmp/sipped-issue-320/phone-ui/Build/Products/Debug-iphoneos/Sipped.app
xcrun devicectl device process launch --device 00008150-000642141420401C Kai.Sipped
```

The script was run again after the final barcode-handoff correction. **Build and installation
succeeded**, but launch was blocked by the phone locking (`FBSOpenApplicationErrorDomain` code 7,
`Locked`). The latest installed build's launch is blocked until the device is unlocked; the earlier
successful launch does not prove this last revision launched.

This confirms installation/launch, not a completed manual feature check. Physical camera capture,
Action button configuration/press, spoken Siri, Spotlight discovery/routing and spoken VoiceOver
remain unverified. iPad runtime and macOS system-surface interactions were not exercised; macOS
compilation and unit checks passed. English resources and large-text UI were checked, without
claiming additional-language or spoken-assistive-technology verification.

## Final review

The implementation does not change the persistence schema, normal Save or Health permission/write
paths. UI fixtures use unique stores/defaults/catalogs. The complete source/resource/documentation
diff was reviewed, and `git diff --check` passed. Changes remain uncommitted on
`issue-320-app-shortcuts`; nothing was pushed and no issue or PR was changed.

The 50 task-owned simulator sessions and matching defaults files, task crash report, and isolated
DerivedData/results/profiles/screenshots/signing probes were removed. No task shortcut catalogs
remain in simulator fixtures, and the simulator was returned to its initial shut-down state.
The pre-existing untracked `default.profraw` was preserved byte-for-byte; its SHA-256 remains
`f769ce7ed25b319f9c0463a7739b045d8d83c96226278feb5022632718168f5b`.
