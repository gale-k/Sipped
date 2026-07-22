import XCTest
@testable import Sipped

@MainActor
final class WishlistFeaturePreferenceTests: XCTestCase {
  func testPreferenceDefaultsOnAndPersistsExplicitValues() throws {
    let defaults = try isolatedDefaults(named: #function)

    // An absent key must preserve the pre-feature experience for existing and new installs.
    XCTAssertTrue(WishlistFeaturePreference.isEnabled(in: defaults))
    defaults.set(false, forKey: WishlistFeaturePreference.storageKey)
    XCTAssertFalse(WishlistFeaturePreference.isEnabled(in: defaults))
    defaults.set(true, forKey: WishlistFeaturePreference.storageKey)
    XCTAssertTrue(WishlistFeaturePreference.isEnabled(in: defaults))
  }

  func testCentralPolicyRemovesWishlistStatusesAndSelectionsOnly() {
    XCTAssertEqual(WishlistFeatureVisibility.statuses(isEnabled: false), [.drank, .bought])
    XCTAssertEqual(
      WishlistFeatureVisibility.sanitisedStatuses(
        [.drank, .wishlist],
        isEnabled: false
      ),
      [.drank]
    )
    XCTAssertNil(
      WishlistFeatureVisibility.sanitisedSelection(.wishlist, isEnabled: false)
    )
    XCTAssertEqual(
      WishlistFeatureVisibility.sanitisedSelection(.bought, isEnabled: false),
      .bought
    )
  }

  func testHiddenAchievementSnapshotRemovesDirectAndDependentWishlistRules() {
    let visible = Achievement(
      id: .firstSip,
      name: "First Sip",
      description: "Visible fixture",
      systemImage: "checkmark",
      unlockedAt: nil
    )
    let source = AchievementSnapshot(achievements: [
      visible,
      achievement(.wishfulThinking),
      achievement(.windowShopper),
      achievement(.oneOfEach),
    ])

    let hidden = WishlistFeatureVisibility.achievementSnapshot(source, isEnabled: false)

    XCTAssertEqual(hidden.achievements.map(\.definitionID), [.firstSip])
    XCTAssertEqual(
      WishlistFeatureVisibility.achievementSnapshot(source, isEnabled: true)
        .achievements.map(\.definitionID),
      source.achievements.map(\.definitionID)
    )
  }

  func testExpeditionPresentationTreatsWishlistAsMissingWithoutNamingIt() {
    let visibleMissing = WishlistFeatureVisibility.expeditionMissingCount(
      missing: 2,
      wishlisted: 3,
      isEnabled: false
    )
    let presentation = ExpeditionPresentationFormatter.presentation(
      packType: .custom,
      geography: nil,
      homeIdentifier: "",
      missing: visibleMissing,
      wishlisted: WishlistFeatureVisibility.expeditionWishlistedCount(
        3,
        isEnabled: false
      ),
      wishlistFeaturesEnabled: false
    )

    XCTAssertEqual(visibleMissing, 5)
    XCTAssertEqual(presentation.progressText, "5 missing")
    XCTAssertEqual(
      WishlistFeatureVisibility.expeditionState(.wishlisted, isEnabled: false),
      .missing
    )
  }

  func testHiddenSearchDocumentDoesNotIndexWishlistTerm() async {
    let backupID = UUID()
    let record = BrandCollectionRecordSnapshot(
      brandID: .monsterEnergy,
      backupID: backupID,
      name: "Future Drink",
      status: .wishlist
    )
    let entry = BrandCollectionEntry(
      id: .record(brandID: .monsterEnergy, backupID: backupID),
      brandID: .monsterEnergy,
      definition: nil,
      record: record,
      isAdditionalRecordForCatalogueDrink: false
    )
    let document = BrandSearchDocument(
      entry: entry,
      wishlistFeaturesEnabled: false
    )

    let result = await BrandSearchIndexRepository().search(
      query: "wishlist",
      documents: [document]
    )

    XCTAssertTrue(result.results.isEmpty)
  }

  func testBackupSettingsApplyCannotEnableWishlistFeatures() throws {
    let sourceDefaults = try isolatedDefaults(named: "\(#function).source")
    let destinationDefaults = try isolatedDefaults(named: "\(#function).destination")
    sourceDefaults.set(true, forKey: WishlistFeaturePreference.storageKey)
    destinationDefaults.set(false, forKey: WishlistFeaturePreference.storageKey)

    let archivedSettings = BackupAppSettings.snapshot(defaults: sourceDefaults)
    try archivedSettings.apply(to: destinationDefaults)

    // The visibility choice is intentionally device-local and outside portable app settings.
    XCTAssertFalse(WishlistFeaturePreference.isEnabled(in: destinationDefaults))
  }

  func testDisabledPreferenceDoesNotMutateOrOmitWishlistCollectionData() throws {
    let defaults = try isolatedDefaults(named: #function)
    let can = Can(
      name: "Preserved Wishlist Drink",
      brandIDRaw: BrandID.monsterEnergy.rawValue,
      status: .wishlist
    )
    defaults.set(false, forKey: WishlistFeaturePreference.storageKey)

    let export = CollectionExporter.makeSnapshot(from: [can], tags: [])

    XCTAssertEqual(can.status, .wishlist)
    XCTAssertEqual(export.cans.first?.status, CanStatus.wishlist.rawValue)
  }

  func testFridgeAccessibilityOmitsWishlistPhraseWithoutChangingCounts() {
    let summary = FridgeBrandSummary(
      id: .monsterEnergy,
      displayName: "Test Brand",
      shortDisplayName: nil,
      monogram: "T",
      accentHex: "#000000",
      configuredFridgeColourHex: nil,
      canSilhouette: .standard,
      trackedCount: 4,
      drankCount: 2,
      wishlistCount: 1,
      unratedCount: 1
    )

    XCTAssertTrue(summary.accessibilityValue().contains("1 wishlisted"))
    XCTAssertFalse(
      summary.accessibilityValue(wishlistFeaturesEnabled: false).contains("wishlist")
    )
    XCTAssertEqual(summary.wishlistCount, 1)
  }

  private func achievement(_ id: AchievementID) -> Achievement {
    Achievement(
      id: id,
      name: id.rawValue,
      description: "Wishlist fixture",
      systemImage: "star",
      unlockedAt: nil
    )
  }

  private func isolatedDefaults(named name: String) throws -> UserDefaults {
    let suiteName = "WishlistFeaturePreferenceTests.\(name).\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
    defaults.removePersistentDomain(forName: suiteName)
    addTeardownBlock {
      defaults.removePersistentDomain(forName: suiteName)
    }
    return defaults
  }
}
