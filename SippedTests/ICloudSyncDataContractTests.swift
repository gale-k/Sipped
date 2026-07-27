import Foundation
import XCTest

@testable import Sipped

@MainActor
final class ICloudSyncDataContractTests: XCTestCase {
  // The contract is source documentation rather than an app resource. Resolve it from the checkout
  // so Xcode and command-line tests verify the exact file future implementation issues will read.
  private var contract: String {
    get throws {
      let repositoryRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
      let contractURL = repositoryRoot
        .appendingPathComponent("docs", isDirectory: true)
        .appendingPathComponent("ICLOUD_SYNC_DATA_CONTRACT.md")
      return try String(contentsOf: contractURL, encoding: .utf8)
    }
  }

  func testContractCoversEveryLivePersistenceIdentifier() throws {
    let text = try contract

    // Referencing production constants makes renamed keys fail this test until their sync
    // classification is deliberately updated in the normative document.
    let liveStorageIdentifiers = [
      BrandPreferencesFileStore.filename,
      BrandPreferencesFileStore.portableFilename,
      BrandPreferencesFileStore.deviceLocalFilename,
      FridgeLayoutFileStore.filename,
      "tracking-activity-v1.json",
      Can.defaultEstimatedPriceKey,
      Can.defaultSizeKey,
      BrandDefaultsStore.storageKey,
      SippedAppTheme.storageKey,
      SippedThemeMode.storageKey,
      SippedAppearanceMode.storageKey,
      SippedBackgroundMotionPreference.storageKey,
      SippedImageTintPreference.enabledStorageKey,
      SippedImageTintPreference.intensityStorageKey,
      SippedShareCardStyle.themeStorageKey,
      SippedShareCardAppearanceMode.storageKey,
      FridgeHomePresentation.storageKey,
      FridgeHomeStyle.storageKey,
      DrinkDetailHeaderLayout.storageKey,
      CollectionShelfPreference.storageKey,
      CollectionShelfFavouriteColour.storageKey,
      FlavourTagCloudPreference.storageKey,
      FlavourTagCloudDisplayStyle.storageKey,
      WishlistFeaturePreference.storageKey,
      ExpeditionHomeBasePreference.storageKey,
      DailyAppearanceController.enabledStorageKey,
      DailyAppearanceController.stateStorageKey,
      ContextTagCatalogueStore.storageKey,
      AchievementNotificationPreference.normalEnabledKey,
      AchievementNotificationPreference.sillyEnabledKey,
      AppIconSelectionController.storageKey,
      "achievementNotifications.history.document",
      "achievementNotifications.history.handledIDs",
      "achievementNotifications.history.version",
      "launchLoading.estimatedDuration",
      "DrinkThumbnails",
      "sipped-v1-safety-backup-manifest.json",
      "sipped-v1-to-v2-ledger.json",
      "recovery/v1-store.json",
    ]

    for identifier in liveStorageIdentifiers {
      XCTAssertTrue(
        text.contains("`\(identifier)`"),
        "The iCloud data contract must classify the live storage identifier '\(identifier)'."
      )
    }

    for modelName in [
      "Can",
      "Tag",
      "ExpeditionPack",
      "ExpeditionItem",
      "GlobalDrinkAssociation",
    ] {
      XCTAssertTrue(
        text.contains("`\(modelName)`"),
        "The iCloud data contract must classify the \(modelName) model."
      )
    }
  }

  func testContractDefinesRequiredSafetyAndUserFacingPolicies() throws {
    let text = try contract
    // Markdown may wrap a sentence across source lines, so collapse whitespace before checking
    // policy wording while still requiring every meaningful word and symbol to remain present.
    let normalisedText = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")

    // These phrases are deliberate product promises. Keeping them under test prevents later
    // implementation issues from quietly weakening data ownership or offline safety.
    let requiredPolicies = [
      "must not silently enable iCloud sync for any existing installation",
      "must never automatically merge data associated with different accounts",
      "Saved on this device · Sync delayed",
      "iCloud storage is full",
      "Restoring from iCloud",
      "Last iCloud activity",
      "Data currently available on this device.",
      "must not show **Sync now**, **Fully synced**",
      "visionOS is deliberately excluded from the first sync release",
      "cloudKitDatabase: .none",
    ]

    for policy in requiredPolicies {
      XCTAssertTrue(
        normalisedText.contains(policy),
        "The iCloud data contract is missing required policy text: \(policy)"
      )
    }
  }

  func testContractSeparatesSourceDerivedAndDeviceLocalData() throws {
    let text = try contract

    // The issue's primary deliverable is the boundary itself, so require all normative categories
    // and the most important examples to remain explicit.
    for category in [
      "**Synchronised source**",
      "**Device-local**",
      "**Derived**",
      "**Reference**",
      "**Recovery artefact**",
    ] {
      XCTAssertTrue(text.contains(category), "Missing contract category \(category)")
    }

    XCTAssertTrue(text.contains("Statistics, charts, counts and estimated totals"))
    XCTAssertTrue(text.contains("Achievement completion/progress"))
    XCTAssertTrue(text.contains("Derived; do not sync separately"))
    XCTAssertTrue(text.contains("System notification authorisation"))
    XCTAssertTrue(text.contains("Temporary form drafts"))
    XCTAssertTrue(text.contains("Manual backups remain available after iCloud adoption"))
  }
}
