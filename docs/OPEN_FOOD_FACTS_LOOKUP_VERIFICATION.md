# Open Food Facts lookup verification

Issue #299, branch `issue-299-open-food-facts-lookup`, based on `fe0cdaf`.
Checks ran locally on Kai's Mac on 4–5 October 2026; no GitHub Actions were triggered or used.
All task build/test products, fixtures downloaded for inspection, screenshots, profiles and
logs were isolated under `/private/tmp/sipped-299-VpxpDW4j` and removed after verification.
`default.profraw` was preserved with SHA-256
`f769ce7ed25b319f9c0463a7739b045d8d83c96226278feb5022632718168f5b`.

## Final local unit and regression suite

```sh
env LLVM_PROFILE_FILE=/private/tmp/sipped-299-VpxpDW4j/final-unit-%p.profraw \
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
-destination 'platform=macOS' \
-derivedDataPath /private/tmp/sipped-299-VpxpDW4j/MacDerivedData \
-resultBundlePath /private/tmp/sipped-299-VpxpDW4j/FinalBarcodeUnit.xcresult \
-enableCodeCoverage NO -parallel-testing-enabled NO \
-disableAutomaticPackageResolution -skipPackageUpdates \
SWIFT_EMIT_LOC_STRINGS=NO CODE_SIGNING_ALLOWED=NO \
-only-testing:SippedTests/OpenFoodFactsLookupTests \
-only-testing:SippedTests/RetailBarcodeTests \
-only-testing:SippedTests/SavedBarcodeLookupTests \
-only-testing:SippedTests/BarcodeCaptureSessionTests \
-only-testing:SippedTests/NutritionSafetyTests test \
> /private/tmp/sipped-299-VpxpDW4j/final-unit.log 2>&1
```

**TEST SUCCEEDED**, exit 0: 58 tests executed, 57 passed, one intentional skip, zero failures.
The opt-in live XCTest was skipped; the separately compiled Swift client smoke below provides
live staging evidence without enabling network in ordinary tests. This command also compiles
the macOS app and tests against the final implementation.

Coverage includes supported/partial v3.6 responses, null/blank fields, explicit zero, invalid
numeric suggestions, raw source/unit/preparation/serving retention, additive unknown fields,
404 versus malformed/transport failures, 429/5xx, timeout/offline/cancellation, declared/chunked
oversized responses through the actual URLSession, identity mismatches, EAN/UPC equivalence,
UPC-E/EAN-8 separation, packaging indicators, request privacy, coalescing, per-waiter cancellation,
last-waiter cancellation with uncooperative late transport, stale presentation requests, TTL,
capacity eviction, transient error recovery and rolling rate budgets. Concurrent rate responses
cannot shorten an active longer cooldown. Existing saved-identity/SwiftData, barcode, camera-gate
and nutrition checks passed unchanged.

Preliminary local verification also passed: a standalone macOS build, the initial provider-only
suite (16 executed, one intentional skip), and a 57-test focused regression suite (one intentional
skip). The final command above supersedes those preliminary test runs after the cooldown correction.

## Simulator UI

```sh
env LLVM_PROFILE_FILE=/private/tmp/sipped-299-VpxpDW4j/ui-%p.profraw \
xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
-destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
-derivedDataPath /private/tmp/sipped-299-VpxpDW4j/UIDerivedData \
-resultBundlePath /private/tmp/sipped-299-VpxpDW4j/BarcodeUI.xcresult \
-enableCodeCoverage NO -parallel-testing-enabled NO \
-disableAutomaticPackageResolution -skipPackageUpdates SWIFT_EMIT_LOC_STRINGS=NO \
-only-testing:SippedUITests/SavedBarcodeLookupUITests \
-only-testing:SippedUITests/BarcodeScannerUITests test \
> /private/tmp/sipped-299-VpxpDW4j/ui.log 2>&1
```

**TEST SUCCEEDED**, exit 0: 14 tests passed, zero failures in 536.523 seconds, iPhone 17 Pro Max,
iOS 26.5 Simulator. Three new provider journeys exercise explicit consent/action, detached
multipack suggestions and attribution, unchanged manual draft, no model created by lookup,
five recoverable provider states, cancelled publication, and no online action on local matches.
The 11 existing camera/saved-lookup journeys include permission fallback, capture cancellation,
eight-digit formats, shared legacy backup IDs, exact record routing, association Cancel/Save/
durable relaunch, Add another, scope and brand-management recovery, and accessibility XXXL.

After the final cancellation wiring and cooldown correction, the affected UI paths are rerun:

