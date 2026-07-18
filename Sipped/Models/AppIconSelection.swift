import Combine
import Foundation
import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// A stable, open identifier keeps saved icon choices readable even when a newer build adds an
/// icon that the current build does not yet recognise.
struct AppIconID: RawRepresentable, Codable, Hashable, Sendable {
    let rawValue: String

    init(rawValue: String) {
        self.rawValue = rawValue
    }

    static let defaultIcon = AppIconID(rawValue: "default")
    static let classicGreen = AppIconID(rawValue: "classic-green")
    static let cobaltBlue = AppIconID(rawValue: "cobalt-blue")
    static let violet = AppIconID(rawValue: "violet")
    static let berryPink = AppIconID(rawValue: "berry-pink")
    static let citrusOrange = AppIconID(rawValue: "citrus-orange")
    static let cherryRed = AppIconID(rawValue: "cherry-red")
    static let monochrome = AppIconID(rawValue: "monochrome")
    static let glassFridge = AppIconID(rawValue: "glass-fridge")
}

/// Immutable icon metadata is deliberately independent from brands and themes. Icon selection is
/// a local, per-device preference and is therefore not included in Sipped backup documents.
struct AppIconDefinition: Identifiable, Hashable, Sendable {
    let id: AppIconID
    let title: String
    let alternateIconName: String?
    let previewAssetName: String
}

enum AppIconCatalogue {
    static let definitions: [AppIconDefinition] = [
        AppIconDefinition(
            id: .defaultIcon,
            title: "Default",
            alternateIconName: nil,
            previewAssetName: "AppIconDefaultPreview"
        ),
        AppIconDefinition(
            id: .classicGreen,
            title: "Classic Green",
            alternateIconName: "AppIconClassicGreen",
            previewAssetName: "AppIconClassicGreenPreview"
        ),
        AppIconDefinition(
            id: .cobaltBlue,
            title: "Cobalt Blue",
            alternateIconName: "AppIconCobaltBlue",
            previewAssetName: "AppIconCobaltBluePreview"
        ),
        AppIconDefinition(
            id: .violet,
            title: "Violet",
            alternateIconName: "AppIconViolet",
            previewAssetName: "AppIconVioletPreview"
        ),
        AppIconDefinition(
            id: .berryPink,
            title: "Berry Pink",
            alternateIconName: "AppIconBerryPink",
            previewAssetName: "AppIconBerryPinkPreview"
        ),
        AppIconDefinition(
            id: .citrusOrange,
            title: "Citrus Orange",
            alternateIconName: "AppIconCitrusOrange",
            previewAssetName: "AppIconCitrusOrangePreview"
        ),
        AppIconDefinition(
            id: .cherryRed,
            title: "Cherry Red",
            alternateIconName: "AppIconCherryRed",
            previewAssetName: "AppIconCherryRedPreview"
        ),
        AppIconDefinition(
            id: .monochrome,
            title: "Monochrome",
            alternateIconName: "AppIconMonochrome",
            previewAssetName: "AppIconMonochromePreview"
        ),
        AppIconDefinition(
            id: .glassFridge,
            title: "Glass Fridge",
            alternateIconName: "AppIconGlassFridge",
            previewAssetName: "AppIconGlassFridgePreview"
        ),
    ]

    static func definition(for id: AppIconID) -> AppIconDefinition? {
        definitions.first { $0.id == id }
    }

    static func definition(forAlternateIconName name: String?) -> AppIconDefinition {
        // A nil system name is Apple's representation of the primary app icon.
        guard let name else { return definitions[0] }
        return definitions.first { $0.alternateIconName == name } ?? definitions[0]
    }
}

enum AppIconPlatformMode: Sendable {
    case systemManaged
    case temporaryDock
    case unavailable
}

@MainActor
protocol AppIconApplying: AnyObject {
    var mode: AppIconPlatformMode { get }
    var supportsSelection: Bool { get }
    var currentAlternateIconName: String? { get }

    func apply(_ definition: AppIconDefinition) async throws
}

enum AppIconSelectionError: LocalizedError {
    case unsupported
    case missingPreview(String)

    var errorDescription: String? {
        switch self {
        case .unsupported:
            "App icon selection is not available on this device."
        case .missingPreview(let name):
            "The \(name) icon artwork could not be loaded."
        }
    }
}

