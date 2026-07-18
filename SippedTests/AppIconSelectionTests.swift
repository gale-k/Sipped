import XCTest
#if os(macOS)
import AppKit
#endif

@testable import Sipped

final class AppIconSelectionTests: XCTestCase {
    func testCatalogueContainsNineOrderedUniqueIcons() {
        XCTAssertEqual(
            AppIconCatalogue.definitions.map(\.id),
            [
                .defaultIcon, .classicGreen, .cobaltBlue, .violet,
                .berryPink, .citrusOrange, .cherryRed, .monochrome, .glassFridge,
            ]
        )
        XCTAssertEqual(Set(AppIconCatalogue.definitions.map(\.id)).count, 9)
        XCTAssertEqual(
            Set(AppIconCatalogue.definitions.compactMap(\.alternateIconName)).count,
            8
        )
        XCTAssertNil(AppIconCatalogue.definitions[0].alternateIconName)
    }

    func testAppIconIDPreservesUnknownRawValues() throws {
        let future = AppIconID(rawValue: "future-icon")
        let encoded = try JSONEncoder().encode(future)

        XCTAssertEqual(try JSONDecoder().decode(AppIconID.self, from: encoded), future)
        XCTAssertNil(AppIconCatalogue.definition(for: future))
    }

    @MainActor
    func testUnknownStoredIDResolvesToDefaultWithoutRewritingStorage() {
        withDefaults { defaults in
            defaults.set("future-icon", forKey: AppIconSelectionController.storageKey)
            let controller = AppIconSelectionController(
                defaults: defaults,
                applier: TestAppIconApplier(mode: .temporaryDock)
            )

            XCTAssertEqual(controller.selectedIconID, .defaultIcon)
            XCTAssertEqual(
                defaults.string(forKey: AppIconSelectionController.storageKey),
                "future-icon"
            )
        }
    }

    @MainActor
    func testSelectionPublishesAndPersistsOnlyAfterPlatformSuccess() async {
        await withAsyncDefaults { defaults in
            let applier = TestAppIconApplier(mode: .systemManaged, suspendsApplication: true)
            let controller = AppIconSelectionController(defaults: defaults, applier: applier)
            let cobalt = try! XCTUnwrap(AppIconCatalogue.definition(for: .cobaltBlue))

            let task = Task { await controller.select(cobalt) }
            await Task.yield()

            XCTAssertTrue(controller.isApplying)
            XCTAssertEqual(controller.selectedIconID, .defaultIcon)
            XCTAssertNil(defaults.string(forKey: AppIconSelectionController.storageKey))

            applier.completeApplication()
            await task.value

            XCTAssertFalse(controller.isApplying)
            XCTAssertEqual(controller.selectedIconID, .cobaltBlue)
            XCTAssertEqual(
                defaults.string(forKey: AppIconSelectionController.storageKey),
                AppIconID.cobaltBlue.rawValue
            )
        }
    }

    @MainActor
    func testFailurePreservesPublishedAndStoredSelection() async {
        await withAsyncDefaults { defaults in
            defaults.set(AppIconID.violet.rawValue, forKey: AppIconSelectionController.storageKey)
            let applier = TestAppIconApplier(mode: .systemManaged)
            applier.applicationError = TestFailure.rejected
            let controller = AppIconSelectionController(defaults: defaults, applier: applier)
            let berry = try! XCTUnwrap(AppIconCatalogue.definition(for: .berryPink))

            await controller.select(berry)

            XCTAssertEqual(controller.selectedIconID, .violet)
            XCTAssertEqual(
                defaults.string(forKey: AppIconSelectionController.storageKey),
                AppIconID.violet.rawValue
            )
            XCTAssertEqual(controller.errorMessage, TestFailure.rejected.localizedDescription)
        }
    }

    @MainActor
    func testConcurrentSelectionIsIgnoredWhileApplicationIsPending() async {
        await withAsyncDefaults { defaults in
            let applier = TestAppIconApplier(mode: .systemManaged, suspendsApplication: true)
            let controller = AppIconSelectionController(defaults: defaults, applier: applier)
            let green = try! XCTUnwrap(AppIconCatalogue.definition(for: .classicGreen))
            let orange = try! XCTUnwrap(AppIconCatalogue.definition(for: .citrusOrange))

            let first = Task { await controller.select(green) }
            await Task.yield()
            await controller.select(orange)

            XCTAssertEqual(applier.appliedIDs, [.classicGreen])
            applier.completeApplication()
            await first.value
            XCTAssertEqual(controller.selectedIconID, .classicGreen)
        }
    }

