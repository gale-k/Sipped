# Dead-code audit — 30 September 2026

Normal-mode audit of the working checkout based on `14eb093`. Two independently confirmed
declarations were removed sequentially: 19 source lines in total. At audit completion, no
commits, pushes, or GitHub Actions had been performed. Git delivery was subsequently requested.

## Candidates investigated

The inspection covered 291 tracked Swift files, application/test/UI-test/widget target
membership, Debug/Release settings, iOS/macOS/visionOS compilation conditions, previews,
protocol witnesses, Objective-C callbacks/selectors, App Intents, URL routing, persistence
schemas, import/export contracts, and asset registrations. Declaration/reference scans were
candidate discovery only; deletion decisions also used ownership, dispatch boundaries, and history.
Ignored historical audit/build snapshots were not treated as current executable targets.
No new static-analysis dependency was installed; no Periphery or SwiftLint configuration was found.

| Candidate | Initial classification | Evidence and final outcome |
| --- | --- | --- |
| `CanDetailView.platformImage(from:)` | Confirmed dead | Private helper with no enclosing-type caller or dynamic exposure. `c6bf69c` removed its only call when gallery loading moved to scalar metadata and deferred attachment loading. Removed and verified. |
| `StatsView.isShowingAllStats` | Confirmed dead | Internal computed property with no current target/test/tool reference, property wrapper, protocol requirement, serialization, or runtime exposure. `0f22156` removed its footer caller and introduced the live `hasStatsFilters` condition. Removed and verified. |
| Store factories and URL helpers listed below | Probably dead | No current caller found for these individual helpers, but the versioned store tooling/recovery boundary has no established retirement policy. Retained. |
| Framework entry points and witnesses listed below | Not dead | Framework dispatch or required protocol metadata establishes valid use. Retained. |
| Nine icon-preview image sets | Not dead | Every name is registered in `AppIconCatalogue`; settings/Dock loading uses the registered strings. Retained. |
| Historical schema/model and migration definitions | Not dead | Current migration plans include earlier schemas, and migration/packaging/gallery tests construct historical stores. Retained. |

The framework-driven declarations checked were:

- `SippedApp` and `SippedWidgetBundle`: `@main` application and widget entry points.
- `FlowLayout.placeSubviews`: `Layout` witness used by rendered tag layouts.
- `ZipExportDocument.fileWrapper` and `readableContentTypes`: `FileDocument` export/read witnesses;
  Settings constructs the document for ZIP export.
- `StatsPlatformFrameProbe.dismantleUIView`: `UIViewRepresentable` lifecycle cleanup;
  the trace overlay constructs this probe.
- `audioRecorderDidFinishRecording` and `audioPlayerDidFinishPlaying`: AVFoundation delegate callbacks.
- `SippedWidgetScopeQuery.suggestedEntities` and `defaultResult`: `EntityQuery` witnesses.
- `SippedWidgetProvider.Intent`: `AppIntentTimelineProvider` associated type.
- `typeDisplayRepresentation`, `defaultQuery`, and `displayRepresentation`:
  App Entity metadata used by the widget configuration system.
- `animatableData` in `ThemeResolution.swift`: SwiftUI `Animatable` interpolation.

## Confirmed dead code

1. `Sipped/Views/CanDetailView.swift`: only the obsolete private `platformImage(from:)`
   declaration was removed. UIKit/AppKit branches inside it had no callers on any platform.
   The active `ThumbnailCache` converters and lazy gallery loader remain used.
2. `Sipped/Views/StatsView+DerivedData.swift`: only `isShowingAllStats` and its associated
   obsolete explanatory comment were removed. Live filters, analytical requests, caches,
   and `hasStatsFilters` remain used.

Both were re-searched immediately before deletion. Neither belongs to a persisted model,
backup format, migration, external/public API, generated source, preview, or runtime registration.

## Removed

- Unit 1: the private decoder and trailing blank line, 10 lines. No dependent tests/resources removed.
- Unit 2: the unused Stats property, its comment, and trailing blank line, 9 lines.
  No dependent tests/resources removed.

## Retained

These 32 declarations remain **Probably dead**. Their apparent lack of callers alone does
not establish that version-specific store/recovery tooling should be retired:

- V4: `makeV4ProductionContainer`, `v4ProductionCloudStoreURL`, `v4LocalApplicationStoreURL`.
- V5: `makeV5ProductionContainer`, `makeV5TestContainer`, `makeV5PreviewContainer`,
  `makeV5FixtureContainer`, `makeV5MigrationStagingContainer`, `makeV5RecoveryContainer`,
  `v5ProductionCloudStoreURL`, `v5LocalApplicationStoreURL`.
- V6: `makeV6ProductionContainer`, `makeV6TestContainer`, `makeV6PreviewContainer`,
  `makeV6FixtureContainer`, `makeV6MigrationStagingContainer`, `makeV6RecoveryContainer`,
  `v6ProductionCloudStoreURL`, `v6LocalApplicationStoreURL`.
