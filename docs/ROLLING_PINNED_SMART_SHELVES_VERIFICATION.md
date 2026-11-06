# Issue #319 local verification

Run on Kai's Mac on 6 November 2026. All build products and test output used isolated DerivedData
under `/private/tmp/sipped-issue-319`. No GitHub Actions were triggered or used. Physical-iPhone
work was initially excluded; Kai subsequently authorised the cable deployment recorded below.

## Build and unit checks

```sh
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath /private/tmp/sipped-issue-319/mac \
  build CODE_SIGNING_ALLOWED=NO

xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath /private/tmp/sipped-issue-319/mac \
  -only-testing:SippedTests/SmartShelfTests \
  -only-testing:SippedTests/SmartShelfRollingPinTests \
  -only-testing:SippedTests/AppInboundNavigationTests test CODE_SIGNING_ALLOWED=NO

xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath /private/tmp/sipped-issue-319/mac \
  test CODE_SIGNING_ALLOWED=NO

git diff --check
```

- Standalone build: **BUILD SUCCEEDED**, exit 0.
- Initial focused runs exposed test-fixture errors: the new pin fixture used the legacy schema,
  old future-criteria tests still used now-supported version 2, and a backup assertion compared
  full event history against the deliberately projected effective events. These fixtures were
  corrected; the production storage/scope policies were retained.
- The complete suite passed twice, including after the final Clear-route and date-review changes.
  Final result: **1,098 tests, one intentional skip, zero failures**, **TEST SUCCEEDED**, exit 0.
  The skipped `OpenFoodFactsLookupTests.testLiveStagingSmoke` requires explicit live-provider opt-in.
- Coverage includes v1 custom dates, v2 rolling criteria, invalid combinations, leap days,
  midnight/month/year boundaries, both DST transitions, time-zone/calendar changes, missing
  `dateDrank`, exact exclusive ends, cache invalidation, pin identity/order/rename/unpin, permanent
  tombstones, future recipes, scope projection, ZIP restore, managed copy and durable relaunch.
- Final 5,000-record rolling evaluation: initial **94.5 ms**, next-day **59.7 ms**. Eight repeated
  same-window evaluations hit the result cache; rollover reused the existing per-brand component
  (one component build total). These are local Debug measurements, not device performance claims.

## iPhone 17 Pro Max simulator

The initial combined run used:

```sh
xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath /private/tmp/sipped-issue-319/ios -parallel-testing-enabled NO \
  -only-testing:SippedUITests/SmartShelfUITests test CODE_SIGNING_ALLOWED=NO
```

Six of seven journeys passed: five date modes save/reopen, pin rename/reorder/relaunch and opening
in all four Fridge presentations, rapid switching/search, rename/delete/cancel, save/update/revert/
detail return, and the pre-existing disabled-Wishlist/XXXL repair journey. The unknown-shelf test
initially queried an AX Other node; its assertion was changed to use the semantic unavailable title.
That run is recorded as failing, not a passing combined suite.
All seven tests had completed before its lengthy post-test simulator diagnostic collector was
stopped to allow result-bundle finalization; no test execution was interrupted.

Final focused verification uses:

```sh
xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath /private/tmp/sipped-issue-319/ios-final -parallel-testing-enabled NO \
  -collect-test-diagnostics never \
  -only-testing:SippedUITests/SmartShelfUITests/testFiveThousandRecordFridgeWithPinStaysUsable \
  -only-testing:SippedUITests/SmartShelfUITests/testEqualNamesOpenDifferentPinnedRecipesByIdentity \
  -only-testing:SippedUITests/SmartShelfUITests/testPortablePinsRenameReorderAndOpenInEveryFridgePresentation \
  -only-testing:SippedUITests/SmartShelfUITests/testUnknownShelfRouteStaysUnavailableAtLargeText \
  test CODE_SIGNING_ALLOWED=NO
```

Result: **4/4 passed**, zero failures, **TEST SUCCEEDED**, exit 0. The journeys confirm equal-name
pins open different saved recipes by UUID, a 5,000-record fixture can render Fridge and open its
All Enabled pin, pin rename/order survive relaunch in all four presentations, Clear exits an
ID-routed shelf, and an unknown UUID stays unavailable at accessibility XXXL. The themed run uses
Berry/light and Clean Glass/dark. Together with the initial run's six passing journeys, all nine
distinct Smart Shelf simulator journeys passed across runs; this is not a claim of one clean
nine-test combined run.

