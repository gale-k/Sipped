import Combine
import Foundation
import SwiftData

// Both preference documents share deterministic, atomic JSON I/O while retaining separate files
// and types. This keeps future backup selection explicit rather than hiding state in UserDefaults.
nonisolated private enum LocalPreferenceFileIO {
  static func decoder() -> JSONDecoder { JSONDecoder() }

  static func encoder() -> JSONEncoder {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return encoder
  }

  static func write<T: Codable & Equatable>(
    _ value: T,
    to fileURL: URL,
    verificationError: Error,
    prepublishValidator: @Sendable (Data) -> Bool
  ) throws -> Data {
    let encoder = encoder()
    let data = try encoder.encode(value)
    // Decode before touching disk so an encoder/schema mistake can never replace a valid file.
    guard try decoder().decode(T.self, from: data) == value else { throw verificationError }
    let fileManager = FileManager.default
    try fileManager.createDirectory(
      at: fileURL.deletingLastPathComponent(),
      withIntermediateDirectories: true
    )

    // Verify a same-directory staging file before the one atomic publish. A failed verification
    // therefore removes only the staging file and leaves the previous live bytes untouched.
    let stagingURL = fileURL.deletingLastPathComponent().appendingPathComponent(
      ".\(fileURL.lastPathComponent).\(UUID().uuidString).staged"
    )
    defer { try? fileManager.removeItem(at: stagingURL) }
    try data.write(to: stagingURL, options: .atomic)
    let stagedData = try Data(contentsOf: stagingURL)
    guard
      prepublishValidator(stagedData),
      try decoder().decode(T.self, from: stagedData) == value
    else {
      throw verificationError
    }

    if fileManager.fileExists(atPath: fileURL.path) {
      _ = try fileManager.replaceItemAt(fileURL, withItemAt: stagingURL)
    } else {
      try fileManager.moveItem(at: stagingURL, to: fileURL)
    }
    return stagedData
  }

  static func defaultDirectoryURL() throws -> URL {
    try FileManager.default.url(
      for: .applicationSupportDirectory,
      in: .userDomainMask,
      appropriateFor: nil,
      create: true
    )
    .appendingPathComponent("Sipped", isDirectory: true)
    .appendingPathComponent("Preferences", isDirectory: true)
  }

  static func restore(_ data: Data?, to fileURL: URL) throws {
    let fileManager = FileManager.default
    if let data {
      try fileManager.createDirectory(
        at: fileURL.deletingLastPathComponent(),
        withIntermediateDirectories: true
      )
      // Rollback bytes were previously read from the verified live file, so exact read-back is the
      // appropriate recovery check instead of decoding with a possibly newer application schema.
      try data.write(to: fileURL, options: .atomic)
      guard try Data(contentsOf: fileURL) == data else {
        throw BrandPreferencesDocumentError.verificationFailed
      }
    } else if fileManager.fileExists(atPath: fileURL.path) {
      // A transaction that created a file must restore the original "absent" state on failure.
      try fileManager.removeItem(at: fileURL)
    }
  }
}

// The compare-and-swap token covers both active files and the preserved legacy source. Comparing
// exact bytes detects another window or process without normalising unknown future fields.
nonisolated struct BrandPreferencesPersistenceSnapshot: Equatable, Sendable {
  let legacyData: Data?
  let portableData: Data?
  let deviceLocalData: Data?
}

