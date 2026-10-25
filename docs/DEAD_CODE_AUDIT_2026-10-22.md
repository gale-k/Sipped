# Dead-code audit — 22 October 2026

Normal-mode audit of the checkout at `ae1ea17` on `main`. One confirmed unused computed
property was removed, comprising six source lines. No behavior change is intended.
No commits, pushes, or GitHub Actions were performed.

## Candidates investigated

The inspection covered 338 tracked Swift files, app/unit-test/UI-test/widget target membership,
the shared widget sources, Debug/Release and iOS/macOS/visionOS compilation conditions,
previews, framework dispatch, selectors, App Intents, URL routing, persistence schemas,
import/export contracts, scripts, asset registrations, and the localization catalogue.
Ignored historical build/audit directories were not treated as current executable targets.

Declaration/reference scans identified candidates; they were not deletion authority.
Ownership, conformance, call sites, and Git history established the sole removal's evidence.
No Periphery or SwiftLint configuration or executable was found, and none was installed.

| Candidate | Initial classification after investigation | Evidence and disposition |
| --- | --- | --- |
| `SippedAdditionalLocalDataReview.hasLocalContent` | Confirmed dead | Only its declaration remained in the tracked repository. `f81fcb0` replaced its sole caller with the collection-specific calculation in `canAddDistinctContent`. Removed; verification is recorded below. |
| 36 versioned store helpers listed below | Probably dead | No current Swift caller for these individual convenience declarations, but no established retirement boundary for their version-specific recovery/tooling role. Retained. |
| `SippedApp`, `SippedWidgetBundle` | Not dead | `@main` entry points of application and widget targets. Retained. |
| `OpenFoodFactsURLSessionTransport.urlSession` | Not dead | `URLSessionTaskDelegate` callback; `load` passes `self` as the task delegate to reject redirects. Retained. |
| `NativeBarcodeCamera` representable methods and coordinator `dataScanner` callbacks | Not dead | SwiftUI lifecycle witnesses and `DataScannerViewControllerDelegate` methods; the scanner explicitly receives its coordinator as delegate. Retained. |
| `AchievementNotificationDelegate.userNotificationCenter` overloads | Not dead | `UNUserNotificationCenterDelegate` callbacks; `install` registers the retained delegate. Retained. |
| `makeCoordinator`, `makeUIView`/`updateUIView`, `makeNSView`/`updateNSView`, and frame-probe dismantling callbacks | Not dead | Platform representable lifecycle hooks in barcode capture, brand switching, launch/focus reporting, and performance instrumentation. Retained. |
| `FlowLayout.placeSubviews`, button-style `makeBody`, `ThemeResolution.animatableData` | Not dead | SwiftUI `Layout`, `ButtonStyle`, and `Animatable` witnesses used by rendered views. Retained. |
| `ZipExportDocument.readableContentTypes`/`fileWrapper` and share-item `transferRepresentation` | Not dead | `FileDocument` and `Transferable` witnesses used by Settings export and share links. Retained. |
| Audio recorder/player completion callbacks | Not dead | AVFoundation delegate dispatch in voice-note controls. Retained. |
| Widget entity metadata, query suggestions/defaults, and provider `Intent` | Not dead | `AppEntity`, `EntityQuery`, and `AppIntentTimelineProvider` requirements consumed by WidgetKit configuration. Retained. |
| Historical schemas/models and `versionIdentifier` | Not dead | Versioned-schema protocol metadata, live migration plans, historical-store tests, and V9-to-V10 migration coverage. Retained. |
| Nine icon previews, nine icon sets, accent color, and bundled font | Not dead | Preview names are registered in `AppIconCatalogue`; build settings register icons/accent; `Info.plist` and `StoryTypography` register/use the font. Retained. |
| Icon generator/source artwork, transition exporter, archive verifier | Not dead | Documented local tools; generator reads its source artwork, exporter is referenced by local instructions and the manual-only workflow, verifier is part of archive verification instructions. Retained. |

The localization catalogue contains 1,059 entries: 1,054 without an explicit extraction state,
five manual entries, and none explicitly marked stale. Generated/localized lookups were not
classified as dead from missing literal references. No localization entries were removed.

## Confirmed dead code

`Sipped/Persistence/SippedCloudAdoptionController.swift`:
`SippedAdditionalLocalDataReview.hasLocalContent`.

- Before removal, `git grep -n -w hasLocalContent` returned only the declaration.
- The owner is an internal Swift value type compiled into the application. It conforms only to
  `Equatable`, `Identifiable`, and `Sendable`; this computed property is not a required witness.
- It has no stored value, property wrapper, `@Model`, `Codable` conformance, Objective-C exposure,
  selector, registration, generated owner, external API, or preview/test/tool caller.
- `ab40ed8` introduced it as the predicate used by `canAddDistinctContent`. `f81fcb0` replaced that
  use when Smart Shelves needed independent import approval. The current controller and review
  view consume `canAddDistinctContent` and `smartShelfCount` directly.
