import Foundation
import CoreData
import SwiftData
import XCTest

@testable import Sipped

@MainActor
final class CloudPersistenceConfigurationTests: XCTestCase {
  func testProductionConfigurationUsesConfirmedPrivateContainerAndFreshV4Store() throws {
    let configuration = SippedStoreConfiguration.v4ProductionCloudConfiguration()

    XCTAssertEqual(SippedCloudContainer.identifier, "iCloud.Kai.Sipped")
    XCTAssertEqual(configuration.cloudKitContainerIdentifier, SippedCloudContainer.identifier)
    XCTAssertEqual(configuration.name, SippedCloudContainer.productionStoreName)
    XCTAssertFalse(configuration.isStoredInMemoryOnly)
    XCTAssertTrue(configuration.allowsSave)
    XCTAssertTrue(configuration.url.lastPathComponent.contains("SippedCloudV4"))
    XCTAssertNotEqual(
      configuration.url.lastPathComponent,
      "default.store",
      "The private V4 configuration must never reopen the existing local V3 store"
    )
  }

  func testEveryNonProductionV4RoleExplicitlyDisablesCloudKit() throws {
    for role in SippedV4LocalStoreRole.allCases {
      let configuration = SippedStoreConfiguration.v4LocalConfiguration(
        role: role,
        isStoredInMemoryOnly: role != .localApplication
      )
      XCTAssertNil(
        configuration.cloudKitContainerIdentifier,
        "\(role.rawValue) unexpectedly discovered a CloudKit container"
      )
      XCTAssertEqual(configuration.name, role.rawValue)
    }

    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent(
        "SippedCloudPersistenceConfigurationTests-\(UUID().uuidString)",
        isDirectory: true
      )
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    // Opening each public role-specific factory proves they remain independent local stores after
    // the app target gains iCloud entitlements.
    let testContainer = try SippedStoreConfiguration.makeV4TestContainer()
    let previewContainer = try SippedStoreConfiguration.makeV4PreviewContainer()
    let fixtureContainer = try SippedStoreConfiguration.makeV4FixtureContainer(
      at: directory.appendingPathComponent("fixture.store")
    )
    let stagingContainer = try SippedStoreConfiguration.makeV4MigrationStagingContainer(
      at: directory.appendingPathComponent("staging.store")
    )
    let recoveryContainer = try SippedStoreConfiguration.makeV4RecoveryContainer(
      at: directory.appendingPathComponent("recovery.store")
    )

    for container in [
      testContainer,
      previewContainer,
      fixtureContainer,
      stagingContainer,
      recoveryContainer,
    ] {
      let configuration = try XCTUnwrap(container.configurations.first)
      XCTAssertNil(configuration.cloudKitContainerIdentifier)
      XCTAssertEqual(
        try container.mainContext.fetchCount(FetchDescriptor<SippedSchemaV4.Can>()),
        0
      )
    }
  }

  func testPlatformPolicySupportsOnlyTheVerifiedDeviceClasses() throws {
    XCTAssertTrue(SippedCloudPlatformPolicy.usesPrivateCloudDatabase(for: .phone))
    XCTAssertTrue(SippedCloudPlatformPolicy.usesPrivateCloudDatabase(for: .desktop))
    XCTAssertFalse(SippedCloudPlatformPolicy.usesPrivateCloudDatabase(for: .tablet))
    XCTAssertFalse(SippedCloudPlatformPolicy.usesPrivateCloudDatabase(for: .spatial))

    #if os(visionOS)
    XCTAssertFalse(SippedCloudPlatformPolicy.usesPrivateCloudDatabase)
    XCTAssertThrowsError(try SippedStoreConfiguration.makeV4ProductionCloudContainer()) { error in
      XCTAssertEqual(
        error as? SippedCloudStoreError,
        .privateCloudUnavailableOnPlatform
      )
    }
    #elseif os(macOS)
    XCTAssertTrue(SippedCloudPlatformPolicy.usesPrivateCloudDatabase)
    #endif
  }

