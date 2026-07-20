# Issue #126 remaining UI test work

The iPhone 17 Pro Max, iOS 26.5 UI run completed 10 tests: seven passed and three failed. These failures remain open and must be corrected and rerun before the UI suite can be reported as passing.

- `testRedBullOnceAndFridgeOrdering`: enabling Red Bull changed the switch to `1`, but the expected `Add Red Bull` navigation surface did not appear.
- `testI.*Brand`: the custom brand was created, but the test did not resolve its button after returning to the Fridge because the accessibility label contains more than the brand name.
- `test.*Layout`: the test expected landscape geometry, while Sipped supports portrait orientation on iPhone.

The overall status of this work is therefore 391/391 unit tests passing and 7/10 UI tests passing. This note intentionally records the shortfall rather than treating these three journeys as complete.