- V7: `makeV7ProductionContainer`, `makeV7PreviewContainer`, `makeV7FixtureContainer`,
  `makeV7MigrationStagingContainer`, `makeV7RecoveryContainer`,
  `v7ProductionCloudStoreURL`, `v7LocalApplicationStoreURL`.
- V8: `makeV8ProductionContainer`, `makeV8PreviewContainer`, `makeV8RecoveryContainer`,
  `v8ProductionCloudStoreURL`, `v8LocalApplicationStoreURL`.
- V9: `makeV9ProductionContainer`; the adoption controller explicitly chooses the local
  or cloud factory instead of this platform-aware convenience wrapper.

No assets, localization entries, compatibility readers, persisted keys, schemas, or model
fields were deleted. Resources addressed through generated or string-based mechanisms were
not deemed dead merely because no direct Swift call appeared.

## Reclassified

None. Both deletion candidates retained their Confirmed dead classification through fresh
reference checks and verification. Framework hooks were classified Not dead during investigation.

## Verification after each removal

All commands ran locally on Kai's Mac. DerivedData and test output were isolated under
`/private/tmp`. Commands below ran from `/Users/kai/Documents/Apps/Sipped`.

### Baseline before editing

```sh
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' -derivedDataPath /private/tmp/SippedDeadCodeAudit -resultBundlePath /private/tmp/SippedDeadCodeBaseline.xcresult test > /private/tmp/SippedDeadCodeBaseline.log 2>&1
```

Failed before any audit edit, exit 65: `SippedTests/AchievementNotificationIntegrationTests.swift:4`
reports that actor `MockAchievementNotificationCentre` cannot conform to the
global-actor-isolated `AchievementNotificationCentreClient` protocol. The unit-test target
did not finish compiling; no unit-test pass is claimed. The unrelated source was preserved.

```sh
xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' -derivedDataPath /private/tmp/SippedDeadCodeAudit -resultBundlePath /private/tmp/SippedDeadCodeUIBaseline.xcresult -only-testing:SippedUITests/CanDetailPhotoNavigationUITests test > /private/tmp/SippedDeadCodeUIBaseline.log 2>&1
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug -destination 'platform=macOS' -derivedDataPath /private/tmp/SippedDeadCodeMac build > /private/tmp/SippedDeadCodeMacBaseline.log 2>&1
```

Passed, exit 0: all 20 UI tests, zero failures, 473.842 seconds, on the iPhone 17 Pro Max
simulator. This includes the 5,000-record photo-memory-cache gate. macOS Debug build passed.
These fixture timings do not measure Kai's physical library or phone.

### Unit 1 — photo helper

```sh
xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' -derivedDataPath /private/tmp/SippedDeadCodeAudit -resultBundlePath /private/tmp/SippedDeadCodePhoto.xcresult -only-testing:SippedUITests/CanDetailPhotoNavigationUITests/testPhotoGallerySwipesInOrderAndReturnsToDetail -only-testing:SippedUITests/CanDetailPhotoNavigationUITests/testRapidArrowNavigationNeverShowsThePreviousPhoto -only-testing:SippedUITests/CanDetailPhotoNavigationUITests/testCompactHeaderOpensLandscapeViewer test > /private/tmp/SippedDeadCodePhoto.log 2>&1
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug -destination 'platform=macOS' -derivedDataPath /private/tmp/SippedDeadCodeMac build > /private/tmp/SippedDeadCodeMacPhoto.log 2>&1
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug -destination 'platform=iOS,id=00008150-000642141420401C' -derivedDataPath /private/tmp/SippedDeadCodeDevice build > /private/tmp/SippedDeadCodeDevicePhoto.log 2>&1
xcrun devicectl device install app --device 00008150-000642141420401C /private/tmp/SippedDeadCodeDevice/Build/Products/Debug-iphoneos/Sipped.app
xcrun devicectl device process launch --device 00008150-000642141420401C Kai.Sipped
```

Passed, all exits 0: 3 UI tests, zero failures, 49.232 seconds; macOS and physical-iPhone
Debug builds. Installation returned `App installed`, bundle ID `Kai.Sipped`, and an on-device
installation URL. Launch separately returned `Launched application with Kai.Sipped bundle identifier`.
Fresh scoped references, `git diff --check`, and the scoped/cumulative diff passed inspection.
Unit 1 was recorded as **removed and verified** before Unit 2 was edited.

### Unit 2 — Stats property

