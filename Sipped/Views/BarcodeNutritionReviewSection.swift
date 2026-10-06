import SwiftUI

// Selection is owned by the parent review. Changing the source or size clears those choices,
// so a newly computed (possibly differently rounded) total always needs fresh acceptance.
struct BarcodeNutritionReviewSection: View {
  let sets: [OpenFoodFactsProduct.NutritionSet]
  let confirmedSize: Int?
  let target: BarcodeDraftTarget?
  @Binding var selectedSet: Int?
  @Binding var selectedMetrics: Set<NutritionMetric>

  var body: some View {
    Section("Provider nutrition") {
      if !sets.isEmpty {
        Picker("Nutrition source", selection: $selectedSet) {
          Text("Choose a source").tag(nil as Int?)
          ForEach(sets.indices, id: \.self) { index in
            Text(sourceTitle(index))
              .tag(Optional(index))
          }
        }
        .accessibilityIdentifier("barcode-nutrition.source")
      }
      Text("Choose the source that matches your label. Sources are kept separate; a missing value is never filled from another set.")
        .font(.caption).foregroundStyle(SippedThemeColor.secondaryText)
      ForEach(NutritionMetric.allCases, id: \.self) { metric in
        VStack(alignment: .leading, spacing: 8) {
          Text(metric.barcodeName).font(.headline)
          switch BarcodeNutritionMapper.preview(sets: sets, selectedSet: selectedSet,
            confirmedSize: confirmedSize, metric: metric) {
          case .unavailable(let explanation):
            Text("Provider information unavailable: \(explanation)")
              .accessibilityIdentifier("barcode-nutrition.\(metric.providerKey).unavailable")
          case .available(let suggestion):
            Text("Provider total: \(suggestion.originalText) \(metric.barcodeUnit) for \(suggestion.sizeMillilitres) ml")
              .accessibilityIdentifier("barcode-nutrition.\(metric.providerKey).preview")
            Text("\(suggestion.source) · as sold · \(suggestion.basis)")
              .font(.caption).foregroundStyle(SippedThemeColor.secondaryText)
            if suggestion.needsRounding {
              Text("Proposed rounding: \(suggestion.originalText) → \(suggestion.value) \(metric.barcodeUnit). Whole numbers only; nearest whole number, halves round up.")
                .accessibilityIdentifier("barcode-nutrition.\(metric.providerKey).rounding")
            }
            Toggle(suggestion.needsRounding
              ? "Use rounded \(metric.barcodeName.lowercased()): \(suggestion.value) \(metric.barcodeUnit)"
              : "Use \(metric.barcodeName.lowercased()): \(suggestion.value) \(metric.barcodeUnit)",
              isOn: Binding(get: { selectedMetrics.contains(metric) }, set: { use in
                if use { selectedMetrics.insert(metric) } else { selectedMetrics.remove(metric) }
              }))
              .accessibilityIdentifier("barcode-nutrition.\(metric.providerKey).use")
          }
          Text(currentValueText(metric)).font(.caption).foregroundStyle(SippedThemeColor.secondaryText)
        }
      }
      Text("Unchecked values keep your current entries. Blank fields continue to inherit Edition defaults where applicable; they do not mean a provider verified zero. Check these defaults in the editor.")
        .font(.caption).foregroundStyle(SippedThemeColor.secondaryText)
    }
    .listRowBackground(SippedThemeColor.elevatedCard)
  }

  private func sourceTitle(_ index: Int) -> String {
    let set = sets[index]
    let preparation = switch set.preparation?.lowercased() {
    case "as_sold": "As sold"; case "prepared": "Prepared"; default: "Unknown preparation"
    }
    let basis = switch set.per?.lowercased() {
    case "100ml": "per 100 ml"; case "100g": "per 100 g"; case "serving": "per serving"; default: "Unknown basis"
    }
    return "\(index + 1) · \(set.source?.capitalized ?? "Unknown source") · \(preparation) · \(basis)"
  }

  private func currentValueText(_ metric: NutritionMetric) -> String {
    if let text = target?.nutritionText[metric], !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      return "Your current entry: \(text). Kept unless you explicitly choose the provider value."
    }
    if let value = target?.nutritionDefaults[metric], metric.isValid(value) {
      return "Your Edition default: \(value) \(metric.barcodeUnit). A blank field uses this; it is not provider information."
    }
    if target != nil { return "Your current value is unknown or its default is unavailable. Check it in the editor." }
    return "Your Edition defaults: blank uses the Edition you choose in the editor, or its ordinary default. This is separate from provider information."
  }
}