- Removing the computed accessor does not alter stored fields, synthesized equality, memberwise
  initialization, migrations, backup decoding, or durable adoption checkpoints.
- A fresh full-repository reference check and inspection of the owner and live callers immediately
  preceded removal. Successful compilation is supporting verification, not the proof of deadness.

## Removed

Unit 1: the five-line `hasLocalContent` computed property and its following blank line.
No dependent tests, resources, imports, stored fields, or other declarations were removed.
The live `canAddDistinctContent` calculation remains unchanged.

## Retained

These 36 declarations remain **Probably dead** because versioned store/recovery support has
no proven retirement point. Absence of direct callers is insufficient to remove them:

- V4: `v4ProductionCloudStoreURL`, `makeV4ProductionContainer`, `v4LocalApplicationStoreURL`.
- V5: `v5ProductionCloudStoreURL`, `makeV5ProductionContainer`, `v5LocalApplicationStoreURL`,
  `makeV5TestContainer`, `makeV5PreviewContainer`, `makeV5FixtureContainer`,
  `makeV5MigrationStagingContainer`, `makeV5RecoveryContainer`.
- V6: `v6ProductionCloudStoreURL`, `makeV6ProductionContainer`, `v6LocalApplicationStoreURL`,
  `makeV6TestContainer`, `makeV6PreviewContainer`, `makeV6FixtureContainer`,
  `makeV6MigrationStagingContainer`, `makeV6RecoveryContainer`.
- V7: `v7ProductionCloudStoreURL`, `makeV7ProductionContainer`, `v7LocalApplicationStoreURL`,
  `makeV7PreviewContainer`, `makeV7FixtureContainer`, `makeV7MigrationStagingContainer`,
  `makeV7RecoveryContainer`.
- V8: `v8ProductionCloudStoreURL`, `v8LocalApplicationStoreURL`, `makeV8ProductionContainer`,
  `makeV8PreviewContainer`, `makeV8RecoveryContainer`.
- V9: `v9ProductionCloudStoreURL`, `v9LocalApplicationStoreURL`, `makeV9ProductionContainer`,
  `makeV9PreviewContainer`, `makeV9RecoveryContainer`.

The surrounding versioned schemas, migration plans, and other factories have demonstrated
callers and remain **Not dead**. For example, `SippedV10MigrationPlan` includes V4–V10,
`SippedMigrationTests` constructs historical stores, and `SmartShelfTests` migrates V9 to V10.

## Reclassified

None during immediate re-confirmation or verification. Framework callbacks were classified
Not dead during investigation; the store helpers remained Probably dead.

## Verification after each removal

All commands ran locally on Kai's Mac with Xcode 27.0 (27A266a), from
`/Users/kai/Documents/Apps/Sipped`. All task-owned build products, logs, profiles, and test
results were isolated under `/private/tmp/SippedDeadCodeAudit-20261022-teGJ6o`.

### Baseline before removal

```sh
LLVM_PROFILE_FILE='/private/tmp/SippedDeadCodeAudit-20261022-teGJ6o/profiles/%p.profraw' \
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=macOS' \
  -derivedDataPath /private/tmp/SippedDeadCodeAudit-20261022-teGJ6o/mac-derived \
  -resultBundlePath /private/tmp/SippedDeadCodeAudit-20261022-teGJ6o/baseline.xcresult \
  -enableCodeCoverage NO -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO test \
  > /private/tmp/SippedDeadCodeAudit-20261022-teGJ6o/baseline.log 2>&1
```

**TEST SUCCEEDED**, exit 0: 1,030 tests reported, one skipped, zero failures,
114.520 seconds. The skipped test is the explicitly opt-in
`OpenFoodFactsLookupTests.testLiveStagingSmoke`; other provider checks use offline fixtures.
The full suite includes 35 adoption-controller tests, 18 adoption-safety tests, and 23 Smart Shelf tests.

The baseline compiler warning about the weak `releasedFixture` variable in
`InMemoryUserDefaultsTests` is unrelated and was preserved. App Intents metadata extraction
was skipped for targets without an AppIntents dependency. Initial sandboxed simulator/device
discovery could not connect to system services; repeating it with the permitted local service
access succeeded and identified the available physical iPhone. These were environment diagnostics,
not failures caused by the removal.

### Unit 1 — unused adoption review property

```sh
LLVM_PROFILE_FILE='/private/tmp/SippedDeadCodeAudit-20261022-teGJ6o/profiles/%p.profraw' \
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=macOS' \
  -derivedDataPath /private/tmp/SippedDeadCodeAudit-20261022-teGJ6o/mac-derived \
  -resultBundlePath /private/tmp/SippedDeadCodeAudit-20261022-teGJ6o/after-removal.xcresult \
  -enableCodeCoverage NO -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO test \
  > /private/tmp/SippedDeadCodeAudit-20261022-teGJ6o/after-removal.log 2>&1
```