```sh
env LLVM_PROFILE_FILE=/private/tmp/sipped-299-VpxpDW4j/final-ui-%p.profraw \
xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
-destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
-derivedDataPath /private/tmp/sipped-299-VpxpDW4j/UIDerivedData \
-resultBundlePath /private/tmp/sipped-299-VpxpDW4j/FinalBarcodeUI.xcresult \
-enableCodeCoverage NO -parallel-testing-enabled NO \
-disableAutomaticPackageResolution -skipPackageUpdates SWIFT_EMIT_LOC_STRINGS=NO \
-only-testing:SippedUITests/SavedBarcodeLookupUITests/testCancelOnlineRequestCannotPublishAndLocalMatchesDoNotOfferLookup \
-only-testing:SippedUITests/SavedBarcodeLookupUITests/testOnlineSuggestionRequiresExplicitActionAndDoesNotPopulateManualDraft \
-only-testing:SippedUITests/BarcodeScannerUITests/testRepeatedDetectionReviewRestartAndReadOnlyLookup test \
> /private/tmp/sipped-299-VpxpDW4j/final-ui.log 2>&1
```

**TEST SUCCEEDED**, exit 0: all three affected journeys passed against the final source, zero failures.

### Visual inspection

```sh
xcrun xcresulttool export attachments \
--path /private/tmp/sipped-299-VpxpDW4j/BarcodeUI.xcresult \
--output-path /private/tmp/sipped-299-VpxpDW4j/screens \
--test-id 'SavedBarcodeLookupUITests/testOnlineSuggestionRequiresExplicitActionAndDoesNotPopulateManualDraft()'
```

Opened the exported suggestion screenshot: selected theme/background, wrapped privacy disclosure,
product/brand/package/whole-product labels, caution text, source link, ODbL attribution and manual
recovery were readable and reachable. No concrete visual defect was found in that inspected state.
These are injected provider suggestions in an isolated fixture, not an optical/network device trial.

## Limited live staging smoke

Used the actual production transport/decoder with its explicit `.staging` configuration.
Staging uses `world.openfoodfacts.net` and the provider's public `off/off` Basic Auth. No production
write, image request, contribution, private collection query or model mutation occurred.
The temporary runner's code was:

```swift
import Foundation

@main struct ProviderSmoke {
  static func main() async throws {
    let client = OpenFoodFactsClient(environment: .staging)
    for code in ["5060166690007", "9765432101237"] {
      let barcode = try RetailBarcode.parse(code)
      let result = try await client.lookup(barcode)
      switch result {
      case .found(let product): print("Staging \(code): found; name=\(product.name ?? "absent"); quantity=\(product.quantity ?? "absent"); nutrition sets=\(product.nutrition.count)")
      case .notFound: print("Staging \(code): notFound")
      default: print("Staging \(code): \(result)"); throw NSError(domain: "Live smoke failed", code: 1)
      }
    }
  }
}
```

```sh
swiftc -parse-as-library Sipped/Models/RetailBarcode.swift \
Sipped/Models/OpenFoodFactsLookup.swift /private/tmp/sipped-299-VpxpDW4j/smoke.swift \
-o /private/tmp/sipped-299-VpxpDW4j/provider-smoke && \
/private/tmp/sipped-299-VpxpDW4j/provider-smoke \
> /private/tmp/sipped-299-VpxpDW4j/smoke.log 2>&1
```

Exit 0: `5060166690007` → found, Monster Energy, `500 ml`, two nutrition input sets;
`9765432101237` → notFound. These are limited staging checks, not representative production
coverage or physical-device network verification. Two preceding read-only curl probes inspected
public staging payloads: the known Monster code and `9999999999994` (which
currently exists as a staging smoke-test product, so it was not used as the absence fixture).

## Physical iPhone build, install and launch

A preliminary isolated iOS build succeeded. The final implementation was rebuilt, installed and
launched using the deploy-sipped-to-iphone skill:

```sh
env LLVM_PROFILE_FILE=/private/tmp/sipped-299-VpxpDW4j/device-final-%p.profraw \
SIPPED_DERIVED_DATA=/private/tmp/sipped-299-VpxpDW4j/DeviceDerivedData \
SIPPED_COREDEVICE_ID=00008150-000642141420401C \
/Users/kai/.codex/skills/deploy-sipped-to-iphone/scripts/deploy_sipped_to_iphone.sh \
> /private/tmp/sipped-299-VpxpDW4j/device-final.log 2>&1
```

The script ran these separate build/install/launch operations:

