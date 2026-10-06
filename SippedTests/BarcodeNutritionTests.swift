import SwiftData
import XCTest
@testable import Sipped

// Synthetic input sets cover the documented OFF input contract, independently of network
// availability. Integration assertions use saved current-schema models and production Stats.
@MainActor final class BarcodeNutritionTests: XCTestCase {
  private typealias Set = OpenFoodFactsProduct.NutritionSet
  private typealias Nutrient = OpenFoodFactsProduct.Nutrient

  func testExplicit32MilligramsPer100MillilitresYields80Per250Can() throws {
    let result = try mapped(set(value: 32), size: 250)
    XCTAssertEqual(result.originalTotal, 80); XCTAssertEqual(result.value, 80)
    XCTAssertFalse(result.needsRounding)
    XCTAssertEqual(result.validatedValue(for: 250), 80)
  }

  func testGramsMilligramsAndVolumeServingConversions() throws {
    XCTAssertEqual(try mapped(set(value: 0.032, unit: "g"), size: 250).value, 80)
    XCTAssertEqual(try mapped(set(value: 400, unit: "mg", key: "sugars"), size: 250, metric: .sugar).value, 1)
    XCTAssertEqual(try mapped(set(value: 0.8, unit: "g", key: "taurine"), size: 250, metric: .taurine).value, 2_000)
    for (amount, unit) in [(250.0, "ml"), (25, "cl"), (2.5, "dl"), (0.25, "l")] {
      let serving = set(value: 80, per: "serving", quantity: amount, perUnit: unit)
      XCTAssertEqual(try mapped(serving, size: 500).value, 160)
    }
  }

  func testSourceSelectionIsExplicitAndSetsAreNeverMerged() throws {
    let sets = [set(value: 32), set(value: 0, unit: "g", source: "manufacturer", key: "sugars")]
    XCTAssertNil(BarcodeNutritionMapper.preview(sets: sets, selectedSet: nil, confirmedSize: 250, metric: .caffeine).suggestion)
    XCTAssertNil(BarcodeNutritionMapper.preview(sets: sets, selectedSet: 9, confirmedSize: 250, metric: .caffeine).suggestion)
    XCTAssertEqual(BarcodeNutritionMapper.preview(sets: sets, selectedSet: 0, confirmedSize: 250, metric: .caffeine).suggestion?.value, 80)
    XCTAssertNil(BarcodeNutritionMapper.preview(sets: sets, selectedSet: 1, confirmedSize: 250, metric: .caffeine).suggestion)
    XCTAssertEqual(BarcodeNutritionMapper.preview(sets: sets, selectedSet: 1, confirmedSize: 250, metric: .sugar).suggestion?.value, 0)
  }

  func testSizeIsExplicitAndProductMultipackAmountDoesNotEnterCalculation() throws {
    let barcode = try RetailBarcode.parse("5060166690007")
    let product = OpenFoodFactsProduct(code: barcode.digits, name: "Drink", brands: "Brand",
      quantity: "6 x 250 ml", productQuantity: 1_500, productQuantityUnit: "ml", nutrition: [set(value: 32)])
    let proposal = BarcodeDraftProposal(barcode: barcode, product: product)
    XCTAssertNil(proposal.sizeMillilitres)
    for size in [nil, 0, -1] as [Int?] {
      XCTAssertNil(BarcodeNutritionMapper.preview(sets: proposal.nutrition, selectedSet: 0, confirmedSize: size, metric: .caffeine).suggestion)
    }
    XCTAssertEqual(BarcodeNutritionMapper.preview(sets: proposal.nutrition, selectedSet: 0, confirmedSize: 250, metric: .caffeine).suggestion?.value, 80)
  }

  func testMassServingUnknownBasisAndContradictory100mlAreUnavailable() {
    for item in [set(value: 32, per: "100g"), set(value: 32, per: nil),
      set(value: 32, per: "container"), set(value: 32, per: "serving"),
      set(value: 32, per: "serving", quantity: 250, perUnit: "g"),
      set(value: 32, per: "serving", quantity: 0, perUnit: "ml"),
      set(value: 32, per: "serving", quantity: 250, perUnit: nil),
      set(value: 32, quantity: 250, perUnit: "ml"), set(value: 32, quantity: 100, perUnit: "g"),
      set(value: 32, quantity: 100, perUnit: nil)] {
      XCTAssertNil(preview(item).suggestion)
    }
  }

  func testConsistentRedundantBasisAndExplicitUnitWhitespaceAreAccepted() throws {
    XCTAssertEqual(try mapped(set(value: 32, unit: " MG ", quantity: 0.1, perUnit: "L"), size: 250).value, 80)
  }

