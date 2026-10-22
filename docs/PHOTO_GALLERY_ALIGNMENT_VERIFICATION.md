# Photo gallery alignment verification

Issue [#315](https://github.com/gale-k/sipped/issues/315), verified locally on 22 October 2026
from base `e6c38a8` plus the working-tree fix, using Xcode 27.0 (`27A266a`).

## Behaviour and regression

Previously, the page's root content could change from an intrinsically small loading indicator
or unavailable label to an expanding image. The first visit to a newly loaded photo could settle
off-centre even while the position label correctly identified that photo.

`CanPhotoViewer` now gives the pager and each stable, UUID-tagged page the same explicit viewport
dimensions. Each page clips its contents, with image zoom and pan inside that container. Image
loading, selected identity, cancellation, zoom reset and the selected-4096/adjacent-720 decode
policy are unchanged. No delay, eager full-gallery decoding, persistence or schema change was added.

The `photo-navigation` fixture provides red portrait, blue landscape and green portrait images.
Its opt-in `SIPPED_TEST_PHOTO_GALLERY=eight` variant repeats these through the eight-photo limit;
`unavailable` substitutes undecodable bytes for the middle photo. Both variants remain inside
the existing isolated UI-test configuration.

The new pixel assertion checks symmetric bounds of the selected fixture colour and rejects any
neighbouring fixture colour at the screenshot's horizontal centreline. The blue landscape fixture
must also reach both screen edges. Portrait images may retain intentional side margins on iPad.
Screenshots are rendered upright before pixel analysis and attachment export so landscape
UIImage orientation does not produce misleading cropped captures or horizontal measurements.
Rotation captures use `XCUIScreen.main` and assert that the screenshot and application viewport
have matching aspect ratios; XCTest's application crop retained portrait bounds after rotation.
The unavailable-page assertion measures the union of the label's icon and text accessibility
frames, since SwiftUI exposes them separately, with two points of tolerance for symbol bounds.

## Evidence and boundaries

- **Before:** the new alignment test failed against unchanged app code: one test, one failure.
  Opened first-visit and return-visit captures showed the clipped blue photo with a green neighbour
  on its first visit, and a correctly centred blue photo on return.
- **After:** the identical targeted journey passed after the layout fix: one test, zero failures,
  `TEST SUCCEEDED`. Both inspected captures showed the centred blue image with no neighbour.
- **Unit coverage:** 29 tests passed, covering aspect-fit and pan bounds, viewport changes,
  request cancellation, stale results, unavailable-image retry, bounded neighbour loading,
  gallery identity, migration and backup/restore.
- **Physical iPhone:** Debug build, installation and launch all succeeded separately. Kai then
  checked a real multi-photo drink using **1 → 2 → 3 → 2** and confirmed that both first and return
  visits were centred.

| Final local run | Result | Coverage |
| --- | --- | --- |
| iPhone 17 Pro Max, iOS 26.5 | 6 tests, 0 failures; `TEST EXECUTE SUCCEEDED` | Cold/return alignment, eight photos in both directions, consecutive swipes, unavailable assets, single photo, pinch/double-tap/pan/Close, adjacent-drink identity |
| iPad Air 11-inch (M4), iOS 26.5 | 3 tests, 0 failures; `TEST SUCCEEDED` | Eight-photo alignment with portrait side margins, unavailable page, portrait/landscape/portrait rotation |
| Final iPad full-display capture | 1 repeated rotation test, 0 failures; `TEST SUCCEEDED` | Matching screen aspect ratio, selected identity retained, complete inspected portrait and landscape captures |
| macOS unit target | 29 tests, 0 failures; `TEST SUCCEEDED` | Geometry, loader, gallery persistence and bounded loading |

Inspected iPhone first/return and unavailable-page pairs were centred with no neighbouring image.
The final inspected iPad landscape capture included both screen edges, the position label and
Close; the photo remained correctly fitted. Intermediate test-only failures were corrected for
split icon/text frames, pixel rounding and XCTest's landscape application crop. An earlier run
was deliberately interrupted when Kai requested a pause; it is not counted as a completed check.

iPhone's app configuration is portrait-only, so rotation coverage uses iPad. Spoken VoiceOver announcements
and the accessibility zoom action were not exercised manually; their existing handlers and
labels remain unchanged. Automated position/value checks are not spoken VoiceOver verification.
Live CloudKit transport and other OS versions are outside this layout verification.

## Exact local commands

All commands ran from the repository root. The shared path below was a fresh task-owned
directory under `/private/tmp`; build products and result bundles were removed after verification.
Curated screenshots were retained in the task's output folder outside the repository.

```sh
ROOT=/private/tmp/sipped-issue-315-LhwPtp

# Run once before the production fix with Before.xcresult, then after it with After.xcresult.
LLVM_PROFILE_FILE="$ROOT/profile-%p.profraw" xcodebuild test \
  -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath "$ROOT/DerivedData" -resultBundlePath "$ROOT/After.xcresult" \
  -only-testing:SippedUITests/CanDetailPhotoNavigationUITests/testPhotoGallerySwipesInOrderAndReturnsToDetail \
  -parallel-testing-enabled NO -enableCodeCoverage NO

# Final iPhone 17 Pro Max / iOS 26.5 regression run.
LLVM_PROFILE_FILE="$ROOT/profile-%p.profraw" xcodebuild test-without-building \
  -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' \
  -derivedDataPath "$ROOT/DerivedData" -resultBundlePath "$ROOT/IPhoneGalleryVerified.xcresult" \
  -only-testing:SippedUITests/CanDetailPhotoNavigationUITests/testPhotoGallerySwipesInOrderAndReturnsToDetail \
  -only-testing:SippedUITests/CanDetailPhotoNavigationUITests/testEightPhotoGalleryStaysCentredInBothDirections \
  -only-testing:SippedUITests/CanDetailPhotoNavigationUITests/testUnavailableGalleryPageKeepsItsPositionAndCentredLayout \
  -only-testing:SippedUITests/CanDetailPhotoNavigationUITests/testCompactHeaderOpensLandscapeViewer \
  -only-testing:SippedUITests/CanDetailPhotoNavigationUITests/testFullScreenViewerZoomsAndReturnsToTheSameDetailPosition \
  -only-testing:SippedUITests/CanDetailPhotoNavigationUITests/testRapidArrowNavigationNeverShowsThePreviousPhoto \
  -parallel-testing-enabled NO -enableCodeCoverage NO

# iPad Air 11-inch (M4) / iOS 26.5, including the final test-helper build.
LLVM_PROFILE_FILE="$ROOT/profile-%p.profraw" xcodebuild test \
  -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=iOS Simulator,id=28D89F31-E4FD-4D1B-9361-BF2887C50040' \
  -derivedDataPath "$ROOT/DerivedData" -resultBundlePath "$ROOT/IPadGalleryFinal.xcresult" \
  -only-testing:SippedUITests/CanDetailPhotoNavigationUITests/testPhotoGalleryKeepsAlignmentAcrossSupportedRotations \
  -only-testing:SippedUITests/CanDetailPhotoNavigationUITests/testEightPhotoGalleryStaysCentredInBothDirections \
  -only-testing:SippedUITests/CanDetailPhotoNavigationUITests/testUnavailableGalleryPageKeepsItsPositionAndCentredLayout \
  -parallel-testing-enabled NO -enableCodeCoverage NO

# Final full-display capture also rejects a stale portrait crop after rotation.
LLVM_PROFILE_FILE="$ROOT/profile-%p.profraw" xcodebuild test \
  -project Sipped.xcodeproj -scheme SippedUITests -configuration Debug \
  -destination 'platform=iOS Simulator,id=28D89F31-E4FD-4D1B-9361-BF2887C50040' \
  -derivedDataPath "$ROOT/DerivedData" -resultBundlePath "$ROOT/IPadScreenCapture.xcresult" \
  -only-testing:SippedUITests/CanDetailPhotoNavigationUITests/testPhotoGalleryKeepsAlignmentAcrossSupportedRotations \
  -parallel-testing-enabled NO -enableCodeCoverage NO

LLVM_PROFILE_FILE="$ROOT/mac-profile-%p.profraw" xcodebuild test \
  -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath "$ROOT/MacDerivedData" \
  -resultBundlePath "$ROOT/UnitTests.xcresult" \
  -only-testing:SippedTests/CanPhotoViewerTests \
  -only-testing:SippedTests/DrinkDetailPhotoLoaderTests \
  -only-testing:SippedTests/CanPhotoGalleryTests \
  -parallel-testing-enabled NO -enableCodeCoverage NO

LLVM_PROFILE_FILE="$ROOT/device-profile-%p.profraw" \
SIPPED_DERIVED_DATA="$ROOT/DeviceDerivedData" \
  /Users/kai/.codex/skills/deploy-sipped-to-iphone/scripts/deploy_sipped_to_iphone.sh

# The script performs these three separate operations:
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug \
  -destination 'platform=iOS,id=00008150-000642141420401C' \
  -derivedDataPath "$ROOT/DeviceDerivedData" build
xcrun devicectl device install app --device 677D40C7-FEA8-5CBA-BEAE-6CAD6B090C3B \
  "$ROOT/DeviceDerivedData/Build/Products/Debug-iphoneos/Sipped.app"
xcrun devicectl device process launch --device 677D40C7-FEA8-5CBA-BEAE-6CAD6B090C3B Kai.Sipped

git diff --check
shasum -a 256 default.profraw
```

Device evidence included `BUILD SUCCEEDED`, `App installed:` with bundle ID `Kai.Sipped`, and
`Launched application with Kai.Sipped bundle identifier.` No GitHub Actions ran.
The pre-existing `default.profraw` remained unchanged with SHA-256
`f769ce7ed25b319f9c0463a7739b045d8d83c96226278feb5022632718168f5b`.