nonisolated struct BrandPreferencesFileStore: Sendable {
  // The original filename remains an immutable migration and downgrade source after the split.
  static let filename = "brand-preferences-v1.json"
  static let portableFilename = "portable-brand-preferences-v1.json"
  static let deviceLocalFilename = "device-local-preferences-v1.json"

  let fileURL: URL
  let portableFileURL: URL
  let deviceLocalFileURL: URL
  private let prepublishValidator: @Sendable (Data) -> Bool

  init(
    directoryURL: URL,
    prepublishValidator: @escaping @Sendable (Data) -> Bool = { _ in true }
  ) {
    fileURL = directoryURL.appendingPathComponent(Self.filename)
    portableFileURL = directoryURL.appendingPathComponent(Self.portableFilename)
    deviceLocalFileURL = directoryURL.appendingPathComponent(Self.deviceLocalFilename)
    self.prepublishValidator = prepublishValidator
  }

  static func live() throws -> BrandPreferencesFileStore {
    BrandPreferencesFileStore(directoryURL: try LocalPreferenceFileIO.defaultDirectoryURL())
  }

  func load(
    registry: BrandRegistry = .legacyCompatibility,
    legacyThemeRawID: String? = nil
  ) throws -> BrandPreferencesDocument {
    let source = try currentData()
    guard
      source.legacyData != nil || source.portableData != nil || source.deviceLocalData != nil
    else {
      // No preference file is the authoritative new-install signal. Do not seed third-party brand
      // names; onboarding will invite the user to create their first local brand instead.
      return .newInstallDocument()
    }

    // Decode the legacy aggregate only when one of the split projections still needs migration.
    // Once both split files exist, a preserved old source can never override newer live values.
    var legacy: BrandPreferencesDocument?
    if source.portableData == nil || source.deviceLocalData == nil,
      let legacyData = source.legacyData
    {
      let decoded = try LocalPreferenceFileIO.decoder().decode(
        BrandPreferencesDocument.self,
        from: legacyData
      )
      guard decoded.formatVersion == BrandPreferencesDocument.currentFormatVersion else {
        throw BrandPreferencesDocumentError.unsupportedVersion(decoded.formatVersion)
      }
      legacy = decoded
    }

    let portable: PortableBrandPreferencesDocument
    if let data = source.portableData {
      portable = try LocalPreferenceFileIO.decoder().decode(
        PortableBrandPreferencesDocument.self,
        from: data
      )
      guard portable.formatVersion == PortableBrandPreferencesDocument.currentFormatVersion else {
        throw BrandPreferencesDocumentError.unsupportedVersion(portable.formatVersion)
      }
    } else {
      portable = legacy?.portableDocument ?? PortableBrandPreferencesDocument(brands: [])
    }

    let deviceLocal: DeviceLocalPreferencesDocument
    if let data = source.deviceLocalData {
      deviceLocal = try LocalPreferenceFileIO.decoder().decode(
        DeviceLocalPreferencesDocument.self,
        from: data
      )
      guard deviceLocal.formatVersion == DeviceLocalPreferencesDocument.currentFormatVersion else {
        throw BrandPreferencesDocumentError.unsupportedVersion(deviceLocal.formatVersion)
      }
    } else {
      deviceLocal = legacy?.deviceLocalDocument ?? DeviceLocalPreferencesDocument()
    }

    let repaired = BrandPreferencesDocument(
      portableDocument: portable,
      deviceLocalDocument: deviceLocal
    ).repaired(registry: registry, legacyThemeRawID: legacyThemeRawID)

    if legacy != nil && (source.portableData == nil || source.deviceLocalData == nil) {
      // Publish both projections as one recoverable migration. The original V1 aggregate is never
      // deleted or rewritten, and an interrupted second write rolls the first back byte-for-byte.
      _ = try publish(
        repaired,
        replacing: source,
        writesOnlyMissingFiles: true
      )
    }
    return repaired
  }

  func save(_ document: BrandPreferencesDocument) throws {
    _ = try save(document, replacing: currentData())
  }

  func save(
    _ document: BrandPreferencesDocument,
    replacing expectedCurrentData: BrandPreferencesPersistenceSnapshot
  ) throws -> BrandPreferencesPersistenceSnapshot {
    guard try currentData() == expectedCurrentData else {
      throw BrandPreferencesDocumentError.staleWrite
    }
    return try publish(document, replacing: expectedCurrentData)
  }

  func currentData() throws -> BrandPreferencesPersistenceSnapshot {
    BrandPreferencesPersistenceSnapshot(
      legacyData: try dataIfPresent(at: fileURL),
      portableData: try dataIfPresent(at: portableFileURL),
      deviceLocalData: try dataIfPresent(at: deviceLocalFileURL)
    )
  }

  private func publish(
    _ document: BrandPreferencesDocument,
    replacing source: BrandPreferencesPersistenceSnapshot,
    writesOnlyMissingFiles: Bool = false
  ) throws -> BrandPreferencesPersistenceSnapshot {
    guard document.formatVersion == BrandPreferencesDocument.currentFormatVersion else {
      throw BrandPreferencesDocumentError.unsupportedVersion(document.formatVersion)
    }
    let portable = document.portableDocument
    let deviceLocal = document.deviceLocalDocument
    let encodedPortable = try LocalPreferenceFileIO.encoder().encode(portable)
    let encodedDeviceLocal = try LocalPreferenceFileIO.encoder().encode(deviceLocal)
    let writesPortable =
      (!writesOnlyMissingFiles || source.portableData == nil)
      && source.portableData != encodedPortable
    let writesDeviceLocal =
      (!writesOnlyMissingFiles || source.deviceLocalData == nil)
      && source.deviceLocalData != encodedDeviceLocal

    do {
      if writesPortable {
        _ = try LocalPreferenceFileIO.write(
          portable,
          to: portableFileURL,
          verificationError: BrandPreferencesDocumentError.verificationFailed,
          prepublishValidator: prepublishValidator
        )
      }
      if writesDeviceLocal {
        _ = try LocalPreferenceFileIO.write(
          deviceLocal,
          to: deviceLocalFileURL,
          verificationError: BrandPreferencesDocumentError.verificationFailed,
          prepublishValidator: prepublishValidator
        )
      }
    } catch {
      do {
        if writesPortable {
          try LocalPreferenceFileIO.restore(source.portableData, to: portableFileURL)
        }
        if writesDeviceLocal {
          try LocalPreferenceFileIO.restore(source.deviceLocalData, to: deviceLocalFileURL)
        }
      } catch {
        // An uncertain rollback blocks the controller through the surfaced verification error.
        throw BrandPreferencesDocumentError.verificationFailed
      }
      throw error
    }
    return try currentData()
  }

  private func dataIfPresent(at url: URL) throws -> Data? {
    guard FileManager.default.fileExists(atPath: url.path) else { return nil }
    return try Data(contentsOf: url)
  }
}