Six saved final-run screenshots were opened and visually inspected: pinned sections in Legacy,
Stylised Brands, Mini Fridge and List; the 5,000-record Fridge; and the unknown shelf at XXXL.
Pin labels, scope labels and action controls were visible within the shared card and followed the
selected themes. The XXXL recovery title/control wrap and the description remains scrollable.
This visual inspection covers those states, not spoken VoiceOver or every possible shelf name.
The initial run's date-control screenshot was also opened: Last 30 days visibly resolves to
8 October–6 November 2026. An extra results screenshot with its shelf banner scrolled offscreen
was rejected as shelf-summary evidence and its redundant capture was removed from the test.

## macOS interaction boundary

The UI target is configured only for iOS platforms. A plain macOS attempt with the following
command exited 70 before testing:

```sh
xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath /private/tmp/sipped-issue-319/mac-ui \
  -parallel-testing-enabled NO -only-testing:SippedUITests/SmartShelfMacUITests \
  test CODE_SIGNING_ALLOWED=NO
```

The repository's documented local desktop override compiled the UI target, excluding an unrelated
iOS-only rating accessibility audit:

```sh
xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=macOS' -sdk macosx SUPPORTED_PLATFORMS=macosx \
  EXCLUDED_SOURCE_FILE_NAMES=RatingPredictionUITests.swift \
  -derivedDataPath /private/tmp/sipped-issue-319/mac-ui \
  -parallel-testing-enabled NO -collect-test-diagnostics never \
  -only-testing:SippedUITests/SmartShelfMacUITests test CODE_SIGNING_ALLOWED=NO
```

The unsigned runner was killed before connecting. Retrying the same command without
`CODE_SIGNING_ALLOWED=NO` hit a linker permission error replacing that runner. A fresh signed run
used the same override with `/private/tmp/sipped-issue-319/mac-ui-signed` and no signing override.
The signed runner reached startup but failed UI-testing initialization with
`com.apple.LocalAuthentication Code=-2`, **Authentication cancelled / Canceled by user**. No desktop
UI test executed. The keyboard-save/pin regression test is retained, but desktop interaction is
unverified; successful macOS compilation/unit tests do not substitute for it.

## Physical-iPhone follow-up

On 6 November 2026 Kai requested deployment after connecting the iPhone by cable. `devicectl list
devices` reported Kai's physical iPhone 17 Pro Max as available and paired. The current working
tree on `issue-319-rolling-pinned-shelves` was built, installed and launched using:

```sh
SIPPED_DERIVED_DATA=/private/tmp/sipped-issue-319-iphone/DerivedData \
SIPPED_COREDEVICE_ID=00008150-000642141420401C \
  /Users/kai/.codex/skills/deploy-sipped-to-iphone/scripts/deploy_sipped_to_iphone.sh
```

The script ran these separate commands:

```sh
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=iOS,id=00008150-000642141420401C' \
  -derivedDataPath /private/tmp/sipped-issue-319-iphone/DerivedData build

xcrun devicectl device install app --device 00008150-000642141420401C \
  /private/tmp/sipped-issue-319-iphone/DerivedData/Build/Products/Debug-iphoneos/Sipped.app

xcrun devicectl device process launch --device 00008150-000642141420401C Kai.Sipped
```

**BUILD SUCCEEDED**, **App installed** (`bundleID: Kai.Sipped`, with an on-device installation URL),
and **Launched application with Kai.Sipped bundle identifier** were separately confirmed. The
deployment script exited 0. This verifies installation and launch, not a manual feature walkthrough.
The follow-up DerivedData and deployment log were removed after recording the result.

## Compact Fridge controls follow-up

On 6 November 2026 Kai requested a smaller pinned-shelves section after reviewing it on the phone.
The heading is now a compact **Pinned shelves** caption, with tighter spacing/padding. Short names
share a line with scope/date metadata; longer text uses a wrapping fallback. Both opening and
menu targets retain their 44-point minimum. Pin storage, identity and actions are unchanged.
Kai also requested smaller Log, Barcode, Timeline and Random buttons. These now use caption-sized
labels with icons above them, a scaled 80-point minimum grid width and six-point gaps, fitting one
row at ordinary iPhone widths. Larger text reflows, while accessibility sizes retain the existing
vertical presentation. The icon/text stack prevents narrow buttons from splitting words.

The following local commands used isolated DerivedData:

