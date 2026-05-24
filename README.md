# Sipped

A personal Monster Energy drink tracker for iOS, iPadOS, and macOS. Log your collection, rate every can, and dig into the stats.

## Features

### Collection
- Track cans across three statuses: **Drank**, **Bought**, and **Wishlist**
- Search, filter, and sort by status, edition, flavour, and more
- Bulk select and mass-edit multiple cans at once

### Logging
Per-can fields include:
- Overall star rating + four vibe ratings: **Taste**, **Can Design**, **Chaos Level**, **Emotional Attachment**
- Buy-again decision (Yes / No / Unsure)
- Photo, notes, can size, custom price, sugar content, drink temperature
- Date added, bought, and drank
- Edition and flavour tags, shelf location, context tags

### Stats
- Summary cards: counts by status, unique tags, total caffeine/taurine/sugar
- Rating histograms, flavour breakdowns, and rating-per-flavour charts
- Drinking calendar, timeline, and monthly reports
- Edition completion tracking
- Head-to-head drink comparison
- **Silly Stats** page with vibe rating charts, scatter plots, and silly awards

### Achievements
Unlockable badges based on collection milestones — counts, ratings, nutritional totals, and more.

### Import / Export
- Export full collection as a ZIP backup (images included)
- Import from ZIP with duplicate detection — skip or replace existing cans
- Import summary shows added / replaced / skipped counts

### Other
- Random drink picker
- Similar drink recommendations based on shared tags
- Shareable drink summary cards
- Customisable edition nutrition values and completion totals
- Dark theme with green Monster-inspired accent colour

## Tech Stack

- **SwiftUI** + **SwiftData** for UI and persistence
- **Swift Charts** for all data visualisations
- Targets **iOS 17+** and **macOS 14+**