  func testMissingPreparedAndModifiedValuesAreUnavailable() {
    for item in [set(value: 32, source: nil), set(value: 32, source: " "),
      set(value: 32, preparation: nil), set(value: 32, preparation: "prepared"),
      set(value: nil), set(value: 32, unit: nil), set(value: 32, unit: "ml"),
      set(value: 32, unit: "μg")] {
      XCTAssertNil(preview(item).suggestion)
    }
    for modifier in ["<", "<=", "~", ">=", ">", "="] {
      XCTAssertNil(preview(set(value: 32, modifier: modifier)).suggestion)
    }
  }

  func testExplicitZeroMissingTaurineAndEmptySetsRemainDistinct() throws {
    XCTAssertEqual(try mapped(set(value: 0), size: 250).value, 0)
    XCTAssertNil(preview(set(value: 0), metric: .taurine).suggestion)
    guard case .unavailable(let reason) = BarcodeNutritionMapper.preview(sets: [], selectedSet: nil,
      confirmedSize: 250, metric: .sugar) else { return XCTFail("Expected unavailable") }
    XCTAssertTrue(reason.contains("No provider nutrition"))
  }

  func testFractionalTotalRoundsNearestWithHalvesUpAndPreservesOriginal() throws {
    let sugar = try mapped(set(value: 10.5, unit: "g", key: "sugars"), size: 250, metric: .sugar)
    XCTAssertEqual(sugar.originalTotal, 26.25); XCTAssertEqual(sugar.value, 26)
    XCTAssertTrue(sugar.needsRounding)
    XCTAssertEqual(try mapped(set(value: 10.6, unit: "g", key: "sugars"), size: 250, metric: .sugar).value, 27)
    let binaryHalf = try mapped(set(value: 1.001, unit: "g", per: "serving", quantity: 200, perUnit: "ml"), size: 500)
    XCTAssertEqual(binaryHalf.originalTotal, 2_502.5); XCTAssertEqual(binaryHalf.value, 2_503)
    // Serving-volume unit conversion also stays decimal; 1.001 l is exactly 1001 ml.
    XCTAssertEqual(try mapped(set(value: 1_001, per: "serving", quantity: 1.001, perUnit: "l"), size: 250).value, 250)
    let tiny = try mapped(set(value: 0.1, unit: "g", key: "sugars"), size: 250, metric: .sugar)
    XCTAssertEqual(tiny.value, 0); XCTAssertTrue(tiny.needsRounding)
    XCTAssertGreaterThan(tiny.originalTotal, 0) // This requires explicit rounding approval, not missing-to-zero coercion.
  }

  func testChangedSizeRecalculatesAndOldAcceptanceCannotBeAppliedToIt() throws {
    let old = try mapped(set(value: 32), size: 250)
    XCTAssertNil(old.validatedValue(for: 500))
    XCTAssertTrue(old.requiresSizeReview(overrideText: "80", size: 500))
    XCTAssertFalse(old.requiresSizeReview(overrideText: "80mg", size: 250))
    XCTAssertFalse(old.requiresSizeReview(overrideText: "90", size: 500)) // An explicitly edited override stays personal.
    XCTAssertEqual(try mapped(set(value: 32), size: 500).value, 160)
  }

  func testBoundaryNegativeNonFiniteOverflowAndUnderflowChecks() throws {
    for metric in NutritionMetric.allCases {
      let max = Double(metric.range.upperBound)
      XCTAssertEqual(try mapped(set(value: max, unit: metric.barcodeUnit, key: metric.providerKey), size: 100, metric: metric).value, metric.range.upperBound)
      for invalid in [-1.0, .nan, .infinity, -.infinity, max + 0.1, .greatestFiniteMagnitude] {
        XCTAssertNil(preview(set(value: invalid, unit: metric.barcodeUnit, key: metric.providerKey), size: 100, metric: metric).suggestion)
      }
    }
    XCTAssertNil(preview(set(value: .greatestFiniteMagnitude, unit: "g")).suggestion)
    XCTAssertNil(preview(set(value: 32, per: "serving", quantity: .leastNonzeroMagnitude, perUnit: "ml")).suggestion)
    XCTAssertNil(preview(set(value: .leastNonzeroMagnitude, unit: "mg", key: "sugars"), metric: .sugar).suggestion)
    XCTAssertNil(preview(set(value: 32), size: Int.max).suggestion)
  }

  func testInitialValuesRefuseWrongSizeOrDuplicateMetricAndLeaveMissingBlank() throws {
    let suggestion = try mapped(set(value: 32), size: 250)
    var initial = DrinkDraftInitialValues(name: nil, sizeMillilitres: 500, barcode: nil,
      source: .init(title: "Open Food Facts", brandText: nil, packageText: nil, url: nil), nutrition: [suggestion])
    XCTAssertNil(initial.nutritionValue(.caffeine))
    initial = .init(name: nil, sizeMillilitres: 250, barcode: nil, source: initial.source, nutrition: [suggestion, suggestion])
    XCTAssertNil(initial.nutritionValue(.caffeine))
    initial = .init(name: nil, sizeMillilitres: 250, barcode: nil, source: initial.source, nutrition: [suggestion])
    XCTAssertEqual(initial.nutritionValue(.caffeine), 80); XCTAssertNil(initial.nutritionValue(.taurine))
  }