nonisolated struct FridgeLayoutFileStore: Sendable {
  static let filename = "fridge-layout-v1.json"

  let fileURL: URL
  private let prepublishValidator: @Sendable (Data) -> Bool

  init(
    directoryURL: URL,
    prepublishValidator: @escaping @Sendable (Data) -> Bool = { _ in true }
  ) {
    fileURL = directoryURL.appendingPathComponent(Self.filename)
    self.prepublishValidator = prepublishValidator
  }

  static func live() throws -> FridgeLayoutFileStore {
    FridgeLayoutFileStore(directoryURL: try LocalPreferenceFileIO.defaultDirectoryURL())
  }

  func load(defaultDocument: FridgeLayoutDocument) throws -> FridgeLayoutDocument {
    guard FileManager.default.fileExists(atPath: fileURL.path) else {
      return try defaultDocument.validated()
    }
    let decoded = try LocalPreferenceFileIO.decoder().decode(
      FridgeLayoutDocument.self,
      from: Data(contentsOf: fileURL)
    )
    return try decoded.validated()
  }

  func save(_ document: FridgeLayoutDocument) throws {
    _ = try write(document)
  }

  func save(
    _ document: FridgeLayoutDocument,
    replacing expectedCurrentData: Data?
  ) throws -> Data {
    guard try currentData() == expectedCurrentData else {
      throw FridgeLayoutDocumentError.staleWrite
    }
    return try write(document)
  }

  func currentData() throws -> Data? {
    guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
    return try Data(contentsOf: fileURL)
  }

  private func write(_ document: FridgeLayoutDocument) throws -> Data {
    let validated = try document.validated()
    return try LocalPreferenceFileIO.write(
      validated,
      to: fileURL,
      verificationError: FridgeLayoutDocumentError.verificationFailed,
      prepublishValidator: prepublishValidator
    )
  }
}