```sh
xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' -derivedDataPath /private/tmp/SippedDeadCodeAudit -resultBundlePath /private/tmp/SippedDeadCodeStats.xcresult -only-testing:SippedUITests/CanDetailPhotoNavigationUITests/testStatsCalendarOpensTheTappedDuplicateRecord -only-testing:SippedUITests/CanDetailPhotoNavigationUITests/testStatsStatusPopoverOpensTheTappedDuplicateAndPreservesItsSelection -only-testing:SippedUITests/CanDetailPhotoNavigationUITests/testRatingRemainsVisibleWhenOpenDetailReturnsFromStats test > /private/tmp/SippedDeadCodeStats.log 2>&1
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug -destination 'platform=macOS' -derivedDataPath /private/tmp/SippedDeadCodeMac build > /private/tmp/SippedDeadCodeMacStats.log 2>&1
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug -destination 'platform=iOS,id=00008150-000642141420401C' -derivedDataPath /private/tmp/SippedDeadCodeDevice build > /private/tmp/SippedDeadCodeDeviceStats.log 2>&1
xcrun devicectl device install app --device 00008150-000642141420401C /private/tmp/SippedDeadCodeDevice/Build/Products/Debug-iphoneos/Sipped.app
xcrun devicectl device process launch --device 00008150-000642141420401C Kai.Sipped
```

Passed, all exits 0: 3 UI tests, zero failures, 82.419 seconds; macOS and physical-iPhone
Debug builds. Installation and launch each returned their separate success confirmations.
Fresh references, `git diff --check`, and the scoped/cumulative diff passed inspection.
Unit 2 was recorded as **removed and verified**.

## Final project verification

```sh
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Release -destination 'generic/platform=iOS' -derivedDataPath /private/tmp/SippedDeadCodeRelease build > /private/tmp/SippedDeadCodeRelease.log 2>&1
git diff --check
git diff -- Sipped/Views/CanDetailView.swift Sipped/Views/StatsView+DerivedData.swift
git status --short --branch
shasum -a 256 Sipped/Localizable.xcstrings default.profraw
```

Release build passed, exit 0, including the widget extension. The final source diff contains
only the two justified removals. No registration, serialization, migration, generated resource,
test, or project configuration was changed. A final reference search found no source references
to either deleted member; the used `ThumbnailCache.platformImage` overloads remain intact.

The pre-existing `Localizable.xcstrings` change and untracked `default.profraw` were preserved
byte-for-byte during the removals and subsequent checks. Their recorded SHA-256 values were:

- `Localizable.xcstrings`: `6975a03e9f2a96464ed070e5489db440d80336d6b4783cb4fb508d985b1e8996`
- `default.profraw`: `5c1fe220c45e479d7bf9cfb298c14588e0f1e141e8aae06c1c1be0692d6afa1c`

The unit-test compilation failure remains pre-existing. visionOS was inspected through source
and configuration but was not built or run. Physical installation and process launch were
verified; manual visual review on the phone is left to Kai. No product behavior change is intended.
Audit-owned temporary DerivedData, logs, and result bundles were deleted after recording results.

## Verification before the requested commit and push

The combined cleanup was checked again locally before Git delivery:

```sh
xcodebuild -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' -derivedDataPath /private/tmp/SippedDeadCodeCommitUI -resultBundlePath /private/tmp/SippedDeadCodeCommitUI.xcresult -only-testing:SippedUITests/CanDetailPhotoNavigationUITests/testPhotoGallerySwipesInOrderAndReturnsToDetail -only-testing:SippedUITests/CanDetailPhotoNavigationUITests/testRapidArrowNavigationNeverShowsThePreviousPhoto -only-testing:SippedUITests/CanDetailPhotoNavigationUITests/testCompactHeaderOpensLandscapeViewer -only-testing:SippedUITests/CanDetailPhotoNavigationUITests/testStatsCalendarOpensTheTappedDuplicateRecord -only-testing:SippedUITests/CanDetailPhotoNavigationUITests/testStatsStatusPopoverOpensTheTappedDuplicateAndPreservesItsSelection -only-testing:SippedUITests/CanDetailPhotoNavigationUITests/testRatingRemainsVisibleWhenOpenDetailReturnsFromStats test > /private/tmp/SippedDeadCodeCommitUI.log 2>&1
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug -destination 'platform=iOS,id=00008150-000642141420401C' -derivedDataPath /private/tmp/SippedDeadCodeCommitDevice build > /private/tmp/SippedDeadCodeCommitDevice.log 2>&1
```

Both exited 0. All six UI tests passed with zero failures in 129.409 seconds, and the fresh
physical-iPhone Debug build passed. The previously recorded unit-test compilation blocker
remains outside this cleanup. The repository's Actions workflow is manual-dispatch only;
no hosted testing was requested or used for delivery.

```sh
xcrun devicectl device install app --device 00008150-000642141420401C /private/tmp/SippedDeadCodeCommitDevice/Build/Products/Debug-iphoneos/Sipped.app
xcrun devicectl device process launch --device 00008150-000642141420401C Kai.Sipped
```

Both exited 0 before committing: installation returned the on-device URL and `Kai.Sipped`
bundle ID, and launch separately confirmed that the application was launched.
