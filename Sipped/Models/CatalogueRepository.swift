import Foundation

nonisolated enum CollectionCatalogueState: Equatable, Sendable {
  case userManaged
  case loaded(packID: String, version: String)
  case importedNotInstalled
  case unavailable
  case failed(String)
}

nonisolated struct CollectionCatalogueLoad: Sendable {
  let packsByBrand: [BrandID: CataloguePack]
  let statesByBrand: [BrandID: CollectionCatalogueState]

  var errorsByBrand: [BrandID: String] {
    statesByBrand.reduce(into: [:]) { result, element in
      guard case .failed(let message) = element.value else { return }
      result[element.key] = message
    }
  }
}

// Catalogue decoding and validation never runs from SwiftUI body evaluation. The actor caches
// immutable packs per brand, and selected-brand requests never load unrelated catalogues.
actor CatalogueRepository {
  typealias Loader = @Sendable (BrandID) throws -> CataloguePack

  static let shared = CatalogueRepository()

  private let registry: BrandRegistry
  private let loader: Loader
  private var cachedStates: [BrandID: CollectionCatalogueState] = [:]
  private var cachedPacks: [BrandID: CataloguePack] = [:]

  init(
    registry: BrandRegistry = .supported,
    loader: @escaping Loader = CatalogueRepository.liveLoader
  ) {
    self.registry = registry
    self.loader = loader
  }

  func load(
    scope: BrandScope,
    preferences: BrandPreferencesDocument
  ) -> CollectionCatalogueLoad {
    let requestedIDs: [BrandID]
    switch scope {
    case .brand(let brandID):
      requestedIDs = [brandID]
    case .allEnabled:
      requestedIDs = preferences.orderedBrands.filter(\.isEnabled).map(\.id)
    case .allIncludingDisabled:
      requestedIDs = preferences.orderedBrands.map(\.id)
    }

    for brandID in requestedIDs where cachedStates[brandID] == nil {
      loadBrand(brandID, preference: preferences.preference(for: brandID))
    }
    let requestedSet = Set(requestedIDs)
    return CollectionCatalogueLoad(
      packsByBrand: cachedPacks.filter { requestedSet.contains($0.key) },
      statesByBrand: cachedStates.filter { requestedSet.contains($0.key) }
    )
  }

  func invalidate(_ brandID: BrandID) {
    // Imported catalogue providers can invalidate one brand without forcing every other cached
    // pack to decode again.
    cachedStates[brandID] = nil
    cachedPacks[brandID] = nil
  }

  private func loadBrand(_ brandID: BrandID, preference: BrandPreference?) {
    guard let definition = registry.definition(for: brandID)
      ?? preference?.userManagedDefinition(registry: registry) else {
      cachedStates[brandID] = .unavailable
      return
    }
    switch definition.catalogueAvailability {
    case .userManaged:
      cachedStates[brandID] = .userManaged
    case .bundled:
      do {
        let loadedPack = try loader(brandID)
        // Validate at the repository boundary as well as in the bundled loader. This prevents an
        // injected, imported or future provider from caching a valid pack under the wrong brand.
        let pack = try CataloguePackValidator.validate(
          loadedPack,
          expectedDefinition: definition
        )
        cachedPacks[brandID] = pack
        cachedStates[brandID] = .loaded(
          packID: pack.packID,
          version: pack.catalogueVersion
        )
      } catch {
        cachedStates[brandID] = .failed(error.localizedDescription)
      }
    case .importable:
      // An imported provider is a future extension point. Absence is intentional and must not
      // trigger another brand's bundled pack as a fallback.
      cachedStates[brandID] = .importedNotInstalled
    case .unavailable:
      cachedStates[brandID] = .unavailable
    }
  }

  nonisolated private static func liveLoader(
    _ brandID: BrandID
  ) throws -> CataloguePack {
    try CataloguePackLoader.loadBundledCatalogue(for: brandID)
  }
}
