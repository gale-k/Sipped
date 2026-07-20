# Issue #126 iPhone QA Remediation

This matrix records the corrective work for the 16 findings in the 19 July 2026 iPhone 17 Pro Max audit. It distinguishes implemented changes from verification evidence; it does not redefine the original finding severity or close issue #126.

## Baseline and constraints

- Branch: `issue-126-user-created-brand-followup`
- Starting commit: `14962ce16c42ab053bfb89be4ff41e4e947fa713`
- Primary simulator: iPhone 17 Pro Max, iOS 26.5
- Xcode: 26.5 (17F42)
- Backup fixture: a copy of the supplied v13 complete backup under `/private/tmp`; the source archive is never modified or committed.
- Compatibility: backup schema v13, stable brand IDs, conflict behaviour, and the persistence model remain unchanged.

## Remediation matrix

| Finding | Result | Corrective direction | Regression evidence |
| --- | --- | --- | --- |
| QA-001 | Implemented | Added contrast-safe semantic text roles for accents, statuses, ratings, tags, and supporting copy while retaining decorative palette colours for fills, borders, and charts. Applied the readable roles across the audited screens. | `BaseThemeTests` checks every readable text role against background, card, and elevated-card surfaces for all themes in light and dark mode. |
| QA-002 | Implemented | Replaced audited fixed text heights, restrictive line limits, scaling, and horizontal-only rows with intrinsic sizing, Dynamic Type styles, `ViewThatFits`, and accessibility-size vertical layouts. | Accessibility XXXL UI journey plus the simulator accessibility-audit pass. |
| QA-003 | Implemented | Restore analysis now resolves saved custom-brand names from archived preferences first and current preferences second. Export selection resolves through current saved preferences. Stable IDs remain the only matching identity. | `BackupV13Tests` covers archived-name precedence; restore preview, conflict, and export-picker paths use the shared resolution. |
| QA-004 | Implemented | Restore completion is queued before preview dismissal and presented from the sheet's `onDismiss`, eliminating competing sheet and alert presentations. | UI journey asserts one `Restore complete` alert only after `Restore Preview` is gone. |
| QA-005 | Implemented | Applied a bottom initial scroll anchor only for an empty collection at accessibility text sizes while retaining the floating-tab safe-area inset. | Accessibility XXXL UI journey asserts the empty-state primary action exists and is hittable without scrolling. |
| QA-006 | Implemented | Stats tag filters now choose an intrinsic-width horizontal row or full-width vertical stack before labels hyphenate. | Stable filter accessibility identifiers plus the default-size and Accessibility XXXL Stats passes. |
| QA-007 | Implemented | Collection Growth uses explicit plot-edge padding and non-truncating abbreviated axis labels. | Populated Stats visual check at default and accessibility text sizes. |
| QA-008 | Implemented | Shortened the navigation title to `Expeditions` and moved the full brand context into a wrapping screen heading. | Populated expedition visual check at default and accessibility text sizes. |
| QA-009 | Implemented | Delete Can and custom-brand deletion now use alerts with explicit destructive and Cancel actions. | UI journey proves custom-brand Cancel leaves the brand intact; drink cancellation remains in the destructive smoke checklist. |
| QA-010 | Implemented | Structured decode failures now retain a safe archive member, coding path, and one-based record number without displaying decoder internals or archive-controlled paths. | `BackupRestoreValidationTests` covers a malformed v13 ZIP record and exact safe diagnostics. |
| QA-011 | Implemented | Fridge cards show the complete custom-brand name with intrinsic vertical wrapping and preserve the full accessibility label/value. | Snapshot test and Accessibility XXXL UI journey cover a long saved brand name. |
| QA-012 | Implemented | Silly Stats now exposes a human-readable accessibility label and hint. Neighbouring icon-only actions retain explicit labels. | Accessibility audit of the Stats toolbar. |
| QA-013 | Implemented | Added stable `fridge.brand.<stable-id>` controls, deterministic user-created fixtures, a create-brand/no-default-content journey, and a portrait-only iPhone orientation assertion. | Complete serial `SippedUITests` run. |
| QA-014 | Implemented | Export success has a stable scroll target, tab-safe bottom inset, and automatic reveal after creation. | All three ZIP scopes in the backup/export simulator smoke pass. |
| QA-015 | Implemented | Replaced the unsupported symbol with the tested `calendar.badge.clock` symbol. | `BaseThemeTests` verifies the shared symbol resolves; unified-log check verifies no missing-symbol fault. |
| QA-016 | Implemented | A main-actor root transition coordinator serialises requests, changes tabs first, waits for explicit destination mount acknowledgement, and publishes scope/path once. Identical router assignments remain no-ops. | `AppNavigationTests` covers exact mount acknowledgement and no-op publication; unified-log and rapid-navigation checks cover the runtime warning. |

## Verification record

The final acceptance run records results here rather than treating an implemented source change as proof by itself.

| Gate | Result |
| --- | --- |
| Source parse and whitespace validation | **Pass:** `git diff --check` returned no errors on 20 July 2026. |
| Clean iPhone 17 Pro Max simulator build | **Pass:** the iOS 26.5 simulator app and UI-test targets built successfully as part of the final serial suite. |
| Complete unit-test suite | **Pass:** 386 tests, 0 failures. Result: `/private/tmp/SippedIssue126FinalMacTests3/Logs/Test/Test-Sipped-2026.07.20_16-08-10-+0100.xcresult`. |
| Complete serial iOS UI-test suite | **Pass:** 11 tests, 0 failures in one uninterrupted iPhone 17 Pro Max session. Result: `/private/tmp/SippedIssue126FinalUITests7/Logs/Test/Test-SippedUITests-2026.07.20_16-09-27-+0100.xcresult`. |
| Fresh-install smoke checklist | **Pass:** no built-in choices appeared; creating `Red Bull` produced an ordinary UUID brand with no drink or expedition content. |
| Populated v13 restore smoke checklist | **Pass:** schema-v13 identity/name precedence and round trips passed in the complete unit suite; restore preview, conflict feedback, and one-time completion passed in the serial UI suite. |
| Light, dark, Accessibility XXXL, Increased Contrast, Reduce Transparency | **Pass:** all five deterministic configurations completed in the populated custom-brand UI audit. Screenshots are retained in the final UI result bundle. |
| Apple accessibility audits | **Pass:** XCTest audited contrast, Dynamic Type, text clipping, and hit regions for the Issue #126 fridge/scope/action targets in all five configurations with no target findings. |
| Unified-log fault check | **Pass:** the complete 16:10:02–16:40:10 serial-suite window contained zero `NavigationRequestObserver tried to update multiple times per frame` faults. |
| Connected-iPhone install and launch after each logical batch | **Pass:** the signed Debug build succeeded, installed as `Kai.Sipped`, and launched successfully on the unlocked connected iPhone at 16:50 on 20 July 2026. |

## Review notes

- QA-009 and QA-010 remain UX findings rather than data-corruption claims.
- QA-013 is test maintenance, not a product defect.
- QA-016 had no proven visible impact in the original audit; remediation targets the confirmed warning and preserves the newest valid route.
- This work adds a launch-time preference/layout retirement only; SwiftData and backup schema v13 remain unchanged. Permanent product data stays empty, while deterministic synthetic records exist only inside isolated Debug UI-test stores.