  func testPreviewSavedOverridesInheritedTaurineAndStatsAgree() throws {
    let caffeine = try mapped(set(value: 32), size: 250)
    let sugar = try mapped(set(value: 10.5, unit: "g", key: "sugars"), size: 250, metric: .sugar)
    let initial = DrinkDraftInitialValues(name: "Reviewed", sizeMillilitres: 250, barcode: nil,
      source: .init(title: "Open Food Facts", brandText: nil, packageText: nil, url: nil), nutrition: [caffeine, sugar])
    let container = try SippedStoreConfiguration.makeV10TestContainer()
    let can = Can(name: "Reviewed", brandIDRaw: BrandID.monsterEnergy.rawValue, status: .drank,
      dateDrank: .now, customCaffeineMilligrams: initial.nutritionValue(.caffeine),
      customTaurineMilligrams: initial.nutritionValue(.taurine), customSugarGrams: initial.nutritionValue(.sugar))
    can.customSizeMilliliters = initial.sizeMillilitres
    let edition = Tag(name: "Label", kind: .edition, brandIDRaw: BrandID.monsterEnergy.rawValue,
      caffeineMilligrams: 200, taurineMilligrams: 1_500, sugarGrams: 55)
    container.mainContext.insert(edition); container.mainContext.insert(can)
    can.editionTags = [edition]; try container.mainContext.save()
    let saved = try XCTUnwrap(ModelContext(container).fetch(FetchDescriptor<Can>()).first)
    XCTAssertEqual(saved.customCaffeineMilligrams, caffeine.value); XCTAssertEqual(saved.customSugarGrams, sugar.value)
    XCTAssertNil(saved.customTaurineMilligrams); XCTAssertEqual(saved.taurineMilligrams, 1_500)
    let stats = statsOutput(cans: [saved], tags: [edition])
    XCTAssertEqual(stats.totalCaffeineMilligrams, 80); XCTAssertEqual(stats.totalSugarGrams, 26)
    XCTAssertEqual(stats.totalTaurineMilligrams, 1_500)
    // A new detached provider reply cannot mutate accepted records or their ordinary overrides.
    _ = try mapped(set(value: 0), size: 250)
    XCTAssertEqual(saved.customCaffeineMilligrams, 80)
  }

  func testSavedExplicitZeroWinsEditionDefaultAndStats() throws {
    let zero = try mapped(set(value: 0), size: 250)
    let can = Can(name: "Zero", brandIDRaw: BrandID.monsterEnergy.rawValue, status: .drank,
      dateDrank: .now, customCaffeineMilligrams: zero.validatedValue(for: 250))
    let edition = Tag(name: "Default", kind: .edition, brandIDRaw: BrandID.monsterEnergy.rawValue, caffeineMilligrams: 160)
    can.editionTags = [edition]
    XCTAssertEqual(can.caffeineMilligrams, 0)
    XCTAssertEqual(statsOutput(cans: [can], tags: [edition]).totalCaffeineMilligrams, 0)
  }

  private func set(value: Double?, unit: String? = "mg", source: String? = "packaging",
    preparation: String? = "as_sold", key: String = "caffeine", per: String? = "100ml",
    quantity: Double? = nil, perUnit: String? = nil, modifier: String? = nil) -> Set {
    Set(source: source, preparation: preparation, per: per, perQuantity: quantity, perUnit: perUnit,
      nutrients: [key: Nutrient(value: value, unit: unit, modifier: modifier)])
  }
  private func preview(_ item: Set, size: Int? = 250, metric: NutritionMetric = .caffeine) -> BarcodeNutritionPreview {
    BarcodeNutritionMapper.preview(sets: [item], selectedSet: 0, confirmedSize: size, metric: metric)
  }
  private func mapped(_ item: Set, size: Int, metric: NutritionMetric = .caffeine) throws -> BarcodeNutritionSuggestion {
    try XCTUnwrap(preview(item, size: size, metric: metric).suggestion)
  }
  private func statsOutput(cans: [Can], tags: [Tag]) -> StatsAnalysisOutput {
    let request = StatsAnalysisRequest(scope: .allIncludingDisabled,
      sourceRevision: StatsSourceRevision(brands: [], globalSpecialMembership: StatsMembershipFingerprint(), globalSpecialMutation: 0),
      preferencesRevision: 0, defaultsRevision: 0, calendar: .current, calendarReferenceDay: .now,
      wishlistFeaturesEnabled: true, selectedStatus: nil, selectedEditionName: "All",
      selectedSpecialName: "All", selectedFlavourName: "All")
    return StatsAnalysisCalculator.calculate(StatsAnalysisInput(request: request,
      records: cans.map(StatsAnalysisRecord.init(can:)), tags: tags.map(StatsAnalysisTag.init(tag:)),
      brandNames: [:], allTagSelection: "All"))
  }
}