    @MainActor
    func testSystemManagedLaunchReconcilesFromActualUIKitName() async {
        await withAsyncDefaults { defaults in
            defaults.set(AppIconID.classicGreen.rawValue, forKey: AppIconSelectionController.storageKey)
            let applier = TestAppIconApplier(
                mode: .systemManaged,
                currentAlternateIconName: "AppIconBerryPink"
            )
            let controller = AppIconSelectionController(defaults: defaults, applier: applier)

            await controller.restoreAtLaunch()

            XCTAssertEqual(controller.selectedIconID, .berryPink)
            XCTAssertTrue(applier.appliedIDs.isEmpty)
        }
    }

    @MainActor
    func testTemporaryDockLaunchReappliesSavedSelectionOnce() async {
        await withAsyncDefaults { defaults in
            defaults.set(AppIconID.glassFridge.rawValue, forKey: AppIconSelectionController.storageKey)
            let applier = TestAppIconApplier(mode: .temporaryDock)
            let controller = AppIconSelectionController(defaults: defaults, applier: applier)

            await controller.restoreAtLaunch()
            await controller.restoreAtLaunch()

            XCTAssertEqual(applier.appliedIDs, [.glassFridge])
        }
    }

    @MainActor
    func testUnavailablePlatformDoesNotAttemptSelection() async {
        await withAsyncDefaults { defaults in
            let applier = TestAppIconApplier(mode: .unavailable, supportsSelection: false)
            let controller = AppIconSelectionController(defaults: defaults, applier: applier)
            let green = try! XCTUnwrap(AppIconCatalogue.definition(for: .classicGreen))

            await controller.select(green)

            XCTAssertTrue(applier.appliedIDs.isEmpty)
            XCTAssertEqual(controller.selectedIconID, .defaultIcon)
            XCTAssertNotNil(controller.errorMessage)
        }
    }

    #if os(macOS)
    @MainActor
    func testEveryPreviewAssetLoadsFromCompiledCatalogue() {
        for definition in AppIconCatalogue.definitions {
            XCTAssertNotNil(
                NSImage(named: NSImage.Name(definition.previewAssetName)),
                "Missing compiled preview asset for \(definition.title)"
            )
        }
    }
    #endif

    private func withDefaults(_ operation: (UserDefaults) -> Void) {
        let suiteName = "AppIconSelectionTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        operation(defaults)
    }

    @MainActor
    private func withAsyncDefaults(_ operation: (UserDefaults) async -> Void) async {
        let suiteName = "AppIconSelectionTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        await operation(defaults)
    }
}

private enum TestFailure: LocalizedError {
    case rejected

    var errorDescription: String? { "The system rejected the icon change." }
}

@MainActor
private final class TestAppIconApplier: AppIconApplying {
    let mode: AppIconPlatformMode
    let supportsSelection: Bool
    let currentAlternateIconName: String?

    var appliedIDs: [AppIconID] = []
    var applicationError: Error?
    private let suspendsApplication: Bool
    private var pendingContinuation: CheckedContinuation<Void, Error>?

    init(
        mode: AppIconPlatformMode,
        supportsSelection: Bool = true,
        currentAlternateIconName: String? = nil,
        suspendsApplication: Bool = false
    ) {
        self.mode = mode
        self.supportsSelection = supportsSelection
        self.currentAlternateIconName = currentAlternateIconName
        self.suspendsApplication = suspendsApplication
    }

    func apply(_ definition: AppIconDefinition) async throws {
        appliedIDs.append(definition.id)
        if let applicationError {
            throw applicationError
        }
        if suspendsApplication {
            try await withCheckedThrowingContinuation { continuation in
                pendingContinuation = continuation
            }
        }
    }

    func completeApplication() {
        pendingContinuation?.resume(returning: ())
        pendingContinuation = nil
    }
}
