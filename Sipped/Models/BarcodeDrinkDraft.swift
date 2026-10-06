import Foundation

// Suggestions and accepted values live only in presentation state. No model identity, personal
// history or raw provider nutrition can cross this boundary into a new physical can.
nonisolated struct BarcodeDraftSource: Equatable, Sendable {
  let title: String
  let brandText: String?
  let packageText: String?
  let url: URL?
}

nonisolated struct DrinkDraftInitialValues: Equatable, Sendable {
  let name: String?
  let sizeMillilitres: Int?
  let barcode: RetailBarcode?
  let source: BarcodeDraftSource
  var nutrition: [BarcodeNutritionSuggestion] = []

  // Recheck the reviewed size at the editor boundary and refuse duplicate metric assignments.
  func nutritionValue(_ metric: NutritionMetric) -> Int? {
    let matches = nutrition.filter { $0.metric == metric }
    guard matches.count == 1 else { return nil }
    return matches[0].validatedValue(for: sizeMillilitres)
  }
}

nonisolated struct BarcodeDraftProposal: Identifiable, Sendable {
  let id = UUID()
  let barcode: RetailBarcode
  let name: String?
  let sizeMillilitres: Int?
  let source: BarcodeDraftSource
  let nutrition: [OpenFoodFactsProduct.NutritionSet]

  init(barcode: RetailBarcode, product: OpenFoodFactsProduct) {
    self.barcode = barcode
    name = product.name
    nutrition = product.nutrition
    // A whole-product amount can be a multipack or another market's package. The reviewer must
    // enter the single can's millilitres; never turn product_quantity into a can size implicitly.
    sizeMillilitres = nil
    source = BarcodeDraftSource(title: "Open Food Facts", brandText: product.brands,
      packageText: product.quantity, url: product.sourceURL)
  }

  init(barcode: RetailBarcode, candidate: SavedBarcodeCandidate? = nil) {
    self.barcode = barcode
    name = candidate?.entry.displayName
    nutrition = []
    let size = candidate?.entry.record?.sizeMillilitres
    sizeMillilitres = size.flatMap { $0 > 0 ? $0 : nil }
    source = BarcodeDraftSource(title: candidate == nil ? "Barcode entry" : "Saved drink",
      brandText: nil, packageText: nil, url: nil)
  }
}

// Contextual lookup captures the current text so a conflict is visible before accepting a
// suggestion. The editor itself remains mounted, retaining every other field and staged photo.
nonisolated struct BarcodeDraftTarget: Sendable {
  let brandID: BrandID
  let name: String
  let sizeMillilitres: Int?
  var nutritionText: [NutritionMetric: String] = [:]
  var nutritionDefaults: [NutritionMetric: Int] = [:]
}

nonisolated enum BarcodeDrinkDraftPolicy {
  static func confirmedSize(_ text: String) -> Int? {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let value = Int(text), value > 0 else { return nil }
    return value
  }

  static func defaultsToSuggestedName(_ name: String?, current: String?) -> Bool {
    guard let name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
    return current == nil || current?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true
      || current == name
  }

  static func appending(_ barcode: RetailBarcode, to text: String) -> String {
    // Split exactly as the manual editor does, preserving legacy entries rather than replacing
    // the old list with the latest scanned value. Validation still runs through ordinary Save.
    let values = text.components(separatedBy: .newlines).filter {
      !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    let appended = BarcodeAssociationPolicy.appending(barcode, to: values)
    return appended == values ? text : appended.joined(separator: "\n")
  }
}