```sh
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath /private/tmp/sipped-319-compact-pins/mac \
  -only-testing:SippedTests/SmartShelfTests \
  -only-testing:SippedTests/SmartShelfRollingPinTests test CODE_SIGNING_ALLOWED=NO

xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath /private/tmp/sipped-319-compact-pins/ios -parallel-testing-enabled NO \
  -collect-test-diagnostics never \
  -only-testing:SippedUITests/SmartShelfUITests/testFiveThousandRecordFridgeWithPinStaysUsable \
  -only-testing:SippedUITests/SmartShelfUITests/testPortablePinsRenameReorderAndOpenInEveryFridgePresentation \
  test CODE_SIGNING_ALLOWED=NO

xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=iOS,id=00008150-000642141420401C' \
  -derivedDataPath /private/tmp/sipped-319-compact-pins/device build

xcrun devicectl device install app --device 00008150-000642141420401C \
  /private/tmp/sipped-319-compact-pins/device/Build/Products/Debug-iphoneos/Sipped.app

xcrun devicectl device process launch --device 00008150-000642141420401C Kai.Sipped

git diff --check
```

Results: **32/32 focused unit tests passed**, **2/2 simulator UI journeys passed**, device
**BUILD SUCCEEDED**, **App installed** (`Kai.Sipped`, on-device installation URL), and
**Launched application with Kai.Sipped bundle identifier**. Each command succeeded with exit 0.
The UI journeys include opening, rename/order persistence, unpin, Clear navigation, all four
Fridge presentations, Berry/light, Clean Glass/dark, and the 5,000-record fixture.

The additional quick-action change used the following focused checks and another device build:

```sh
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath /private/tmp/sipped-319-compact-pins/mac \
  -only-testing:SippedTests/FridgeHomeStyleTests \
  -only-testing:SippedTests/FridgeHomeLayoutOrderTests \
  -only-testing:SippedTests/FridgeHomeSnapshotTests test CODE_SIGNING_ALLOWED=NO

xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath /private/tmp/sipped-319-compact-pins/ios -parallel-testing-enabled NO \
  -collect-test-diagnostics never \
  -only-testing:SippedUITests/MultiBrandUserJourneysUITests/testThreeTabShellAndFridgeFeatureSheets \
  -only-testing:SippedUITests/SmartShelfUITests/testFiveThousandRecordFridgeWithPinStaysUsable \
  test CODE_SIGNING_ALLOWED=NO
```

The 22 Fridge unit tests passed, and the updated device build succeeded. The shell/feature-sheet
journey verifies the ordinary single-row placement, Log/Timeline/Random destinations and the
largest accessibility category's vertical, hittable actions.
Screenshot review caught word splitting in an intermediate horizontal icon/text arrangement;
the final icon-above-title layout was rebuilt and the same two simulator journeys rerun.
The final run passed **2/2**, zero failures, exit 0. Final iOS device and macOS builds passed,
and the device install/launch commands above succeeded again with the final layout. The final
macOS build command was:

```sh
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath /private/tmp/sipped-319-compact-pins/mac \
  build CODE_SIGNING_ALLOWED=NO
```

The final dark and Clean Glass/light screenshots were opened and inspected: Log, Barcode,
Timeline and Random share one row with complete, unbroken titles, followed by the smaller pinned
card. A manually reused simulator session hit its existing adoption-path guard after a test
reinstall changed the temporary container path; that capture was rejected, and the light comparison
was recaptured successfully using the fresh passing fixture. No persistence code was changed.

Five saved test screenshots were opened and inspected. Additional runtime captures used the same
isolated 5,000-record fixture in Clean Glass/light, first at ordinary text size, then Accessibility
Large (`UICTContentSizeCategoryAccessibilityL`). The complete pinned card and its edges are visible
in those captures: ordinary labels share a line, while larger labels stack without truncation.
The earlier Accessibility XXXL capture extended below the viewport and was not used as complete-card
evidence. Those accessibility captures check the pinned-card fallback; the final quick-action
accessibility behavior is covered by the feature-sheet journey. This checks the simulator layout;
phone installation/launch is separate from a manual phone walkthrough. Task-specific captures,
logs, DerivedData and all eight synthetic fixture sessions were removed after review.

## Equal-width shortcut follow-up

On 6 November 2026 Kai requested that all four shortcuts share the whole available row width.
The adaptive grid was replaced by four equal flexible columns. XX Large and XXX Large standard
text use two equal columns, while accessibility categories retain the vertical stack. This avoids
reserving unused adaptive columns on wider viewports and preserves the compact icon/title buttons.

