import Foundation
import SwiftUI
import Combine

// A daily bundle stores stable identifiers rather than view types or colours. This keeps the
// persisted contract portable across iOS and macOS and lets renamed or retired options fail safe.
struct DailyAppearanceBundle: Codable, Equatable, Identifiable {
    let dayKey: String
    let themeRaw: String
    let detailHeaderLayoutRaw: String
    let collectionShelfViewEnabled: Bool
    let collectionShelfFavouriteColourRaw: String?
    let generatedAt: Date

    var id: String { dayKey }

    var fingerprint: String {
        [
            themeRaw,
            detailHeaderLayoutRaw,
            collectionShelfViewEnabled ? "shelf" : "grid",
            collectionShelfFavouriteColourRaw ?? "none",
        ].joined(separator: "|")
    }

    var summary: String {
        let theme = SippedAppTheme(rawValue: themeRaw)?.title ?? SippedAppTheme.classic.title
        let header = DrinkDetailHeaderLayout(rawValue: detailHeaderLayoutRaw)?.title
            ?? DrinkDetailHeaderLayout.fullHero.title
        let shelf = collectionShelfViewEnabled ? "Collection Shelf" : "Collection Grid"
        let favourite = collectionShelfFavouriteColourRaw
            .flatMap(CollectionShelfFavouriteColour.init(rawValue:))?.title

        return [theme, header, shelf, favourite.map { "\($0) Favourites" }]
            .compactMap { $0 }
            .joined(separator: " · ")
    }
}

// Recent days are retained so a timezone change that revisits an earlier local date reuses that
// date's bundle instead of rapidly generating several different appearances.
struct DailyAppearanceStoredState: Codable, Equatable {
    var recentBundles: [DailyAppearanceBundle]
}

struct DailyAppearanceAccessibilityProfile: Equatable {
    var increasedContrast: Bool

    nonisolated static let standard = DailyAppearanceAccessibilityProfile(increasedContrast: false)
}

enum DailyAppearanceCompatibility {
    static func isValid(
        _ bundle: DailyAppearanceBundle,
        profile: DailyAppearanceAccessibilityProfile
    ) -> Bool {
        guard let theme = SippedAppTheme(rawValue: bundle.themeRaw),
              SippedAppTheme.selectableCases.contains(theme),
              DrinkDetailHeaderLayout(rawValue: bundle.detailHeaderLayoutRaw) != nil else {
            return false
        }

        // Increased Contrast receives the dedicated audited palette. The shelf itself already
        // substitutes opaque surfaces when Reduce Transparency or Differentiate Without Colour is on.
        if profile.increasedContrast, theme != .highContrast {
            return false
        }

        if bundle.collectionShelfViewEnabled {
            return bundle.collectionShelfFavouriteColourRaw
                .flatMap(CollectionShelfFavouriteColour.init(rawValue:)) != nil
        }
        return bundle.collectionShelfFavouriteColourRaw == nil
    }

    static func candidates(
        dayKey: String,
        generatedAt: Date,
        profile: DailyAppearanceAccessibilityProfile
    ) -> [DailyAppearanceBundle] {
        var result: [DailyAppearanceBundle] = []

        for theme in SippedAppTheme.selectableCases {
            for header in DrinkDetailHeaderLayout.allCases {
                let grid = DailyAppearanceBundle(
                    dayKey: dayKey,
                    themeRaw: theme.rawValue,
                    detailHeaderLayoutRaw: header.rawValue,
                    collectionShelfViewEnabled: false,
                    collectionShelfFavouriteColourRaw: nil,
                    generatedAt: generatedAt
                )
                if isValid(grid, profile: profile) { result.append(grid) }

                for colour in CollectionShelfFavouriteColour.allCases {
                    let shelf = DailyAppearanceBundle(
                        dayKey: dayKey,
                        themeRaw: theme.rawValue,
                        detailHeaderLayoutRaw: header.rawValue,
                        collectionShelfViewEnabled: true,
                        collectionShelfFavouriteColourRaw: colour.rawValue,
                        generatedAt: generatedAt
                    )
                    if isValid(shelf, profile: profile) { result.append(shelf) }
                }
            }
        }
        return result
    }

    static func safeDefault(dayKey: String, generatedAt: Date) -> DailyAppearanceBundle {
        DailyAppearanceBundle(
            dayKey: dayKey,
            themeRaw: SippedAppTheme.classic.rawValue,
            detailHeaderLayoutRaw: DrinkDetailHeaderLayout.fullHero.rawValue,
            collectionShelfViewEnabled: false,
            collectionShelfFavouriteColourRaw: nil,
            generatedAt: generatedAt
        )
    }
}

