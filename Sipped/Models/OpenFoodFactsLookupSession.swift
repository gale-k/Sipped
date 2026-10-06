import Combine
import Foundation

// UI request identity is independent of the cache key: re-scanning the same barcode, editing
// input, changing scope, starting local lookup, and closing the sheet all invalidate publication.
@MainActor final class OpenFoodFactsLookupSession: ObservableObject {
  enum Phase: Equatable { case idle, loading, result(OpenFoodFactsOutcome) }
  @Published private(set) var phase: Phase = .idle
  private let repository: any OpenFoodFactsLookingUp
  private var generation = UUID()
  private var task: Task<Void, Never>?

  init(repository: (any OpenFoodFactsLookingUp)? = nil) {
    self.repository = repository ?? Self.configuredRepository()
  }

  func start(_ barcode: RetailBarcode) {
    reset()
    let requestedGeneration = generation
    phase = .loading
    task = Task { [weak self, repository] in
      do {
        let result = try await repository.lookup(barcode)
        guard !Task.isCancelled, let self, generation == requestedGeneration else { return }
        phase = .result(result)
      } catch {
        guard !Task.isCancelled, let self, generation == requestedGeneration else { return }
        phase = .idle
      }
    }
  }

  func reset() {
    generation = UUID(); task?.cancel(); task = nil; phase = .idle
  }

  private static func configuredRepository() -> any OpenFoodFactsLookingUp {
    #if DEBUG
    let environment = ProcessInfo.processInfo.environment
    // UI fixtures are restricted to the existing isolated test store. They exercise presentation
    // without contacting production; normal Debug/device builds always use the production client.
    if environment["SIPPED_UI_TESTING"] == "1", environment["SIPPED_TEST_SESSION_ID"] != nil,
      let fixture = environment["SIPPED_TEST_OPEN_FOOD_FACTS"] {
      return OpenFoodFactsUITestLookup(fixture: fixture)
    }
    #endif
    return OpenFoodFactsRepository.shared
  }
}

#if DEBUG
private nonisolated struct OpenFoodFactsUITestLookup: OpenFoodFactsLookingUp {
  let fixture: String
  func lookup(_ barcode: RetailBarcode) async throws -> OpenFoodFactsOutcome {
    switch fixture {
    case "offline": return .offline
    case "not-found": return .notFound
    case "timeout": return .timeout
    case "rate-limited": return .rateLimited(retryAfter: 60)
    case "invalid": return .invalidResponse
    case "delayed": try await Task.sleep(for: .seconds(30))
    default: break
    }
    if fixture == "partial" {
      return .found(OpenFoodFactsProduct(code: barcode.digits, name: nil, brands: nil,
        quantity: nil, productQuantity: nil, productQuantityUnit: nil, nutrition: []))
    }
    if fixture == "nutrition" {
      // Competing sources and absent taurine exercise explicit selection without production
      // requests. The whole-product amount is a multipack, independent of the reviewed size.
      return .found(OpenFoodFactsProduct(code: barcode.digits, name: "Provider suggestion", brands: "Provider brand",
        quantity: "6 x 250 ml", productQuantity: 1500, productQuantityUnit: "ml", nutrition: [
          .init(source: "packaging", preparation: "as_sold", per: "100ml", perQuantity: 100, perUnit: "ml",
            nutrients: ["caffeine": .init(value: 32, unit: "mg", modifier: nil),
              "sugars": .init(value: 10.5, unit: "g", modifier: nil)]),
          .init(source: "manufacturer", preparation: "as_sold", per: "serving", perQuantity: 0.25, perUnit: "l",
            nutrients: ["caffeine": .init(value: 0, unit: "g", modifier: nil),
              "sugars": .init(value: 0, unit: "g", modifier: nil)])]))
    }
    // A single-can fixture still requires manual size confirmation; the full fixture exercises
    // the multipack correction path. Both remain private, deterministic test-store suggestions.
    if fixture == "single" {
      return .found(OpenFoodFactsProduct(code: barcode.digits, name: "Provider suggestion", brands: "Provider brand",
        quantity: "250 ml", productQuantity: 250, productQuantityUnit: "ml", nutrition: []))
    }
    return .found(OpenFoodFactsProduct(code: barcode.digits, name: "Provider suggestion", brands: "Provider brand",
      quantity: "6 x 250 ml", productQuantity: 1500, productQuantityUnit: "ml", nutrition: []))
  }
}
#endif