```sh
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
-destination 'platform=iOS,id=00008150-000642141420401C' \
-derivedDataPath /private/tmp/sipped-299-VpxpDW4j/DeviceDerivedData build
xcrun devicectl device install app --device 00008150-000642141420401C \
/private/tmp/sipped-299-VpxpDW4j/DeviceDerivedData/Build/Products/Debug-iphoneos/Sipped.app
xcrun devicectl device process launch --device 00008150-000642141420401C Kai.Sipped
```

- Build: **BUILD SUCCEEDED**.
- Install: **App installed**, `bundleID: Kai.Sipped`, installation under
  `/private/var/containers/Bundle/Application/961B78F4-206A-4B58-BB6F-54E26F282BF0/Sipped.app/`.
- Launch: **Launched application with Kai.Sipped bundle identifier**; deployment exit 0.

User trial: Fridge → Barcode → enter/scan a valid code with no saved match in the chosen scope →
**Look up online**. Confirm suggestions/source are displayed, Cancel online lookup works, and
**Continue manually** retains only the barcode. Applying suggestions to a form remains #300.
Physical installation/launch is verified; the user's production-network/product trial is pending.

## Final boundaries

No schema, durable model, migration, backup, CloudKit, accepted form fields or remote images were
changed. Provider values cannot refresh saved records. The existing Save/conflict/identity guards
remain in place. The feature README and specific documentation now describe the implemented step.
Git diff/status and the complete new-file review found no unrelated changes; `git diff --check`
passed. Git delivery was subsequently requested and verified as described below.

## Pre-commit delivery verification — 5 October 2026

The user explicitly requested commit/push/PR/merge and waived phone deployment as a delivery
condition while the iPhone remained unavailable. The earlier physical install/launch proof above
still describes the earlier successful deployment; no new phone launch is claimed for this delivery.
No implementation code changed between the earlier final verification and this delivery rerun.

Exact pre-commit local commands:

```sh
env LLVM_PROFILE_FILE=/private/tmp/sipped-299-delivery-2Ik9GlNe/unit-%p.profraw \
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
-destination 'platform=macOS' \
-derivedDataPath /private/tmp/sipped-299-delivery-2Ik9GlNe/MacDerivedData \
-resultBundlePath /private/tmp/sipped-299-delivery-2Ik9GlNe/Unit.xcresult \
-enableCodeCoverage NO -parallel-testing-enabled NO \
-disableAutomaticPackageResolution -skipPackageUpdates \
SWIFT_EMIT_LOC_STRINGS=NO CODE_SIGNING_ALLOWED=NO \
-only-testing:SippedTests/OpenFoodFactsLookupTests \
-only-testing:SippedTests/RetailBarcodeTests \
-only-testing:SippedTests/SavedBarcodeLookupTests \
-only-testing:SippedTests/BarcodeCaptureSessionTests \
-only-testing:SippedTests/NutritionSafetyTests test \
> /private/tmp/sipped-299-delivery-2Ik9GlNe/unit.log 2>&1

env LLVM_PROFILE_FILE=/private/tmp/sipped-299-delivery-2Ik9GlNe/ui-%p.profraw \
xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
-destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
-derivedDataPath /private/tmp/sipped-299-delivery-2Ik9GlNe/UIDerivedData \
-resultBundlePath /private/tmp/sipped-299-delivery-2Ik9GlNe/UI.xcresult \
-enableCodeCoverage NO -parallel-testing-enabled NO \
-disableAutomaticPackageResolution -skipPackageUpdates SWIFT_EMIT_LOC_STRINGS=NO \
-only-testing:SippedUITests/SavedBarcodeLookupUITests/testCancelOnlineRequestCannotPublishAndLocalMatchesDoNotOfferLookup \
-only-testing:SippedUITests/SavedBarcodeLookupUITests/testOnlineSuggestionRequiresExplicitActionAndDoesNotPopulateManualDraft \
-only-testing:SippedUITests/BarcodeScannerUITests/testRepeatedDetectionReviewRestartAndReadOnlyLookup test \
> /private/tmp/sipped-299-delivery-2Ik9GlNe/ui.log 2>&1
```

Both commands returned exit 0 and **TEST SUCCEEDED**. Unit/regression results: 58 executed,
57 passed, one intentional live-test skip, zero failures. Focused simulator results: three
passed, zero failures. `git diff --check` passed, and `default.profraw` retained the hash above.
The sole GitHub workflow was inspected read-only: it supports only `workflow_dispatch`, so
this delivery does not trigger hosted testing. Task-created delivery artifacts are removed afterward.
