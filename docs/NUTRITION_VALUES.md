# Nutrition numeric contract

Drink overrides and tag nutrition defaults use optional whole numbers per drink. These storage
bounds are deliberately generous to retain unusual valid records; they are not consumption advice.

| Value | Unit | Inclusive range |
| --- | --- | --- |
| Caffeine | milligrams | 0–10,000 |
| Taurine | milligrams | 0–100,000 |
| Sugar | grams | 0–1,000 |

`NutritionMetric` defines the shared contract for the drink form, Edition settings, and backup
restore. Blank form values and omitted or `null` backup fields remain absent. Explicit zero remains
zero. Manual entry accepts an optional matching `mg` or `g` suffix, rejects fractions and invalid
text, and blocks Save for out-of-range values. Edition controls use the same limits.

[Reviewed barcode nutrition](BARCODE_NUTRITION.md) converts only explicit supported units/bases
for a confirmed single-can volume. Fractional provider totals retain a visible original value and
require explicit acceptance of nearest-whole-number rounding (halves up). Blank and zero keep this
same contract; provider absence never turns an inherited Edition value into a verified zero.

## Restore and existing data

Every supported v13–v18 ZIP is checked during analysis. Out-of-range drink overrides or tag defaults,
including detached tags, reject the entire archive. Restore-plan preflight repeats these checks
before Settings publishes imported preferences. Synchronous restore and the background commit also
validate the actual staged nutrition writes before updating, deleting, or saving destination data.
Valid older archives retain their existing version and merge/replacement rules.

Existing unsafe persisted values are preserved until explicitly edited or reset. Reading Stats or
Settings does not repair or overwrite them. An explicit valid drink value still wins over an unsafe
Edition default. An unsafe resolved value does not fall through to a different default.

## Totals and achievements

Consumed nutrition totals include only Drank records. Existing resolution, brand scope, filters,
and default/missing semantics remain unchanged. Missing values contribute no known measurement;
an empty known total remains zero. Brand summaries retain sample counts for provided values.

Each nutrient total is optional. It becomes unavailable if any included resolved value is outside
that nutrient's range, or checked addition reports integer overflow. No wrapping, saturation,
partial sum, or substitute zero is presented. A combined brand total also becomes unavailable when
one of its subtotals is unavailable or their sum overflows.

Stats displays **Unavailable** for affected measurements. Counts, prices, ratings, navigation, and
other valid nutrients remain usable. Nutrition achievements with an unavailable total have no
computed unlock date or progress; unrelated achievements still work. Threshold-date arithmetic is
checked independently. Stored achievement notification history is not rewritten.

Edition Settings warns about unsafe saved values and bounds the control's displayed value to keep
Stepper arithmetic safe. The saved default changes only when the person adjusts or resets it.

## Coverage

`NutritionSafetyTests` exercises zero, missing/default values, upper bounds, invalid extremes,
aggregate overflow, persisted unsafe data through the production Stats/brand/achievement consumers,
target collection and preference preservation on failed analysis/restore, and production ZIP
round trips for every supported backup version. The form UI journey verifies that invalid caffeine,
taurine, and sugar block Save and that correcting them permits persistence.
