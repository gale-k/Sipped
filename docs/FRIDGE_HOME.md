# Fridge Home

The first Sipped tab is **Fridge**. It presents the user's enabled, fridge-visible brands using the
selected **Legacy**, **Stylised Brands**, or **Mini Fridge** style and opens a brand-scoped
collection when a bay or shelf is selected. The permanent root tabs are Fridge, Stats and Settings;
Log and Random open from labelled Fridge actions. See [Display Fridges](DISPLAY_FRIDGE.md) for the
cabinet, stocking, colour, accessibility and performance contracts of both modern styles.

## Source of truth

Fridge reads brand choices from `BrandPreferencesDocument` and orders visible brands using the
logical shelf/slot values in `FridgeLayoutDocument`. A brand is shown only when both `isEnabled`
and `isVisibleInFridge` are true. Hiding or disabling a brand never deletes its drinks, tags,
expeditions or associations.

Saved coordinates describe logical order rather than pixels. Compact accessibility layouts may
render one column, ordinary iPhone widths two columns and wider macOS windows more columns without
rewriting the document. Missing or colliding positions resolve deterministically from durable brand
order; the editor rewrites only visible placements into a collision-free two-column logical grid
when the user chooses Done. See [Fridge Editing](FRIDGE_EDITING.md).

Each navigation value is a stable `BrandID`. Display names, monograms and accessible accent colours
come from the persisted brand preference. The private legacy registry is consulted only while
restoring or migrating old identifiers; an unknown identifier is never assigned a real-world name.

Every brand opens the same data-driven Collection screen, preserving add, search, filter,
expedition, mass-edit and full-detail behaviour whenever the available data supports it. Fridge and each
collection share one native navigation stack, preserving platform back, swipe and keyboard
semantics. Opening a brand never creates placeholder records.

## Lightweight summaries

`FridgeHomeSnapshot` receives small scalar snapshots containing only brand identity, status and
rating. It calculates:

- tracked record count;
- consumed record count;
- wishlist record count; and
- consumed records still awaiting a rating.

It does not decode photographs, traverse tag relationships, load a product catalogue or create
`Can` records. This preserves the data rule that one `Can` is one user tracking record and, when
Drank, one consumption log.

## Layout and interaction

- One visible brand receives one intentional full-width cooler bay.
- Several brands use a lazy adaptive grid, retaining saved logical placement order across iPhone
  and macOS.
- Brand & Fridge settings can retain the original shared cooler, render every brand as its own glass-front
  cabinet, or put every visible brand on a labelled shelf inside one shared display cabinet.
- Empty and partially stocked **Stylised Brands** cabinets keep all three shelves visible.
  **Mini Fridge** keeps every brand shelf visible and fills it from that brand's drank count.
- A no-visible-brand state explains that data is safe and directs configuration to Brand & Fridge
  in Settings without exposing another management entry point.
- Log, Barcode, Timeline and Random use compact caption-sized buttons in four equal flexible
  columns, filling the available width. XX Large and XXX Large text use two equal columns;
  accessibility sizes use a full-width vertical stack. All retain at least 44-point tap targets. Layout
  editing lives only in Brand & Fridge settings.
- Switching tabs preserves each navigation path. Identical framework selection callbacks are
  ignored so initial tab mounting never resets a stack in the same rendered frame.

Native interactive Liquid Glass is limited to Legacy Fridge brand bays. All fridge reflections are
static gradients, avoiding continuous blur or image work. **Stylised Brands** creates at most twelve
decorative cans per brand; **Mini Fridge** creates at most five per brand. Reduced Transparency
replaces glass treatments with opaque themed surfaces.

## Accessibility

Every brand bay exposes the textual brand name plus tracked, drank, wishlist and unrated counts.
Colour and monograms are decorative rather than the sole identifier. Brand & Fridge settings can
select an explicit list containing the same brands, summaries and actions. Accessibility Dynamic
Type sizes automatically use that list so text is never forced into the visual bay geometry, and
quick actions reflow vertically rather than shrinking their labels.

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
