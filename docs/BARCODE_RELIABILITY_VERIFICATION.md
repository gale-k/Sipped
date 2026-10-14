# Barcode reliability and accessibility verification

Initial verification for [#303](https://github.com/gale-k/sipped/issues/303), on Kai's Mac,
7 October 2026. Branch: `issue-303-barcode-verification`. Starting revision:
`c526043282dcf8903a1620133036f417bb96c71b`.
Builds, profiles, result bundles and exported screenshots are isolated under
`/private/tmp/sipped-303-fTcUAP` during this work. No GitHub-hosted Actions are used.
This record separates local automated checks, physical deployment and tester-reported can trials.
Physical two-visible-barcode selection and spoken VoiceOver remain unverified. The reported
nine optical attempts do not establish performance for every label or lighting condition;
per-attempt metadata, provider timing and end-to-end timing were not supplied.
The 10 October continuation records the restored branch and fresh checks separately below.
The 12 October follow-up records additional phone results and the clarified timeout guidance.
The 14 October delivery section records the final branch and refreshed local checks.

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

## 10 October continuation

Work resumed on `barcode-accessibility-followup` at
`dfeb1de1bd6d80051116440942ca88f11b21dceb` (`Improve barcode accessibility and scanner coverage`).
The feature was committed after the initial verification and then reverted on `main` by
`21a32df` (`Revert deferred barcode accessibility changes`). This follow-up branch retains it.
No new commit or remote delivery is part of this continuation.

The production diff against `c526043282dcf8903a1620133036f417bb96c71b` still has SHA-256
`cefd0a60961e974b9654e845d919a6677a3ad6281325c13508c24032aeed50b2`, matching the presentation
changes verified above. The app and barcode UI tests have not changed since those checks.
Parent commit `898fa3d` changes unit-test preference fixtures to instance-local, in-memory
defaults. The affected backup/adoption/defaults suites and the new fixture tests were refreshed
locally; the earlier UI results are historical evidence, not claimed as newly executed.

```sh
LLVM_PROFILE_FILE=/private/tmp/sipped-303-resume-ecFsti/unit-%p.profraw \
  xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=macOS' \
  -derivedDataPath /private/tmp/sipped-303-resume-ecFsti/MacDerivedData \
  -enableCodeCoverage NO -parallel-testing-enabled NO \
  -only-testing:SippedTests/InMemoryUserDefaultsTests \
  -only-testing:SippedTests/CloudKitAwareBackupTests \
  -only-testing:SippedTests/MultiBrandBackupContractTests \
  -only-testing:SippedTests/SippedCloudAdoptionControllerTests \
  -only-testing:SippedTests/SippedCloudAdoptionSafetyTests \
  -only-testing:SippedTests/BrandDefaultsTests \
  -resultBundlePath /private/tmp/sipped-303-resume-ecFsti/unit.xcresult \
  test SWIFT_EMIT_LOC_STRINGS=NO \
  > /private/tmp/sipped-303-resume-ecFsti/unit.log 2>&1
```

Result: exit 0, **TEST SUCCEEDED**, 89 tests passed, no failures or skips.
This is an overlapping regression refresh, not 89 additional distinct barcode checks.
Fresh read-only device details still identify iPhone 17 Pro Max (`iPhone18,2`),
iOS 27.0.1 (`24A446`).

The restored branch was freshly built, installed and launched on that phone:

```sh
LLVM_PROFILE_FILE=/private/tmp/sipped-303-resume-ecFsti/device-%p.profraw \
  xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'generic/platform=iOS' \
  -derivedDataPath /private/tmp/sipped-303-resume-ecFsti/DeviceDerivedData \
  build SWIFT_EMIT_LOC_STRINGS=NO \
  > /private/tmp/sipped-303-resume-ecFsti/device-build.log 2>&1

xcrun devicectl device install app --device 00008150-000642141420401C \
  /private/tmp/sipped-303-resume-ecFsti/DeviceDerivedData/Build/Products/Debug-iphoneos/Sipped.app \
  --json-output /private/tmp/sipped-303-resume-ecFsti/install.json \
  > /private/tmp/sipped-303-resume-ecFsti/install.log 2>&1

xcrun devicectl device process launch --device 00008150-000642141420401C Kai.Sipped \
  --json-output /private/tmp/sipped-303-resume-ecFsti/launch.json \
  > /private/tmp/sipped-303-resume-ecFsti/launch.log 2>&1
```

Build: exit 0, **BUILD SUCCEEDED**. Install: exit 0, **App installed**, bundle ID
`Kai.Sipped`, installation URL
`file:///private/var/containers/Bundle/Application/72E57BF4-1050-4B8D-8B01-215A5B6F216A/Sipped.app/`.
Launch: exit 0, **Launched application with Kai.Sipped bundle identifier**.
The installed bundle is version 1.0, build 2. These are fresh deployment results;
the physical scan and spoken accessibility outcomes below still require the tester's report.

## Real-can trial protocol and record

Kai agreed to run trials after deployment and reported qualitative phone results on
12 October 2026, recorded below. The planned counts are a protocol, not a confirmed attempt
count. Earlier informal camera reports for #298 lack a denominator for this build and are
not reused as #303 evidence.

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

### 12 October tester report

These reports refer to the 15-item phone checklist supplied in the conversation and the
follow-up build deployed on 10 October. Device/OS/revision metadata is recorded in that
deployment section; no new device metadata was queried for this report. Kai confirmed three
cans with three attempts each: nine reported attempts, with no capture failures. Capture took
approximately three seconds per attempt, with occasional repositioning to remove glare.
This is a self-reported 9/9 detection result for this small sample, with estimated timing;
it is not a universal accuracy claim or evidence of recognition through unmitigated glare.
Individual optical identifiers, formats, sizes, label conditions and per-attempt lighting/times
have not been logged. The supplied manual-input pair is verified separately below. No local
matching or provider-request denominator is inferred from the nine optical attempts.

| Phone check | Tester observation | Assessment and follow-up |
| --- | --- | --- |
| 1. Lighting | Scanning worked when the can/camera was angled to remove glare from the barcode. | Success reported with repositioning. This does not establish recognition through unmitigated glare. |
| 2. Captured digits | Digits were correct. | No wrong digits reported; nine captures reported, without individual printed/captured pairs. |
| 3. Saved matching | Finding the saved match worked correctly. | Qualitative local-match success reported; individual expected owners not recorded. |
| 4. Repeated scans | Repeated scanning worked correctly. | Qualitative success reported. Repeats are not added separately to the reported nine attempts. |
| 5. Two visible barcodes | Two barcodes were not available. | Not exercised. The tester's expectation of success is not physical evidence. |
| 6. Cancel/reopen | Worked correctly; camera privacy indicator remained for approximately one second after Cancel. | Record the observed indicator delay separately from the successful dismissal/reopen report. No camera activity after that delay was reported. |
| 7. Background/resume | Worked correctly, including the explicit Resume scanning button. | Qualitative lifecycle success reported. |
| 8. Manual entry | Automatic accepted `5060335635174`; entering shortened `506033563517` led to an online no-product result. A subsequent malformed-input retry reported invalid format. | Both original inputs pass production parsing: EAN-13 and UPC-A with different canonical identities. The later retry confirms physical validation feedback by report. The shorter value's structural validity does not prove it was issued to any product. |
| 9. Offline | Saved match was shown with no Wi-Fi. An unmatched retry for `5056784908846` showed loading, then a timeout; two supplied phone images retain association and Continue manually. On 13 October, the tester confirmed the deployed connection guidance appears and Continue manually opens. | The physical retest confirms the clarified timeout message and usable manual recovery by report. The timeout does not establish the precise network cause; request time was not supplied. |
| 10. Online lookup | The shortened manual code returned no online product. A subsequent unmatched-product trial found the correct product with correct information. | Qualitative provider success and the separate missing-record outcome are recorded. Individual product fields and request time were not supplied. |
| 11. Review | Suggested-drink review worked as expected. | Qualitative review success reported; no individual product fields or nutrition values are supplied. |
| 12. Cancel/Save/relaunch | After clarification, the tester confirmed all steps worked as intended. | Qualitative success reported for Cancel creating no drink, Save creating one intended record, and reopening/rescanning finding that saved record. |
| 13. Camera permission | Camera permission behavior worked as expected. | Qualitative permission-recovery success reported. |
| 14. Large text | Large font worked as expected. | Qualitative large-text success reported; this is separate from spoken accessibility evidence. |
| 15. VoiceOver | Tester cannot access VoiceOver for the trial. | Spoken labels, order and return focus remain unverified physically. |

Source inspection for the reported manual/offline behavior confirms:

- `SavedBarcodeLookupView.submit()` calls `SavedBarcodeLookupPolicy.barcode()`, which parses
  `RetailBarcode` and checks length, format and checksum before enabling a lookup. Invalid
  submission clears the result and displays validation instead of offering online lookup.
- The online action is inside the `matches.isEmpty` branch of `resultSections`. There is no
  network-connectivity condition hiding it, and a saved match does not offer online lookup.
- Preparing a suggestion stages accepted fields in the ordinary editor. The drink is created
  only by its Save transaction; Cancel must leave no new drink. Independently saved new brands
  remain saved even if the drink is later cancelled, as documented in `BARCODE_DRINK_DRAFTS.md`.

The exact manual inputs were additionally checked on the Mac using the production
`Sipped/Models/RetailBarcode.swift`, not a second checksum implementation. A temporary
`main.swift` asserts the two inferred formats and their different canonical identities, then
asserts rejection of `123` (length) and `5060335635175` (incorrect check digit):

```sh
xcrun swiftc -module-cache-path /private/tmp/sipped-303-manual-nh0q_jrz/ModuleCache \
  Sipped/Models/RetailBarcode.swift /private/tmp/sipped-303-manual-nh0q_jrz/main.swift \
  -o /private/tmp/sipped-303-manual-nh0q_jrz/barcode-probe

LLVM_PROFILE_FILE=/private/tmp/sipped-303-manual-nh0q_jrz/probe-%p.profraw \
  /private/tmp/sipped-303-manual-nh0q_jrz/barcode-probe
```

Both commands exited 0. Probe output:

```text
PASS original: 5060335635174, EAN-13, GTIN 05060335635174
PASS shortened: 506033563517, UPC-A, GTIN 00506033563517
PASS rejected 123: Enter a complete 8, 12, 13 or 14-digit barcode matching its format.
PASS rejected 5060335635175: The barcode check digit is incorrect. Check the printed digits.
```

The subsequent phone report confirms malformed-input validation, correct product information
and Save/Cancel/relaunch by observation. The supplied timeout images motivate the wording
improvement below. Physical two-label selection and spoken VoiceOver remain unverified;
the available scan timings do not establish end-to-end workflow or provider request times.

### 12 October timeout-guidance follow-up

The supplied phone images show `Find by barcode`, EAN-13 `5056784908846`, no saved match
in All enabled brands, and a transition from Looking up product to
`Open Food Facts took too long to respond. Try again or continue manually.` Both images
show the selected light Sipped theme with association and manual-entry actions available.
This demonstrates the visible timeout state, not the underlying URLSession error or proof
that Open Food Facts itself was slow. The tester reported this during the offline trial.

`OpenFoodFactsClient` already distinguishes explicit connectivity errors (`notConnectedToInternet`,
`networkConnectionLost`, `dataNotAllowed`, `internationalRoamingOff`) from `timedOut`.
The outcome retains no definitive cause for a timeout. The timeout message in
`OpenFoodFactsResultView` now reads:

> Online lookup timed out. Check your internet connection and try again, or continue manually.

The adjacent source comment explains why the guidance is neutral. Error classification,
request timeouts, caching, matching, Save/Cancel and the dedicated offline message are unchanged.
The existing provider-failure UI journey now retains a timeout screenshot for visual review;
no new test duplicates the wording. Local follow-up commands were:

```sh
LLVM_PROFILE_FILE=/private/tmp/sipped-303-timeout-1xgxCK/mac-%p.profraw \
  xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=macOS' \
  -derivedDataPath /private/tmp/sipped-303-timeout-1xgxCK/MacDerivedData \
  -enableCodeCoverage NO -parallel-testing-enabled NO \
  -only-testing:SippedTests/OpenFoodFactsLookupTests \
  -resultBundlePath /private/tmp/sipped-303-timeout-1xgxCK/mac.xcresult \
  test SWIFT_EMIT_LOC_STRINGS=NO \
  > /private/tmp/sipped-303-timeout-1xgxCK/mac.log 2>&1

LLVM_PROFILE_FILE=/private/tmp/sipped-303-timeout-1xgxCK/ui-%p.profraw \
  xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath /private/tmp/sipped-303-timeout-1xgxCK/UIDerivedData \
  -enableCodeCoverage NO -parallel-testing-enabled NO -collect-test-diagnostics never \
  -only-testing:SippedUITests/SavedBarcodeLookupUITests/testProviderFailuresKeepManualAndAssociationRecoveryAvailable \
  -resultBundlePath /private/tmp/sipped-303-timeout-1xgxCK/ui.xcresult \
  test SWIFT_EMIT_LOC_STRINGS=NO \
  > /private/tmp/sipped-303-timeout-1xgxCK/ui.log 2>&1

LLVM_PROFILE_FILE=/private/tmp/sipped-303-timeout-1xgxCK/device-%p.profraw \
  xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'generic/platform=iOS' \
  -derivedDataPath /private/tmp/sipped-303-timeout-1xgxCK/DeviceDerivedData \
  build SWIFT_EMIT_LOC_STRINGS=NO \
  > /private/tmp/sipped-303-timeout-1xgxCK/device-build.log 2>&1

xcrun xcresulttool export attachments \
  --path /private/tmp/sipped-303-timeout-1xgxCK/ui.xcresult \
  --output-path /private/tmp/sipped-303-timeout-1xgxCK/attachments
```

Mac test result: exit 0, **TEST SUCCEEDED**, 19 executed: 18 passed, one optional live-staging
smoke skipped, no failures. UI result: exit 0, **TEST SUCCEEDED**, one existing journey passed
(87.277 seconds), exercising offline/not-found/timeout/rate-limited/invalid provider fixtures
and actual manual/association recovery. These refresh existing coverage rather than add
distinct checks to the earlier totals. Device build: exit 0, **BUILD SUCCEEDED**.

The local iPhone 17 Pro Max Simulator runs iOS 26.5. Exported attachments were opened.
The timeout image `3B30F4BD-A22A-4B2D-B9ED-6EF3C634A6D3.png` shows the complete new message,
its card edges, attribution, association action and Continue manually in the green Sipped
theme. Text wraps without clipping, and the passing journey actually opens and cancels the
manual editor. The offline attachment is scrolled with part of its final line below the
viewport and is not cited as proof of complete visual visibility. Fixture code/theme and
simulator OS differ from the phone images; this verifies the revised error rendering and
recovery, not a reproduction of the phone's network conditions.

The working app source is `dfeb1de1bd6d80051116440942ca88f11b21dceb` plus this timeout-copy
change. SHA-256 of the binary production diff against `c526043282dcf8903a1620133036f417bb96c71b`
for `BarcodeDraftReviewView.swift`, `SavedBarcodeLookupView.swift` and
`OpenFoodFactsResultView.swift` is
`89779be94237b770aee9a172a57264c584a8ea4b75b290ae0d591314fc897761`.

Earlier on 12 October, CoreDevice reported the physical phone unavailable. Kai deferred install/launch
until home because university Wi-Fi interrupts the Mac-to-phone connection. The revised
message had not been installed or launched at that point. The home deployment is recorded
below, followed by the successful physical recovery report received on 13 October. The earlier
scan/matching/persistence reports describe the 10 October build.

### 12 October home deployment

Kai returned home and resumed the deferred deployment. CoreDevice reported the physical
iPhone available (paired); fresh details identify iPhone 17 Pro Max (`iPhone18,2`),
iOS 27.0.1 (`24A446`). The branch remains `barcode-accessibility-followup` at
`dfeb1de1bd6d80051116440942ca88f11b21dceb` plus the reviewed timeout-copy change.
The production-diff SHA-256 still matches
`89779be94237b770aee9a172a57264c584a8ea4b75b290ae0d591314fc897761`, so the earlier local
provider tests and recovery UI result apply to the same app source. They were not rerun for
this source-identical deployment. A fresh physical iOS build, install and launch were run:

```sh
LLVM_PROFILE_FILE=/private/tmp/sipped-303-home-Czqd8f/device-%p.profraw \
  xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'generic/platform=iOS' \
  -derivedDataPath /private/tmp/sipped-303-home-Czqd8f/DeviceDerivedData \
  build SWIFT_EMIT_LOC_STRINGS=NO \
  > /private/tmp/sipped-303-home-Czqd8f/build.log 2>&1

xcrun devicectl device install app --device 00008150-000642141420401C \
  /private/tmp/sipped-303-home-Czqd8f/DeviceDerivedData/Build/Products/Debug-iphoneos/Sipped.app \
  --json-output /private/tmp/sipped-303-home-Czqd8f/install.json \
  > /private/tmp/sipped-303-home-Czqd8f/install.log 2>&1

xcrun devicectl device process launch --device 00008150-000642141420401C Kai.Sipped \
  --json-output /private/tmp/sipped-303-home-Czqd8f/launch.json \
  > /private/tmp/sipped-303-home-Czqd8f/launch.log 2>&1
```

Build: exit 0, **BUILD SUCCEEDED**. Install: exit 0, **App installed**, bundle ID
`Kai.Sipped`, installation URL
`file:///private/var/containers/Bundle/Application/5DCB423F-8DF8-4BA5-9620-3EB6D12AD850/Sipped.app/`.
Launch: exit 0, **Launched application with Kai.Sipped bundle identifier**.
The installed bundle is version 1.0, build 2. No app-source changes followed the build.
The revised message is now deployed; install and launch success do not replace the physical
message/recovery retest. Kai was asked to retry an unmatched code with Wi-Fi/mobile data off,
check either explicit offline guidance or the new timeout connection guidance, open and
cancel the manual draft, and restore connectivity afterward. The message/manual-entry result
was reported on 13 October, as recorded below.

### 13 October physical recovery retest

Kai reported the result of the requested unmatched-code retry on the updated phone build:

> Online lookup timed out. Check your internet connection and try again, or continue manually.

Kai also confirmed that **Continue manually** still opens. The deployed timeout wording and
manual fallback therefore pass this physical retest by tester report. This is the build
installed and launched on 12 October; no device/OS metadata was queried again for the reply.
The report supplies no new optical attempts, provider response time or end-to-end duration,
and does not change the earlier sample's denominators. Physical two-visible-barcode selection
and spoken VoiceOver remain unverified.

For each optical attempt, use this row format:

| Can/printed digits/format/volume/condition | Light/distance/zoom | Preview ready? | Captured within 15 s / elapsed seconds | Intended digits correct? | Expected vs actual saved owners | Provider result/completeness/request seconds if requested | Deliberate end-to-end outcome/seconds/endpoint |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Per-attempt details pending | — | — | — | — | — | — | — |

Report detection successes over all preview-ready attempts, correctness over captured selections,
local matching over attempts with known expected saved ownership, provider availability over
actual provider requests, and deliberate end-to-end completion over attempted workflows.
Keep those denominators separate. An unknown local owner or unrequested provider lookup is
`not assessed`, not a failure or a success. Do not derive a universal accuracy percentage from
this small set or combine synthetic scanner callbacks with physical observations.

For a failure, retain the row, reproduction steps and this build's revision/fingerprint. Retest
the same can and conditions after the targeted fix. Broader CloudKit convergence/release work
in #145/#154/#171 is outside this verification record.

## 14 October delivery verification

Delivery uses `issue-303-barcode-delivery`, based on current `main` at
`21a32df00ef35f1d6b95d31c6d018e0b7ed7a2fa`. Because that revision reverted the earlier
barcode commit, the delivery explicitly reapplies its complete presentation and verification
changes, then includes the timeout follow-up and phone reports. All 11 intended files were
checked byte-for-byte against the follow-up working tree before refreshing verification.
No schema, matching, provider classification, or persistence implementation changes are added.
The production-diff fingerprint remains
`89779be94237b770aee9a172a57264c584a8ea4b75b290ae0d591314fc897761`.

Verification uses Xcode 27.0 (`27A266a`) on Kai's Mac. The following are fresh local runs;
the earlier all-journey coverage and real-can reports remain separate historical evidence.
No GitHub-hosted Actions were triggered or used; the repository workflow is manual-dispatch-only.

```sh
LLVM_PROFILE_FILE=/private/tmp/sipped-303-delivery-4iqvr06n/mac-%p.profraw xcodebuild -project Sipped.xcodeproj -configuration Debug \
  -scheme Sipped \
  -destination platform=macOS \
  -derivedDataPath /private/tmp/sipped-303-delivery-4iqvr06n/MacDerivedData \
  -enableCodeCoverage NO -parallel-testing-enabled NO -collect-test-diagnostics never \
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
  -resultBundlePath /private/tmp/sipped-303-delivery-4iqvr06n/mac.xcresult test SWIFT_EMIT_LOC_STRINGS=NO \
  > /private/tmp/sipped-303-delivery-4iqvr06n/mac.log 2>&1
```

```sh
LLVM_PROFILE_FILE=/private/tmp/sipped-303-delivery-4iqvr06n/ios-session-%p.profraw xcodebuild -project Sipped.xcodeproj -configuration Debug \
  -scheme Sipped \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath /private/tmp/sipped-303-delivery-4iqvr06n/SimulatorDerivedData \
  -enableCodeCoverage NO -parallel-testing-enabled NO -collect-test-diagnostics never \
  -only-testing:SippedTests/BarcodeScannerSessionTests \
  -resultBundlePath /private/tmp/sipped-303-delivery-4iqvr06n/ios-session.xcresult test SWIFT_EMIT_LOC_STRINGS=NO \
  > /private/tmp/sipped-303-delivery-4iqvr06n/ios-session.log 2>&1
```

```sh
LLVM_PROFILE_FILE=/private/tmp/sipped-303-delivery-4iqvr06n/ui-%p.profraw xcodebuild -project Sipped.xcodeproj -configuration Debug \
  -scheme SippedUITests \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath /private/tmp/sipped-303-delivery-4iqvr06n/SimulatorDerivedData \
  -enableCodeCoverage NO -parallel-testing-enabled NO -collect-test-diagnostics never \
  -only-testing:SippedUITests/BarcodeAccessibilityUITests \
  -only-testing:SippedUITests/SavedBarcodeLookupUITests/testProviderFailuresKeepManualAndAssociationRecoveryAvailable \
  -only-testing:SippedUITests/BarcodeDrinkDraftUITests/testPartialSuggestionBrandCreationPreservesReviewAtLargeText \
  -only-testing:SippedUITests/BarcodeNutritionUITests/testAcceptedProviderValuesSurviveSaveProcessRelaunchAndExactLookup \
  -only-testing:SippedUITests/BarcodePersistenceUITests/testExistingDetailEditorBarcodeDraftSurvivesImportedDeletion \
  -resultBundlePath /private/tmp/sipped-303-delivery-4iqvr06n/ui.xcresult test SWIFT_EMIT_LOC_STRINGS=NO \
  > /private/tmp/sipped-303-delivery-4iqvr06n/ui.log 2>&1
```

```sh
LLVM_PROFILE_FILE=/private/tmp/sipped-303-delivery-4iqvr06n/device-%p.profraw xcodebuild -project Sipped.xcodeproj -configuration Debug \
  -scheme Sipped \
  -destination generic/platform=iOS \
  -derivedDataPath /private/tmp/sipped-303-delivery-4iqvr06n/DeviceDerivedData build SWIFT_EMIT_LOC_STRINGS=NO \
  > /private/tmp/sipped-303-delivery-4iqvr06n/device-build.log 2>&1
```

All four commands exited 0. macOS: **TEST SUCCEEDED**, 266 executed, 265 passed,
one optional live-provider smoke skipped, no failures. iOS session: **TEST SUCCEEDED**,
four passed, no failures or skips. UI: **TEST SUCCEEDED**, ten passed in this single run,
no failures or skips. Physical iOS build: **BUILD SUCCEEDED**. The ten UI journeys refresh
all six accessibility cases plus provider-error/manual recovery, nested brand creation,
nutrition Save/relaunch/exact lookup, and an existing editor's imported-deletion recovery.
They overlap the earlier 35-journey evidence and are not added to its distinct-journey count.

Attachments were exported with:

```sh
xcrun xcresulttool export attachments \
  --path /private/tmp/sipped-303-delivery-4iqvr06n/ui.xcresult \
  --output-path /private/tmp/sipped-303-delivery-4iqvr06n/attachments
```

Four actual screenshots were opened for final review: timeout recovery
(`69507326-A5C9-4509-AADB-E0ED408E01EC.png`), XXXL source review
(`EAF0471C-236A-4066-B6CB-8C24ADB66BCA.png`), complete XXXL barcode and format
(`E5488B85-F34D-4731-AF77-41F8E08A658A.png`), and normal typed input
(`6E649CC1-38D3-42D1-B5FC-05DD72601130.png`). The timeout message, attribution,
association and Continue manually fit within the themed form. The full Review drink title
fits beside Cancel and Prepare; the source form scrolls at XXXL. All 13 result digits remain
visible over two lines, and the typed input shows its complete 12-digit value. Measured row
heights again grew from 52 to 155.33 points for digits and 52 to 132.33 for format/scope.
These images do not establish spoken VoiceOver order or physical camera performance.

Fresh device details identify iPhone 17 Pro Max (`iPhone18,2`), iOS 27.0.1 (`24A446`).
Installation and launch were then run separately:

```sh
xcrun devicectl device install app --device 00008150-000642141420401C \
  /private/tmp/sipped-303-delivery-4iqvr06n/DeviceDerivedData/Build/Products/Debug-iphoneos/Sipped.app \
  --json-output /private/tmp/sipped-303-delivery-4iqvr06n/install.json \
  > /private/tmp/sipped-303-delivery-4iqvr06n/install.log 2>&1

xcrun devicectl device process launch --device 00008150-000642141420401C Kai.Sipped \
  --json-output /private/tmp/sipped-303-delivery-4iqvr06n/launch.json \
  > /private/tmp/sipped-303-delivery-4iqvr06n/launch.log 2>&1
```

Install: exit 0, **App installed**, bundle ID `Kai.Sipped`, installation URL
`file:///private/var/containers/Bundle/Application/01178944-A0D0-4E03-8920-FBDFA917853E/Sipped.app/`.
Launch: exit 0, **Launched application with Kai.Sipped bundle identifier**.
The installed bundle is version 1.0, build 2. No app-source changes followed these checks.

This delivery records the observed successes and remaining limits. The nine reported physical
captures, approximately three seconds each with repositioning where needed, remain a small
self-reported sample. Physical two-visible-barcode selection, spoken VoiceOver, individual
can metadata, provider timings and end-to-end timings are not established. Step 10 (#304)
still owns the final shared guide/README and parent-issue progress review.

The stopped simulator app's 15 new fixture directories and 15 matching test preference files
were removed after the UI run. Before/after inventories confirmed all 1,354 baseline fixture
directories and 1,415 baseline preference files remain. The existing `default.profraw` hash
is unchanged. The temporary delivery root is retained only through Git delivery and removed
at completion, after the exact commands, results and visual observations are preserved here.

## Cleanup

Removed `/private/tmp/sipped-303-fTcUAP`, including task-created DerivedData, logs, result bundles,
profiles and exported screenshots, after recording results and opening the relevant images.
Removed 76 task-created simulator fixture directories and their 76 matching defaults files;
the simulator reported the test app had already stopped. The before/after inventory confirms
all 1,354 pre-existing fixture directories and 1,415 pre-existing preference files remain.
The repository's pre-existing untracked `default.profraw` is unchanged (SHA-256
`f769ce7ed25b319f9c0463a7739b045d8d83c96226278feb5022632718168f5b`).

On 10 October, removed `/private/tmp/sipped-303-resume-ecFsti` after recording the fresh
89-test result and separate successful build/install/launch. It contained the task's new
DerivedData, profiles, result bundle, logs and read-only device metadata. No simulator test
fixtures were created in this continuation. The existing `default.profraw` still has the
same SHA-256. At that point only this verification document was modified in the working tree.

On 12 October, removed `/private/tmp/sipped-303-manual-nh0q_jrz`, including the temporary
probe source, executable and isolated Swift module cache, after recording its commands/results.
That parser probe did not change production app source, and `default.profraw` retained the
SHA-256 above.

After the timeout follow-up, removed `/private/tmp/sipped-303-timeout-1xgxCK`, including
all three DerivedData directories, logs, profiles, result bundles and exported screenshots,
after recording results and opening the timeout image. The stopped UI test created five
isolated fixture directories and five matching preference files; only those were removed.
Xcode relocated the simulator app container during installation, so cleanup used its newly
resolved path. Before/after name inventories confirmed all 1,354 baseline fixture directories
and 1,415 baseline test preference files remain. `default.profraw` retains the SHA-256 above.
The deferred phone deployment was resumed using the fresh directory recorded above.

After the successful home build/install/launch, removed `/private/tmp/sipped-303-home-Czqd8f`,
including DerivedData, logs, profiles and temporary device metadata. The installed phone app
is independent of that directory. No simulator fixtures were created in this deployment;
the pre-existing `default.profraw` still has the SHA-256 above.

Commands above record the executed paths; the temporary results/images are no longer retained.
For another run, create a fresh directory under `/private/tmp` and replace that root throughout
the commands. The installed phone app is independent of the deleted build directory.
The 14 October delivery explicitly restores the previously reverted implementation on current
main, together with the timeout follow-up. Earlier continuation statements describe those dates,
not the final delivery status.

## 14 October documentation review (#304)

Branch `issue-304-barcode-documentation` starts at verified main
`78f98e447dc32a6351df43bdeea25fc8888c47a0` (PR #313). This change updates README and the existing
barcode guides to describe the implemented workflow, rather than the original staged plan. It
corrects action names/location, camera confirmation, shared-backup-ID recovery, draft acceptance,
timeout guidance and accepted-field persistence. The
[compact evidence matrix](BARCODE_SCANNING.md#verification-evidence-and-remaining-limits)
separates local tests, deployment and user-reported trials, with the remaining limits intact.

The app source, tests, project settings and persistence schema are unchanged. The 14 October
unit/UI results above therefore remain the app verification evidence; they were not rerun or
counted again for these documentation edits. Existing comments were checked in
[RetailBarcode](../Sipped/Models/RetailBarcode.swift),
[SavedBarcodeLookup](../Sipped/Models/SavedBarcodeLookup.swift),
[BarcodeCaptureSession](../Sipped/Models/BarcodeCaptureSession.swift),
[OpenFoodFactsLookupSession](../Sipped/Models/OpenFoodFactsLookupSession.swift),
[BarcodeDrinkDraft](../Sipped/Models/BarcodeDrinkDraft.swift) and
[BarcodeNutritionMapper](../Sipped/Models/BarcodeNutritionMapper.swift). They explain the relevant
normalisation, identity, cancellation, draft and conversion policies; no code edits were needed.
The separate nutrition, persistence and ordinary-search guides still match the implementation.

Local documentation checks:

```sh
git diff --check
git diff --exit-code 78f98e447dc32a6351df43bdeea25fc8888c47a0 -- Sipped SippedTests SippedUITests Sipped.xcodeproj
python3 /private/tmp/sipped-304-ra_lcxdv/check_docs.py
```

The temporary Python standard-library checker verifies local Markdown file/heading links in
changed documents, documentation-only scope, unchanged HEAD and the pre-existing `default.profraw`
hash. All three commands exited 0. The final checker passed for **six Markdown files and 114 local
file/anchor links**, with clean diff whitespace, documentation-only scope, unchanged HEAD and
unchanged `default.profraw`. UI labels, source
ownership, storage/default semantics and numeric examples were also compared with the live code
and existing focused tests. The Open Food Facts API introduction and licence page were rechecked;
their source links and dates are in [provider documentation](OPEN_FOOD_FACTS_LOOKUP.md).

The user-required phone check rebuilt the unchanged app source locally in a new isolated directory:

```sh
LLVM_PROFILE_FILE=/private/tmp/sipped-304-ra_lcxdv/device-%p.profraw xcodebuild \
  -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination generic/platform=iOS \
  -derivedDataPath /private/tmp/sipped-304-ra_lcxdv/DeviceDerivedData \
  build SWIFT_EMIT_LOC_STRINGS=NO \
  > /private/tmp/sipped-304-ra_lcxdv/device-build.log 2>&1

xcrun devicectl list devices --timeout 20 \
  --json-output /private/tmp/sipped-304-ra_lcxdv/devices.json

xcrun devicectl device install app --device 00008150-000642141420401C \
  /private/tmp/sipped-304-ra_lcxdv/DeviceDerivedData/Build/Products/Debug-iphoneos/Sipped.app \
  --json-output /private/tmp/sipped-304-ra_lcxdv/install.json \
  > /private/tmp/sipped-304-ra_lcxdv/install.log 2>&1

xcrun devicectl device info lockState --device 00008150-000642141420401C --timeout 20 \
  --json-output /private/tmp/sipped-304-ra_lcxdv/lock-state.json \
  > /private/tmp/sipped-304-ra_lcxdv/lock-state.log 2>&1

xcrun devicectl device install app --device 00008150-000642141420401C \
  /private/tmp/sipped-304-ra_lcxdv/DeviceDerivedData/Build/Products/Debug-iphoneos/Sipped.app \
  --timeout 45 --json-output /private/tmp/sipped-304-ra_lcxdv/install-retry.json \
  > /private/tmp/sipped-304-ra_lcxdv/install-retry.log 2>&1

xcrun devicectl device process launch --device 00008150-000642141420401C Kai.Sipped \
  --timeout 30 --json-output /private/tmp/sipped-304-ra_lcxdv/launch.json \
  > /private/tmp/sipped-304-ra_lcxdv/launch.log 2>&1
```

Build: exit 0, **BUILD SUCCEEDED**. Discovery showed the physical iPhone 17 Pro Max (`iPhone18,2`),
iOS 27.0.1 (24A446), available/paired. The first install exited 1 after a CoreDevice connection reset
(`CoreDeviceError 4000`, network error 54). A read-only lock-state probe then succeeded and the
single install retry exited 0: **App installed**, bundle ID `Kai.Sipped`, version 1.0 (2), URL
`file:///private/var/containers/Bundle/Application/11805D2B-D9C7-45A8-875A-05501FFF3181/Sipped.app/`.
Launch separately exited 0: **Launched application with Kai.Sipped bundle identifier**. No new
optical, spoken VoiceOver or live CloudKit trial is claimed by this deployment.

Parent [#2](https://github.com/gale-k/sipped/issues/2) was updated and reread through the GitHub API:
the nine closed steps #295–#303 are checked, #304 remains pending documentation delivery, and the
parent remains open. Its dated progress summary links the committed app evidence and preserves
the untested areas. No GitHub-hosted Actions were triggered, rerun or used for verification.

After final review, removed `/private/tmp/sipped-304-ra_lcxdv`: task-created DerivedData, build/profile
outputs, device logs/metadata, issue snapshots/update drafts and the temporary link checker. This
review created no simulator fixtures or test preference files. The pre-existing `default.profraw`
retains SHA-256 `f769ce7ed25b319f9c0463a7739b045d8d83c96226278feb5022632718168f5b`.
The six reviewed Markdown files remain uncommitted on `issue-304-barcode-documentation`, ready for
Git delivery. No app-source changes followed the successful physical launch.
