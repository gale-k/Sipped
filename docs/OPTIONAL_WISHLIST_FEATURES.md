# Optional Wishlist Features

Sipped stores `Drank`, `Bought`, and `Wishlist` as durable collection statuses. The **Show Wishlist
Features** toggle in **Settings → Appearance** changes only how wishlist-specific UI is presented;
it does not change that storage model.

## Preference and propagation

- `showWishlistFeatures` is the single `UserDefaults` key and defaults to `true` when absent.
- `RootView` observes the key once and injects `wishlistFeaturesEnabled` into the SwiftUI
  environment, so tabs, destinations, sheets and achievement notification delivery agree.
- `WishlistFeatureVisibility` owns reusable status, selection, achievement and expedition
  presentation rules. Screens must use this policy instead of adding their own preference keys.
- The toggle lives inside the existing responsive Appearance card lane. Conditional content is
  removed from stacks and grids rather than replaced with fixed empty frames, preserving iPhone,
  iPad and resizable macOS layout behaviour.

## Disabled presentation

When disabled, Sipped removes wishlist creation and transition actions, status badges and search
terms, status filters and sorts, wishlist statistics and achievement definitions, activity
categories, fridge metrics, restore-preview labels, and wishlist-specific empty-state or
accessibility text. Expedition wishlist matches are presented as missing and included in the
visible missing total.

Wishlist records remain ordinary tracked records in collection and detail navigation, but their
wishlist status is not named or symbolised. Re-enabling the toggle restores the stored status and
all feature-specific presentation immediately.

## Data and backup contract

- Toggling never writes to a `Can`, expedition association, achievement history, or migration
  record.
- Collection export, restore, migrations and synchronisation continue to encode and decode the
  original wishlist status.
- The visibility preference is intentionally not part of `BackupAppSettings`. Importing data or
  settings therefore cannot turn the feature back on.
- Existing wishlist records can still be edited while hidden; the status picker is withheld and
  saving unrelated fields preserves the original wishlist value.

## Verification expectations

Unit tests cover default and persisted preference resolution, central visibility transforms,
search/filter sanitisation, expedition presentation, achievement removal, and backup independence.
UI coverage launches an isolated populated fixture with the preference disabled and confirms that
the Appearance toggle is off while wishlist controls and summaries remain absent.