@MainActor
final class FridgeLayoutController: ObservableObject {
  @Published private(set) var document: FridgeLayoutDocument
  @Published private(set) var loadErrorMessage: String?

  private let store: FridgeLayoutFileStore?
  private var persistedFileData: Data?
  // Adoption keeps layout edits on the mounted replica, just like portable brand preferences.
  var portablePreferencesContainer: ModelContainer?

  init(defaultDocument: FridgeLayoutDocument) {
    document = defaultDocument
    persistedFileData = nil
    do {
      let liveStore = try FridgeLayoutFileStore.live()
      store = liveStore
      do {
        persistedFileData = try liveStore.currentData()
        document = try liveStore.load(defaultDocument: defaultDocument)
        loadErrorMessage = nil
      } catch {
        // Preserve an unreadable or future layout and block edits instead of replacing it.
        loadErrorMessage = error.localizedDescription
      }
    } catch {
      store = nil
      loadErrorMessage = error.localizedDescription
    }
  }

  init(
    document: FridgeLayoutDocument,
    store: FridgeLayoutFileStore? = nil
  ) {
    self.store = store
    persistedFileData = try? store?.currentData()
    self.document = (try? document.validated()) ?? FridgeLayoutDocument(placements: [])
    loadErrorMessage = nil
  }

  func reload(defaultDocument: FridgeLayoutDocument) {
    guard let store else { return }
    do {
      persistedFileData = try store.currentData()
      document = try store.load(defaultDocument: defaultDocument)
      loadErrorMessage = nil
    } catch {
      loadErrorMessage = error.localizedDescription
    }
  }

  func commit(
    _ draft: FridgeLayoutDocument,
    expectedSource: FridgeLayoutDocument? = nil,
    updatesPortableStore: Bool = true,
    savePortableChanges: (ModelContext) throws -> Void = { try $0.saveWithRollback() }
  ) throws {
    guard loadErrorMessage == nil else {
      throw FridgeLayoutDocumentError.unresolvedLoadFailure
    }
    if let expectedSource, expectedSource != document {
      throw FridgeLayoutDocumentError.staleWrite
    }
    let validated = try draft.validated()
    let changesLayout = updatesPortableStore && validated != document
    let context = changesLayout ? portablePreferencesContainer.map(ModelContext.init) : nil
    context?.autosaveEnabled = false
    defer { context?.rollback() }
    if let context {
      try SippedV4PortablePreferencesCopy.stageLayoutChange(validated, in: context)
    }
    let previousDocument = document
    var savedFile = false
    if let store {
      persistedFileData = try store.save(validated, replacing: persistedFileData)
      savedFile = true
    }
    do {
      if let context, context.hasChanges { try savePortableChanges(context) }
    } catch {
      // Hydration treats the managed record as authoritative. Restore the file on a failed save
      // so Done cannot report a durable edit that the next import would silently undo.
      if savedFile, let store {
        do {
          persistedFileData = try store.save(previousDocument, replacing: persistedFileData)
        } catch {
          loadErrorMessage = error.localizedDescription
          throw FridgeLayoutDocumentError.verificationFailed
        }
      }
      throw error
    }
    // Keep the previous layout visible until both durable writes have succeeded.
    document = validated
  }

  func preflightCommit(expectedSource: FridgeLayoutDocument) throws {
    guard loadErrorMessage == nil else {
      throw FridgeLayoutDocumentError.unresolvedLoadFailure
    }
    guard expectedSource == document else {
      throw FridgeLayoutDocumentError.staleWrite
    }
    if let store, try store.currentData() != persistedFileData {
      throw FridgeLayoutDocumentError.staleWrite
    }
  }

  func enterTransactionRecoveryState(
    restoring document: FridgeLayoutDocument,
    detail: String
  ) {
    // A failed compensating write may leave uncertain bytes on disk. Keep Home on the known-good
    // pre-edit layout and block further writes until reload/relaunch can reconcile the live file.
    self.document = document
    loadErrorMessage = detail
  }
}

