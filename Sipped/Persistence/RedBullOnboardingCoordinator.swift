import Foundation
import SwiftData

nonisolated enum RedBullOnboardingCompletionError: LocalizedError, Equatable {
  case catalogueNotReady
  case expeditionNotReady
  case unsupportedTheme(String)

  var errorDescription: String? {
    switch self {
    case .catalogueNotReady:
      "The Red Bull UK catalogue is not ready, so the brand was not enabled."
    case .expeditionNotReady:
      "The optional UK checklist is unavailable. Turn it off or retry loading."
    case .unsupportedTheme(let rawID):
      "The selected theme '\(rawID)' is not compatible with Red Bull."
    }
  }
}

nonisolated struct RedBullOnboardingCompletion: Equatable, Sendable {
  let placementResolution: FridgePlacementResolution
  let installedUKExpedition: Bool
}

@MainActor
enum RedBullOnboardingCoordinator {
  static func complete(
    draft: RedBullOnboardingDraft,
    selectedThemeRawID: String?,
    catalogue: CataloguePack?,
    expeditionAnalysis: ExpeditionImportAnalysis?,
    basePreferences: BrandPreferencesDocument,
    expectedPreferences: BrandPreferencesDocument,
    preferencesController: BrandPreferencesController,
    layoutController: FridgeLayoutController,
    modelContext: ModelContext,
    registry: BrandRegistry = .supported,
    planner: FridgePlacementPlanner = FridgePlacementPlanner()
  ) throws -> RedBullOnboardingCompletion {
    guard let catalogue else {
      throw RedBullOnboardingCompletionError.catalogueNotReady
    }
    guard
      let definition = registry.definition(for: .redBull),
      definition.readiness.isReadyForSelection,
      definition.catalogueAvailability == .bundled
    else {
      throw RedBullOnboardingCompletionError.catalogueNotReady
    }
    _ = try RedBullUKCatalogue.validate(catalogue, registry: registry)
    if let selectedThemeRawID,
      !definition.themeRecommendations.availableThemeRawIDs.contains(selectedThemeRawID),
      expectedPreferences.preference(for: .redBull)?.selectedThemeRawID != selectedThemeRawID
    {
      throw RedBullOnboardingCompletionError.unsupportedTheme(selectedThemeRawID)
    }
    if draft.includeUKExpedition, expeditionAnalysis == nil {
      throw RedBullOnboardingCompletionError.expeditionNotReady
    }
    if let expeditionAnalysis {
      _ = try BundledRedBullExpeditionPackLoader.validate(expeditionAnalysis)
    }

    let sourceLayout = layoutController.document
    // Reject stale scene/file snapshots before the optional SwiftData install or layout write.
    // Final compare-and-swap checks remain in place to guard the publication boundary as well.
    try preferencesController.preflightCommit(expectedSource: expectedPreferences)
    try layoutController.preflightCommit(expectedSource: sourceLayout)
    let placementResolution = planner.resolve(
      brandID: .redBull,
      wantsVisible: draft.showInFridge,
      layout: sourceLayout
    )
    let updatedLayout = planner.applying(
      placementResolution,
      for: .redBull,
      to: sourceLayout
    )
    var updatedPreferences = basePreferences
    updatedPreferences.setEnabled(true, for: .redBull)
    updatedPreferences.setVisibleInFridge(placementResolution.isVisible, for: .redBull)
    updatedPreferences.setSelectedThemeRawID(selectedThemeRawID, for: .redBull)

    if draft.includeUKExpedition, let expeditionAnalysis {
      // Install/reuse the optional checklist while Red Bull is still disabled. If the process is
      // interrupted here, explicit Red Bull data remains safely stored and hidden for a retry.
      let existingPacks = try modelContext.fetch(FetchDescriptor<ExpeditionPack>())
      _ = try ExpeditionStore.installBundledRedBullPack(
        expeditionAnalysis,
        existingPacks: existingPacks,
        context: modelContext
      )
    }

    let layoutChanged = updatedLayout != sourceLayout
    if layoutChanged {
      try layoutController.commit(updatedLayout, expectedSource: sourceLayout)
    }
    do {
      // Preferences publish last. Catalogue loading never creates Can rows, and a dormant
      // checklist/placement is safe if a crash occurs before this final enablement boundary.
      try preferencesController.commit(
        updatedPreferences,
        expectedSource: expectedPreferences
      )
    } catch {
      if layoutChanged {
        // Best-effort rollback restores the prior layout. Even if disk failure prevents rollback,
        // the still-disabled brand makes an orphan Red Bull placement inert and recoverable.
        try? layoutController.commit(sourceLayout, expectedSource: updatedLayout)
      }
      throw error
    }

    return RedBullOnboardingCompletion(
      placementResolution: placementResolution,
      installedUKExpedition: draft.includeUKExpedition
    )
  }
}
