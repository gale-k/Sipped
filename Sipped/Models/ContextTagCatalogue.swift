import Foundation

// Context tags describe the circumstances around drinking a can. They deliberately remain
// separate from SwiftData's brand-aware drink taxonomy so changing a preset cannot rewrite
// historical mood or occasion strings stored on existing drinks.
nonisolated enum ContextTagKind: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
  case mood
  case occasion

  var id: String { rawValue }

  var displayName: String {
    switch self {
    case .mood: "Mood"
    case .occasion: "Occasion"
    }
  }

  var pluralDisplayName: String {
    switch self {
    case .mood: "Moods"
    case .occasion: "Occasions"
    }
  }
}

// Stable catalogue identity allows two presets to be edited independently even when their names
// change. Drink records still store strings for backwards-compatible backup and display behaviour.
nonisolated struct ContextTagPreset: Codable, Equatable, Hashable, Identifiable, Sendable {
  let id: UUID
  var kind: ContextTagKind
  var name: String

  init(id: UUID = UUID(), kind: ContextTagKind, name: String) {
    self.id = id
    self.kind = kind
    self.name = name
  }
}

nonisolated enum ContextTagCatalogueError: LocalizedError, Equatable {
  case emptyName
  case duplicateName
  case missingPreset

  var errorDescription: String? {
    switch self {
    case .emptyName: "Enter a tag name."
    case .duplicateName: "A tag with this name already exists in this section."
    case .missingPreset: "This context tag is no longer available."
    }
  }
}

// This small document is a portable preference catalogue. Its names are suggestions for future
// form selections; they are never treated as authority over strings already saved on drinks.
nonisolated struct ContextTagCatalogueDocument: Codable, Equatable, Sendable {
  static let currentFormatVersion = 1

  var formatVersion: Int = currentFormatVersion
  var presets: [ContextTagPreset]

  // Deterministic built-in identities survive relaunch before a custom catalogue is first saved.
  // Existing saved UUIDs remain authoritative and are never remapped by display name.
  static let builtIn = ContextTagCatalogueDocument(
    presets:
      CanMood.allCases.map { ContextTagPreset(
        id: SippedPortablePreferenceIdentity.appPreference("context-preset/mood/\($0.rawValue)"),
        kind: .mood, name: $0.rawValue.capitalized) }
      + CanOccasion.allCases.map { ContextTagPreset(
        id: SippedPortablePreferenceIdentity.appPreference("context-preset/occasion/\($0.rawValue)"),
        kind: .occasion, name: $0.rawValue.capitalized) }
  )

  func presets(for kind: ContextTagKind) -> [ContextTagPreset] {
    presets
      .filter { $0.kind == kind }
      .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
  }

  mutating func add(name: String, kind: ContextTagKind) throws {
    let trimmed = Self.trimmed(name)
    guard !trimmed.isEmpty else { throw ContextTagCatalogueError.emptyName }
    guard !contains(name: trimmed, kind: kind) else {
      throw ContextTagCatalogueError.duplicateName
    }
    presets.append(ContextTagPreset(kind: kind, name: trimmed))
  }

  mutating func rename(id: UUID, to name: String) throws {
    guard let index = presets.firstIndex(where: { $0.id == id }) else {
      throw ContextTagCatalogueError.missingPreset
    }
    let trimmed = Self.trimmed(name)
    guard !trimmed.isEmpty else { throw ContextTagCatalogueError.emptyName }
    let kind = presets[index].kind
    guard !presets.contains(where: {
      $0.id != id && $0.kind == kind && Self.lookupKey($0.name) == Self.lookupKey(trimmed)
    }) else {
      throw ContextTagCatalogueError.duplicateName
    }
    presets[index].name = trimmed
  }

  mutating func remove(id: UUID) throws {
    guard let index = presets.firstIndex(where: { $0.id == id }) else {
      throw ContextTagCatalogueError.missingPreset
    }
    presets.remove(at: index)
  }

  func validated() throws -> ContextTagCatalogueDocument {
    guard formatVersion == Self.currentFormatVersion else {
      throw ContextTagCatalogueError.missingPreset
    }
    var keys: Set<String> = []
    var cleaned: [ContextTagPreset] = []
    for preset in presets {
      let name = Self.trimmed(preset.name)
      guard !name.isEmpty else { throw ContextTagCatalogueError.emptyName }
      let key = "\(preset.kind.rawValue):\(Self.lookupKey(name))"
      guard keys.insert(key).inserted else { throw ContextTagCatalogueError.duplicateName }
      cleaned.append(ContextTagPreset(id: preset.id, kind: preset.kind, name: name))
    }
    return ContextTagCatalogueDocument(formatVersion: formatVersion, presets: cleaned)
  }

  private func contains(name: String, kind: ContextTagKind) -> Bool {
    presets.contains { $0.kind == kind && Self.lookupKey($0.name) == Self.lookupKey(name) }
  }

  private static func trimmed(_ value: String) -> String {
    value.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private static func lookupKey(_ value: String) -> String {
    trimmed(value).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
  }
}

// UserDefaults keeps this preference outside the SwiftData schema. A missing or unreadable value
// safely restores the original built-in choices without touching any drink's historical strings.
nonisolated enum ContextTagCatalogueStore {
  static let storageKey = "contextTagCatalogue"

  static func load(defaults: UserDefaults = .standard) -> ContextTagCatalogueDocument {
    document(from: defaults.data(forKey: storageKey) ?? Data())
  }

  static func document(from data: Data) -> ContextTagCatalogueDocument {
    guard !data.isEmpty,
      let decoded = try? JSONDecoder().decode(ContextTagCatalogueDocument.self, from: data),
      let validated = try? decoded.validated()
    else { return .builtIn }
    return validated
  }

  static func encoded(_ document: ContextTagCatalogueDocument) throws -> Data {
    try JSONEncoder().encode(document.validated())
  }

  static func save(_ document: ContextTagCatalogueDocument, defaults: UserDefaults = .standard) throws {
    defaults.set(try encoded(document), forKey: storageKey)
  }
}
