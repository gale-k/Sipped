# Optional Can Features

Each brand stores two independent display switches under **Settings → Brand & Fridge → Manage Brands → Brand Settings**:

- **Show drink stories** controls story presentation and Missing Data checks for every drink in
  the selected brand. The dedicated Missing Data page adds or removes its Can Story row immediately
  when the selected brand changes; turning Stories off preserves all saved story text.
- **Show can texture** makes the per-can **Can texture** choice available for the selected brand.
  Each tracked can can independently save Yes or No. New cans default to Yes while the brand feature
  is enabled, preserving the earlier all-textured creation behaviour.

Edition Defaults can override that starting value for each Edition tag. A new can follows its
selected Edition until the person changes the can-level toggle; that manual choice then wins. Mass
Edit can set Yes or No across a selection when every selected can belongs to a texture-enabled brand.

Different brands keep independent values. New brands start with Stories on and Can Texture off.
Turning **Show can texture** off hides the form control and detail pill without erasing saved
per-can values. Re-enabling it restores those choices. Can detail shows the pill whenever the brand
setting is enabled, explicitly reporting the tracked can's saved value as Yes or No. Catalogue-only
entries do not gain a synthetic texture value.

The settings are optional fields in the existing version-one brand-preferences document, so older
files and version 13 complete-app backups continue to decode. On first launch, Sipped derives a
missing brand value from its historical per-can flags: if any record enabled a feature, the brand
keeps it enabled; an empty brand uses the new-brand defaults. The migration is idempotent and never
rewrites story text or drink records.

SwiftData schema V3/V4 and `CanExport` retain `hasStory` and `hasTexture` for sync, backup and
downgrade compatibility. Story presentation continues to resolve through `BrandPreferencesDocument`;
texture presentation combines the brand gate with the tracked can's existing `hasTexture` value.
