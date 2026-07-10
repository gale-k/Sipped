# Sipped

A personal Monster Energy drink tracker for iOS, iPadOS, and macOS. Log your collection, rate every can, and dig into the stats.

## Features

### Collection
- Track cans across three statuses: **Drank**, **Bought**, and **Wishlist**
- Search, filter, and sort by status, buy-again decision, edition, flavour, rating, date, and favourites
- Bulk select and mass-edit multiple cans at once

### Logging
Per-can fields include:
- Overall star rating + four vibe ratings: **Taste**, **Can Design**, **Chaos Level**, **Emotional Attachment**
- Buy-again decision (Yes / No / Unsure)
- Photo, notes, standard or custom can size, custom price, caffeine, taurine, sugar, and drink temperature
- Date added, bought, and drank
- Edition, flavour, and special tags; optional occasion and mood context

### Stats
- Summary cards: counts by status, unique tags, total caffeine/taurine/sugar
- Rating histograms, flavour breakdowns, and rating-per-flavour charts
- Drinking calendar, growth timeline, monthly reports, and a Year in Review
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
- Multiple Monster-inspired themes, appearance modes, image tinting, and grid or shelf collection layouts

## Tech Stack

- **SwiftUI** + **SwiftData** for UI and persistence
- **Swift Charts** for all data visualisations
- Deployment targets: **iOS/iPadOS 26.5+**, **macOS 26.4+**, and **visionOS 26.5+**