/// The live adapter contains the only platform-specific icon calls. The controller can therefore
/// be tested without presenting UIKit's system confirmation or changing the developer's Dock.
@MainActor
final class LiveAppIconApplier: AppIconApplying {
    var mode: AppIconPlatformMode {
        #if os(iOS)
        .systemManaged
        #elseif os(macOS)
        .temporaryDock
        #else
        .unavailable
        #endif
    }

    var supportsSelection: Bool {
        #if os(iOS)
        UIApplication.shared.supportsAlternateIcons
        #elseif os(macOS)
        true
        #else
        false
        #endif
    }

    var currentAlternateIconName: String? {
        #if os(iOS)
        UIApplication.shared.alternateIconName
        #else
        nil
        #endif
    }

    func apply(_ definition: AppIconDefinition) async throws {
        guard supportsSelection else {
            throw AppIconSelectionError.unsupported
        }

        #if os(iOS)
        // UIKit owns the home-screen icon. Awaiting its completion is essential: publishing or
        // saving before this callback would leave Settings out of sync after a system rejection.
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            UIApplication.shared.setAlternateIconName(definition.alternateIconName) { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: ())
                }
            }
        }
        #elseif os(macOS)
        if definition.id == .defaultIcon {
            // nil restores the bundle icon. AppKit documents applicationIconImage as temporary,
            // so Sipped reapplies a non-default selection on every process launch.
            NSApplication.shared.applicationIconImage = nil
        } else {
            guard let image = NSImage(named: NSImage.Name(definition.previewAssetName)) else {
                throw AppIconSelectionError.missingPreview(definition.title)
            }
            NSApplication.shared.applicationIconImage = image
        }
        #else
        throw AppIconSelectionError.unsupported
        #endif
    }
}

@MainActor
final class AppIconSelectionController: ObservableObject {
    static let storageKey = "selectedSippedAppIconID"

    @Published private(set) var selectedIconID: AppIconID
    @Published private(set) var isApplying = false
    @Published private(set) var errorMessage: String?

    let applier: any AppIconApplying
    private let defaults: UserDefaults
    private var didRestoreAtLaunch = false

    init(
        defaults: UserDefaults = .standard,
        applier: (any AppIconApplying)? = nil
    ) {
        self.defaults = defaults
        // Constructing the live adapter inside this main-actor initializer avoids evaluating a
        // main-actor default argument from an otherwise nonisolated call site.
        self.applier = applier ?? LiveAppIconApplier()

        let storedID = AppIconID(
            rawValue: defaults.string(forKey: Self.storageKey) ?? AppIconID.defaultIcon.rawValue
        )
        // Unknown future IDs remain untouched in UserDefaults and resolve visually to Default.
        selectedIconID = AppIconCatalogue.definition(for: storedID)?.id ?? .defaultIcon
    }

    var selectedDefinition: AppIconDefinition {
        AppIconCatalogue.definition(for: selectedIconID) ?? AppIconCatalogue.definitions[0]
    }

    var mode: AppIconPlatformMode { applier.mode }
    var supportsSelection: Bool { applier.supportsSelection }

    func restoreAtLaunch() async {
        guard !didRestoreAtLaunch else { return }
        didRestoreAtLaunch = true

        switch applier.mode {
        case .systemManaged:
            // iOS is authoritative because users can restore the primary icon outside Sipped by
            // reinstalling the app. Reconciliation does not rewrite storage until a new choice succeeds.
            selectedIconID = AppIconCatalogue.definition(
                forAlternateIconName: applier.currentAlternateIconName
            ).id
        case .temporaryDock:
            // AppKit's icon is process-local, so reapply the saved resolved definition each launch.
            do {
                try await applier.apply(selectedDefinition)
                errorMessage = nil
            } catch {
                errorMessage = error.localizedDescription
            }
        case .unavailable:
            break
        }
    }

    func select(_ definition: AppIconDefinition) async {
        guard !isApplying, definition.id != selectedIconID else { return }
        guard applier.supportsSelection else {
            errorMessage = AppIconSelectionError.unsupported.localizedDescription
            return
        }

        isApplying = true
        errorMessage = nil
        defer { isApplying = false }

        do {
            try await applier.apply(definition)
            // State and persistence change only after the platform confirms success.
            selectedIconID = definition.id
            defaults.set(definition.id.rawValue, forKey: Self.storageKey)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