struct DailyAppearanceEnvironmentValue: Equatable {
    let isEnabled: Bool
    let bundle: DailyAppearanceBundle?

    static let disabled = DailyAppearanceEnvironmentValue(isEnabled: false, bundle: nil)

    func effectiveThemeRaw(manual: String) -> String {
        isEnabled ? (bundle?.themeRaw ?? manual) : manual
    }

    func effectiveDetailHeaderRaw(manual: String) -> String {
        isEnabled ? (bundle?.detailHeaderLayoutRaw ?? manual) : manual
    }

    func effectiveShelfEnabled(manual: Bool) -> Bool {
        isEnabled ? (bundle?.collectionShelfViewEnabled ?? manual) : manual
    }

    func effectiveFavouriteColourRaw(manual: String) -> String {
        guard isEnabled, bundle?.collectionShelfViewEnabled == true else { return manual }
        return bundle?.collectionShelfFavouriteColourRaw ?? manual
    }
}

private struct DailyAppearanceEnvironmentKey: EnvironmentKey {
    static let defaultValue = DailyAppearanceEnvironmentValue.disabled
}

extension EnvironmentValues {
    var dailyAppearance: DailyAppearanceEnvironmentValue {
        get { self[DailyAppearanceEnvironmentKey.self] }
        set { self[DailyAppearanceEnvironmentKey.self] = newValue }
    }
}

@MainActor
final class DailyAppearanceController: ObservableObject {
    static let enabledStorageKey = "dailyAppearanceEnabled"
    static let stateStorageKey = "dailyAppearanceState"

    @Published private(set) var isEnabled: Bool
    @Published private(set) var currentBundle: DailyAppearanceBundle?

    private let defaults: UserDefaults
    private let nowProvider: () -> Date
    private let calendarProvider: () -> Calendar
    private let indexSelector: (Int) -> Int
    private var recentBundles: [DailyAppearanceBundle]

    init(
        defaults: UserDefaults = .standard,
        nowProvider: @escaping () -> Date = Date.init,
        calendarProvider: @escaping () -> Calendar = { .autoupdatingCurrent },
        indexSelector: @escaping (Int) -> Int = { upperBound in
            Int.random(in: 0..<max(upperBound, 1))
        }
    ) {
        self.defaults = defaults
        self.nowProvider = nowProvider
        self.calendarProvider = calendarProvider
        self.indexSelector = indexSelector
        isEnabled = defaults.bool(forKey: Self.enabledStorageKey)

        if let data = defaults.data(forKey: Self.stateStorageKey),
           let state = try? JSONDecoder().decode(DailyAppearanceStoredState.self, from: data) {
            recentBundles = state.recentBundles
        } else {
            recentBundles = []
        }
        currentBundle = nil

        if isEnabled {
            refresh()
        }
    }

    var environmentValue: DailyAppearanceEnvironmentValue {
        DailyAppearanceEnvironmentValue(isEnabled: isEnabled, bundle: currentBundle)
    }

    func setEnabled(
        _ enabled: Bool,
        profile: DailyAppearanceAccessibilityProfile = .standard
    ) {
        guard enabled != isEnabled else { return }
        isEnabled = enabled
        defaults.set(enabled, forKey: Self.enabledStorageKey)

        if enabled {
            refresh(profile: profile)
        } else {
            // The bundle stays cached for history, but effective values immediately return to the
            // untouched manual keys as soon as this published flag becomes false.
            if currentBundle != nil { currentBundle = nil }
        }
    }

    func refresh(
        now: Date? = nil,
        calendar: Calendar? = nil,
        profile: DailyAppearanceAccessibilityProfile = .standard
    ) {
        guard isEnabled else {
            // @Published emits even for nil-to-nil assignments. Avoiding that no-op publication is
            // important at launch because it otherwise rebuilds the root NavigationStack mid-mount.
            if currentBundle != nil { currentBundle = nil }
            return
        }

        let date = now ?? nowProvider()
        let activeCalendar = calendar ?? calendarProvider()
        let key = Self.dayKey(for: date, calendar: activeCalendar)

        if let saved = recentBundles.first(where: { $0.dayKey == key }),
           DailyAppearanceCompatibility.isValid(saved, profile: profile) {
            // Move a revisited local date to the front so process-wide theme resolution and the
            // controller agree after timezone changes.
            recentBundles.removeAll { $0.dayKey == key }
            recentBundles.insert(saved, at: 0)
            if currentBundle != saved { currentBundle = saved }
            persistState()
            return
        }

        generateBundle(dayKey: key, generatedAt: date, profile: profile, shuffling: false)
    }

