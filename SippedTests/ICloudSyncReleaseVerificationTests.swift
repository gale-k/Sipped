import Foundation
import XCTest

@testable import Sipped

final class ICloudSyncReleaseVerificationTests: XCTestCase {
  func testReleaseRunbookTracksEveryIssueScenario() throws {
    let runbook = try sourceText("docs/ICLOUD_SYNC_RELEASE_VERIFICATION.md")

    // Stable IDs make omissions visible in code review when the release matrix is edited. They
    // cover every scenario retained by the release record without pretending that automated
    // evidence replaces a physical-device, CloudKit Console or TestFlight result. Deferred live
    // resilience scenarios remain visible in issue #171.
    let expectedScenarioIDs: Set<String> = [
      "ADOPT-01", "ADOPT-02", "ADOPT-03", "ADOPT-04", "ADOPT-05", "ADOPT-06",
      "HYDRATE-01", "HYDRATE-02", "HYDRATE-03", "HYDRATE-04", "HYDRATE-05", "HYDRATE-06",
      "CONCUR-01", "CONCUR-02", "CONCUR-03", "CONCUR-04", "CONCUR-05", "CONCUR-06",
      "CONCUR-07", "CONCUR-08",
      "STATE-01", "STATE-02", "STATE-03", "STATE-04",
      "BACKUP-01", "BACKUP-02", "BACKUP-03", "BACKUP-04",
      "PHOTO-01", "PHOTO-02", "PHOTO-03", "PHOTO-04",
      "RELEASE-01", "RELEASE-02", "RELEASE-03", "RELEASE-04", "RELEASE-05", "RELEASE-06",
    ]
    let documentedScenarioIDs = Set(
      runbook
        .split(separator: "\n")
        .compactMap { line -> String? in
          let columns = line.split(separator: "|").map {
            $0.trimmingCharacters(in: .whitespaces)
          }
          guard columns.count >= 2, expectedScenarioIDs.contains(columns[0]) else { return nil }
          return columns[0]
        }
    )

    XCTAssertEqual(documentedScenarioIDs, expectedScenarioIDs)
  }

  func testProductionPromotionRemainsAnExplicitManualGate() throws {
    let runbook = try sourceText("docs/ICLOUD_SYNC_RELEASE_VERIFICATION.md")

    // A repository test can verify the release contract, but it must never convert a pending
    // production operation into a claimed pass. These phrases keep promotion and TestFlight
    // evidence visibly gated on real approval and signed builds.
    for requiredText in [
      "production schema remains unpromoted",
      "Blocked pending approval",
      "Do not select **Deploy Schema Changes**",
      "explicitly approved promotion",
      "signed iPhone and macOS Release products",
      "scripts/verify_cloudkit_distribution_archive.sh",
      "public release remains gated by #171",
      "Rollback and emergency disable",
    ] {
      XCTAssertTrue(runbook.contains(requiredText), "Missing release gate: \(requiredText)")
    }
  }

  func testRetainedDevelopmentSchemaMatchesTheReviewedCloudKitContract() throws {
    let schema = try sourceText("docs/evidence/cloudkit-development-2026-07-29.ckdb")

    // The retained export is intentionally schema-only evidence. These assertions detect an
    // accidental replacement with record data or a schema that loses the V4 identity, asset or
    // coordination fields reviewed in CloudKit Console.
    XCTAssertTrue(schema.hasPrefix("DEFINE SCHEMA"))
    XCTAssertFalse(schema.contains(" UNIQUE"))
    XCTAssertFalse(schema.contains("INSERT "))
    XCTAssertFalse(schema.contains("VALUES "))

    for recordType in [
      "CD_Can", "CD_ExpeditionItem", "CD_ExpeditionPack", "CD_FridgeLayout",
      "CD_GlobalDrinkAssociation", "CD_PortableAppPreference",
      "CD_PortableBrandPreference", "CD_Tag", "SippedInitialSeedLeaseV1",
    ] {
      XCTAssertTrue(
        schema.contains("RECORD TYPE \(recordType) ("),
        "Missing reviewed Development record type: \(recordType)"
      )
    }

    XCTAssertTrue(schema.contains("CD_photoData_ckAsset"))
    XCTAssertTrue(schema.contains("ASSET"))
    XCTAssertTrue(schema.contains("CD_packRecord"))
    XCTAssertTrue(schema.contains("CD_targetCanRecord"))
    XCTAssertTrue(schema.contains("CD_syncID"))
    XCTAssertTrue(schema.contains("QUERYABLE SEARCHABLE SORTABLE"))
  }

  func testDistributionArchiveVerifierRequiresEffectiveProductionEntitlements() throws {
    let verifier = try sourceText("scripts/verify_cloudkit_distribution_archive.sh")

    // The source entitlement plist is a development template. Release evidence must come from the
    // effective entitlements embedded in each signed archive, so keep every distribution invariant
    // explicit and reviewable in the read-only verifier.
    for requiredText in [
      "/usr/bin/codesign -d --entitlements :-",
      "expected_bundle_identifier=\"Kai.Sipped\"",
      "expected_build_number=\"2\"",
      "expected_cloud_container=\"iCloud.Kai.Sipped\"",
      "Apple Development",
      "push_environment",
      "production",
      "get-task-allow",
    ] {
      XCTAssertTrue(verifier.contains(requiredText), "Missing archive check: \(requiredText)")
    }
  }

  func testRunbookDocumentsVisionOSExclusionAndUnverifiedLeaseLimitation() throws {
    let runbook = try sourceText("docs/ICLOUD_SYNC_RELEASE_VERIFICATION.md")

    XCTAssertTrue(runbook.contains("visionOS use explicit local V4 stores"))
    XCTAssertTrue(runbook.contains("has no iCloud or push entitlement"))
    XCTAssertTrue(runbook.contains("unverified** initial seed"))
    XCTAssertTrue(runbook.contains("cannot take over automatically"))
  }

  private func sourceText(_ relativePath: String) throws -> String {
    let testFile = URL(fileURLWithPath: #filePath)
    let repositoryRoot = testFile
      .deletingLastPathComponent()
      .deletingLastPathComponent()
    return try String(
      contentsOf: repositoryRoot.appendingPathComponent(relativePath),
      encoding: .utf8
    )
  }
}