  func testProjectCapabilitiesEntitlementsAndBackgroundModeMatchTheContract() throws {
    let cloudEntitlements = try propertyList("Sipped/Sipped.entitlements")
    XCTAssertEqual(
      cloudEntitlements["com.apple.developer.icloud-container-identifiers"] as? [String],
      [SippedCloudContainer.identifier]
    )
    XCTAssertEqual(
      cloudEntitlements["com.apple.developer.icloud-services"] as? [String],
      ["CloudKit"]
    )
    // The source plist is shared by Debug and Release; the build setting supplies the effective
    // development or production push value that is verified separately in signed archives.
    XCTAssertEqual(
      cloudEntitlements["aps-environment"] as? String,
      "$(SIPPED_APS_ENVIRONMENT)"
    )
    XCTAssertEqual(
      cloudEntitlements["com.apple.developer.aps-environment"] as? String,
      "$(SIPPED_APS_ENVIRONMENT)"
    )

    let visionEntitlements = try propertyList("Sipped/SippedVision.entitlements")
    XCTAssertNil(visionEntitlements["com.apple.developer.icloud-container-identifiers"])
    XCTAssertNil(visionEntitlements["com.apple.developer.icloud-services"])

    let info = try propertyList("Sipped/Info.plist")
    XCTAssertTrue((info["UIBackgroundModes"] as? [String])?.contains("remote-notification") == true)

    let project = try sourceText("Sipped.xcodeproj/project.pbxproj")
    for requiredSetting in [
      "CODE_SIGN_ENTITLEMENTS = Sipped/Sipped.entitlements;",
      "\"CODE_SIGN_ENTITLEMENTS[sdk=xros*]\" = Sipped/SippedVision.entitlements;",
      "\"CODE_SIGN_ENTITLEMENTS[sdk=xrsimulator*]\" = Sipped/SippedVision.entitlements;",
      "com.apple.BackgroundModes",
      "com.apple.Push",
      "com.apple.iCloud",
      "ENABLE_OUTGOING_NETWORK_CONNECTIONS = YES;",
    ] {
      XCTAssertTrue(project.contains(requiredSetting), "Missing project setting \(requiredSetting)")
    }

    // Both app and extension configurations use the deliberate TestFlight candidate number.
    // Keeping all four settings together prevents an embedded extension version mismatch.
    XCTAssertEqual(
      project.components(separatedBy: "CURRENT_PROJECT_VERSION = 2;").count - 1,
      4
    )

    // Debug keeps its convenient development identity, while Release allows automatic signing to
    // choose the distribution identity required by the archive/export operation.
    XCTAssertEqual(
      project.components(
        separatedBy: "\"CODE_SIGN_IDENTITY[sdk=macosx*]\" = \"Apple Development\";"
      ).count - 1,
      1
    )
  }

  func testWidgetTargetsShareOnlyTheIOSAppGroupContract() throws {
    // Widgets are iOS-only, so the shared group belongs on the iOS app override and extension
    // without broadening the already-reviewed macOS or visionOS entitlement surfaces.
    let macEntitlements = try propertyList("Sipped/Sipped.entitlements")
    let iOSEntitlements = try propertyList("Sipped/SippediOS.entitlements")
    let visionEntitlements = try propertyList("Sipped/SippedVision.entitlements")
    let widgetEntitlements = try propertyList("SippedWidgets/SippedWidgets.entitlements")
    XCTAssertNil(macEntitlements["com.apple.security.application-groups"])
    XCTAssertNil(visionEntitlements["com.apple.security.application-groups"])
    XCTAssertEqual(
      iOSEntitlements["com.apple.security.application-groups"] as? [String],
      [SippedWidgetConstants.appGroupIdentifier]
    )
    XCTAssertEqual(
      widgetEntitlements["com.apple.security.application-groups"] as? [String],
      [SippedWidgetConstants.appGroupIdentifier]
    )

    // The app keeps its existing CloudKit capability, while the extension is deliberately limited
    // to the snapshot container and therefore cannot open or migrate the production SwiftData store.
    XCTAssertEqual(
      iOSEntitlements["com.apple.developer.icloud-container-identifiers"] as? [String],
      [SippedCloudContainer.identifier]
    )
    XCTAssertNil(widgetEntitlements["com.apple.developer.icloud-container-identifiers"])

    let project = try sourceText("Sipped.xcodeproj/project.pbxproj")
    for requiredSetting in [
      "\"CODE_SIGN_ENTITLEMENTS[sdk=iphoneos*]\" = Sipped/SippediOS.entitlements;",
      "\"CODE_SIGN_ENTITLEMENTS[sdk=iphonesimulator*]\" = Sipped/SippediOS.entitlements;",
      "CODE_SIGN_ENTITLEMENTS = SippedWidgets/SippedWidgets.entitlements;",
    ] {
      XCTAssertTrue(project.contains(requiredSetting), "Missing widget setting \(requiredSetting)")
    }
  }

