# Reviewed barcode nutrition

Implemented for [#301](https://github.com/gale-k/sipped/issues/301). Online nutrition is a suggestion,
not an automatic edit. It passes through a detached mapper and explicit review before becoming
ordinary per-can overrides in the drink editor. No new persistent nutrition or provenance fields
are introduced here. [Barcode persistence](BARCODE_PERSISTENCE.md) verifies the existing storage,
sync-copy and ZIP paths without adding a schema migration.

## Review a suggestion

For a lookup while editing, use **Scan or enter a barcode** in the bottom **Barcode** card,
below **Advanced Metadata**. Accepted provider/default summaries and size warnings appear near
the top in **Barcode suggestions**.

1. After an explicit online lookup, choose **Review suggested drink**.
2. Confirm the size printed on **one can**, enter whole millilitres, and enable **Use this size**.
   The product quantity and package text are context only. A `6 × 250 ml` product with a total
   quantity of 1,500 ml never automatically becomes a 1,500 ml can.
3. Choose a **Nutrition source** that matches your label, including its preparation and basis.
   Even one source requires selection. Multiple sets remain separate; missing nutrients are not
   filled from another source. Only explicitly `as_sold` sets are supported for this first version.
4. Read each per-can preview. All nutrition choices start unchecked, including explicit zero.
   Enable only the values you want. Existing editor entries are shown and kept unless selected
   for replacement. Fractional totals have a separate, explicit rounded-value toggle.
5. Prepare the draft or apply the choices. The normal editor shows accepted provider information,
   your Edition/default amounts and unknown personal values separately. Inspect and edit them,
   then use ordinary **Save**. Cancelling either review or editor saves no drink or nutrition edit.

Changing the source, size text or **Use this size** clears nutrition approvals and recalculates
the preview. A previous checkbox cannot approve a different total. In the editor, changing size
keeps accepted amounts intact but blocks Save for any untouched provider totals. Scan again to
review a new calculation, edit each affected value manually, or check the label and choose
**Keep these checked per-can values**. Confirmation makes those amounts personal overrides.

## Conversion and rounding rules

The mapper reads Open Food Facts v3.6 `nutrition.input_sets`; it does not use `aggregated_set`,
computed values, package totals, textual size guesses or inferred density. The contributor's
numeric nutrient value is interpreted with its explicit unit.

| Input | Calculation or result |
| --- | --- |
| 32 mg caffeine per 100 ml, confirmed 250 ml can | `32 × 250 / 100 = 80 mg` |
| 0.032 g caffeine per 100 ml, confirmed 250 ml can | `0.032 × 1,000 × 250 / 100 = 80 mg` |
| 80 mg per 250 ml serving, confirmed 500 ml can | `80 × 500 / 250 = 160 mg` |
| Serving explicitly 0.25 l, 25 cl or 2.5 dl | Each is 250 ml; a serving is never assumed to be one can |
| 400 mg sugars per 100 ml, confirmed 250 ml can | `400 / 1,000 × 250 / 100 = 1 g` |
| 10.5 g sugars per 100 ml, confirmed 250 ml can | Preview `26.25 g`; explicitly accept `26 g` |
| 10.6 g sugars per 100 ml, confirmed 250 ml can | Preview `26.5 g`; explicitly accept `27 g` |
| Explicit provider 0 with valid basis/unit/size | Preview and accepted override are zero |
| Missing taurine | Provider information unavailable; no zero is invented |
| Per 100 g, mass-based serving or unspecified serving | Unavailable; enter checked per-can nutrition manually |

Storage remains optional whole numbers: caffeine `0...10,000 mg`, taurine `0...100,000 mg`, sugar
`0...1,000 g`. These are data bounds, not consumption advice. Positive fractional totals round to
the nearest whole number, with exact halves rounding up. The original total and proposed rounded
amount are both visible before acceptance, including positive fractions that propose zero.
Conversion checks finite provider inputs, uses checked decimal arithmetic (so binary floating-point
error cannot change an exact half's rounding), and then performs bounded integer conversion with
the existing `NutritionMetric` policy. Invalid, negative, non-finite, overflowing, underflowing or
out-of-range results cannot be accepted. A total just above a bound is rejected even if rounding
down would fit. An inequality or approximation modifier cannot become an exact per-can total.

Missing source/preparation/unit/size, unsupported units/basis and contradictory quantity metadata
produce actionable unavailable explanations. Redundant metadata on `100ml` sets may be absent;
when supplied it must describe exactly 100 ml. Invalid supplied quantities remain distinguishable
from absent metadata through decoding, even though unsafe raw numbers are omitted from display.

## Defaults, edits and persistence

For ordinary user-managed cans, a blank field retains existing Edition/default resolution.
Missing provider nutrition never becomes a provider verified zero. The review/editor labels these
default values separately from accepted provider totals. An invalid inherited default remains
unavailable under the established policy. Catalogue forms retain their existing exact-fact rules.

Accepted values become ordinary explicit overrides, so zero wins over an Edition default. Future
provider replies cannot assign editor fields or replace saved overrides automatically. Personal
notes, photos, ratings, dates, tags, packaging, old barcodes and other unselected fields retain the
reviewed-draft workflow's existing behaviour. Source attribution and calculation context last only
for the current presentation; reopening a saved drink treats the amount as an ordinary personal
override. Persistent provenance and a separate unknown-despite-default state are outside #301.
Stats and backup restore continue using the shared whole-number policy without schema changes.

## Provider contract

Primary sources checked during implementation:

- [Nutrition input sets](https://github.com/openfoodfacts/openfoodfacts-server/blob/main/docs/api/ref/schemas/product_nutrition_v3.yaml)
- [Preparation and basis](https://github.com/openfoodfacts/openfoodfacts-server/blob/main/docs/api/ref/schemas/product_nutrition_properties.yaml)
- [Nutrient units and modifiers](https://github.com/openfoodfacts/openfoodfacts-server/blob/main/docs/api/ref/schemas/nutrient_values_v3_base.yaml)
- [Input-value assignment and aggregation](https://github.com/openfoodfacts/openfoodfacts-server/blob/main/lib/ProductOpener/Nutrition.pm)

## Local verification

`BarcodeNutritionTests` exercises conversions, explicit source selection, missing values, zero,
multipacks, serving ambiguity, rounding, bounds, extreme arithmetic, size revalidation and
saved current-schema records through production Stats. `OpenFoodFactsLookupTests` covers invalid
quantity decoding. `BarcodeNutritionUITests` exercises review, source/size approval reset, default
labels, explicit zero, large text, contextual manual overrides and size confirmation before Save.
Existing nutrition safety/restore, Stats, barcode draft and manual form tests protect shared paths.
See [local verification](BARCODE_NUTRITION_VERIFICATION.md) for exact commands, results and separate
physical build/install/launch evidence.
