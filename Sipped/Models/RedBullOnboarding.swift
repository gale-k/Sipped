import Combine
import Foundation

nonisolated enum RedBullOnboardingStep: Int, CaseIterable, Equatable, Sendable {
  case welcome
  case catalogue
  case fridge
  case theme
  case expedition
  case review

  var title: String {
    switch self {
    case .welcome: "Welcome"
    case .catalogue: "Catalogue"
    case .fridge: "Fridge"
    case .theme: "Theme"
    case .expedition: "UK checklist"
    case .review: "Review"
    }
  }
}

nonisolated enum RedBullOnboardingThemeChoice: Equatable, Sendable {
  case global
  case recommended
  case specific(String)
  case preserveUnknown(String)
}

nonisolated struct RedBullOnboardingDraft: Equatable, Sendable {
  var showInFridge: Bool
  var themeChoice: RedBullOnboardingThemeChoice
  var includeUKExpedition: Bool
}

nonisolated enum RedBullOnboardingPhase: Equatable, Sendable {
  case loading
  case ready
  case saving
  case failed(String)
  case complete
}

nonisolated enum RedBullOnboardingPolicy {
  static func shouldOfferAfterImport(
    importedBrandIDRaws: [String?],
    redBullIsEnabled: Bool
  ) -> Bool {
    // Only explicit stable identity triggers the offer. Legacy display names and unknown brands
    // remain stored without being guessed, reassigned or silently enabled.
    !redBullIsEnabled
      && importedBrandIDRaws.contains(BrandID.redBull.rawValue)
  }
}

@MainActor
final class RedBullOnboardingModel: ObservableObject {
  @Published private(set) var phase: RedBullOnboardingPhase = .loading
  @Published private(set) var step: RedBullOnboardingStep = .welcome
  @Published var draft: RedBullOnboardingDraft
  @Published private(set) var catalogue: CataloguePack?
  @Published private(set) var expeditionAnalysis: ExpeditionImportAnalysis?
  @Published private(set) var optionalExpeditionErrorMessage: String?
  @Published private(set) var hasUnavailableSavedTheme = false

  let compatibleThemes: [SippedAppTheme]
  let recommendedThemeRawID: String
  let initialPlacementResolution: FridgePlacementResolution

  private let catalogueLoader: @Sendable () throws -> CataloguePack
  private let expeditionLoader: @Sendable () throws -> ExpeditionImportAnalysis

  init(
    preference: BrandPreference?,
    layout: FridgeLayoutDocument,
    registry: BrandRegistry = .supported,
    planner: FridgePlacementPlanner = FridgePlacementPlanner(),
    catalogueLoader: @escaping @Sendable () throws -> CataloguePack = {
      try RedBullUKCatalogue.load()
    },
    expeditionLoader: @escaping @Sendable () throws -> ExpeditionImportAnalysis = {
      try BundledRedBullExpeditionPackLoader.load()
    }
  ) {
    let definition = registry.definition(for: .redBull)
    let allowedRawIDs = Set(definition?.themeRecommendations.availableThemeRawIDs ?? [])
    compatibleThemes = SippedAppTheme.selectableCases.filter { allowedRawIDs.contains($0.rawValue) }
    recommendedThemeRawID =
      definition?.themeRecommendations.recommendedThemeRawID
      ?? SippedAppTheme.classic.rawValue
    initialPlacementResolution = planner.resolve(
      brandID: .redBull,
      wantsVisible: true,
      layout: layout
    )

    let savedThemeRawID = preference?.selectedThemeRawID
    let savedThemeIsValid =
      savedThemeRawID.map {
        allowedRawIDs.contains($0) && SippedAppTheme(rawValue: $0) != nil
      } ?? false
    hasUnavailableSavedTheme = savedThemeRawID != nil && !savedThemeIsValid
    let initialThemeChoice =
      savedThemeRawID.flatMap { rawID in
        savedThemeIsValid
          ? RedBullOnboardingThemeChoice.specific(rawID)
          : RedBullOnboardingThemeChoice.preserveUnknown(rawID)
      } ?? .global
    draft = RedBullOnboardingDraft(
      showInFridge: initialPlacementResolution.isVisible,
      themeChoice: initialThemeChoice,
      includeUKExpedition: false
    )
    self.catalogueLoader = catalogueLoader
    self.expeditionLoader = expeditionLoader
  }

  func load() {
    phase = .loading
    do {
      // Catalogue validation is fatal: Red Bull cannot become enabled with an incomplete pack.
      catalogue = try catalogueLoader()
      do {
        expeditionAnalysis = try expeditionLoader()
        optionalExpeditionErrorMessage = nil
      } catch {
        // The checklist is explicitly optional, so catalogue onboarding may continue without it.
        expeditionAnalysis = nil
        draft.includeUKExpedition = false
        optionalExpeditionErrorMessage = error.localizedDescription
      }
      phase = .ready
    } catch {
      catalogue = nil
      phase = .failed(error.localizedDescription)
    }
  }

  func retry() {
    step = .welcome
    load()
  }

  func moveForward() {
    guard phase == .ready,
      let index = RedBullOnboardingStep.allCases.firstIndex(of: step),
      index < RedBullOnboardingStep.allCases.index(before: RedBullOnboardingStep.allCases.endIndex)
    else { return }
    step = RedBullOnboardingStep.allCases[index + 1]
  }

  func moveBack() {
    guard phase == .ready,
      let index = RedBullOnboardingStep.allCases.firstIndex(of: step),
      index > RedBullOnboardingStep.allCases.startIndex
    else { return }
    step = RedBullOnboardingStep.allCases[index - 1]
  }

  func setThemeChoice(_ choice: RedBullOnboardingThemeChoice) {
    switch choice {
    case .global, .recommended:
      draft.themeChoice = choice
    case .specific(let rawID):
      guard compatibleThemes.contains(where: { $0.rawValue == rawID }) else { return }
      draft.themeChoice = choice
    case .preserveUnknown(let rawID):
      // Only the exact opaque value loaded into this draft can be retained by this older build.
      guard draft.themeChoice == .preserveUnknown(rawID) else { return }
      draft.themeChoice = choice
    }
  }

  func setIncludeUKExpedition(_ included: Bool) {
    draft.includeUKExpedition = included && expeditionAnalysis != nil
  }

  func beginSaving() {
    guard phase == .ready, step == .review else { return }
    phase = .saving
  }

  func finishSaving() {
    phase = .complete
  }

  func failSaving(_ error: Error) {
    phase = .failed(error.localizedDescription)
  }

  func resolvedThemeRawID() -> String? {
    switch draft.themeChoice {
    case .global:
      nil
    case .recommended:
      recommendedThemeRawID
    case .specific(let rawID):
      compatibleThemes.contains(where: { $0.rawValue == rawID }) ? rawID : nil
    case .preserveUnknown(let rawID):
      rawID
    }
  }
}
