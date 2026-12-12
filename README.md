# Sipped

**A native Apple application for energy drink collection management, caffeine tracking, and personal taste analytics.**

Sipped brings a personal drink collection, consumption history, and rating analysis into one place. It is an independently developed project exploring reliable local-first application design, safe data migration and recovery, and native Apple platform integrations.

![Sipped: collection browser, taste analytics, and restore preview](assets/showcase.png)

*Simulator captures using fictional sample data. Live cloud transfers, camera scanning, and HealthKit writes were not exercised during the screenshot capture.*

## What it does

- Organise drinks across user-created brands, with photos, ratings, tags, packaging variants, and saved Smart Shelves.
- Review consumption history, caffeine totals, rating trends, and personalised taste insights.
- Scan barcodes and review product information from Open Food Facts before saving it.
- Optionally record caffeine in Apple Health on iPhone, and access logging shortcuts and Home Screen widgets.
- Synchronise eligible installations through private iCloud storage and create independent backups.

## Engineering highlights

| Area | Implementation |
| --- | --- |
| Persistence | SwiftData with versioned schemas, stable record identities, and non-destructive migration checkpoints. |
| Synchronisation | Private CloudKit-backed storage on eligible platforms; reconciliation of non-overlapping edits and explicit review of competing changes. |
| Recovery | Versioned ZIP archives, restore previews, scope-aware imports, and a verified recovery copy before destructive replacement. |
| Networking | Open Food Facts integration with request coalescing, caching, cancellation, and rate-limit handling. |
| Analytics | Swift Charts, evidence-aware taste analysis, and on-device rating estimates that can withhold predictions when there is insufficient history. |
| Native integration | HealthKit, WidgetKit, and App Intents, with platform-specific availability and permission checks. |
| Quality | Unit and UI tests, accessibility checks, and a performance regression harness. |

## Technology

Swift · SwiftUI · SwiftData · CloudKit · HealthKit · Swift Charts · WidgetKit · App Intents · VisionKit · XCTest

## Project structure

| Location | Purpose |
| --- | --- |
| [`Sipped/`](Sipped/) | Application UI, models, persistence, and native integrations |
| [`SippedTests/`](SippedTests/) | Unit tests and engineering regression checks |
| [`SippedUITests/`](SippedUITests/) | UI workflows, accessibility, and performance tests |
| [`SippedWidgets/`](SippedWidgets/) | Widget extension |
| [`SippedWidgetShared/`](SippedWidgetShared/) | Shared widget data and routing contracts |
| [`docs/`](docs/) | Detailed design, migration, verification, and feature documentation |

## Getting started

1. Open `Sipped.xcodeproj` in Xcode with the SDK for your intended platform installed.
2. Select a compatible simulator or device. Review Signing & Capabilities before building for physical hardware or using account-dependent features.
3. Build and run the app using a local or isolated test configuration when exploring the source.

The repository configures iOS/iPadOS, macOS, and visionOS targets. Availability of individual features varies by platform. See the detailed reference for signing, cloud configuration, migration safety, and supported platform versions. Do not use personal collection data when exercising destructive recovery or migration workflows.

## Documentation and testing

- [Full feature and engineering reference](FEATURE_REFERENCE.md) — existing detailed README, retained as a separate root-level file.
- [Technical documentation](docs/) — design contracts, verification scope, and release gates.
- [Unit tests](SippedTests/) and [UI tests](SippedUITests/).

## Development status

Sipped is an ongoing independent project. The repository contains implementation and verification records, including outstanding release and device-validation gates. A simulator demonstration is not evidence of App Store distribution or production cloud reliability.

## Licence

[MIT](LICENSE)
