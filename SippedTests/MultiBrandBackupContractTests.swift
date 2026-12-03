import SwiftData
import XCTest
@testable import Sipped

@MainActor
final class MultiBrandBackupContractTests: XCTestCase {
    func testCurrentBackupScopesRoundTripPreservedDuplicateIDsAndPhotos() throws {
        let duplicateID = UUID()
        let firstPhoto = Data([0xff, 0xd8, 0xff, 0xe0, 0x53, 0x49, 0x50, 0x50, 0x45, 0x44])
        let secondPhoto = Data([0xff, 0xd8, 0xff, 0xe1, 0x42, 0x41, 0x43, 0x4b, 0x55, 0x50])
        let first = Can(
            name: "Preserved duplicate one",
            backupID: duplicateID,
            brandIDRaw: BrandID.redBull.rawValue,
            status: .bought,
            photoData: firstPhoto
        )
        let second = Can(
            name: "Preserved duplicate two",
            backupID: duplicateID,
            brandIDRaw: BrandID.redBull.rawValue,
            status: .wishlist,
            photoData: secondPhoto
        )

        for selection in [
            BackupExportSelection.completeApp,
            .selectedBrand(.redBull),
        ] {
            let snapshot = CollectionExporter.makeSnapshot(
                from: [first, second],
                tags: [],
                selection: selection
            )
            let zipData = try CollectionExporter.makeZipData(snapshot: snapshot)
            let entries = try StoredZipArchive.readEntries(from: zipData)
            let imageEntries = entries.filter { $0.key.hasPrefix("images/") }

            // Both images survive even though the lossless migration intentionally kept the same
            // durable ID on both records. Their archive paths must never collide.
            XCTAssertEqual(imageEntries.count, 2)
            XCTAssertEqual(Set(imageEntries.values), Set([firstPhoto, secondPhoto]))

            let url = try writeZip(zipData)
            defer { try? FileManager.default.removeItem(at: url) }
            let sameStoreAnalysis = try BackupRestorer.analyze(
                at: url,
                existingCans: [first, second]
            )
            XCTAssertEqual(sameStoreAnalysis.exactDuplicateCount, 2)
            XCTAssertTrue(sameStoreAnalysis.newCans.isEmpty)
            XCTAssertTrue(sameStoreAnalysis.duplicates.isEmpty)

            let emptyStoreAnalysis = try BackupRestorer.analyze(at: url, existingCans: [])
            XCTAssertEqual(emptyStoreAnalysis.newCans.count, 2)
        }

        let preferencesSnapshot = CollectionExporter.makeSnapshot(
            from: [first, second],
            tags: [],
            selection: .preferencesOnly,
            brandPreferences: .legacySeedDocument(registry: .legacyCompatibility),
            fridgeLayout: FridgeLayoutDocument.defaultDocument(
                preferences: .legacySeedDocument(registry: .legacyCompatibility)
            ),
            appSettings: makeAppSettings()
        )
        let preferencesAnalysis = try analyse(
            snapshot: preferencesSnapshot,
            existingCans: [first, second]
        )
        XCTAssertEqual(preferencesAnalysis.scope.kind, .preferencesOnly)
        XCTAssertTrue(preferencesAnalysis.export.cans.isEmpty)
    }

    func testSelectedBrandExportFiltersRecordsTagsExpeditionsAndPortablePreferences() throws {
        let fixture = makeTwoBrandFixture()

        let snapshot = CollectionExporter.makeSnapshot(
            from: fixture.cans,
            tags: fixture.tags,
            expeditionPacks: fixture.packs,
            expeditionAssociations: fixture.associations,
            selection: .selectedBrand(.redBull),
            brandPreferences: fixture.preferences,
            fridgeLayout: fixture.layout,
            appSettings: makeAppSettings(),
            achievementNotificationHistory: fixture.history
        )
        let analysis = try analyse(snapshot: snapshot, existingCans: [])

        XCTAssertEqual(analysis.scope.kind, .selectedBrand)
        XCTAssertEqual(analysis.scope.selectedBrandIDRaw, BrandID.redBull.rawValue)
        XCTAssertEqual(analysis.export.cans.map(\.name), ["Red Bull local find"])
        XCTAssertEqual(
            Set(analysis.export.tagNutrition.map(\.name)),
            Set(["Red berry", "Found abroad"])
        )
        XCTAssertTrue(analysis.export.tagNutrition.allSatisfy { tag in
            tag.kind == TagKind.special.rawValue
                ? tag.brandIDRaw == nil
                : tag.brandIDRaw == BrandID.redBull.rawValue
        })
        XCTAssertEqual(analysis.export.expeditions?.packs.map(\.title), ["Red Bull UK"])
        XCTAssertEqual(
            Set(analysis.export.expeditions?.activePackInstanceIDsByBrand?.keys.map { $0 } ?? []),
            [BrandID.redBull.rawValue]
        )
        XCTAssertEqual(
            analysis.export.expeditions?.associations.map(\.brandIDRaw),
            [BrandID.redBull.rawValue]
        )
        XCTAssertEqual(
            analysis.export.personalisation?.brandPreferences?.brands.map(\.brandIDRaw),
            [BrandID.redBull.rawValue]
        )
        let selectedBrandPreference = try XCTUnwrap(
            analysis.export.personalisation?.brandPreferences?.preference(for: .redBull)
        )
        XCTAssertEqual(selectedBrandPreference.selectedCanDesignRawID, CanDesignPreset.bolt.rawValue)
        XCTAssertEqual(
            selectedBrandPreference.selectedCanDesignSecondaryColourRawID,
            CanDesignSecondaryColour.themeAccent.rawValue
        )
        XCTAssertEqual(
            analysis.export.personalisation?.fridgeLayout?.placements.map(\.brandIDRaw),
            [BrandID.redBull.rawValue]
        )
        XCTAssertNil(analysis.export.personalisation?.appSettings)
        XCTAssertNil(analysis.export.achievementNotificationHistory)
    }

