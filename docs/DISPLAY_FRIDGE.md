# Display Fridges

Sipped provides two optional Fridge Home presentations inspired by compact glass-front drinks
cabinets. **Settings > Brand & Fridge > Fridge Style** contains four mutually exclusive choices:

- **List** replaces the visual fridge with the same brand actions and summaries in semantic rows.
- **Legacy** keeps the original Sipped cooler and remains the default for existing and new installs.
- **Stylised Brands** gives every visible brand its own complete display cabinet.
- **Mini Fridge** puts every visible brand inside one shared display cabinet.

## Rendering contract

Each visible brand remains one ordinary button with the stable `fridge.brand.<brand-id>`
accessibility identifier. The display styles change only that button's presentation.

### Stylised Brands

- A complete outer cabinet frame, lit header, glass door, reflection and handle stay visible.
- Three wire-style shelves hold six upright decorative cans each.
- Empty brands retain all shelves and show an intentional **Ready to stock** treatment.
- Partially filled brands show cans followed by explicit empty shelf spaces.
- Collections above eighteen records show a full cabinet and an overflow count while the footer
  continues to report the exact tracked, drank, wishlist and unrated totals.

The Stylised Brands stock plan reflects tracked records in descending recent-activity order. Each
record uses the later of `dateAdded` and `dateDrank`, so drinking an older can moves it ahead of
records that were added more recently but have had no newer activity. The newest activity occupies
the leftmost position on the top shelf, followed row-by-row by older records. Drank, bought and
wishlist records retain their own decorative states without being regrouped by status. Hiding
Wishlist presentation removes those cans while preserving the relative activity order of every
remaining record. A favourite displays a filled heart in place of its normal status badge without
changing that status.

### Mini Fridge

One outer frame, marquee, glass door, reflection and handle surround all visible brands. Each brand
has one labelled, selectable wire shelf inside the shared cabinet. Its decorative stock uses that
brand's newest drank records while its exact capacity and overflow remain driven by the drank count:

- Zero drinks keeps six intentional empty can positions.
- One through six drinks show the same number of upright cans.
- More than six drinks fill the shelf and show the exact remaining overflow count.

The six newest visible drank records retain favourite hearts in Mini Fridge; older drinks remain
represented by the exact overflow count.

The cabinet footer reports the exact number of visible brands and total drank records. Keeping one
row for a zero-drink brand ensures that **Mini Fridge** really includes every fridge-visible brand.

The decorative cans are not new collection records or nested buttons. Selecting anywhere in a
Stylised Brands cabinet, or on a Mini Fridge shelf, follows the existing brand route. The normal
Collection screen continues to open individual tracked cans and all established can-detail
interactions.

## Colour and can shape

A valid explicit brand colour is used for the cabinet gasket, lighting and cans in Stylised Brands,
and for that brand's shelf and cans in Mini Fridge. When the brand has no valid configured colour,
its stock uses the active semantic theme accent. This provides the global fridge colour by default
and respects a saved per-brand theme when Theme Behaviour is set to **Per Brand**. Unknown colour
or theme values are retained by persistence and render through the safe theme fallback.

Every selected design uses the same 24:46 Red Bull can proportion. Historic **Default fridge
appearance** values remain in saved brand data for downgrade compatibility but no longer alter the
current can geometry.

## Adaptation, accessibility and performance

Stylised Brands cabinets use a lazy adaptive grid. iPhone keeps a readable cabinet width, while
iPad and resizable Mac windows add columns without rewriting the user's logical fridge order. Mini
Fridge uses one vertically adapting shared cabinet and retains the same saved brand order.
Accessibility Dynamic Type continues to use the existing semantic brand list, so long names and
status counts are never forced into decorative cabinet geometry.

Reduce Transparency removes reflections and uses the existing opaque semantic fridge surfaces. The
cabinets have no continuous animation, blur or image decoding. `FridgeHomeSnapshot` copies only
scalar brand, status, favourite, rating, added-date and optional drank-date values. It precomputes
the bounded Mini Fridge drank subset so shelf rows never rescan a large history, while
`FridgeDisplayStockPlan` caps Stylised Brands at eighteen cans per brand and
`FridgeAllBrandsStockPlan` caps Mini Fridge at six cans per brand regardless of collection size.
The existing 1,000-record aggregation gate therefore remains unchanged.

## Persistence and backup

`fridgeHomeStyle` stores the stable raw values `legacy`, `display`, and `all-brands` in app
preferences. The pre-existing `display` value now appears as Stylised Brands, while `all-brands`
appears as Mini Fridge, so the label changes do not alter a saved choice. Unknown values render as
Legacy without being rewritten. Complete-app and preferences-only v13 backups include
`fridgeHomeStyleRaw`; older archives decode to Legacy.
**Reset Fridge Style** in Brand & Fridge restores Legacy without changing collection data.
Appearance no longer exposes or resets this preference.

The unified picker still maps List to the existing `fridgeHomePresentation` key and its `fridge`
and `list` raw values. Choosing List leaves the last `fridgeHomeStyle` value intact; choosing any
visual alternative returns the presentation to `fridge` and stores that selected style. The four
options are therefore exclusive in the UI without migrating either persistence contract. Layout
customisation resolves those same values so its title, position terminology and movement geometry
always match the effective presentation.