@MainActor
final class BrandPreferencesController: ObservableObject {
  // Visible preference edits publish explicitly. Last-destination metadata is persisted silently
  // so NavigationStack is not rebuilt while it is in the middle of applying the same route.
  private(set) var document: BrandPreferencesDocument
  @Published private(set) var loadErrorMessage: String?

  // Theme scopes observe this deliberately narrow projection instead of the whole preferences
  // controller. Navigation snapshots, fridge order and visibility therefore cannot repaint every
  // preserved tab when their values change.
  private(set) lazy var themeProjection = BrandThemePreferencesProjection(document: document)

  private let registry: BrandRegistry
  private let legacyThemeRawID: String?
  private let store: BrandPreferencesFileStore?
  private var persistedFileData: BrandPreferencesPersistenceSnapshot?
  // Adoption rebinds this whenever the active store changes. User saves must reach the managed
  // replica before publishing, because cloud hydration later treats those rows as authoritative.
  var portablePreferencesContainer: ModelContainer?

  init(
    registry: BrandRegistry = .legacyCompatibility,
    legacyThemeRawID: String? = SippedProcessDefaults.current.string(
      forKey: SippedAppTheme.storageKey
    )
  ) {
    self.registry = registry
    self.legacyThemeRawID = legacyThemeRawID
    document = .newInstallDocument()
    persistedFileData = nil

    do {
      let liveStore = try BrandPreferencesFileStore.live()
      store = liveStore
      do {
        document = try liveStore.load(registry: registry, legacyThemeRawID: legacyThemeRawID)
        // Loading may migrate the combined V1 source into the two split files. Capture the
        // post-migration bytes so the first edit compares against the actual live representation.
        persistedFileData = try liveStore.currentData()
        loadErrorMessage = nil
      } catch {
        // Keep the unreadable/future file untouched. The settings UI exposes the problem and
        // blocks writes rather than silently replacing state with the shown in-memory defaults.
        loadErrorMessage = error.localizedDescription
      }
    } catch {
      store = nil
      persistedFileData = nil
      loadErrorMessage = error.localizedDescription
    }
  }

  init(
    document: BrandPreferencesDocument,
    registry: BrandRegistry = .legacyCompatibility,
    store: BrandPreferencesFileStore? = nil,
    legacyThemeRawID: String? = nil
  ) {
    self.registry = registry
    self.store = store
    self.legacyThemeRawID = legacyThemeRawID
    persistedFileData = try? store?.currentData()
    self.document = document.repaired(
      registry: registry,
      legacyThemeRawID: legacyThemeRawID
    )
    loadErrorMessage = nil
  }

  func reload() {
    guard let store else { return }
    do {
      let loaded = try store.load(registry: registry, legacyThemeRawID: legacyThemeRawID)
      persistedFileData = try store.currentData()
      objectWillChange.send()
      document = loaded
      themeProjection.update(from: loaded)
      loadErrorMessage = nil
    } catch {
      loadErrorMessage = error.localizedDescription
    }
  }

  func commit(
    _ draft: BrandPreferencesDocument,
    expectedSource: BrandPreferencesDocument? = nil,
    updatesPortableStore: Bool = true,
    savePortableChanges: (ModelContext) throws -> Void = { try $0.saveWithRollback() }
  ) throws {
    guard loadErrorMessage == nil else {
      throw BrandPreferencesDocumentError.unresolvedLoadFailure
    }
    if let expectedSource, expectedSource != document {
      throw BrandPreferencesDocumentError.staleWrite
    }
    let repaired = draft.repaired(registry: registry, legacyThemeRawID: legacyThemeRawID)
    let changesBrands = updatesPortableStore && repaired.brands != document.brands
    let context = changesBrands ? portablePreferencesContainer.map(ModelContext.init) : nil
    context?.autosaveEnabled = false
    defer { context?.rollback() }
    if let context {
      try SippedV4PortablePreferencesCopy.stageBrandChanges(
        from: document, to: repaired, in: context
      )
    }
    let previousDocument = document
    var savedFile = false
    if let store {
      guard let persistedFileData else {
        throw BrandPreferencesDocumentError.staleWrite
      }
      self.persistedFileData = try store.save(repaired, replacing: persistedFileData)
      savedFile = true
    }
    do {
      if let context, context.hasChanges { try savePortableChanges(context) }
    } catch {
      // A failed managed save must not leave a successful-looking file-only edit. Compensate the
      // verified file write and keep the editor open; block later writes if compensation fails.
      if savedFile, let store, let persistedFileData {
        do {
          self.persistedFileData = try store.save(previousDocument, replacing: persistedFileData)
        } catch {
          loadErrorMessage = error.localizedDescription
          throw BrandPreferencesDocumentError.verificationFailed
        }
      }
      throw error
    }
    // Publish only after the complete atomic write and read-back verification succeeds.
    objectWillChange.send()
    document = repaired
    themeProjection.update(from: repaired)
  }

