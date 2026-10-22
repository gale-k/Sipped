# Settings presentation contract

Sipped's Settings destinations use one presentation layer while retaining their existing feature
state, storage and navigation contracts. The source of truth is the family of `SippedSettings…`
views in `Sipped/Views/SettingsComponents.swift` and the Settings tokens in
`SippedPrimaryContentLayout`.

## Participating destinations

The shared contract covers **Brand & Fridge**, **Appearance**, **Defaults**, **Tags**, **Missing
Data**, **Expeditions**, **Notifications**, **Apple Health**, and **Data Management**. Historical Drink Tags and
Context Tags routes also use the shared page shell.

Every participating destination must use `SippedSettingsPage`. It supplies:

- the 680-point responsive outer lane and 28-point horizontal insets;
- 24-point page padding and sibling-section spacing;
- the themed screen background and inline navigation title; and
- the common bottom safe-area treatment.

Do not add a destination-local `ScrollView`, native grouped `List`, page width, outer padding, or
background when this shell can express the page.

## Section hierarchy

Use `SippedSettingsSection` for a direct title, subtitle and content region. Titles and subtitles
sit on the page background; they are not embedded in an intermediate navigation card. Separate
sibling sections with `SippedSettingsSectionDivider`.

Use the other shared components by intent:

- `SippedSettingsContentCard` for a substantial group of related controls;
- `SippedSettingsControlSection` for a labelled picker or similarly compact control;
- `SippedSettingsDisclosureSection` for a direct heading that expands a content card; and
- `SettingsActionLabel` for a navigation or task row inside a section.

Defaults, Tags and Missing Data use the same `SippedSettingsControlSection` presentation for their
brand choice, including the same `SippedSettingsMenuValueLabel`, card geometry and chevron. Defaults
and Tags retain their existing explicit optional brand bindings, while Missing Data invokes the
root brand-selection callback so the collection and review route continue to share one active brand.

## Action hierarchy

`SippedSettingsActionButton` ties action semantics to presentation:

- `.primary` uses the accent treatment for the section's principal next step;
- `.reset` uses a neutral outlined treatment for restoring reversible defaults; and
- `.destructive` uses the danger colour only for an irreversible operation.

Resetting appearance, the app icon, Edition defaults or fridge style must never be presented in
red. **Delete Entire Collection** is the destination-level destructive operation and retains its
warning and final confirmation sequence. Nested editors continue to use red for genuinely
irreversible delete or replace actions.

## Behaviour that presentation must not own

The shared components do not create settings state. Feature views continue to own their original
bindings, `AppStorage` keys, SwiftData identities, controllers, staged editors, confirmation flows,
routes and accessibility identifiers. In particular:

- Brand & Fridge still translates four visible choices into the established style and
  presentation keys;
- Manage Brands remains a staged child editor and may retain its dense native `List`;
- changing a Defaults or Tags brand clears or reconciles only the existing local selection state;
- changing the Missing Data brand continues through the root `selectBrand` callback;
- notification disclosure state remains local to the destination; and
- Data Management keeps CloudKit adoption, backup and deletion logic outside the presentation
  layer.

## Verification

`PrimaryContentLayoutTests.testSettingsPresentationContractUsesOnePageAndControlRhythm` pins the
shared geometry. The on-demand UI journey
`MultiBrandUserJourneysUITests.testSettingsDestinationsShareThePresentationContract` opens all
eight destinations through their public Settings rows, verifies each shared page identifier, and
keeps representative top and lower-page screenshots in the test result bundle. Its
`…AtLargeDynamicType` companion repeats the same complete route at the largest accessibility text
size.

`CaffeineHealthUITests` covers the Apple Health destination, its individual and Mass Edit review
sheets, and the automatic new-can preview, including normal light-theme cards and the largest
accessibility text size in a dark theme.

Run the journey on an iPhone 17 Pro Max simulator and inspect every attachment at normal and large
Dynamic Type before changing this contract. Also build macOS and generic iOS so shared SwiftUI code
cannot diverge by platform.