    func testSelectedBrandRestoreRejectsTagMovedOutsideScopeInBothModes() async throws {
        let container = try SippedStoreConfiguration.makeV10TestContainer()
        let original = BrandID.monsterEnergy
        let destination = BrandID.redBull
        let context = container.mainContext
        let tag = Tag(name: "Original", kind: .edition, brandIDRaw: original.rawValue,
                      caffeineMilligrams: 85)
        context.insert(tag)
        try context.save()
        let tagID = tag.syncID
        // A real one-brand export includes the detached Edition. No drink identity collision can
        // mask whether tag ownership itself is checked during restore.
        let snapshot = CollectionExporter.makeSnapshot(from: [], tags: [tag], selection: .selectedBrand(original))
        let url = try writeZip(CollectionExporter.makeZipData(snapshot: snapshot))
        defer { try? FileManager.default.removeItem(at: url) }
        let beforeMove = try BackupRestorer.analyze(at: url, existingCans: [], existingTags: [tag])
        XCTAssertTrue(beforeMove.tagConflicts.isEmpty)

        let controller = BrandPreferencesController(document: .legacySeedDocument())
        let preferences = controller.document
        var draft = preferences
        draft.removeBrand(original)
        try BrandDataMutationCoordinator.apply(
            .move(to: destination), sourceID: original, preferencesDraft: draft,
            expectedPreferences: preferences, controller: controller, container: container
        )
        let movedContext = ModelContext(container)
        let moved = try XCTUnwrap(movedContext.fetch(FetchDescriptor<Tag>()).first)
        XCTAssertEqual(moved.syncID, tagID)
        XCTAssertEqual(moved.resolvedBrandID, destination)
        moved.caffeineMilligrams = 145
        let destinationDrink = Can(name: "Destination drink", brandIDRaw: destination.rawValue)
        movedContext.insert(destinationDrink)
        destinationDrink.editionTags = [moved]
        try movedContext.save()

        XCTAssertThrowsError(try BackupRestorer.analyze(
            at: url, existingCans: [destinationDrink], existingTags: [moved]
        )) { error in
            XCTAssertTrue(error.localizedDescription.contains("now belongs to another brand"))
        }
        // Both commit modes must also stop when the tag moves after analysis. This exercises the
        // production worker as well as the preview against the same app-produced ZIP.
        for mode in [BackupRestoreMode.merge, .replace] {
            let plan = try beforeMove.makeCommitPlan(replacingIDs: [], replacingExpeditionPackIDs: [], mode: mode)
            do {
                _ = try await BackupRestorer.commitInBackground(plan, container: container)
                XCTFail("A selected-brand restore must not rewrite a moved tag in \(mode).")
            } catch {
                XCTAssertTrue(error.localizedDescription.contains("now belongs to another brand"))
            }
            let fresh = ModelContext(container)
            let saved = try XCTUnwrap(fresh.fetch(FetchDescriptor<Can>()).first)
            let savedTag = try XCTUnwrap(saved.editionTags.first)
            XCTAssertEqual(savedTag.syncID, tagID)
            XCTAssertEqual(savedTag.resolvedBrandID, destination)
            XCTAssertEqual(saved.caffeineMilligrams, 145)
            XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<Tag>()), 1)
        }
    }

    func testSameBrandTagMergeKeepsNewerDefinitionUntilExplicitlyReplaced() async throws {
        let brand = BrandID.redBull.rawValue
        let archived = Tag(name: "Original", kind: .edition, brandIDRaw: brand, caffeineMilligrams: 85)
        let incoming = Can(name: "Archived drink", brandIDRaw: brand, editionTags: [archived])
        let snapshot = CollectionExporter.makeSnapshot(from: [incoming], tags: [archived], selection: .selectedBrand(.redBull))
        let url = try writeZip(CollectionExporter.makeZipData(snapshot: snapshot))
        defer { try? FileManager.default.removeItem(at: url) }

        let destination = try SippedStoreConfiguration.makeV10TestContainer()
        let context = destination.mainContext
        let newer = Tag(syncID: archived.syncID, revision: 3, name: "Original Plus", kind: .edition,
                        brandIDRaw: brand, caffeineMilligrams: 145)
        let existing = Can(name: "Newer drink", brandIDRaw: brand)
        context.insert(newer)
        context.insert(existing)
        existing.editionTags = [newer]
        try context.save()

        let analysis = try BackupRestorer.analyze(at: url, existingCans: [existing], existingTags: [newer])
        let conflict = try XCTUnwrap(analysis.tagConflicts.first)
        XCTAssertEqual(analysis.tagConflicts.count, 1)
        XCTAssertEqual(conflict.existing.caffeineMilligrams, 145)
        XCTAssertEqual(conflict.incoming.caffeineMilligrams, 85)
        let keep = try analysis.makeCommitPlan(replacingIDs: [], replacingExpeditionPackIDs: [], mode: .merge)
        _ = try await BackupRestorer.commitInBackground(keep, container: destination)

        let afterSkip = ModelContext(destination)
        let skippedCans = try afterSkip.fetch(FetchDescriptor<Can>())
        let skippedTags = try afterSkip.fetch(FetchDescriptor<Tag>())
        XCTAssertEqual(skippedCans.count, 2)
        // Restoring the incoming drink must resolve the old name to the retained record even
        // though the later rename would otherwise make the legacy name lookup create a new tag.
        XCTAssertTrue(skippedCans.allSatisfy { $0.editionTags.first?.syncID == newer.syncID && $0.caffeineMilligrams == 145 })
        XCTAssertEqual(skippedTags.map(\.name), ["Original Plus"])
        XCTAssertEqual(skippedTags.map(\.revision), [3])

        let updatedAnalysis = try BackupRestorer.analyze(at: url, existingCans: skippedCans, existingTags: skippedTags)
        let replace = try updatedAnalysis.makeCommitPlan(
            replacingIDs: [], replacingExpeditionPackIDs: [], replacingTagConflictIDs: [conflict.id], mode: .merge
        )
        _ = try await BackupRestorer.commitInBackground(replace, container: destination)
        let afterReplace = ModelContext(destination)
        let replacedCans = try afterReplace.fetch(FetchDescriptor<Can>())
        XCTAssertEqual(replacedCans.count, 2)
        XCTAssertTrue(replacedCans.allSatisfy { $0.editionTags.first?.syncID == newer.syncID && $0.caffeineMilligrams == 85 })
        XCTAssertEqual(try afterReplace.fetch(FetchDescriptor<Tag>()).map(\.name), ["Original"])
    }

    func testPreferencesOnlyExportExcludesCollectionExpeditionsAndHistory() throws {
        let fixture = makeTwoBrandFixture()
        let settings = makeAppSettings()

        let snapshot = CollectionExporter.makeSnapshot(
            from: fixture.cans,
            tags: fixture.tags,
            expeditionPacks: fixture.packs,
            expeditionAssociations: fixture.associations,
            selection: .preferencesOnly,
            brandPreferences: fixture.preferences,
            fridgeLayout: fixture.layout,
            appSettings: settings,
            achievementNotificationHistory: fixture.history
        )
        let analysis = try analyse(snapshot: snapshot, existingCans: [])

        XCTAssertEqual(analysis.scope.kind, .preferencesOnly)
        XCTAssertTrue(analysis.export.cans.isEmpty)
        XCTAssertTrue(analysis.export.tagNutrition.isEmpty)
        XCTAssertTrue(analysis.export.expeditions?.packs.isEmpty ?? false)
        XCTAssertTrue(analysis.export.expeditions?.associations.isEmpty ?? false)
        XCTAssertNil(analysis.export.achievementNotificationHistory)
        XCTAssertEqual(
            analysis.export.personalisation?.brandPreferences?.brands,
            fixture.preferences.brands
        )
        XCTAssertNil(analysis.export.personalisation?.brandPreferences?.lastOpenedBrandIDRaw)
        XCTAssertNil(analysis.export.personalisation?.brandPreferences?.startupModeRaw)
        XCTAssertNil(analysis.export.personalisation?.brandPreferences?.lastNavigationSnapshot)
        XCTAssertEqual(
            analysis.export.personalisation?.brandPreferences?
                .canDesignSecondaryColour(for: .monsterEnergy),
            .adaptiveMonochrome
        )
        XCTAssertEqual(analysis.export.personalisation?.fridgeLayout, fixture.layout)
        XCTAssertNil(analysis.export.personalisation?.appSettings)
    }

    func testCompleteAppExportKeepsBothBrandsAndPortablePersonalisation() throws {
        let fixture = makeTwoBrandFixture()
        let settings = makeAppSettings()

        let snapshot = CollectionExporter.makeSnapshot(
            from: fixture.cans,
            tags: fixture.tags,
            expeditionPacks: fixture.packs,
            expeditionAssociations: fixture.associations,
            selection: .completeApp,
            brandPreferences: fixture.preferences,
            fridgeLayout: fixture.layout,
            appSettings: settings,
            achievementNotificationHistory: fixture.history
        )
        let analysis = try analyse(snapshot: snapshot, existingCans: [])

        XCTAssertEqual(analysis.scope.kind, .completeApp)
        XCTAssertEqual(Set(analysis.export.cans.compactMap(\.brandIDRaw)), Set([
            BrandID.monsterEnergy.rawValue,
            BrandID.redBull.rawValue,
        ]))
        XCTAssertEqual(analysis.export.expeditions?.packs.count, 2)
        XCTAssertEqual(analysis.export.expeditions?.associations.count, 2)
        XCTAssertEqual(
            Set(analysis.export.expeditions?.activePackInstanceIDsByBrand?.keys.map { $0 } ?? []),
            Set([BrandID.monsterEnergy.rawValue, BrandID.redBull.rawValue])
        )
        XCTAssertEqual(
            analysis.export.personalisation?.brandPreferences?.brands,
            fixture.preferences.brands
        )
        XCTAssertEqual(analysis.export.personalisation?.fridgeLayout, fixture.layout)
        XCTAssertNil(analysis.export.personalisation?.appSettings)
        XCTAssertNil(analysis.export.achievementNotificationHistory)
    }

    func testExactDuplicateSkipsAutomaticallyButChangedStableIDBecomesConflict() throws {
        // Subseconds are intentionally present because the historical ISO-8601 archive shape
        // stores whole seconds; reading back Sipped's own file must still be an exact match.
        let stableDate = Date(timeIntervalSince1970: 1_750_000_000.789)
        let backupID = UUID()
        let existing = Can(
            name: "Stable Red Bull",
            backupID: backupID,
            brandIDRaw: BrandID.redBull.rawValue,
            status: .bought,
            notes: "Unchanged",
            dateAdded: stableDate,
            dateBought: stableDate
        )
        let snapshot = CollectionExporter.makeSnapshot(
            from: [existing],
            tags: [],
            selection: .selectedBrand(.redBull)
        )

        let exact = try analyse(snapshot: snapshot, existingCans: [existing])
        XCTAssertEqual(exact.exactDuplicateCount, 1)
        XCTAssertTrue(exact.newCans.isEmpty)
        XCTAssertTrue(exact.duplicates.isEmpty)

        // The durable identity still matches, but changed user content must require an explicit
        // replacement choice instead of being silently treated as the exact same record.
        existing.notes = "Changed locally after export"
        let conflict = try analyse(snapshot: snapshot, existingCans: [existing])
        XCTAssertEqual(conflict.exactDuplicateCount, 0)
        XCTAssertTrue(conflict.newCans.isEmpty)
        XCTAssertEqual(conflict.duplicates.map(\.id), [existing.syncID])
    }

    func testUnknownBrandPreferenceIsPreservedButForcedDisabledWhenMerged() throws {
        let unknownID = "future-energy"
        let restored = BackupPersonalisation(
            brandPreferences: BrandPreferencesDocument(brands: [
                BrandPreference(
                    brandIDRaw: unknownID,
                    isEnabled: true,
                    isVisibleInFridge: true,
                    logicalOrder: 0,
                    selectedThemeRawID: "future-theme"
                )
            ]),
            fridgeLayout: nil,
            appSettings: nil
        )

        let merged = restored.mergingBrandPreferences(
            into: .legacySeedDocument(registry: .legacyCompatibility),
            registry: .supported
        )
        let preserved = try XCTUnwrap(merged.preference(for: BrandID(rawValue: unknownID)))

        XCTAssertEqual(preserved.brandIDRaw, unknownID)
        XCTAssertFalse(preserved.isEnabled)
        XCTAssertFalse(preserved.isVisibleInFridge)
        XCTAssertEqual(preserved.selectedThemeRawID, "future-theme")
    }

    func testUserCreatedBrandMetadataRestoresEnabledByStableIdentity() throws {
        let brandID = BrandID(rawValue: "7a566282-a7d6-49a4-921b-eac21ef0318f")
        let restored = BackupPersonalisation(
            brandPreferences: BrandPreferencesDocument(brands: [
                BrandPreference(
                    brandIDRaw: brandID.rawValue,
                    isEnabled: true,
                    isVisibleInFridge: true,
                    logicalOrder: 0,
                    displayName: "Fictional Drinks",
                    colourHex: "#7A5CFA",
                    customEmoji: "✨"
                )
            ])
        )

        let merged = restored.mergingBrandPreferences(
            into: .newInstallDocument(),
            registry: .supported
        )
        let brand = try XCTUnwrap(merged.preference(for: brandID))

        XCTAssertTrue(brand.isEnabled)
        XCTAssertTrue(brand.isVisibleInFridge)
        XCTAssertEqual(brand.displayName, "Fictional Drinks")
        XCTAssertEqual(brand.colourHex, "#7A5CFA")
        XCTAssertEqual(brand.customEmoji, "✨")
    }

    func testBackupAppSettingsNeverSerialisesOrRestoresPerDeviceAppIcon() throws {
        // This fixture exercises preference values without creating a persistent test domain.
        let defaults = InMemoryUserDefaults()

        defaults.set(AppIconID.violet.rawValue, forKey: AppIconSelectionController.storageKey)
        let settings = BackupAppSettings.snapshot(defaults: defaults)
        let encoded = try JSONEncoder().encode(settings)
        let encodedObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: encoded) as? [String: Any]
        )

        XCTAssertNil(encodedObject[AppIconSelectionController.storageKey])
        XCTAssertFalse(encodedObject.keys.contains { $0.localizedCaseInsensitiveContains("icon") })

        // Applying portable settings must leave the device's newer icon selection untouched.
        defaults.set(AppIconID.glassFridge.rawValue, forKey: AppIconSelectionController.storageKey)
        try settings.apply(to: defaults)
        XCTAssertEqual(
            defaults.string(forKey: AppIconSelectionController.storageKey),
            AppIconID.glassFridge.rawValue
        )
    }

    func testVersionOneAppSettingsDecodeWithDailyAppearanceSafelyDisabled() throws {
        // Construct the legacy payload from today's encoder so the test remains exhaustive as
        // unrelated portable settings are added, then remove only the version-two fields.
        let encoded = try JSONEncoder().encode(makeAppSettings())
        var object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: encoded) as? [String: Any]
        )
        object["formatVersion"] = 1
        object.removeValue(forKey: "dailyAppearanceEnabled")
        object.removeValue(forKey: "dailyAppearanceStateData")
        object.removeValue(forKey: "fridgeHomeStyleRaw")

        let legacyData = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(BackupAppSettings.self, from: legacyData)
        let validated = try decoded.validated()

        XCTAssertFalse(validated.dailyAppearanceEnabled)
        XCTAssertNil(validated.dailyAppearanceStateData)
        XCTAssertEqual(validated.fridgeHomeStyleRaw, FridgeHomeStyle.legacy.rawValue)
        XCTAssertEqual(validated.formatVersion, BackupAppSettings.currentFormatVersion)
    }

    func testBackupAppSettingsRoundTripsAndAppliesAllBrandsFridgeStyle() throws {
        // This fixture exercises preference values without creating a persistent test domain.
        let defaults = InMemoryUserDefaults()
        var settings = makeAppSettings()
        settings.fridgeHomeStyleRaw = FridgeHomeStyle.allBrands.rawValue

        let decoded = try JSONDecoder().decode(
            BackupAppSettings.self,
            from: JSONEncoder().encode(settings)
        )
        try decoded.apply(to: defaults)

        XCTAssertEqual(decoded.fridgeHomeStyleRaw, FridgeHomeStyle.allBrands.rawValue)
        XCTAssertEqual(
            defaults.string(forKey: FridgeHomeStyle.storageKey),
            FridgeHomeStyle.allBrands.rawValue
        )
    }

    func testBackupAppSettingsRoundTripDailyAppearanceState() throws {
        let bundle = DailyAppearanceBundle(
            dayKey: "gregorian-1-2026-7-18",
            themeRaw: SippedAppTheme.citrus.rawValue,
            detailHeaderLayoutRaw: DrinkDetailHeaderLayout.compact.rawValue,
            collectionShelfViewEnabled: true,
            collectionShelfFavouriteColourRaw: CollectionShelfFavouriteColour.green.rawValue,
            generatedAt: Date(timeIntervalSince1970: 1_768_000_000)
        )
        let stateData = try JSONEncoder().encode(
            DailyAppearanceStoredState(recentBundles: [bundle])
        )
        var settings = makeAppSettings()
        settings.dailyAppearanceEnabled = true
        settings.dailyAppearanceStateData = stateData

        let decoded = try JSONDecoder().decode(
            BackupAppSettings.self,
            from: JSONEncoder().encode(settings)
        )

        XCTAssertEqual(decoded, settings)
    }

    func testAchievementNotificationHistoryMergesExactScopesWithoutBroadening() throws {
        // This fixture exercises preference values without creating a persistent test domain.
        let defaults = InMemoryUserDefaults()
        let history = AchievementNotificationHistory(
            defaults: defaults,
            keyPrefix: "backup-contract"
        )
        let existing = AchievementNotificationHistoryDocument(
            version: AchievementNotificationHistoryDocument.currentVersion,
            handledIdentities: [
                .brand(achievementIDRaw: "shared-rule", brandID: .monsterEnergy)
            ]
        )
        try history.replaceWithBackupDocument(existing)

        let restored = AchievementNotificationHistoryDocument(
            version: AchievementNotificationHistoryDocument.currentVersion,
            handledIdentities: [
                .global(achievementIDRaw: "global-rule"),
                .brand(achievementIDRaw: "shared-rule", brandID: .redBull),
            ]
        )
        try history.mergeBackupDocument(restored)

        XCTAssertEqual(
            history.handledIdentities,
            Set(existing.handledIdentities + restored.handledIdentities)
        )
        XCTAssertFalse(history.handledIdentities.contains(
            .global(achievementIDRaw: "shared-rule")
        ))
    }

    func testExpeditionPackConflictRequiresChoiceAndNeverChangesBrand() throws {
        let fixedDate = Date(timeIntervalSince1970: 1_750_000_000)
        let incomingFixture = makeExpedition(
            brandID: .redBull,
            title: "Incoming Red Bull",
            targetBackupID: UUID(),
            fixedDate: fixedDate
        )
        let snapshot = CollectionExporter.makeSnapshot(
            from: [],
            tags: [],
            expeditionPacks: [incomingFixture.pack],
            selection: .selectedBrand(.redBull)
        )
        incomingFixture.pack.sourceNotes = "Keep this local edit"

        let analysis = try analyse(
            snapshot: snapshot,
            existingCans: [],
            existingExpeditionPacks: [incomingFixture.pack]
        )
        XCTAssertEqual(analysis.expeditionPackConflicts.map(\.id), [incomingFixture.pack.instanceID])

        let container = try makeContainer()
        container.mainContext.insert(incomingFixture.pack)
        try container.mainContext.save()
        _ = try BackupRestorer.restore(
            analysis,
            replacingIDs: [],
            replacingExpeditionPackIDs: [],
            context: container.mainContext,
            existingTags: []
        )
        XCTAssertEqual(incomingFixture.pack.sourceNotes, "Keep this local edit")

        _ = try BackupRestorer.restore(
            analysis,
            replacingIDs: [],
            replacingExpeditionPackIDs: [incomingFixture.pack.instanceID],
            context: container.mainContext,
            existingTags: []
        )
        XCTAssertEqual(incomingFixture.pack.sourceNotes, "Test fixture")
        XCTAssertEqual(incomingFixture.pack.resolvedBrandID, .redBull)

        let monsterFixture = makeExpedition(
            brandID: .monsterEnergy,
            title: "Local Monster",
            targetBackupID: UUID(),
            fixedDate: fixedDate,
            instanceID: incomingFixture.pack.instanceID
        )
        XCTAssertThrowsError(try analyse(
            snapshot: snapshot,
            existingCans: [],
            existingExpeditionPacks: [monsterFixture.pack]
        )) { error in
            XCTAssertTrue(error.localizedDescription.contains("another brand"))
        }
    }

    func testCurrentBackupRoundTripsCanonicalRedBullSourceIntoUUIDOwner() throws {
        let ownerBrandID = BrandID(rawValue: "b96904c1-a25f-4ab6-bdaf-76c24da6a332")
        let fixedDate = Date(timeIntervalSince1970: 1_750_000_000)
        let target = Can(
            name: "Locally owned Red Bull",
            backupID: UUID(),
            brandIDRaw: ownerBrandID.rawValue,
            status: .bought,
            dateAdded: fixedDate,
            dateBought: fixedDate
        )
        let fixture = makeSplitIdentityExpedition(
            ownerBrandID: ownerBrandID,
            sourceBrandID: .redBull,
            title: "Portable Red Bull",
            targetCan: target,
            fixedDate: fixedDate
        )
        let snapshot = CollectionExporter.makeSnapshot(
            from: [target],
            tags: [],
            expeditionPacks: [fixture.pack],
            expeditionAssociations: [fixture.association],
            selection: .selectedBrand(ownerBrandID)
        )

        let analysis = try analyse(snapshot: snapshot, existingCans: [])

        XCTAssertEqual(analysis.export.version, 19)
        XCTAssertEqual(analysis.export.expeditions?.packs.first?.brandIDRaw, ownerBrandID.rawValue)
        XCTAssertEqual(
            analysis.export.expeditions?.packs.first?.items.first?.brandIDRaw,
            ownerBrandID.rawValue
        )
        XCTAssertEqual(
            analysis.export.expeditions?.packs.first?.items.first?.globalDrinkKey,
            "red-bull:portable-red-bull"
        )
        XCTAssertEqual(
            analysis.export.expeditions?.associations.first?.brandIDRaw,
            ownerBrandID.rawValue
        )
        XCTAssertEqual(
            Set(analysis.export.expeditions?.activePackInstanceIDsByBrand?.keys.map { $0 } ?? []),
            [ownerBrandID.rawValue]
        )

        let destination = try makeContainer()
        _ = try BackupRestorer.restore(
            analysis,
            replacingIDs: [],
            context: destination.mainContext,
            existingTags: []
        )
        try destination.mainContext.save()

        let restoredPack = try XCTUnwrap(
            destination.mainContext.fetch(FetchDescriptor<ExpeditionPack>()).first
        )
        let restoredAssociation = try XCTUnwrap(
            destination.mainContext.fetch(FetchDescriptor<GlobalDrinkAssociation>()).first
        )
        XCTAssertEqual(restoredPack.brandIDRaw, ownerBrandID.rawValue)
        XCTAssertEqual(restoredPack.items.first?.brandIDRaw, ownerBrandID.rawValue)
        XCTAssertEqual(restoredPack.items.first?.globalDrinkKey, "red-bull:portable-red-bull")
        XCTAssertEqual(restoredAssociation.brandIDRaw, ownerBrandID.rawValue)
        XCTAssertEqual(restoredAssociation.globalDrinkKey, "red-bull:portable-red-bull")
        XCTAssertEqual(restoredAssociation.targetCan?.brandIDRaw, ownerBrandID.rawValue)
        XCTAssertFalse(restoredAssociation.requiresResolution)
    }

    func testVersionFourteenRemainsReadableUnderOwnerEqualsSourceContract() throws {
        let fixedDate = Date(timeIntervalSince1970: 1_750_000_000)
        let legacyFixture = makeExpedition(
            brandID: .redBull,
            title: "V14 Red Bull",
            targetBackupID: UUID(),
            fixedDate: fixedDate
        )
        let legacySnapshot = CollectionExporter.makeSnapshot(
            from: [],
            tags: [],
            expeditionPacks: [legacyFixture.pack],
            selection: .selectedBrand(.redBull)
        )

        let readable = try analyse(
            snapshot: legacySnapshot,
            existingCans: [],
            version: 14
        )
        XCTAssertEqual(readable.export.version, 14)

        let ownerBrandID = BrandID(rawValue: "6a491ac0-800d-42d5-bfa8-26ff63ebe249")
        let splitFixture = makeSplitIdentityExpedition(
            ownerBrandID: ownerBrandID,
            sourceBrandID: .redBull,
            title: "Invalid split V14",
            fixedDate: fixedDate
        )
        let splitSnapshot = CollectionExporter.makeSnapshot(
            from: [],
            tags: [],
            expeditionPacks: [splitFixture.pack],
            selection: .selectedBrand(ownerBrandID)
        )
        XCTAssertThrowsError(try analyse(
            snapshot: splitSnapshot,
            existingCans: [],
            version: 14
        )) { error in
            XCTAssertTrue(error.localizedDescription.contains("does not match its global drink key"))
        }
    }

    func testVersionFifteenRejectsConflictingSourceOwnerAssignments() throws {
        let fixedDate = Date(timeIntervalSince1970: 1_750_000_000)
        let firstOwner = BrandID(rawValue: "17823235-e8a1-46f5-bfee-ecf0f4cc6e23")
        let secondOwner = BrandID(rawValue: "d49fb69e-d9bd-4ee6-a25d-0e46ff1bcd1c")
        let firstRedBull = makeSplitIdentityExpedition(
            ownerBrandID: firstOwner,
            sourceBrandID: .redBull,
            title: "First Red Bull owner",
            fixedDate: fixedDate
        )
        let secondRedBull = makeSplitIdentityExpedition(
            ownerBrandID: secondOwner,
            sourceBrandID: .redBull,
            title: "Second Red Bull owner",
            fixedDate: fixedDate
        )
        let duplicateSourceSnapshot = CollectionExporter.makeSnapshot(
            from: [],
            tags: [],
            expeditionPacks: [firstRedBull.pack, secondRedBull.pack]
        )
        XCTAssertThrowsError(try analyse(
            snapshot: duplicateSourceSnapshot,
            existingCans: []
        )) { error in
            XCTAssertTrue(error.localizedDescription.contains("more than one local owner"))
        }

        let sameOwnerMonster = makeSplitIdentityExpedition(
            ownerBrandID: firstOwner,
            sourceBrandID: .monsterEnergy,
            title: "Same owner Monster",
            fixedDate: fixedDate
        )
        let duplicateOwnerSnapshot = CollectionExporter.makeSnapshot(
            from: [],
            tags: [],
            expeditionPacks: [firstRedBull.pack, sameOwnerMonster.pack]
        )
        XCTAssertThrowsError(try analyse(
            snapshot: duplicateOwnerSnapshot,
            existingCans: []
        )) { error in
            XCTAssertTrue(error.localizedDescription.contains("more than one source brand"))
        }
    }

    func testVersionFifteenRejectsMixedPackSourcesAndWrongOwnerTarget() throws {
        let fixedDate = Date(timeIntervalSince1970: 1_750_000_000)
        let ownerBrandID = BrandID(rawValue: "25355988-009b-46a8-9d95-896e7b1412c9")
        let otherBrandID = BrandID(rawValue: "868eb1f3-0f1e-448e-a39b-3292db85845a")
        let mixedFixture = makeSplitIdentityExpedition(
            ownerBrandID: ownerBrandID,
            sourceBrandID: .redBull,
            title: "Mixed source pack",
            fixedDate: fixedDate
        )
        mixedFixture.pack.items.append(ExpeditionItem(
            itemID: "monster-item",
            globalDrinkKey: "monster-energy:monster-item",
            brandIDRaw: ownerBrandID.rawValue,
            canonicalName: "Monster item",
            brand: "Display text only",
            aliases: [],
            availability: "current",
            rarity: "common",
            priority: 1,
            bestStores: [],
            itemNotes: "",
            originalOrder: 1
        ))
        let mixedSnapshot = CollectionExporter.makeSnapshot(
            from: [],
            tags: [],
            expeditionPacks: [mixedFixture.pack]
        )
        XCTAssertThrowsError(try analyse(snapshot: mixedSnapshot, existingCans: [])) { error in
            XCTAssertTrue(error.localizedDescription.contains("more than one source brand"))
        }

        let wrongOwnerTarget = Can(
            name: "Wrong owner target",
            backupID: UUID(),
            brandIDRaw: otherBrandID.rawValue,
            status: .bought,
            dateAdded: fixedDate,
            dateBought: fixedDate
        )
        let associationFixture = makeSplitIdentityExpedition(
            ownerBrandID: ownerBrandID,
            sourceBrandID: .redBull,
            title: "Wrong owner association",
            targetCan: wrongOwnerTarget,
            fixedDate: fixedDate
        )
        let wrongTargetSnapshot = CollectionExporter.makeSnapshot(
            from: [wrongOwnerTarget],
            tags: [],
            expeditionAssociations: [associationFixture.association]
        )
        XCTAssertThrowsError(try analyse(
            snapshot: wrongTargetSnapshot,
            existingCans: []
        )) { error in
            XCTAssertTrue(error.localizedDescription.contains("target can owner"))
        }
    }

    func testVersionFifteenRejectsAssignmentsConflictingWithLocalPacksOrLinks() throws {
        let fixedDate = Date(timeIntervalSince1970: 1_750_000_000)
        let existingOwner = BrandID(rawValue: "8e8fc54b-506b-4be3-8270-d69e506a1ae3")
        let incomingOwner = BrandID(rawValue: "e919c108-c597-4f3c-850a-f6910525544f")
        let existing = makeSplitIdentityExpedition(
            ownerBrandID: existingOwner,
            sourceBrandID: .redBull,
            title: "Existing Red Bull",
            fixedDate: fixedDate
        )
        let incoming = makeSplitIdentityExpedition(
            ownerBrandID: incomingOwner,
            sourceBrandID: .redBull,
            title: "Incoming Red Bull",
            fixedDate: fixedDate
        )
        let snapshot = CollectionExporter.makeSnapshot(
            from: [],
            tags: [],
            expeditionPacks: [incoming.pack]
        )

        // A pack and a saved link independently retain the assignment. Restore must reject either
        // conflict during analysis, before the preview can authorise any model mutation.
        XCTAssertThrowsError(try analyse(
            snapshot: snapshot,
            existingCans: [],
            existingExpeditionPacks: [existing.pack]
        )) { error in
            XCTAssertTrue(error.localizedDescription.contains("more than one local owner"))
        }
        XCTAssertThrowsError(try analyse(
            snapshot: snapshot,
            existingCans: [],
            existingExpeditionAssociations: [existing.association]
        )) { error in
            XCTAssertTrue(error.localizedDescription.contains("more than one local owner"))
        }
    }

    func testExplicitV13ScopeRejectsUnscopedOrCrossBrandExpeditionItems() throws {
        let fixture = makeExpedition(
            brandID: .redBull,
            title: "Red Bull validation",
            targetBackupID: UUID(),
            fixedDate: Date(timeIntervalSince1970: 1_750_000_000)
        )
        var pack = try XCTUnwrap(ExpeditionStore.makeBackup(
            packs: [fixture.pack],
            associations: []
        ).packs.first)
        pack.items[0].brandIDRaw = nil
        var export = CollectionExport(
            version: 13,
            exportDate: .now,
            cans: [],
            expeditions: ExpeditionBackupPayload(
                packs: [pack],
                activePackInstanceIDsByBrand: [:],
                activePackInstanceID: nil,
                associations: []
            ),
            backupScope: BackupExportScope(
                kind: .selectedBrand,
                selectedBrandIDRaw: BrandID.redBull.rawValue
            )
        )
        XCTAssertThrowsError(try analyse(export: export)) { error in
            XCTAssertTrue(error.localizedDescription.contains("missing its brand ID"))
        }

        pack.items[0].brandIDRaw = BrandID.redBull.rawValue
        pack.items[0].globalDrinkKey = "monster-energy:cross-brand-fixture"
        export.expeditions?.packs = [pack]
        XCTAssertThrowsError(try analyse(export: export)) { error in
            XCTAssertTrue(error.localizedDescription.contains("does not match"))
        }
    }

    func testCompleteV13InfersPreservedLegacyMonsterExpeditionIdentity() throws {
        let fixture = makeExpedition(
            brandID: .monsterEnergy,
            title: "Preserved legacy Monster pack",
            targetBackupID: UUID(),
            fixedDate: Date(timeIntervalSince1970: 1_750_000_000)
        )
        var pack = try XCTUnwrap(ExpeditionStore.makeBackup(
            packs: [fixture.pack],
            associations: []
        ).packs.first)
        pack.packID = "monster-energy-legacy-2026"
        pack.brandIDRaw = nil
        pack.items[0].brandIDRaw = nil
        pack.items[0].globalDrinkKey = "monster:legacy-fixture"
        let association = ExpeditionAssociationBackup(
            globalDrinkKey: "monster:legacy-fixture",
            targetDrinkBackupID: nil,
            lastKnownDrinkName: "Legacy fixture",
            source: .restored,
            requiresResolution: true,
            updatedAt: Date(timeIntervalSince1970: 1_750_000_000),
            brandIDRaw: nil
        )
        let export = CollectionExport(
            version: 13,
            exportDate: .now,
            cans: [],
            expeditions: ExpeditionBackupPayload(
                packs: [pack],
                activePackInstanceIDsByBrand: [:],
                activePackInstanceID: nil,
                associations: [association]
            ),
            backupScope: BackupExportScope(kind: .completeApp)
        )

        let analysis = try analyse(export: export)

        XCTAssertEqual(analysis.export.expeditions?.packs.first?.brandIDRaw, BrandID.monsterEnergy.rawValue)
        XCTAssertEqual(analysis.export.expeditions?.packs.first?.items.first?.brandIDRaw, BrandID.monsterEnergy.rawValue)
        XCTAssertEqual(analysis.export.expeditions?.associations.first?.brandIDRaw, BrandID.monsterEnergy.rawValue)
    }

    private struct TwoBrandFixture {
        var cans: [Can]
        var tags: [Tag]
        var packs: [ExpeditionPack]
        var associations: [GlobalDrinkAssociation]
        var preferences: BrandPreferencesDocument
        var layout: FridgeLayoutDocument
        var history: AchievementNotificationHistoryDocument
    }

    private func makeTwoBrandFixture() -> TwoBrandFixture {
        let fixedDate = Date(timeIntervalSince1970: 1_750_000_000)
        let monsterFlavour = Tag(
            name: "Citrus",
            kind: .flavour,
            brandIDRaw: BrandID.monsterEnergy.rawValue
        )
        let redBullFlavour = Tag(
            name: "Red berry",
            kind: .flavour,
            brandIDRaw: BrandID.redBull.rawValue
        )
        let monsterSpecial = Tag(name: "Corner shop", kind: .special)
        let redBullSpecial = Tag(name: "Found abroad", kind: .special)
        let monster = Can(
            name: "Monster local find",
            backupID: UUID(),
            brandIDRaw: BrandID.monsterEnergy.rawValue,
            status: .bought,
            dateAdded: fixedDate,
            dateBought: fixedDate,
            flavourTags: [monsterFlavour],
            specialTags: [monsterSpecial]
        )
        let redBull = Can(
            name: "Red Bull local find",
            backupID: UUID(),
            brandIDRaw: BrandID.redBull.rawValue,
            status: .bought,
            dateAdded: fixedDate,
            dateBought: fixedDate,
            flavourTags: [redBullFlavour],
            specialTags: [redBullSpecial]
        )
        let monsterExpedition = makeExpedition(
            brandID: .monsterEnergy,
            title: "Monster UK",
            targetBackupID: monster.backupID,
            fixedDate: fixedDate
        )
        let redBullExpedition = makeExpedition(
            brandID: .redBull,
            title: "Red Bull UK",
            targetBackupID: redBull.backupID,
            fixedDate: fixedDate
        )
        let preferences = BrandPreferencesDocument(
            brands: [
                BrandPreference(
                    brandIDRaw: BrandID.monsterEnergy.rawValue,
                    isEnabled: true,
                    isVisibleInFridge: true,
                    logicalOrder: 0,
                    selectedThemeRawID: "classic-sipped",
                    selectedCanDesignRawID: CanDesignPreset.orbit.rawValue,
                    selectedCanDesignSecondaryColourRawID:
                        CanDesignSecondaryColour.adaptiveMonochrome.rawValue
                ),
                BrandPreference(
                    brandIDRaw: BrandID.redBull.rawValue,
                    isEnabled: true,
                    isVisibleInFridge: true,
                    logicalOrder: 1,
                    selectedThemeRawID: "berry-pop",
                    selectedCanDesignRawID: CanDesignPreset.bolt.rawValue,
                    selectedCanDesignSecondaryColourRawID:
                        CanDesignSecondaryColour.themeAccent.rawValue
                ),
            ],
            lastOpenedBrandIDRaw: BrandID.redBull.rawValue,
            startupModeRaw: AppStartupMode.lastBrand.rawValue
        )
        let layout = FridgeLayoutDocument(placements: [
            FridgePlacement(brandIDRaw: BrandID.monsterEnergy.rawValue, shelf: 0, slot: 0),
            FridgePlacement(brandIDRaw: BrandID.redBull.rawValue, shelf: 0, slot: 1),
        ])
        let history = AchievementNotificationHistoryDocument(
            version: AchievementNotificationHistoryDocument.currentVersion,
            handledIdentities: [
                .global(achievementIDRaw: "global-fixture"),
                .brand(achievementIDRaw: "monster-fixture", brandID: .monsterEnergy),
                .brand(achievementIDRaw: "red-bull-fixture", brandID: .redBull),
            ]
        )
        return TwoBrandFixture(
            cans: [monster, redBull],
            tags: [monsterFlavour, redBullFlavour, monsterSpecial, redBullSpecial],
            packs: [monsterExpedition.pack, redBullExpedition.pack],
            associations: [monsterExpedition.association, redBullExpedition.association],
            preferences: preferences,
            layout: layout,
            history: history
        )
    }

    private func makeExpedition(
        brandID: BrandID,
        title: String,
        targetBackupID: UUID,
        fixedDate: Date,
        instanceID: UUID = UUID()
    ) -> (pack: ExpeditionPack, association: GlobalDrinkAssociation) {
        let drinkID = title.replacingOccurrences(of: " ", with: "-").lowercased()
        let globalKey = "\(brandID.rawValue):\(drinkID)"
        let item = ExpeditionItem(
            itemID: drinkID,
            globalDrinkKey: globalKey,
            brandIDRaw: brandID.rawValue,
            canonicalName: title,
            brand: title,
            aliases: [],
            availability: "current",
            rarity: "common",
            priority: 1,
            bestStores: [],
            itemNotes: "",
            originalOrder: 0
        )
        let pack = ExpeditionPack(
            instanceID: instanceID,
            packID: "\(brandID.rawValue)-fixture",
            brandIDRaw: brandID.rawValue,
            packType: .custom,
            title: title,
            countryOrRegion: "United Kingdom",
            lastUpdated: fixedDate,
            sourceNotes: "Test fixture",
            importedAt: fixedDate,
            isActive: true,
            items: [item]
        )
        let association = GlobalDrinkAssociation(
            updatedAt: fixedDate,
            globalDrinkKey: globalKey,
            brandIDRaw: brandID.rawValue,
            targetDrinkBackupID: targetBackupID,
            lastKnownDrinkName: title,
            source: .manual
        )
        return (pack, association)
    }

    private func makeSplitIdentityExpedition(
        ownerBrandID: BrandID,
        sourceBrandID: BrandID,
        title: String,
        targetCan: Can? = nil,
        fixedDate: Date,
        instanceID: UUID = UUID()
    ) -> (pack: ExpeditionPack, association: GlobalDrinkAssociation) {
        let drinkID = title.replacingOccurrences(of: " ", with: "-").lowercased()
        let globalKey = "\(sourceBrandID.rawValue):\(drinkID)"
        let item = ExpeditionItem(
            itemID: drinkID,
            globalDrinkKey: globalKey,
            brandIDRaw: ownerBrandID.rawValue,
            canonicalName: title,
            brand: title,
            aliases: [],
            availability: "current",
            rarity: "common",
            priority: 1,
            bestStores: [],
            itemNotes: "",
            originalOrder: 0
        )
        let pack = ExpeditionPack(
            instanceID: instanceID,
            packID: "\(sourceBrandID.rawValue):fixture",
            brandIDRaw: ownerBrandID.rawValue,
            packType: .custom,
            title: title,
            countryOrRegion: "United Kingdom",
            lastUpdated: fixedDate,
            sourceNotes: "Split identity test fixture",
            importedAt: fixedDate,
            isActive: true,
            items: [item]
        )
        let association = GlobalDrinkAssociation(
            updatedAt: fixedDate,
            globalDrinkKey: globalKey,
            brandIDRaw: ownerBrandID.rawValue,
            targetDrinkBackupID: targetCan?.backupID,
            targetCanSyncID: targetCan?.syncID,
            lastKnownDrinkName: title,
            source: .manual,
            requiresResolution: targetCan == nil,
            targetCan: targetCan
        )
        return (pack, association)
    }

    private func makeAppSettings() -> BackupAppSettings {
        BackupAppSettings(
            defaultEstimatedPrice: 2.5,
            defaultSizeRaw: CanSize.ml500.rawValue,
            globalThemeRaw: "classic-sipped",
            themeModeRaw: SippedThemeMode.constant.rawValue,
            appearanceModeRaw: SippedAppearanceMode.system.rawValue,
            fridgeHomeStyleRaw: FridgeHomeStyle.display.rawValue,
            detailHeaderLayoutRaw: DrinkDetailHeaderLayout.fullHero.rawValue,
            reduceBackgroundMotion: false,
            imageTintEnabled: true,
            imageTintIntensity: 0.25,
            collectionShelfViewEnabled: true,
            collectionShelfFavouriteColourRaw: "green",
            showFlavourTagCloud: true,
            normalAchievementNotificationsEnabled: true,
            sillyAchievementNotificationsEnabled: false,
            homeBaseLocationID: ""
        )
    }

    private func analyse(
        snapshot: CollectionExporter.Snapshot,
        existingCans: [Can],
        existingExpeditionPacks: [ExpeditionPack] = [],
        existingExpeditionAssociations: [GlobalDrinkAssociation] = [],
        version: Int = CollectionExporter.currentVersion
    ) throws -> BackupRestoreAnalysis {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("multi-brand-contract-\(UUID().uuidString).zip")
        try CollectionExporter.makeZipData(snapshot: snapshot, version: version)
            .write(to: url, options: .atomic)
        defer { try? FileManager.default.removeItem(at: url) }
        return try BackupRestorer.analyze(
            at: url,
            existingCans: existingCans,
            existingExpeditionPacks: existingExpeditionPacks,
            existingExpeditionAssociations: existingExpeditionAssociations
        )
    }

    private func analyse(export source: CollectionExport) throws -> BackupRestoreAnalysis {
        var export = source
        export.backupScope = export.backupScope ?? BackupExportScope(kind: .completeApp)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("multi-brand-export-\(UUID().uuidString).zip")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        // Direct model fixtures still pass through the same ZIP envelope as production restore.
        let data = try StoredZipArchive.makeData(
            entries: [("collection.json", try encoder.encode(export))]
        )
        try data.write(to: url, options: .atomic)
        defer { try? FileManager.default.removeItem(at: url) }
        return try BackupRestorer.analyze(at: url, existingCans: [])
    }

    private func writeZip(_ data: Data) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("multi-brand-duplicate-\(UUID().uuidString).zip")
        try data.write(to: url, options: .atomic)
        return url
    }

    private func makeContainer() throws -> ModelContainer {
        let schema = Schema([
            Can.self,
            Tag.self,
            ExpeditionPack.self,
            ExpeditionItem.self,
            GlobalDrinkAssociation.self,
        ])
        return try ModelContainer(
            for: schema,
            configurations: [
                // Contract fixtures must never infer CloudKit from the host app's entitlements.
                ModelConfiguration(
                    nil,
                    schema: schema,
                    isStoredInMemoryOnly: true,
                    allowsSave: true,
                    groupContainer: .none,
                    cloudKitDatabase: .none
                )
            ]
        )
    }
}
