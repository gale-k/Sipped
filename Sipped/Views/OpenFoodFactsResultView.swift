import SwiftUI

// This screen displays detached provider suggestions. It has no editor, persistence, remote
// image loading, or automatic conversion of a whole product into one can's nutrition/size.
struct OpenFoodFactsResultView: View {
  let outcome: OpenFoodFactsOutcome

  var body: some View {
    switch outcome {
    case .found(let product):
      Text("Product suggestion").font(.headline)
      Text(product.name ?? "Product name unavailable")
        .accessibilityIdentifier("barcode-online.product")
      if let brands = product.brands { Text("Brand on record: \(brands)") }
      if let quantity = product.quantity { Text("Package: \(quantity)") }
      if let amount = product.productQuantity, let unit = product.productQuantityUnit {
        Text("Whole product: \(amount.formatted()) \(unit)")
      }
      Text("Check the label and market. Package totals can describe a multipack. Nothing has been added to your drink.")
        .font(.caption).foregroundStyle(SippedThemeColor.secondaryText)
      // Keep source, preparation, basis, modifiers and units beside each raw input-set value.
      // No estimate or per-100g value is silently presented as a per-can measurement.
      ForEach(Array(product.nutrition.enumerated()), id: \.offset) { _, set in
        if !set.nutrients.isEmpty {
          Text("Nutrition source: \(set.source ?? "unknown") · \(set.preparation ?? "unknown preparation") · per \(set.per ?? "unknown basis")")
            .font(.caption)
          if set.per == "serving", let amount = set.perQuantity, let unit = set.perUnit {
            Text("Serving: \(amount.formatted()) \(unit)").font(.caption)
          }
          ForEach(["caffeine", "taurine", "sugars"], id: \.self) { key in
            if let nutrient = set.nutrients[key], let value = nutrient.value {
              Text("\(key.capitalized): \(nutrient.modifier ?? "")\(value.formatted()) \(nutrient.unit ?? "unknown unit")")
                .font(.caption)
            }
          }
        }
      }
      Link("Open product page", destination: product.sourceURL)
        // Links retain action contrast when the surrounding lookup applies semantic body text.
        .foregroundStyle(SippedThemeColor.accentText)
    case .notFound:
      message("No product found in Open Food Facts. You can still enter it manually.")
    case .offline:
      message("You appear to be offline. Saved-drink lookup and manual entry are still available.")
    case .timeout:
      // A timeout does not identify whether connectivity or the provider stalled. Give a useful
      // connection check without attributing the failure to either end of the request.
      message("Online lookup timed out. Check your internet connection and try again, or continue manually.")
    case .rateLimited(let delay):
      message("Online lookup is temporarily limited. Try again in \(Int(min(delay.rounded(.up), Double(Int.max / 2)))) seconds or continue manually.")
    case .unavailableService:
      message("Open Food Facts is unavailable right now. Try again or continue manually.")
    case .invalidResponse:
      message("The product response could not be verified. Try again or continue manually.")
    }
    Link("Data from Open Food Facts · ODbL", destination: URL(string: "https://world.openfoodfacts.org/data")!)
      .foregroundStyle(SippedThemeColor.accentText)
      .font(.caption).accessibilityIdentifier("barcode-online.attribution")
  }

  private func message(_ text: String) -> some View {
    Text(text).accessibilityIdentifier("barcode-online.status")
  }
}