**TEST SUCCEEDED**, exit 0: 1,030 tests reported, the same one skipped, zero failures,
112.033 seconds. This full suite also serves as the targeted regression check: all 35
adoption-controller tests, 18 adoption-safety tests, and 23 Smart Shelf tests passed.
In particular, interrupted reviewed imports and shelf-only imports with overlapping drink
identities continue to pass without changing the live approval calculation.

Immediately after removal, `git grep -n -w hasLocalContent` returned no tracked references,
`git diff --check` passed, and the scoped/cumulative diff showed only the six-line source
deletion. The audit report was added afterwards. No further removal candidates are queued.

### Unit 1 — physical iPhone verification

The deployment skill's inspected script was invoked with the task-owned DerivedData path and
the connected phone's current UDID:

```sh
SIPPED_DERIVED_DATA=/private/tmp/SippedDeadCodeAudit-20261022-teGJ6o/device-derived \
SIPPED_COREDEVICE_ID=00008150-000642141420401C \
LLVM_PROFILE_FILE='/private/tmp/SippedDeadCodeAudit-20261022-teGJ6o/profiles/%p.profraw' \
/Users/kai/.codex/skills/deploy-sipped-to-iphone/scripts/deploy_sipped_to_iphone.sh \
  > /private/tmp/SippedDeadCodeAudit-20261022-teGJ6o/device.log 2>&1
```

The script ran these effective commands sequentially:

```sh
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=iOS,id=00008150-000642141420401C' \
  -derivedDataPath /private/tmp/SippedDeadCodeAudit-20261022-teGJ6o/device-derived build
xcrun devicectl device install app --device 00008150-000642141420401C \
  /private/tmp/SippedDeadCodeAudit-20261022-teGJ6o/device-derived/Build/Products/Debug-iphoneos/Sipped.app
xcrun devicectl device process launch --device 00008150-000642141420401C Kai.Sipped
```

All exited 0. The signed Debug app/widget build returned **BUILD SUCCEEDED**. Installation
separately returned **App installed:** with bundle ID `Kai.Sipped` and an on-device installation
URL. Launch separately returned **Launched application with Kai.Sipped bundle identifier.**
Unit 1's outcome is **removed and verified**. No manual visual or live two-device CloudKit
verification is claimed; the property had no runtime caller or rendered UI.

## Final project verification

```sh
LLVM_PROFILE_FILE='/private/tmp/SippedDeadCodeAudit-20261022-teGJ6o/profiles/%p.profraw' \
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Release \
  -destination 'generic/platform=iOS' \
  -derivedDataPath /private/tmp/SippedDeadCodeAudit-20261022-teGJ6o/release-derived build \
  > /private/tmp/SippedDeadCodeAudit-20261022-teGJ6o/release.log 2>&1
```

**BUILD SUCCEEDED**, exit 0, including the widget extension. No compiler warnings or errors
were reported in this Release build. Final review found no regression or new verification failure.

The final review uses these checks:

```sh
git grep -n -w hasLocalContent -- Sipped SippedTests SippedUITests SippedWidgets SippedWidgetShared scripts
git diff --check
git diff --no-index --check /dev/null docs/DEAD_CODE_AUDIT_2026-10-22.md
git diff -- Sipped/Persistence/SippedCloudAdoptionController.swift
git diff --cached --stat
git status --short --branch
shasum -a 256 default.profraw Sipped/Localizable.xcstrings
```

The scoped search has no matches; both whitespace checks pass; the index is unchanged.
A byte-for-byte comparison with `HEAD` verifies that the Swift file differs only by the exact
six-line deletion. All 36 retained helper declarations were independently checked to still exist.
No registration, resource, schema, compatibility reader, test, or project setting was modified.
The new report is the only additional file created in the repository.

The pre-existing untracked `default.profraw` and the localization catalogue retain their
initial SHA-256 values:

- `default.profraw`: `f769ce7ed25b319f9c0463a7739b045d8d83c96226278feb5022632718168f5b`.
- `Sipped/Localizable.xcstrings`: `83d0ebfc44bdfd20b71b8cd70b9fbdb62ec1f598587ebdffb881b86b4d6c5e72`.

The app's macOS tests, physical-iPhone Debug build, and generic-iOS Release build were verified.
Simulator UI tests and visionOS compilation were not run; visionOS was inspected through source/configuration.
No visual change is intended. These checks do not establish that every possible dormant path
in the repository is dead or live; uncertain candidates were preserved.

After recording results, `/private/tmp/SippedDeadCodeAudit-20261022-teGJ6o` was deleted and
its absence verified. This removed all audit-owned DerivedData, logs, profiles, and result bundles.
Existing files outside that task-owned directory were preserved. Changes remain uncommitted.
