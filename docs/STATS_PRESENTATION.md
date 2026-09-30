# Stats presentation

Stats leads with status and taxonomy controls so the scope is visible before any results.
The active collection's all-time total, status counts and filter description follow the controls.
Selected taxonomy names use full-width wrapping rows; accessibility text replaces the status
segments with a menu. Reset clears status and taxonomy filters while retaining the selected brand
and date range.

## Groups and navigation

- **Your taste:** top edition/flavour highlights, Taste DNA, Rating Calibration and Taste Evolution.
  The three insight rows open their existing destinations directly, without an extra collapse header.
- **Activity:** Sip Happens Calendar, Context Insights and Collection Growth.
- **Collection:** nutrition/spend and tag totals, status breakdown, applicable edition completion,
  and cans per flavour.
- **Ratings & comparisons:** flavour ratings, rating distribution and Head-to-Head.

Cards retain their existing applicability rules. Achievements, Silly Stats and the individual-brand
flavour cloud remain in the navigation bar. Chart selections, calendar drink routes and comparison
pickers use the same state and destinations as before.

The **Stats Layout** page in Settings lets each person drag the three-line handles to reorder these
four groups, hide any group, and restore the default order. Each compact row keeps its visibility
toggle beside the handle, with Move up/Move down actions available to VoiceOver. The all-time
summary, filters, scoped overview, empty/recovery states and bounded-range explanation stay fixed
so the page always retains its context and controls.
The layout is stored on the current device and repaired safely if a later app version adds a group.

Combined brand scopes also offer **Scoped Overview** and a separate, initially collapsed **Brand
comparison**. Expanding the comparison shows every included brand, including zero-record brands.

## Date range meaning

The existing range selector applies to logged consumption and the consumption-derived brand
insights (ratings, streaks, common size and missing-data coverage). **Tracked and favourite counts
are all-time totals within the active status/tag filters**, including when a bounded range is chosen.
The screen labels this distinction; metric definitions have not changed.

A bounded range replaces the lifetime summary/charts with Scoped Overview and its explanation.
Selecting All Time restores the lifetime groups. Individual-brand Stats remains all-time; the
calendar year and Taste Evolution destination retain their independent controls.

## Layout and analytical lifetime

The page continues to use `SippedPrimaryContentLayout`, floating-tab-bar clearance, stable section
identities, `StatsStableLazyCardStack` and `DeferredStatsCard`. Group headings are independent lazy
rows. They do not enclose charts in eager stacks or create new analytical tasks. Root-owned snapshots,
request identities and result caches are unchanged.

The local UI suite includes deterministic screenshot checkpoints, bounded-range/filter recovery,
large-text navigation, calendar/chart drill-down, comparison-state retention and deferred deep-card
construction. Use the iPhone 17 Pro Max simulator and isolated DerivedData under `/private/tmp`;
screenshots must be opened and inspected as well as captured.
