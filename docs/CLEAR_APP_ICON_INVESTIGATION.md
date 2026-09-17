# Clear Home Screen icon artwork

Issue: [#271](https://github.com/gale-k/sipped/issues/271)

## Finding and remedy — 17 September 2026

Kai reported excessive opacity in Clear Light and almost no change when switching to Clear Dark. This was reproduced on the iPhone 17 Pro Max simulator running iOS 26.5: Apple icons darkened, while Sipped retained a bright fridge frame and panel. Reduce Transparency and Increase Contrast were both confirmed **off** in Settings → Accessibility → Display & Text Size. Bold Text was on. The existing blue/teal wallpaper and small labelled icon size were used throughout the matched comparison.

The installed target was `Kai.Sipped`, built from `8f21dc4904b5da83fe5c5162028fa79e25f0cf2d` plus the existing unrelated persistence work and this icon change. Simulator UUID: `B3216E36-F8E3-4BFC-8A4B-E1D203C683B9`. Read-only inspection of SpringBoard's saved layout identified the target at **page 2, row 3, column 3**. The adjacent icon to its left is `Kai.Sipped.Baseline`, a separate installation. The target's ordinary green artwork corresponds visually to Classic Green, but its live selection was not independently confirmed in Sipped Settings.

All nine icon sets previously reused full-colour artwork in their tinted slots (including the bright frame/background). Apple's [asset-catalog guidance](https://developer.apple.com/documentation/xcode/configuring-your-app-icon) specifies grayscale tinted artwork. Apple's [Icon Composer presentation](https://developer.apple.com/videos/play/wwdc2025/361/) explains mono artwork's role in both Clear and Tinted appearances. In the controlled experiment, changing only the tinted-slot artwork made the target darken appropriately in Clear Dark. This establishes an artwork contribution to the reported problem; it does not imply that Sipped controls the system's material opacity.

The remedy supplies dedicated grayscale artwork in every icon set's existing, supported `tinted` slot. It preserves the recognisable can and face motif while making the fridge frame near-black against a black background. iOS supplies the Clear material and its light/dark treatment. The generated files are fully opaque; this is a luminance design change, not a whole-image opacity reduction. No unsupported Clear appearance key or accessibility override is used.

## Authoring and regeneration

Artwork source: `scripts/icon-source/AppIcon-Mono.png` is the checked-in 1024 × 1024 mono artwork, edited from the primary icon using image generation. It is intentionally separate from ordinary colour artwork. The can's scale and silhouette remain close to the original, with neutral label and rim details and a subdued frame.

Run from the repository root:

```sh
swift -module-cache-path /private/tmp/Sipped271-MonoCache scripts/generate_alternate_icons.swift --mono-only
```

This writes `AppIcon-Mono-1024.png` into all nine app-icon sets. The generator normalizes the source to identical grayscale RGB channels and fully opaque alpha. The asset catalog manifests reference those copies only for tinted appearance. A full generator run without `--mono-only` refreshes mono artwork as well as the existing colour palette and preview pipeline. Review source artwork changes visually in both Clear variants before shipping them.

All colour choices intentionally share one mono design: Clear/Tinted styling is supplied by iOS. Their original Default and Dark PNGs, Settings previews, macOS images, selection identifiers, and UIKit selection/reconciliation code are unchanged. The original primary dark asset remains separate; alternate ordinary-dark slots retain their prior behaviour.

A full Icon Composer migration was considered, but the existing supported tinted slot corrected the demonstrated problem without replacing shared macOS assets or introducing a new layered build pipeline. Layered authoring remains an option for a future icon redesign, not a requirement established by this reproduction.

## Local verification

All builds and tests ran locally; no GitHub Actions were triggered.

```sh
xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug -destination 'platform=iOS Simulator,id=B3216E36-F8E3-4BFC-8A4B-E1D203C683B9' -derivedDataPath /private/tmp/Sipped271-Mono build
xcrun simctl install B3216E36-F8E3-4BFC-8A4B-E1D203C683B9 /private/tmp/Sipped271-Mono/Build/Products/Debug-iphonesimulator/Sipped.app
xcrun simctl launch B3216E36-F8E3-4BFC-8A4B-E1D203C683B9 Kai.Sipped

xcodebuild -project Sipped.xcodeproj -scheme Sipped -configuration Debug -destination 'platform=macOS' -derivedDataPath /private/tmp/Sipped271-MonoMac -only-testing:SippedTests/AppIconSelectionTests test

SIPPED_DERIVED_DATA=/private/tmp/Sipped271-MonoDevice /Users/kai/.codex/skills/deploy-sipped-to-iphone/scripts/deploy_sipped_to_iphone.sh
```

Results:

- Simulator asset compilation, build, installation and launch passed.
- macOS build and all **10 icon-selection tests passed**, zero failures.
- Physical iPhone build, installation and launch each passed for `Kai.Sipped`.
- Manifest/file inspection verified nine identical mono copies, all referenced images present, and eight alternate icon names in the compiled iOS Info.plist.
- Byte comparison against HEAD confirmed that all **25 existing default/dark/macOS/preview images** are unchanged.
- Default, ordinary Dark, and Tinted Light (wallpaper azure tint, luma 100%) were also inspected for the current icon. The original Default Home Screen appearance was restored afterward.
- Clear Light and Clear Dark were visually inspected before and after the change on the same wallpaper. Clear Dark now shows a dark background with a readable can; Clear Light retains system translucency with a much less prominent frame. No new clipping or bright halo was observed at the inspected small icon size.

Evidence files were saved and reopened in this Codex task's visualization directory: `sipped271-clear-light-baseline.png`, `sipped271-clear-dark-before.png`, `sipped271-clear-light-after.png`, `sipped271-clear-dark-after.png`, and `sipped271-accessibility-baseline.png`. The right-hand Sipped icon is the target; the left-hand baseline app is not the target. Temporary build directories and logs are removed after verification.

## Remaining acceptance checks

Kai reviewed the installed result and reported that it was much better. This confirms acceptance of the visible improvement, without claiming that every icon/settings combination was exercised. Full light/dark wallpaper and icon-size coverage, active Reduce Transparency/Increase Contrast checks, broader tinted colour/dark-variant coverage, and applying/relaunching every alternate icon are not yet complete. Simulator coordinate interactions intermittently return `noWindowsAvailable`; accessibility actions allowed the Home Screen comparison, but Sipped Settings navigation remained blocked. Unit tests and compiled alternate entries do not substitute for exercising every icon through UIKit. Do not close #271 until these remaining acceptance checks are satisfied.