  #if DEBUG && !os(visionOS)
  func testGeneratedCoreDataModelCanBeInspectedBeforeSchemaCreation() throws {
    let swiftDataSchema = SippedStoreConfiguration.v4Schema
    let managedObjectModel = try XCTUnwrap(
      NSManagedObjectModel.makeManagedObjectModel(for: swiftDataSchema)
    )

    // CloudKit record types are generated from this managed-object representation. Compare every
    // generated field and relationship with V4 before a developer changes the remote schema.
    let managedEntitiesByName = Dictionary(
      uniqueKeysWithValues: try managedObjectModel.entities.map { entity in
        (try XCTUnwrap(entity.name), entity)
      }
    )
    XCTAssertEqual(Set(managedEntitiesByName.keys), Set(swiftDataSchema.entities.map(\.name)))

    for swiftDataEntity in swiftDataSchema.entities {
      let managedEntity = try XCTUnwrap(managedEntitiesByName[swiftDataEntity.name])
      XCTAssertEqual(
        Set(managedEntity.attributesByName.keys),
        Set(swiftDataEntity.attributes.map(\.name)),
        "Generated attributes differ for \(swiftDataEntity.name)"
      )
      XCTAssertEqual(
        Set(managedEntity.relationshipsByName.keys),
        Set(swiftDataEntity.relationships.map(\.name)),
        "Generated relationships differ for \(swiftDataEntity.name)"
      )
      XCTAssertTrue(
        managedEntity.uniquenessConstraints.isEmpty,
        "\(swiftDataEntity.name) generated an unsupported uniqueness constraint"
      )

      for swiftDataRelationship in swiftDataEntity.relationships {
        let managedRelationship = try XCTUnwrap(
          managedEntity.relationshipsByName[swiftDataRelationship.name]
        )
        XCTAssertTrue(managedRelationship.isOptional)
        XCTAssertEqual(
          managedRelationship.inverseRelationship?.name,
          swiftDataRelationship.inverseName
        )
        XCTAssertNotEqual(managedRelationship.deleteRule, .denyDeleteRule)
      }
    }

    let managedPhoto = try XCTUnwrap(
      managedEntitiesByName["Can"]?.attributesByName["photoData"]
    )
    XCTAssertTrue(managedPhoto.allowsExternalBinaryDataStorage)
  }

  func testDevelopmentSchemaInitializerRequiresAnExplicitNonTestLaunch() {
    let key = SippedCloudKitDevelopmentSchema.launchEnvironmentKey

    XCTAssertFalse(
      SippedCloudKitDevelopmentSchema.isRequested(
        environment: [:],
        isTestHost: false,
        isUITest: false
      )
    )
    XCTAssertFalse(
      SippedCloudKitDevelopmentSchema.isRequested(
        environment: [key: "1"],
        isTestHost: true,
        isUITest: false
      )
    )
    XCTAssertFalse(
      SippedCloudKitDevelopmentSchema.isRequested(
        environment: [key: "1"],
        isTestHost: false,
        isUITest: true
      )
    )
    XCTAssertTrue(
      SippedCloudKitDevelopmentSchema.isRequested(
        environment: [key: "1"],
        isTestHost: false,
        isUITest: false
      )
    )
  }
  #endif

  private func propertyList(_ relativePath: String) throws -> [String: Any] {
    let data = try Data(contentsOf: repositoryURL(relativePath))
    return try XCTUnwrap(
      PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
    )
  }

  private func sourceText(_ relativePath: String) throws -> String {
    try String(contentsOf: repositoryURL(relativePath), encoding: .utf8)
  }

  private func repositoryURL(_ relativePath: String) -> URL {
    URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .appendingPathComponent(relativePath)
  }
}