  func preflightCommit(expectedSource: BrandPreferencesDocument) throws {
    guard loadErrorMessage == nil else {
      throw BrandPreferencesDocumentError.unresolvedLoadFailure
    }
    guard expectedSource == document else {
      throw BrandPreferencesDocumentError.staleWrite
    }
    if let store {
      guard let persistedFileData, try store.currentData() == persistedFileData else {
        throw BrandPreferencesDocumentError.staleWrite
      }
    }
  }

  func enterTransactionRecoveryState(
    restoring document: BrandPreferencesDocument,
    detail: String
  ) {
    // A failed compensating write means the on-disk bytes are uncertain. Keep the known pre-restore
    // projection visible and block further writes until reload/relaunch reconciles the file.
    objectWillChange.send()
    self.document = document
    themeProjection.update(from: document)
    loadErrorMessage = detail
  }

  func recordNavigationSnapshot(_ snapshot: AppNavigationSnapshot) throws {
    var updated = document
    updated.recordNavigationSnapshot(snapshot)
    guard updated != document else { return }
    guard loadErrorMessage == nil else {
      throw BrandPreferencesDocumentError.unresolvedLoadFailure
    }
    // Navigation records use the same verified CAS write as visible settings. They update the
    // controller's complete source document without emitting objectWillChange: no visible setting
    // changed, and publishing here would ask NavigationStack to rebuild during its own path update.
    if let store {
      guard let persistedFileData else {
        throw BrandPreferencesDocumentError.staleWrite
      }
      self.persistedFileData = try store.save(updated, replacing: persistedFileData)
    }
    document = updated
  }

  func migrateLegacyDisplaySettingsIfNeeded(
    from records: [LegacyBrandDisplayRecord]
  ) {
    guard loadErrorMessage == nil else { return }
    let migrated = document.migratingLegacyDisplaySettings(from: records)
    guard migrated != document else { return }

    do {
      // The same verified compare-and-swap used by explicit edits makes this migration safe when
      // another app window changes brand settings during launch.
      try commit(migrated, expectedSource: document)
    } catch {
      // Keep the readable in-memory source and block later writes until Reload reconciles the
      // file. Rendering still has safe Story-on and Texture-off fallbacks for nil values.
      loadErrorMessage = error.localizedDescription
    }
  }
}

@MainActor
final class BrandThemePreferencesProjection: ObservableObject {
  @Published private(set) var document: BrandPreferencesDocument

  init(document: BrandPreferencesDocument) {
    self.document = document
  }

  func update(from updatedDocument: BrandPreferencesDocument) {
    guard Self.signature(for: document) != Self.signature(for: updatedDocument) else { return }
    document = updatedDocument
  }

  private struct Entry: Hashable {
    let brandIDRaw: String
    let isEnabled: Bool
    let selectedThemeRawID: String?
  }

  private static func signature(for document: BrandPreferencesDocument) -> [Entry] {
    // Ordering and fridge-only values are intentionally absent because the resolver never reads
    // them. Sorting makes the comparison deterministic for repaired and imported documents.
    document.brands
      .map {
        Entry(
          brandIDRaw: $0.brandIDRaw,
          isEnabled: $0.isEnabled,
          selectedThemeRawID: $0.selectedThemeRawID
        )
      }
      .sorted { $0.brandIDRaw < $1.brandIDRaw }
  }
}
