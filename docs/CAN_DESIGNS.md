# Reusable can designs

Sipped lets every saved brand choose one built-in can design from **Settings → Brand & Fridge →
Manage Brands → Brand Settings → Can Design**. The picker applies the brand's current colour to all
previews and shows the selected artwork on a live shelf before the staged brand changes are saved.

## Presets and rendering

The built-in identifiers are `classic`, `split`, `stripe`, `wave`, `label`, `minimal`, `outlined`,
`gradient`, `chevron`, `burst`, `orbit`, and `bolt`. They are reusable presets rather than
assignments: any number of brands may store the same identifier, and no design is owned or locked
by a brand.

`CanDesignView` is the shared, scale-independent SwiftUI renderer for Settings previews, Legacy
fridge cards, Stylised Brands shelves, and Mini Fridge shelves. It accepts only a resolved preset,
brand colour, secondary-colour mode, monogram, optional status symbol, and placeholder state. It
does not read SwiftData, images, or a brand controller. The fridge therefore keeps its existing
bounded work: eighteen decorative cans per visible Stylised Brands cabinet and six per visible
Mini Fridge shelf. The picker's live shelf also shows six full-sized cans so its spacing matches
the real fridge.

Fridge stock keeps status and favourite metadata separate. A favourited tracked drink replaces its
usual checkmark, bag or star badge with `heart.fill`, while its saved status continues to control
counts, Wishlist visibility and Mini Fridge eligibility. The live shelf and every preset card include
the same heart treatment, so the picker previews the artwork used by a real favourite.

Every call site derives its width from the same 24:46 Red Bull can aspect ratio. Historic
`defaultShelfStyleRaw` values remain in saved brand data for downgrade compatibility, but no longer
alter can geometry or appear as a current setting.

The brand colour remains a separate preference. Changing the colour alters the same selected design
without changing its identifier; changing the design leaves the colour untouched. The second colour
is independently selectable as `adaptive-monochrome` (black in Light Mode, white in Dark Mode) or
`theme-accent` (the nearest resolved Sipped theme accent, including a brand-scoped theme). Theme
accent colours participate in decorative artwork, replace the neutral body of Minimal and Outlined,
and replace the dark endpoint of the Gradient and Orbit fills. Gradient and Orbit hold the complete,
full-strength brand colour through their first two stops before transitioning to the dark or theme
endpoint. Contrasting theme foregrounds keep the Minimal and Outlined details visible. Fixed
highlights, rims, shadows, and readable foregrounds remain structural rather than user-selectable.

The picker guarantees at least three design columns at its narrowest supported width. Its adaptive
grid adds more columns when space is available on iPad and resizable macOS presentations.

## Persistence and migration

`BrandPreference.selectedCanDesignRawID` and
`BrandPreference.selectedCanDesignSecondaryColourRawID` store open raw identifiers alongside the
other per-brand appearance choices. New brands explicitly receive `classic` and
`adaptive-monochrome`. Existing version-one brand preference documents decode missing optional
fields and repair them to those defaults in memory without changing brand identity, collection
records, fridge layout, statistics, or other preferences.

Unknown non-empty identifiers are retained through load, save, downgrade, and backup restore. A
build that does not recognise one renders `classic` or `adaptive-monochrome` safely until the user
explicitly selects a supported value. This mirrors Sipped's existing forward-compatible theme
behaviour.

## Backup contract

Both optional raw identifiers are part of the existing `BrandPreferencesDocument` embedded by
complete, selected-brand, and preferences-only v13 ZIP backups. No backup or local-document version
bump is needed because older archives omit the optional fields and older decoders already tolerate
additional brand-preference properties. Restore continues to merge whole brand preference entries
by stable `brandIDRaw`, preserving local brands that are not present in the archive.

## Adding another built-in design

Add a stable case, title, and explanation to `CanDesignPreset`, then add its vector layers to
`CanDesignView`. Do not reuse or rename a shipped raw identifier. New rendering must use the supplied
brand and secondary colours, derive geometry from `CanDesignMetrics`, and keep the existing
placeholder, monogram, status, highlight, and rim layers.
