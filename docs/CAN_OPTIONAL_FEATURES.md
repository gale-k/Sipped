# Optional Can Features

Each brand stores two independent display switches under **Settings → Brand & Fridge → Manage Brands → Brand Settings**:

- **Show drink stories** controls story presentation and Missing Data checks for every drink in
  the selected brand. The dedicated Missing Data page adds or removes its Can Story row immediately
  when the selected brand changes; turning Stories off preserves all saved story text.
- **Show can texture** controls the texture marker for every drink in the selected brand.

Different brands keep independent values. New brands start with Stories on and Can Texture off.
The can add/edit form no longer exposes per-can controls.

The settings are optional fields in the existing version-one brand-preferences document, so older
files and version 13 complete-app backups continue to decode. On first launch, Sipped derives a
missing brand value from its historical per-can flags: if any record enabled a feature, the brand
keeps it enabled; an empty brand uses the new-brand defaults. The migration is idempotent and never
rewrites story text or drink records.

SwiftData schema V3 and `CanExport` retain `hasStory` and `hasTexture` only for backup and downgrade
compatibility. Current presentation always resolves through `BrandPreferencesDocument`.
