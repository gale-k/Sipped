# Personal rating predictions

Sipped can estimate a rating for an untried Wishlist record, an immutable catalogue drink, or a
missing item in an active Expedition pack. The estimate is labelled **Predicted for you** and never
becomes the drink's Main Rating. Saving an actual rating removes the prediction from prominence.

## Eligibility and inputs

At least 15 finished records with a Main Rating above zero are required. A candidate also needs two
explicit structured features beyond its brand and at least three sufficiently similar neighbours.
The deterministic v1 model may use stable brand, flavour, edition and special-tag identities,
explicit size and temperature, and explicit drink or verified catalogue nutrition bands.

Names, aliases, notes, stories, photos, voice notes, marketing copy and inferred ownership are not
model inputs. Equal names across brands remain separate. Catalogue and Expedition candidates must
resolve through an exact `DrinkKey`; unresolved legacy Expedition ownership is suppressed rather
than guessed.

## Calculation and explanation

`RatingPredictionIndex` builds one immutable, Sendable feature index for the current source
generation. Weighted Jaccard similarity ranks neighbours with stable UUID tie-breaking. Brand is
useful identity evidence but cannot make a neighbour eligible by itself. Calculation is capped at
eight neighbours and five displayed contributors.

The weighted result is bounded from 0.5 to 5 and rounded to the rating control's half-star
precision. The UI includes a conservative range, confidence, the strongest matching feature
reasons, eligible sample count, personal mean baseline, deterministic model identity and exact
contributing-drink links.

Before publication, deterministic leave-one-out validation compares the model's mean absolute
error with the user's personal-mean baseline. A model with too few validation cases or worse error
is suppressed with neutral language. Sparse candidates and weak overlap similarly show why an
estimate is unavailable.

## Privacy, lifecycle and performance

Prediction snapshots contain only the listed scalar values and stable IDs. They are calculated on
device, are never persisted, backed up, synced, sent to analytics or requested from a network or
account service. SwiftUI tasks are keyed by candidate and source history, so navigation, edits,
scope changes and record changes cancel obsolete work before it can publish.

Catalogue details calculate lazily when opened. Expedition cards expose an explicit **Predict
rating** action only for active, exact catalogue-backed items, avoiding work across every card.
Unit tests cover thresholds, identity, deterministic ordering, bounds, rounding, explanations,
cancellation and 1,000/5,000-record performance. Simulator regression testing covers the complete
unit suite and relevant UI accessibility journeys.

Related contracts: [Taste DNA](TASTE_DNA.md), [Expedition Packs](EXPEDITION_PACK_FORMAT.md), and
the Collection and Stats descriptions in the project [README](../README.md).
