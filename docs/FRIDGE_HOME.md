# Fridge Home

The first Sipped tab is **Home**. It presents the user's enabled, fridge-visible brands as a
glass-front drinks cooler and opens a brand-scoped collection when a bay is selected. The five
tabs remain Home, Log, Random, Stats and Settings.

## Source of truth

Home reads brand choices from `BrandPreferencesDocument` and follows its logical order. A brand is
shown only when both `isEnabled` and `isVisibleInFridge` are true. Hiding or disabling a brand never
deletes its drinks, tags, expeditions or associations.

`FridgeLayoutDocument` remains a separate logical shelf/slot document. Issue #40 does not rewrite
layout positions while adapting to a device width; interactive placement and conflict resolution
belong to the staged fridge editor introduced by issue #41.

Each navigation value is a stable `BrandID`. Display names, monograms and accessible accent colours
come from `BrandRegistry`; an unknown identifier stays visible with neutral Sipped-owned fallback
tokens and is never inferred to be Monster Energy.

Monster Energy opens the complete existing user-managed Collection screen, preserving add, search,
filter, expedition, mass-edit and detail behaviour. Home and that collection share one native
navigation stack, preserving platform back, swipe and keyboard semantics. Other brands enter a
strictly scoped, read-only record landing without creating placeholders; issue #43 adds the
bundled-definition overlay, detail routes and common brand collection tools.

## Lightweight summaries

`FridgeHomeSnapshot` receives small scalar snapshots containing only brand identity, status and
rating. It calculates:

- tracked record count;
- consumed record count;
- wishlist record count; and
- consumed records still awaiting a rating.

It does not load catalogue packs, decode photographs, traverse tag relationships or create `Can`
records. This preserves the data rule that one `Can` is one user tracking record and, when Drank,
one consumption log. The Red Bull catalogue overlay is handled by the later brand-collection layer,
not by Home.

## Layout and interaction

- One visible brand receives one intentional full-width cooler bay.
- Several brands use a lazy adaptive grid, retaining preference order across iPhone and macOS.
- A no-visible-brand state explains that data is safe and opens the staged Brands & Fridge editor.
- Fridge magnets open Log, Random and the staged Edit Fridge flow.
- Reselecting the Home tab clears its brand navigation path, matching the other tabs' pop-to-root
  behaviour.

Native interactive Liquid Glass is limited to brand bays. The cooler reflection is a static
gradient, avoiding continuous blur or image work. Reduced Transparency replaces the glass fill with
an opaque themed card, while Reduced Motion removes the presentation toggle animation.

## Accessibility

Every brand bay exposes the textual brand name plus tracked, drank, wishlist and unrated counts.
Colour and monograms are decorative rather than the sole identifier. The header button switches to
an explicit list containing the same brands, summaries and actions. Accessibility Dynamic Type sizes
automatically use that list so text is never forced into the visual bay geometry, and quick actions
reflow vertically rather than shrinking their labels.

Both layouts use ordinary buttons and navigation values, preserving VoiceOver order, switch access
and macOS keyboard focus. The no-visible state and every quick action have descriptive labels and
hints.

## Verification

Issue #40 covers:

- enabled/visible filtering and stored logical order;
- per-brand count isolation and unknown-brand fallback;
- one-brand, list and no-visible state behaviour;
- iPhone 17 Pro Max and compact iPhone layouts;
- adaptive macOS layout and keyboard-accessible controls;
- light/dark themes, Reduced Motion, Reduced Transparency and accessibility Dynamic Type; and
- full macOS tests plus iOS, macOS and visionOS compilation.

Physical iPhone installation is performed only once, after every other issue #40 gate has passed.
