# Barcode reliability and accessibility verification

Verification for [#303](https://github.com/gale-k/sipped/issues/303), on Kai's Mac,
7 October 2026. Branch: `issue-303-barcode-verification`. Starting revision:
`c526043282dcf8903a1620133036f417bb96c71b`.
Builds, profiles, result bundles and exported screenshots are isolated under
`/private/tmp/sipped-303-fTcUAP` during this work. No GitHub-hosted Actions are used.
The local automated work and physical deployment are verified; completion of #303 still awaits
the real-can trial and spoken VoiceOver reports described below.

## Evidence boundaries

| Layer | Evidence and interpretation |
| --- | --- |
| Supported identifiers | Retail format, length and check-digit tests; leading-zero GTIN equivalence; explicitly separate UPC-E and EAN-8 identities; original legacy strings remain unchanged. |
| Saved ownership | Exact catalogue/manual matching, hidden enabled brands, explicit scopes, disabled brands, duplicate physical owners/backup IDs, stale/deleted targets, learned associations and read-only lookup. A local miss does not imply failed optical recognition. |
| External product data | Injected transport and UI results for found, partial, absent, malformed, oversized, rate-limited, service failure, timeout, offline, cancelled and out-of-order replies. These fixtures prove handling, not current provider coverage. |
| Request/resource bounds | Local URLSession fixtures reject declared and streamed oversized bodies; repository tests cover coalescing, cancellation of individual/last waiters, late replies, cache expiry/capacity, rolling request budgets and cooldowns. No network performance or production availability percentage is inferred. |
| Nutrition | Explicit source/basis/unit/serving conversion, independent multipack and can amounts, explicit zero versus missing, inherited defaults, rounding, range/overflow protection and invalidation of approvals when size/source changes. |
| Camera lifecycle | The actual iOS session stops its attached controller synchronously, keeps invalid reads open, releases on capture/pause/unavailability/close, rejects old callbacks/controllers and cannot revive after cancellation. A stop-closure fixture is not optical or hardware performance evidence. |
| Presentation/accessibility | Actual iPhone 17 Pro Max Simulator screenshots, normal and accessibility XXXL text, Berry Pop/light and Clean Glass/dark, keyboard/manual recovery, text-clipping and hit-region audits, and measured barcode row growth between fresh category launches. |
| Persistence/regressions | Actual Save/Cancel/failure/retry, exact-owner reopening, process relaunch, imported edit/deletion conflicts, synthetic archive round trips and manual drink history/search. No personal collection is restored or exported. |
| Physical camera | Build, install and launch are recorded separately below. Actual can trials, VoiceOver focus and optical behavior require the real phone and a person handling the cans. |

## Local unit and persistence checks

The final combined command builds the macOS app and runs the relevant current suites:

```sh
LLVM_PROFILE_FILE=/private/tmp/sipped-303-fTcUAP/mac-%p.profraw \
  xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=macOS' \
  -derivedDataPath /private/tmp/sipped-303-fTcUAP/MacDerivedData \
  -enableCodeCoverage NO -parallel-testing-enabled NO \
  -only-testing:SippedTests/BarcodePersistenceTests \
  -only-testing:SippedTests/SavedBarcodeLookupTests \
  -only-testing:SippedTests/SippedCanEditConflictTests \
  -only-testing:SippedTests/CloudKitAwareBackupTests \
  -only-testing:SippedTests/BackupV13Tests \
  -only-testing:SippedTests/MultiBrandBackupContractTests \
  -only-testing:SippedTests/SippedV4ReconcilerTests \
  -only-testing:SippedTests/SippedCloudAdoptionControllerTests \
  -only-testing:SippedTests/SippedCloudAdoptionSafetyTests \
  -only-testing:SippedTests/BarcodeNutritionTests \
  -only-testing:SippedTests/NutritionSafetyTests \
  -only-testing:SippedTests/OpenFoodFactsLookupTests \
  -only-testing:SippedTests/RetailBarcodeTests \
  -only-testing:SippedTests/BarcodeCaptureSessionTests \
  -only-testing:SippedTests/BarcodeDrinkDraftTests \
  -only-testing:SippedTests/BrandSearchTests \
  -only-testing:SippedTests/CataloguePackValidationTests \
  -only-testing:SippedTests/PersistenceTransactionTests \
  -only-testing:SippedTests/BrandCollectionTests \
  -resultBundlePath /private/tmp/sipped-303-fTcUAP/mac-final.xcresult \
  test SWIFT_EMIT_LOC_STRINGS=NO \
  > /private/tmp/sipped-303-fTcUAP/mac-final.log 2>&1
```

Result: exit 0, **TEST SUCCEEDED**, 266 executed: 265 passed, one skipped, no failures.
Earlier component runs passed: 237 executed with one
optional live staging test skipped, and 29 manual-history/collection tests with no failures.
The live staging skip does not count as measured provider availability. The final title/label
changes were also compiled for macOS after the last presentation edit:

```sh
LLVM_PROFILE_FILE=/private/tmp/sipped-303-fTcUAP/mac-build-%p.profraw \
  xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=macOS' \
  -derivedDataPath /private/tmp/sipped-303-fTcUAP/MacDerivedData \
  build SWIFT_EMIT_LOC_STRINGS=NO \
  > /private/tmp/sipped-303-fTcUAP/mac-build-final.log 2>&1
```

Result: exit 0, **BUILD SUCCEEDED**.

The iOS-only session resource checks use the production session and the existing explicit,
isolated scanner-event hook. Tests restore all environment overrides even on failure, and run
serially so they cannot alter another test's permission/fixture environment.

```sh
LLVM_PROFILE_FILE=/private/tmp/sipped-303-fTcUAP/ios-unit-%p.profraw \
  xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath /private/tmp/sipped-303-fTcUAP/IOSUnitDerivedData \
  -enableCodeCoverage NO -parallel-testing-enabled NO \
  -only-testing:SippedTests/BarcodeScannerSessionTests \
  -resultBundlePath /private/tmp/sipped-303-fTcUAP/ios-session.xcresult \
  test SWIFT_EMIT_LOC_STRINGS=NO \
  > /private/tmp/sipped-303-fTcUAP/ios-session.log 2>&1
```

Result: exit 0, **TEST SUCCEEDED**, four tests passed, no failures. Subsequent presentation
changes do not alter the session under test.

## Actual simulator journeys and accessibility

Runtime: local iPhone 17 Pro Max Simulator, iOS 26.5. Unique fixture sessions redirect stores,
brand documents and defaults away from the normal installation. Camera events and provider
responses are injected; editor, navigation, Save and durable stores are production paths.

The final complete journey command is:

```sh
LLVM_PROFILE_FILE=/private/tmp/sipped-303-fTcUAP/ui-%p.profraw \
  xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath /private/tmp/sipped-303-fTcUAP/UIDerivedData \
  -enableCodeCoverage NO -parallel-testing-enabled NO \
  -only-testing:SippedUITests/BarcodeAccessibilityUITests \
  -only-testing:SippedUITests/BarcodeScannerUITests \
  -only-testing:SippedUITests/SavedBarcodeLookupUITests \
  -only-testing:SippedUITests/BarcodeDrinkDraftUITests \
  -only-testing:SippedUITests/BarcodeNutritionUITests \
  -only-testing:SippedUITests/BarcodePersistenceUITests \
  -only-testing:SippedUITests/MultiBrandUserJourneysUITests/testNutritionBoundsBlockSaveAndPersistCorrectedValues \
  -resultBundlePath /private/tmp/sipped-303-fTcUAP/ui-final.xcresult \
  test SWIFT_EMIT_LOC_STRINGS=NO \
  > /private/tmp/sipped-303-fTcUAP/ui-final.log 2>&1
```

Result: exit 65, **TEST FAILED**, 35 executed: 33 passed and two failed. All 29 existing
journeys and four new accessibility cases passed. The failures were in the new provider-review
test's size-toggle setup and the native typed-input clipping report described below. Their
corrected focused retest is recorded separately; this failed run is not described as passing.

The denied/restricted/unsupported fallback case passed but reported 3,839.624 seconds. Its
log contains large gaps between ordinary XCTest actions, including a five-second element wait
whose next logged check appeared roughly 145 seconds later. The cause of the wall-clock delay
was not established. This is neither a camera-detection measurement nor evidence of optical
or product response time; automated run duration is kept separate from physical trial timing.

The two-case corrected run used the same command, with
`-collect-test-diagnostics never`, only
`BarcodeAccessibilityUITests/testProviderDraftSourceAndNutritionReviewAtLargestTextInLightTheme`
and `BarcodeAccessibilityUITests/testTypedBarcodeHasStableLabelAndCompleteValueAtNormalText`,
result `ui-accessibility-retested.xcresult` and log `ui-accessibility-retested.log`.
Result: exit 65, **TEST FAILED**, one passed and one failed. Typed input passed. The provider
journey's test scroll gesture began at screen y≈688, inside the visible numeric keyboard at
y=655–898, so repeated gestures could not reveal the size switch. The helper now computes both
gesture endpoints within the form viewport above the keyboard. This is a test-navigation fix;
the production form and its explicit size/source approval rules are unchanged.

All six new accessibility cases are rerun after that shared helper correction:

```sh
LLVM_PROFILE_FILE=/private/tmp/sipped-303-fTcUAP/ui-accessibility-final-%p.profraw \
  xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath /private/tmp/sipped-303-fTcUAP/UIDerivedData \
  -enableCodeCoverage NO -parallel-testing-enabled NO \
  -collect-test-diagnostics never \
  -only-testing:SippedUITests/BarcodeAccessibilityUITests \
  -resultBundlePath /private/tmp/sipped-303-fTcUAP/ui-accessibility-final.xcresult \
  test SWIFT_EMIT_LOC_STRINGS=NO \
  > /private/tmp/sipped-303-fTcUAP/ui-accessibility-final.log 2>&1
```

Result: exit 65, **TEST FAILED**, six executed: five passed and one failed. The provider screen,
explicit size/source selection, 80 mg preview and nutrition clipping/hit-region audit passed
their steps. After Cancel, the lookup retained its earlier scroll position; the association row
was above the visible area and absent from the lazy accessibility tree. The helper incorrectly
searched downwards to the bottom. This journey now supplies an upward search when that row is
absent; the other five cases retain the helper's existing default behavior. Disabling verbose
diagnostic collection does not disable assertions, audits or attached screenshots.

The affected journey is retested on its own after this return-navigation correction:

```sh
LLVM_PROFILE_FILE=/private/tmp/sipped-303-fTcUAP/ui-provider-final-%p.profraw \
  xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath /private/tmp/sipped-303-fTcUAP/UIDerivedData \
  -enableCodeCoverage NO -parallel-testing-enabled NO \
  -collect-test-diagnostics never \
  -only-testing:SippedUITests/BarcodeAccessibilityUITests/testProviderDraftSourceAndNutritionReviewAtLargestTextInLightTheme \
  -resultBundlePath /private/tmp/sipped-303-fTcUAP/ui-provider-final.xcresult \
  test SWIFT_EMIT_LOC_STRINGS=NO \
  > /private/tmp/sipped-303-fTcUAP/ui-provider-final.log 2>&1
```

Result: exit 0, **TEST SUCCEEDED**, one test passed, no failures (96.894 seconds). The complete
provider journey now passes: rendered source review, keyboard entry, explicit size/source,
80 mg preview, accessibility audits and Cancel returning to an unmatched lookup.

Consolidated UI evidence is **35 distinct passing journeys**: 29 existing journeys in
`ui-final.xcresult`, five accessibility cases in `ui-accessibility-final.xcresult`, and the
remaining provider accessibility case in `ui-provider-final.xcresult`. Repeated executions
are not added to that count. The initial combined command and intermediate retests failed
as recorded above; no single all-35 passing run is claimed. Production code is unchanged
through all final runs; the last test-only change adds the provider journey's return direction.

The accessibility suite additionally checks captured review and deliberate saved selection,
denied-camera/offline manual recovery, provider-source/nutrition review, and full barcode/format
labels at normal and XXXL text. The final clipping/hit-region audit does not exempt toolbar
controls. Its only exception is the native single-line `Printed barcode` field's text-clipping
report: Xcode flags both empty and populated states. Its prompt and typed digits are inspected
in normal-text screenshots, while the journey asserts its full spoken label and exact value.
Larger editable input uses native horizontal scrolling. Static captured/result digits must still
wrap completely and pass the clipping audit; hit-region reports are never exempted.
Dynamic Type is measured between independent category launches rather than claimed
from the heuristic audit alone. Spoken VoiceOver and focus restoration remain physical checks.

### Findings and retest targets

- The original largest-text review screenshot showed the title as `Review…` because the wide
  `Prepare draft` action consumed the navigation bar. The title is now `Review drink` and visible actions are `Prepare`/`Apply`;
  their accessibility labels remain `Prepare draft`/`Apply choices`. Retest the source review
  screen, nested brand return, new-draft acceptance and contextual application.
- The first audit reported partially supported Dynamic Type on UIKit navigation controls.
  Those controls use the system's bounded toolbar typography. The next run also flagged normal
  Form summary rows. Explicit category launches and measured heights are the font-growth check;
  clipping/hit-region audits and actual screenshot inspection remain required.
- A new automation helper reserved 70 points at the bottom, although the scanner sheet's manual
  action was already visible below that artificial boundary. The helper now uses the foreground
  navigation bar, the actual keyboard boundary when present, and the home-indicator margin.
  This was a test-navigation defect, not evidence that manual recovery was unavailable.
- The new nutrition audit initially expected a preview without selecting one of two competing
  sources. The app correctly withheld it. The journey now explicitly chooses the packaging
  source before checking 80 mg for 250 ml. It also taps the actual nested UISwitch, rather than
  the labelled row that can merely dismiss the keyboard, and asserts size approval before
  expecting a preview. No implicit-source or implicit-size behavior was added.
- `ui-accessibility-initial.xcresult` completed with four font-scaling audit failures. The
  superseded `ui-reliability.xcresult` was deliberately interrupted after confirming the title
  defect and helper/audit issues; it is not a successful full-regression result.
- `ui-accessibility-fixed.xcresult` completed with three passes and two clipping findings. The
  title still needed shortening; the other report was the fully visible empty prompt described
  above. `ui-accessibility-reviewed.xcresult` had three passing cases, the prompt report and the
  missing explicit-source test setup. Xcode then stalled in `Finalize test log`; that failed run
  was terminated and is not reported as a completed success.

The explicit category comparison passed: barcode row height grew from 52 to 155.33 points,
and format/scope row height from 52 to 132.33 points. These are accessibility row bounds,
including padding, not font point sizes. The complete 13 digits and format were visually
inspected in the exported XXXL screenshot; wrapped digits remain complete.

Screenshots were exported from the completed `ui-final.xcresult` and opened for actual visual
inspection. The light/XXXL provider-source screen now displays the whole `Review drink` title
beside Cancel and Prepare, matching the original clipped screen's theme, category and content.
The normal/light typed-input image shows all `012345678905` digits in the field; its accessibility
value assertion also passed before the scoped audit exception was added. The normal/light
captured review shows complete digits, format and all three deliberate actions. The dark/XXXL
scrolled capture retains Use barcode, Scan again and Enter digits manually without clipping;
denied and offline guidance wraps within the selected theme. The fractional nutrition screen
shows 80 mg caffeine, missing taurine distinct from zero, and 26.25 → 26 g sugar with an explicit
rounding switch. The imported-conflict screen keeps themed, distinct Mine/Remote choices.
Passing tests also verify that off-screen controls can be reached by scrolling; screenshots do
not claim that every large-text row fits in one viewport or establish spoken VoiceOver order.
The passing `ui-provider-final.xcresult` source and nutrition screenshots were also exported
and opened: the compact title is complete and the 80 mg/250 ml amount and packaging/per-100-ml
basis wrap within the light/XXXL form.

## Physical build, install and launch

Read-only CoreDevice details identify the phone as iPhone 17 Pro Max (`iPhone18,2`),
iOS 27.0.1 (`24A446`). The final app is version 1.0, build 2, from the starting revision above
plus these presentation changes. SHA-256 of the production diff for
`Sipped/Views/BarcodeDraftReviewView.swift` and `Sipped/Views/SavedBarcodeLookupView.swift`:
`cefd0a60961e974b9654e845d919a6677a3ad6281325c13508c24032aeed50b2`.

```sh
LLVM_PROFILE_FILE=/private/tmp/sipped-303-fTcUAP/device-%p.profraw \
  xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'generic/platform=iOS' \
  -derivedDataPath /private/tmp/sipped-303-fTcUAP/DeviceDerivedData \
  build SWIFT_EMIT_LOC_STRINGS=NO \
  > /private/tmp/sipped-303-fTcUAP/device-build.log 2>&1

xcrun devicectl device install app --device 00008150-000642141420401C \
  /private/tmp/sipped-303-fTcUAP/DeviceDerivedData/Build/Products/Debug-iphoneos/Sipped.app \
  > /private/tmp/sipped-303-fTcUAP/device-install.log 2>&1

xcrun devicectl device process launch --device 00008150-000642141420401C Kai.Sipped \
  > /private/tmp/sipped-303-fTcUAP/device-launch.log 2>&1
```

All three commands exited 0. Separately observed **BUILD SUCCEEDED**, **App installed** with
`bundleID: Kai.Sipped` and installation URL
`file:///private/var/containers/Bundle/Application/F7B329CA-2DC2-4F40-805E-C8EF69DB7FAD/Sipped.app/`,
then **Launched application with Kai.Sipped bundle identifier**.
The native build uses the generic physical iOS destination; installation and launch use the
specific connected phone. No implementation changes follow that deployment.
Build success, installation URL and explicit launch success must each be recorded; none
establishes optical accuracy, a permission interaction or spoken VoiceOver behavior.

## Real-can trial protocol and record

Kai agreed to run trials after deployment. **No #303 physical attempts have been reported yet.**
The planned counts below are a protocol, not measured successes or failures. Earlier informal
camera reports for #298 lack a denominator for this build and are not reused as #303 evidence.

Choose three cans available to the tester: one clear label, one small/curved label, and one
reflective or worn label if available. Record unavailable label types/formats instead of claiming
they were tested. Write each can's printed digits, format if known, volume and label condition.

1. Scan each can once in normal light, once in low light, and once with glare: nine planned
   attempts. Start timing when the preview is ready; stop when `Barcode captured` appears.
   Stop an unsuccessful attempt after 15 seconds and record the timeout. Keep failed attempts
   in the denominator. Record distance/zoom or turning the can if needed; do not change the label.
2. Compare **every captured digit** with the intended can before choosing `Use barcode`.
   UPC-A can be represented as EAN-13 with one leading zero; record both printed and captured
   representations and the reported format instead of classifying that equivalent form as wrong.
   A captured wrong code is a selection error even if its check digit passes. Record a camera
   start/permission failure separately from a scan whose preview was ready but did not detect.
3. Record the local result after `Use barcode`: expected saved owner(s), actual owner(s), or a
   genuine local miss. Several physical owners must require selection. For a miss, deliberately
   try online lookup once and record found/partial/not-found/offline/service error, whether the
   product matches this market/package, and which name/size/nutrition facts are missing. Separately
   time the deliberate workflow from preview readiness to opening the chosen saved drink or
   completing Save; record the endpoint and any pauses for reading/review. Keep this end-to-end
   duration separate from detection time and provider request time.
4. Repeat one code three times using `Scan again`/reopening, and place two labels in view once.
   Confirm one reviewed code and one deliberate action per session, no automatic owner choice,
   and no duplicate save. Rescan if the reviewed code is not the intended label.
5. While scanning, background and return: capture should stay paused until `Resume scanning`.
   Cancel and check the camera privacy indicator releases. Reopen and confirm it works again.
6. With networking off, find a known saved code and use manual entry. For a code with no local
   owner, online failure must still allow association/manual creation. If practical, deny camera
   in Settings, check manual entry and `Open Settings`, then restore the tester's preference.
7. At the tester's largest text and selected theme, use VoiceOver to traverse captured digits,
   Use/Scan again/manual/Cancel, saved choices, source attribution and nutrition switches.
   Record whether labels and order make sense and where focus returns after dismissal.

For each optical attempt, use this row format:

| Can/printed digits/format/volume/condition | Light/distance/zoom | Preview ready? | Captured within 15 s / elapsed seconds | Intended digits correct? | Expected vs actual saved owners | Provider result/completeness/request seconds if requested | Deliberate end-to-end outcome/seconds/endpoint |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Awaiting tester report | — | — | — | — | — | — | — |

Report detection successes over all preview-ready attempts, correctness over captured selections,
local matching over attempts with known expected saved ownership, provider availability over
actual provider requests, and deliberate end-to-end completion over attempted workflows.
Keep those denominators separate. An unknown local owner or unrequested provider lookup is
`not assessed`, not a failure or a success. Do not derive a universal accuracy percentage from
this small set or combine synthetic scanner callbacks with physical observations.

For a failure, retain the row, reproduction steps and this build's revision/fingerprint. Retest
the same can and conditions after the targeted fix. Broader CloudKit convergence/release work
in #145/#154/#171 is outside this verification record.

## Cleanup

Removed `/private/tmp/sipped-303-fTcUAP`, including task-created DerivedData, logs, result bundles,
profiles and exported screenshots, after recording results and opening the relevant images.
Removed 76 task-created simulator fixture directories and their 76 matching defaults files;
the simulator reported the test app had already stopped. The before/after inventory confirms
all 1,354 pre-existing fixture directories and 1,415 pre-existing preference files remain.
The repository's pre-existing untracked `default.profraw` is unchanged (SHA-256
`f769ce7ed25b319f9c0463a7739b045d8d83c96226278feb5022632718168f5b`).

Commands above record the executed paths; the temporary results/images are no longer retained.
For another run, create a fresh directory under `/private/tmp` and replace that root throughout
the commands. The installed phone app is independent of the deleted build directory. Changes
remain uncommitted; no commits or remote delivery are part of this implementation request.