```sh
xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath /private/tmp/sipped-319-shortcut-width/ios -parallel-testing-enabled NO \
  -collect-test-diagnostics never \
  -only-testing:SippedUITests/MultiBrandUserJourneysUITests/testThreeTabShellAndFridgeFeatureSheets \
  -only-testing:SippedUITests/SmartShelfUITests/testFiveThousandRecordFridgeWithPinStaysUsable \
  test CODE_SIGNING_ALLOWED=NO

xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath /private/tmp/sipped-319-shortcut-width/mac \
  -only-testing:SippedTests/FridgeHomeStyleTests \
  -only-testing:SippedTests/FridgeHomeLayoutOrderTests \
  -only-testing:SippedTests/FridgeHomeSnapshotTests test CODE_SIGNING_ALLOWED=NO

xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'generic/platform=iOS' \
  -derivedDataPath /private/tmp/sipped-319-shortcut-width/device build

xcrun simctl install E784A570-27B7-4794-BCCA-1AA15CF5CA2D \
  /private/tmp/sipped-319-shortcut-width/ios/Build/Products/Debug-iphonesimulator/Sipped.app

SIMCTL_CHILD_SIPPED_UI_TESTING=1 \
SIMCTL_CHILD_SIPPED_TEST_SESSION_ID=shortcut-width-ipad-01a1b02e \
SIMCTL_CHILD_SIPPED_TEST_BRAND_FIXTURE=user-created-populated \
SIMCTL_CHILD_SIPPED_TEST_ROUTE_URL=sipped://v1/global/home \
  xcrun simctl launch --terminate-running-process E784A570-27B7-4794-BCCA-1AA15CF5CA2D \
  Kai.Sipped -sippedAppTheme clean-glass -sippedAppearanceMode light

git diff --check
```

Results: **2/2 simulator UI journeys passed**, **22/22 focused macOS unit tests passed**, and the
signed generic iOS build succeeded, all exit 0. Saved iPhone 17 Pro Max and iPad Pro 11-inch (M5)
simulator screenshots were opened and inspected; all four buttons have equal widths, complete
labels and extend across the usable row, including the wider iPad viewport.

The initial physical-destination build command (same iOS build command with destination
`platform=iOS,id=00008150-000642141420401C`) exited 70 because Xcode could not find the unavailable
iPhone. Kai subsequently explicitly requested no phone update. No physical installation or launch
was performed during this follow-up. The three iPhone fixture sessions, the isolated iPad fixture,
and all task-specific DerivedData/logs/screenshots were removed after review.

## Equal-width layout iPhone deployment

On 6 November 2026 the current source tree, including the equal-width shortcuts, was built,
installed and launched on Kai's physical iPhone using the deployment skill:

```sh
SIPPED_DERIVED_DATA=/private/tmp/sipped-319-iphone.EMw4pC/DerivedData \
SIPPED_COREDEVICE_ID=00008150-000642141420401C \
LLVM_PROFILE_FILE=/private/tmp/sipped-319-iphone.EMw4pC/%p.profraw \
  /Users/kai/.codex/skills/deploy-sipped-to-iphone/scripts/deploy_sipped_to_iphone.sh
```

The script ran these build/install/launch commands in order:

```sh
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=iOS,id=00008150-000642141420401C' \
  -derivedDataPath /private/tmp/sipped-319-iphone.EMw4pC/DerivedData build

xcrun devicectl device install app --device 00008150-000642141420401C \
  /private/tmp/sipped-319-iphone.EMw4pC/DerivedData/Build/Products/Debug-iphoneos/Sipped.app

xcrun devicectl device process launch --device 00008150-000642141420401C Kai.Sipped
```

All three commands succeeded; the script exited 0. Xcode reported `** BUILD SUCCEEDED **`,
CoreDevice reported `App installed:` with `bundleID: Kai.Sipped` and an on-device installation
URL, and launch reported `Launched application with Kai.Sipped bundle identifier.`
The read-only check `xcrun devicectl device info lockState --device 00008150-000642141420401C`
also succeeded and reported `passcodeRequired: false`. An initial sandboxed
`xcrun devicectl list devices` timed out initializing CoreDeviceService; the approved elevated
deployment and lock-state commands succeeded. No unit or UI tests were rerun for this
deployment-only step, and installation/launch do not establish a manual phone UI walkthrough.
The task-specific DerivedData and logs were removed afterward; `default.profraw` was unchanged.

## Limits

Spoken VoiceOver, live cross-device CloudKit transport, physical-device UI/performance, and an
actual overnight device-clock transition are not claimed. Calendar and rollover behavior is
verified with deterministic injected clocks. Physical installation and launch are verified above;
the manual feature walkthrough remains separate. Git delivery uses this local verification record;
it does not depend on hosted Actions.

Task-created build products, logs, exported screenshots, result bundles and eleven isolated
simulator fixture/defaults sessions were removed after review. The pre-existing `default.profraw`
was preserved unchanged. Implementation was prepared on `issue-319-rolling-pinned-shelves`.
