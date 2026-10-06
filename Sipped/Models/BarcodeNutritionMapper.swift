import Foundation

// This detached result can only be made by the checked mapper. Acceptance still revalidates
// its single-can size; no raw provider Double can be assigned to a persisted nutrition field.
nonisolated struct BarcodeNutritionSuggestion: Equatable, Sendable {
  let metric: NutritionMetric
  let originalTotal: Double
  private let originalDecimal: Decimal
  let value: Int
  let sizeMillilitres: Int
  let source: String
  let basis: String

  fileprivate init(metric: NutritionMetric, originalDecimal: Decimal, value: Int,
    sizeMillilitres: Int, source: String, basis: String) {
    self.metric = metric; self.originalDecimal = originalDecimal
    self.originalTotal = NSDecimalNumber(decimal: originalDecimal).doubleValue; self.value = value
    self.sizeMillilitres = sizeMillilitres; self.source = source; self.basis = basis
  }

  var needsRounding: Bool { originalDecimal != Decimal(value) }
  var originalText: String { originalDecimal.formatted(.number.precision(.significantDigits(1...38))) }

  func validatedValue(for size: Int?) -> Int? {
    guard size == sizeMillilitres, sizeMillilitres > 0, originalTotal.isFinite,
      originalTotal >= 0, originalTotal <= Double(metric.range.upperBound),
      originalDecimal <= Decimal(metric.range.upperBound), metric.isValid(value),
      BarcodeNutritionMapper.rounded(originalDecimal) == Decimal(value)
    else { return nil }
    return value
  }

  func requiresSizeReview(overrideText: String, size: Int?) -> Bool {
    metric.parsedInput(overrideText) == value && validatedValue(for: size) == nil
  }
}

nonisolated enum BarcodeNutritionPreview: Equatable, Sendable {
  case unavailable(String)
  case available(BarcodeNutritionSuggestion)

  var suggestion: BarcodeNutritionSuggestion? {
    if case .available(let value) = self { return value }
    return nil
  }
}

extension NutritionMetric {
  nonisolated var barcodeName: String {
    switch self { case .caffeine: "Caffeine"; case .taurine: "Taurine"; case .sugar: "Sugar" }
  }
  nonisolated var barcodeUnit: String { self == .sugar ? "g" : "mg" }
  nonisolated var providerKey: String { self == .sugar ? "sugars" : String(describing: self) }
}

