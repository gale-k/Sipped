import Foundation

// Stats groups use stable identifiers so saved layouts survive title and presentation changes.
nonisolated enum StatsSectionGroup: String, CaseIterable, Hashable, Identifiable, Sendable {
  case taste
  case activity
  case collection
  case comparisons

  var id: String { rawValue }

  var title: String {
    switch self {
    case .taste: "Your taste"
    case .activity: "Activity"
    case .collection: "Collection"
    case .comparisons: "Ratings & comparisons"
    }
  }

  var subtitle: String {
    switch self {
    case .taste: "Rating highlights and deeper insights"
    case .activity: "Logged dates, context and collection growth"
    case .collection: "Totals, status and tags"
    case .comparisons: "Flavour ratings and drink comparisons"
    }
  }

  var systemImage: String {
    switch self {
    case .taste: "star.bubble.fill"
    case .activity: "calendar.badge.clock"
    case .collection: "square.grid.2x2.fill"
    case .comparisons: "chart.bar.xaxis"
    }
  }
}

// Raw identifiers let an older app ignore a future section instead of rejecting the whole layout.
nonisolated struct StatsSectionLayoutRecord: Codable, Equatable, Sendable {
  var sectionRaw: String
  var isEnabled: Bool

  init(sectionRaw: String, isEnabled: Bool) {
    self.sectionRaw = sectionRaw
    self.isEnabled = isEnabled
  }

  init(section: StatsSectionGroup, isEnabled: Bool = true) {
    sectionRaw = section.rawValue
    self.isEnabled = isEnabled
  }
}

nonisolated struct StatsSectionLayoutDocument: Codable, Equatable, Sendable {
  static let storageKey = "statsSectionLayout.v1"
  static let currentFormatVersion = 1

  var formatVersion = currentFormatVersion
  var records: [StatsSectionLayoutRecord]

  static let defaultDocument = StatsSectionLayoutDocument(
    records: StatsSectionGroup.allCases.map { StatsSectionLayoutRecord(section: $0) }
  )

  // Repair preserves the first saved occurrence and appends newly introduced groups as visible.
  func repaired() -> Self {
    var seen = Set<StatsSectionGroup>()
    var repairedRecords: [StatsSectionLayoutRecord] = []
    for record in records {
      guard let section = StatsSectionGroup(rawValue: record.sectionRaw),
            seen.insert(section).inserted else { continue }
      repairedRecords.append(.init(section: section, isEnabled: record.isEnabled))
    }
    for section in StatsSectionGroup.allCases where !seen.contains(section) {
      repairedRecords.append(.init(section: section))
    }
    return Self(records: repairedRecords)
  }

  var orderedSections: [StatsSectionGroup] {
    repaired().records.compactMap { StatsSectionGroup(rawValue: $0.sectionRaw) }
  }

  var enabledSections: [StatsSectionGroup] {
    repaired().records.compactMap { record in
      guard record.isEnabled else { return nil }
      return StatsSectionGroup(rawValue: record.sectionRaw)
    }
  }

  func isEnabled(_ section: StatsSectionGroup) -> Bool {
    repaired().records.first { $0.sectionRaw == section.rawValue }?.isEnabled ?? true
  }

  mutating func setEnabled(_ isEnabled: Bool, for section: StatsSectionGroup) {
    self = repaired()
    guard let index = records.firstIndex(where: { $0.sectionRaw == section.rawValue }) else {
      return
    }
    records[index].isEnabled = isEnabled
  }

  mutating func move(_ section: StatsSectionGroup, by offset: Int) {
    self = repaired()
    guard let source = records.firstIndex(where: { $0.sectionRaw == section.rawValue }) else {
      return
    }
    let destination = source + offset
    guard records.indices.contains(destination) else { return }
    let record = records.remove(at: source)
    records.insert(record, at: destination)
  }

  // List destinations describe the insertion point before removal. Adjust it by the number of
  // earlier source records, keeping each record's visibility attached during either drag direction.
  mutating func move(fromOffsets source: IndexSet, toOffset destination: Int) {
    self = repaired()
    guard !source.isEmpty, source.allSatisfy({ records.indices.contains($0) }),
          (0...records.count).contains(destination) else { return }
    let moved = source.map { records[$0] }
    let insertion = destination - source.filter { $0 < destination }.count
    for index in source.reversed() {
      records.remove(at: index)
    }
    records.insert(contentsOf: moved, at: insertion)
  }

  static func decode(_ data: Data) -> Self {
    guard !data.isEmpty,
          let decoded = try? JSONDecoder().decode(Self.self, from: data),
          decoded.formatVersion == currentFormatVersion else {
      return .defaultDocument
    }
    return decoded.repaired()
  }

  func encoded() -> Data {
    // Encoding this small validated value cannot normally fail; the default keeps AppStorage safe
    // if Foundation ever rejects a future document shape.
    (try? JSONEncoder().encode(repaired()))
      ?? (try? JSONEncoder().encode(Self.defaultDocument))
      ?? Data()
  }
}
