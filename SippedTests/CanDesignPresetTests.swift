import Foundation
import XCTest

@testable import Sipped

final class CanDesignPresetTests: XCTestCase {
  func testBuiltInIdentifiersAndFallbackRemainStable() {
    XCTAssertEqual(
      CanDesignPreset.allCases.map(\.rawValue),
      [
        "classic", "split", "stripe", "wave", "label", "minimal", "outlined", "gradient",
        "chevron", "burst", "orbit", "bolt",
      ]
    )
    XCTAssertEqual(CanDesignPreset.resolve(nil), .classic)
    XCTAssertEqual(CanDesignPreset.resolve("future-design"), .classic)
    XCTAssertEqual(
      CanDesignSecondaryColour.allCases.map(\.rawValue),
      ["adaptive-monochrome", "theme-accent"]
    )
    XCTAssertEqual(CanDesignSecondaryColour.resolve(nil), .adaptiveMonochrome)
    XCTAssertEqual(CanDesignSecondaryColour.resolve("future-colour"), .adaptiveMonochrome)

    // All renderer call sites derive width from this one Red Bull ratio instead of a preset or
    // historic brand silhouette, so changing design can never change the can's apparent size.
    XCTAssertEqual(CanDesignMetrics.width(forHeight: 46), 24, accuracy: 0.000_1)
    XCTAssertEqual(
      CanDesignMetrics.width(forHeight: 92) / 92,
      CanDesignMetrics.aspectRatio,
      accuracy: 0.000_1
    )
  }

  func testExistingPreferenceWithoutDesignMigratesToClassicWithoutChangingIdentity() throws {
    // This is the exact minimal shape of a brand entry written before issue #142. Optional fields
    // are absent so the test proves the existing v1 document remains decodable without a version bump.
    let legacyJSON = Data(
      """
      {
        "formatVersion": 1,
        "brands": [
          {
            "brandIDRaw": "existing-brand",
            "isEnabled": true,
            "isVisibleInFridge": true,
            "logicalOrder": 0,
            "displayName": "Existing Brand",
            "colourHex": "#24A148"
          }
        ]
      }
      """.utf8
    )

    let decoded = try JSONDecoder().decode(BrandPreferencesDocument.self, from: legacyJSON)
    XCTAssertNil(decoded.preference(for: BrandID(rawValue: "existing-brand"))?.selectedCanDesignRawID)
    XCTAssertNil(
      decoded.preference(for: BrandID(rawValue: "existing-brand"))?
        .selectedCanDesignSecondaryColourRawID
    )

    let migrated = decoded.repaired(registry: .supported)
    let preference = try XCTUnwrap(
      migrated.preference(for: BrandID(rawValue: "existing-brand"))
    )
    XCTAssertEqual(preference.selectedCanDesignRawID, CanDesignPreset.classic.rawValue)
    XCTAssertEqual(
      preference.selectedCanDesignSecondaryColourRawID,
      CanDesignSecondaryColour.adaptiveMonochrome.rawValue
    )
    XCTAssertEqual(preference.displayName, "Existing Brand")
    XCTAssertEqual(preference.colourHex, "#24A148")
    XCTAssertTrue(preference.isEnabled)
    XCTAssertTrue(preference.isVisibleInFridge)
  }