// OFF v3.6 input_sets keep the contributor's numeric value/unit, unlike aggregated_set which
// normalizes and merges sources. Never combine competing sets or infer density/package size.
nonisolated enum BarcodeNutritionMapper {
  static func preview(sets: [OpenFoodFactsProduct.NutritionSet], selectedSet: Int?,
    confirmedSize: Int?, metric: NutritionMetric) -> BarcodeNutritionPreview {
    guard !sets.isEmpty else { return .unavailable("No provider nutrition supplied. Check the can’s label or enter your own value.") }
    guard let selectedSet, sets.indices.contains(selectedSet) else {
      return .unavailable("Choose the nutrition source that matches your can’s label.")
    }
    let set = sets[selectedSet]
    guard let source = cleaned(set.source), !source.isEmpty else {
      return .unavailable("This set has no source. Check the label and enter this value manually.")
    }
    guard cleaned(set.preparation) == "as_sold" else {
      return .unavailable("Only clearly labelled as-sold nutrition can be used. Prepared or unspecified values need manual review.")
    }
    guard !set.hasInvalidBasisQuantity else {
      return .unavailable("The supplied nutrition quantity is invalid. Check the label and enter a per-can value manually.")
    }
    guard let size = confirmedSize, size > 0 else {
      return .unavailable("Confirm one can’s size in ml and turn on Use this size.")
    }
    let basisVolume: Decimal
    let basis: String
    switch cleaned(set.per) {
    case "100ml":
      // Redundant metadata is optional, but when present it must agree with the stated basis.
      if set.perQuantity != nil || set.perUnit != nil {
        guard volume(quantity: set.perQuantity, unit: set.perUnit) == 100 else {
          return .unavailable("The 100 ml basis conflicts with its quantity or unit. Check the label and enter this value manually.")
        }
      }
      basisVolume = 100; basis = "per 100 ml"
    case "serving":
      guard let ml = volume(quantity: set.perQuantity, unit: set.perUnit) else {
        return .unavailable("This serving needs an explicit positive volume in ml, cl, dl or l. A weight or unspecified serving cannot determine one can’s nutrition.")
      }
      basisVolume = ml
      basis = "per \(ml.formatted(.number.precision(.significantDigits(1...38)))) ml serving"
    case "100g":
      return .unavailable("Nutrition per 100 g cannot be converted to ml without a density. Check the label and enter the per-can value manually.")
    default:
      return .unavailable("No supported nutrition basis supplied. Check for per-100-ml or a serving with an explicit volume.")
    }
    guard let nutrient = set.nutrients[metric.providerKey], let raw = nutrient.value else {
      return .unavailable("No usable \(metric.barcodeName.lowercased()) supplied by this source. Missing is not zero; check the label.")
    }
    guard raw.isFinite, raw >= 0 else { return .unavailable("The provider value is invalid. Enter a checked per-can value manually.") }
    guard cleaned(nutrient.modifier) == nil else {
      return .unavailable("An approximate or inequality value cannot become an exact total. Check the label and enter a per-can value manually.")
    }
    let factor: Decimal
    switch (cleaned(nutrient.unit), metric) {
    case ("mg", .caffeine), ("mg", .taurine), ("g", .sugar): factor = 1
    case ("g", .caffeine), ("g", .taurine): factor = 1_000
    case ("mg", .sugar): factor = 0.001
    default: return .unavailable("An explicit g or mg nutrient unit is required. Check the label and enter this value manually.")
    }
    // Parse the provider Double's decimal representation before unit/volume arithmetic. Binary
    // products such as 1.001 g × 1000 × 500 / 200 otherwise round an exact 2502.5 down.
    // Decimal arithmetic errors (including underflow) fail closed; division alone may have a
    // repeating fractional expansion, which is still displayed before whole-number approval.
    guard var input = decimal(raw) else { return .unavailable(metric.inputMessage) }
    var unitFactor = factor, volume = basisVolume, canSize = Decimal(size)
    var converted = Decimal(), numerator = Decimal(), total = Decimal()
    guard NSDecimalMultiply(&converted, &input, &unitFactor, .plain) == .noError,
      NSDecimalMultiply(&numerator, &converted, &canSize, .plain) == .noError else {
      return .unavailable("This total cannot be calculated safely. \(metric.inputMessage)")
    }
    let division = NSDecimalDivide(&total, &numerator, &volume, .plain)
    guard division == .noError || division == .lossOfPrecision,
      !total.isNaN, total >= 0, raw == 0 || total > 0,
      total <= Decimal(metric.range.upperBound) else {
      return .unavailable("This total exceeds safe storage limits or cannot be calculated. \(metric.inputMessage)")
    }
    let value = NSDecimalNumber(decimal: rounded(total)).intValue
    guard metric.isValid(value) else { return .unavailable(metric.inputMessage) }
    return .available(BarcodeNutritionSuggestion(metric: metric, originalDecimal: total, value: value,
      sizeMillilitres: size, source: source, basis: basis))
  }

  private static func cleaned(_ value: String?) -> String? {
    value.flatMap { text in
      let clean = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
      return clean.isEmpty ? nil : clean
    }
  }

  fileprivate static func rounded(_ total: Decimal) -> Decimal {
    var original = total, rounded = Decimal()
    NSDecimalRound(&rounded, &original, 0, .plain) // All accepted inputs are nonnegative: halves round up.
    return rounded
  }

  private static func decimal(_ number: Double) -> Decimal? {
    guard number.isFinite,
      let value = Decimal(string: String(number), locale: Locale(identifier: "en_US_POSIX")), !value.isNaN,
      number == 0 || value != 0 else { return nil }
    return value
  }

  private static func volume(quantity: Double?, unit: String?) -> Decimal? {
    guard let quantity, quantity > 0, var original = decimal(quantity) else { return nil }
    var factor: Decimal
    switch cleaned(unit) { case "ml": factor = 1; case "cl": factor = 10
    case "dl": factor = 100; case "l": factor = 1_000; default: return nil }
    var ml = Decimal()
    guard NSDecimalMultiply(&ml, &original, &factor, .plain) == .noError, !ml.isNaN, ml > 0 else { return nil }
    return ml
  }
}
