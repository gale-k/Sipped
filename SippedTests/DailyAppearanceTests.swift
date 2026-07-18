import XCTest
@testable import Sipped

@MainActor
final class DailyAppearanceTests: XCTestCase {
    func testEnablingCreatesStableBundleWithoutOverwritingManualPreferences() throws {
        let fixture = try makeFixture()
        defer { fixture.defaults.removePersistentDomain(forName: fixture.suiteName) }
        fixture.defaults.set(SippedAppTheme.berry.rawValue, forKey: SippedAppTheme.storageKey)
        fixture.defaults.set(
            DrinkDetailHeaderLayout.compact.rawValue,
            forKey: DrinkDetailHeaderLayout.storageKey
        )

        let controller = makeController(defaults: fixture.defaults, now: fixture.firstDay)
        controller.setEnabled(true)
        let firstBundle = try XCTUnwrap(controller.currentBundle)
        controller.refresh()

        XCTAssertEqual(controller.currentBundle, firstBundle)
        XCTAssertEqual(
            fixture.defaults.string(forKey: SippedAppTheme.storageKey),
            SippedAppTheme.berry.rawValue
        )
        XCTAssertEqual(
            fixture.defaults.string(forKey: DrinkDetailHeaderLayout.storageKey),
            DrinkDetailHeaderLayout.compact.rawValue
        )
    }

    func testNewLocalDayAvoidsImmediateRepeatAndRevisitedDayReusesItsBundle() throws {
        let fixture = try makeFixture()
        defer { fixture.defaults.removePersistentDomain(forName: fixture.suiteName) }
        let controller = makeController(defaults: fixture.defaults, now: fixture.firstDay)
        controller.setEnabled(true)
        let firstBundle = try XCTUnwrap(controller.currentBundle)

        controller.refresh(now: fixture.secondDay, calendar: fixture.calendar)
        let secondBundle = try XCTUnwrap(controller.currentBundle)
        XCTAssertNotEqual(secondBundle.fingerprint, firstBundle.fingerprint)

        controller.refresh(now: fixture.firstDay, calendar: fixture.calendar)
        XCTAssertEqual(controller.currentBundle, firstBundle)
    }

    func testShuffleChangesTodayButDisablingRestoresManualEffectiveValues() throws {
        let fixture = try makeFixture()
        defer { fixture.defaults.removePersistentDomain(forName: fixture.suiteName) }
        let controller = makeController(defaults: fixture.defaults, now: fixture.firstDay)
        controller.setEnabled(true)
        let original = try XCTUnwrap(controller.currentBundle)

        controller.shuffleToday()
        XCTAssertNotEqual(controller.currentBundle?.fingerprint, original.fingerprint)

        controller.setEnabled(false)
        XCTAssertFalse(controller.environmentValue.isEnabled)
        XCTAssertEqual(
            controller.environmentValue.effectiveThemeRaw(manual: SippedAppTheme.grape.rawValue),
            SippedAppTheme.grape.rawValue
        )
    }

    func testIncreasedContrastOnlyGeneratesAuditedHighContrastTheme() throws {
        let fixture = try makeFixture()
        defer { fixture.defaults.removePersistentDomain(forName: fixture.suiteName) }
        let controller = makeController(defaults: fixture.defaults, now: fixture.firstDay)

        controller.setEnabled(
            true,
            profile: DailyAppearanceAccessibilityProfile(increasedContrast: true)
        )

        XCTAssertEqual(controller.currentBundle?.themeRaw, SippedAppTheme.highContrast.rawValue)
    }

    func testMalformedStoredBundleRegeneratesSafely() throws {
        let fixture = try makeFixture()
        defer { fixture.defaults.removePersistentDomain(forName: fixture.suiteName) }
        let invalid = DailyAppearanceBundle(
            dayKey: DailyAppearanceController.dayKey(
                for: fixture.firstDay,
                calendar: fixture.calendar
            ),
            themeRaw: "retired-theme",
            detailHeaderLayoutRaw: "retired-header",
            collectionShelfViewEnabled: true,
            collectionShelfFavouriteColourRaw: "retired-colour",
            generatedAt: fixture.firstDay
        )
        fixture.defaults.set(true, forKey: DailyAppearanceController.enabledStorageKey)
        fixture.defaults.set(
            try JSONEncoder().encode(DailyAppearanceStoredState(recentBundles: [invalid])),
            forKey: DailyAppearanceController.stateStorageKey
        )

        let controller = makeController(defaults: fixture.defaults, now: fixture.firstDay)
        let regenerated = try XCTUnwrap(controller.currentBundle)

        XCTAssertNotEqual(regenerated.fingerprint, invalid.fingerprint)
        XCTAssertTrue(
            DailyAppearanceCompatibility.isValid(regenerated, profile: .standard)
        )
    }

    private func makeController(defaults: UserDefaults, now: Date) -> DailyAppearanceController {
        DailyAppearanceController(
            defaults: defaults,
            nowProvider: { now },
            calendarProvider: { self.fixedCalendar },
            indexSelector: { _ in 0 }
        )
    }

    private var fixedCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private func makeFixture() throws -> (
        defaults: UserDefaults,
        suiteName: String,
        calendar: Calendar,
        firstDay: Date,
        secondDay: Date
    ) {
        let suiteName = "DailyAppearanceTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        let calendar = fixedCalendar
        let firstDay = try XCTUnwrap(
            calendar.date(from: DateComponents(year: 2026, month: 7, day: 18, hour: 12))
        )
        let secondDay = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: firstDay))
        return (defaults, suiteName, calendar, firstDay, secondDay)
    }
}