  func testNewBrandsReceiveClassicAndAssignmentsAreReusableAndPersisted() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
      "can-design-tests-\(UUID().uuidString)",
      isDirectory: true
    )
    defer { try? FileManager.default.removeItem(at: directory) }

    var document = BrandPreferencesDocument.newInstallDocument()
    let firstID = try document.addBrand(UserBrandDraft(name: "First Brand"))
    let secondID = try document.addBrand(UserBrandDraft(name: "Second Brand"))

    XCTAssertEqual(document.canDesign(for: firstID), .classic)
    XCTAssertEqual(document.canDesign(for: secondID), .classic)
    XCTAssertEqual(document.canDesignSecondaryColour(for: firstID), .adaptiveMonochrome)
    XCTAssertEqual(document.canDesignSecondaryColour(for: secondID), .adaptiveMonochrome)

    // Presets are reusable values, not exclusive assignments or per-drink records.
    document.setSelectedCanDesignRawID(CanDesignPreset.wave.rawValue, for: firstID)
    document.setSelectedCanDesignRawID(CanDesignPreset.wave.rawValue, for: secondID)
    document.setSelectedCanDesignSecondaryColourRawID(
      CanDesignSecondaryColour.themeAccent.rawValue,
      for: firstID
    )
    document.setSelectedCanDesignSecondaryColourRawID(
      CanDesignSecondaryColour.themeAccent.rawValue,
      for: secondID
    )

    let store = BrandPreferencesFileStore(directoryURL: directory)
    try store.save(document)
    let restored = try store.load(registry: .supported)

    XCTAssertEqual(restored.canDesign(for: firstID), .wave)
    XCTAssertEqual(restored.canDesign(for: secondID), .wave)
    XCTAssertEqual(
      restored.preference(for: firstID)?.selectedCanDesignRawID,
      CanDesignPreset.wave.rawValue
    )
    XCTAssertEqual(
      restored.preference(for: secondID)?.selectedCanDesignRawID,
      CanDesignPreset.wave.rawValue
    )
    XCTAssertEqual(restored.canDesignSecondaryColour(for: firstID), .themeAccent)
    XCTAssertEqual(restored.canDesignSecondaryColour(for: secondID), .themeAccent)
  }

  func testUnknownDesignIdentifierIsPreservedWhileRenderingFallsBackSafely() throws {
    let brandID = BrandID(rawValue: "future-brand")
    let futureRawID = "holographic-v2"
    let futureSecondaryRawID = "ultraviolet-accent-v2"
    let source = BrandPreferencesDocument(brands: [
      BrandPreference(
        brandIDRaw: brandID.rawValue,
        isEnabled: true,
        isVisibleInFridge: true,
        logicalOrder: 0,
        selectedCanDesignRawID: futureRawID,
        selectedCanDesignSecondaryColourRawID: futureSecondaryRawID,
        displayName: "Future Brand"
      )
    ])

    let repaired = source.repaired(registry: .supported)

    XCTAssertEqual(repaired.preference(for: brandID)?.selectedCanDesignRawID, futureRawID)
    XCTAssertEqual(
      repaired.preference(for: brandID)?.selectedCanDesignSecondaryColourRawID,
      futureSecondaryRawID
    )
    XCTAssertEqual(repaired.canDesign(for: brandID), .classic)
    XCTAssertEqual(repaired.canDesignSecondaryColour(for: brandID), .adaptiveMonochrome)
    let roundTrip = try JSONDecoder().decode(
      BrandPreferencesDocument.self,
      from: JSONEncoder().encode(repaired)
    )
    XCTAssertEqual(roundTrip.preference(for: brandID)?.selectedCanDesignRawID, futureRawID)
    XCTAssertEqual(
      roundTrip.preference(for: brandID)?.selectedCanDesignSecondaryColourRawID,
      futureSecondaryRawID
    )
  }

  func testBackupPersonalisationRoundTripsAndMergesSelectedDesign() throws {
    let brandID = BrandID(rawValue: "portable-brand")
    var preferences = BrandPreferencesDocument(brands: [
      BrandPreference(
        brandIDRaw: brandID.rawValue,
        isEnabled: true,
        isVisibleInFridge: true,
        logicalOrder: 0,
        displayName: "Portable Brand"
      )
    ])
    preferences.setSelectedCanDesignRawID(CanDesignPreset.outlined.rawValue, for: brandID)
    preferences.setSelectedCanDesignSecondaryColourRawID(
      CanDesignSecondaryColour.themeAccent.rawValue,
      for: brandID
    )

    let source = BackupPersonalisation(brandPreferences: preferences)
    let restored = try JSONDecoder().decode(
      BackupPersonalisation.self,
      from: JSONEncoder().encode(source)
    )
    let merged = try restored.validated().mergingBrandPreferences(
      into: .newInstallDocument(),
      registry: .supported
    )

    XCTAssertEqual(merged.canDesign(for: brandID), .outlined)
    XCTAssertEqual(
      merged.preference(for: brandID)?.selectedCanDesignRawID,
      CanDesignPreset.outlined.rawValue
    )
    XCTAssertEqual(merged.canDesignSecondaryColour(for: brandID), .themeAccent)
  }
}
