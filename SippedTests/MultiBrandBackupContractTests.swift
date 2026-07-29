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
        let suiteName = "MultiBrandBackupContractTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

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
        let suiteName = "MultiBrandBackupFridgeStyleTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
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
        let suiteName = "MultiBrandBackupHistoryTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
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
        existingExpeditionPacks: [ExpeditionPack] = []
    ) throws -> BackupRestoreAnalysis {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("multi-brand-contract-\(UUID().uuidString).zip")
        try CollectionExporter.makeZipData(snapshot: snapshot).write(to: url, options: .atomic)
        defer { try? FileManager.default.removeItem(at: url) }
        return try BackupRestorer.analyze(
            at: url,
            existingCans: existingCans,
            existingExpeditionPacks: existingExpeditionPacks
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
