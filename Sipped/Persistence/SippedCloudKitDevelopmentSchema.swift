#if DEBUG && !os(visionOS)
import CoreData
import Foundation
import SwiftData

// This opt-in development utility follows Apple's SwiftData schema-initialisation sequence. It uses
// Core Data only to create CloudKit's development record types and retains that coordinator until
// the process exits so CloudKit's final asynchronous callbacks cannot race a removed store. The
// normal app still opens its separate local V3 store, and this utility never reads or copies V3.
nonisolated enum SippedCloudKitDevelopmentSchema {
  static let launchEnvironmentKey = "SIPPED_INITIALIZE_CLOUDKIT_SCHEMA"

  // Schema initialisation completes synchronously, but Core Data can finish bookkeeping on its
  // mirroring delegate afterwards. Process-lifetime retention prevents those callbacks from trying
  // to save through a coordinator whose store has already been removed.
  nonisolated(unsafe) private static var retainedContainer: NSPersistentCloudKitContainer?

  static func isRequested(
    environment: [String: String],
    isTestHost: Bool,
    isUITest: Bool
  ) -> Bool {
    environment[launchEnvironmentKey] == "1" && !isTestHost && !isUITest
  }

  @MainActor
  static func initializeIfRequested(
    environment: [String: String],
    isTestHost: Bool,
    isUITest: Bool
  ) throws -> Bool {
    guard isRequested(
      environment: environment,
      isTestHost: isTestHost,
      isUITest: isUITest
    ) else {
      return false
    }
    guard SippedCloudPlatformPolicy.usesPrivateCloudDatabase else {
      throw SippedCloudStoreError.privateCloudUnavailableOnPlatform
    }
    try initialize()
    return true
  }

  @MainActor
  private static func initialize() throws {
    let configuration = SippedStoreConfiguration.v10ProductionCloudConfiguration()
    guard
      let managedObjectModel = NSManagedObjectModel.makeManagedObjectModel(
        for: SippedStoreConfiguration.v10Schema
      )
    else {
      throw SippedCloudKitDevelopmentSchemaError.managedObjectModelUnavailable
    }

    try autoreleasepool {
      let description = NSPersistentStoreDescription(url: configuration.url)
      description.cloudKitContainerOptions = NSPersistentCloudKitContainerOptions(
        containerIdentifier: SippedCloudContainer.identifier
      )
      // The callback completes before loadPersistentStores returns, allowing schema initialisation
      // to start only after the empty V4 store has loaded successfully.
      description.shouldAddStoreAsynchronously = false

      let container = NSPersistentCloudKitContainer(
        name: SippedCloudContainer.productionStoreName,
        managedObjectModel: managedObjectModel
      )
      container.persistentStoreDescriptions = [description]

      var loadedStoreCount = 0
      var loadError: Error?
      container.loadPersistentStores { _, error in
        loadedStoreCount += 1
        loadError = error
      }
      if let loadError {
        throw loadError
      }
      guard loadedStoreCount == 1 else {
        throw SippedCloudKitDevelopmentSchemaError.storeDidNotLoad
      }

      // CloudKit creates temporary records solely to materialise record types and fields, then
      // removes those records. No V3 collection or preference data enters this empty store.
      try container.initializeCloudKitSchema(options: [])
      retainedContainer = container
    }
  }
}

nonisolated enum SippedCloudKitDevelopmentSchemaError: LocalizedError, Equatable {
  case managedObjectModelUnavailable
  case storeDidNotLoad

  var errorDescription: String? {
    switch self {
    case .managedObjectModelUnavailable:
      "SwiftData could not create the V7 managed object model for CloudKit inspection."
    case .storeDidNotLoad:
      "The empty V7 development store did not load before CloudKit schema initialisation."
    }
  }
}
#endif