    func shuffleToday(
        now: Date? = nil,
        calendar: Calendar? = nil,
        profile: DailyAppearanceAccessibilityProfile = .standard
    ) {
        guard isEnabled else { return }
        let date = now ?? nowProvider()
        let activeCalendar = calendar ?? calendarProvider()
        generateBundle(
            dayKey: Self.dayKey(for: date, calendar: activeCalendar),
            generatedAt: date,
            profile: profile,
            shuffling: true
        )
    }

    func reloadFromDefaults(profile: DailyAppearanceAccessibilityProfile = .standard) {
        let restoredEnabled = defaults.bool(forKey: Self.enabledStorageKey)
        if isEnabled != restoredEnabled { isEnabled = restoredEnabled }
        if let data = defaults.data(forKey: Self.stateStorageKey),
           let state = try? JSONDecoder().decode(DailyAppearanceStoredState.self, from: data) {
            recentBundles = state.recentBundles
        } else {
            recentBundles = []
        }
        refresh(profile: profile)
    }

    func reset() {
        defaults.removeObject(forKey: Self.enabledStorageKey)
        resetGeneratedState()
    }

    func resetGeneratedState() {
        // The settings reset has already committed the portable enablement choice, while cached
        // daily bundles belong only to this device.
        if isEnabled { isEnabled = false }
        if currentBundle != nil { currentBundle = nil }
        recentBundles = []
        defaults.removeObject(forKey: Self.stateStorageKey)
    }

    private func generateBundle(
        dayKey: String,
        generatedAt: Date,
        profile: DailyAppearanceAccessibilityProfile,
        shuffling: Bool
    ) {
        let previousFingerprint = shuffling
            ? currentBundle?.fingerprint
            : recentBundles.first(where: { $0.dayKey != dayKey })?.fingerprint
        let allCandidates = DailyAppearanceCompatibility.candidates(
            dayKey: dayKey,
            generatedAt: generatedAt,
            profile: profile
        )
        let alternatives = allCandidates.filter { $0.fingerprint != previousFingerprint }
        let pool = alternatives.isEmpty ? allCandidates : alternatives
        let selected: DailyAppearanceBundle

        if pool.isEmpty {
            selected = DailyAppearanceCompatibility.safeDefault(
                dayKey: dayKey,
                generatedAt: generatedAt
            )
        } else {
            let requestedIndex = indexSelector(pool.count)
            let safeIndex = requestedIndex == .min ? 0 : abs(requestedIndex)
            let index = safeIndex % pool.count
            selected = pool[index]
        }

        recentBundles.removeAll { $0.dayKey == dayKey }
        recentBundles.insert(selected, at: 0)
        recentBundles = Array(recentBundles.prefix(7))
        if currentBundle != selected { currentBundle = selected }
        persistState()
    }

    private func persistState() {
        guard let data = try? JSONEncoder().encode(
            DailyAppearanceStoredState(recentBundles: recentBundles)
        ) else { return }
        defaults.set(data, forKey: Self.stateStorageKey)
    }

    static func dayKey(for date: Date, calendar: Calendar) -> String {
        let components = calendar.dateComponents([.era, .year, .month, .day], from: date)
        // Split each optional component explicitly to keep this date-boundary path cheap for the
        // Swift type checker as the app's strict-concurrency settings evolve.
        let era = String(components.era ?? 0)
        let year = String(components.year ?? 0)
        let month = String(components.month ?? 0)
        let day = String(components.day ?? 0)
        return "\(calendar.identifier)-\(era)-\(year)-\(month)-\(day)"
    }

    static func effectiveThemeRaw(defaults: UserDefaults = SippedProcessDefaults.current) -> String? {
        guard defaults.bool(forKey: enabledStorageKey),
              let data = defaults.data(forKey: stateStorageKey),
              let state = try? JSONDecoder().decode(DailyAppearanceStoredState.self, from: data)
        else { return nil }
        let activeDayKey = dayKey(for: Date(), calendar: .autoupdatingCurrent)
        return state.recentBundles.first(where: { $0.dayKey == activeDayKey })?.themeRaw
    }
}
