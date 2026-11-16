import Foundation

// A shelf stores a recipe, never a live filter or result list. References carry durable identity;
// names are only fallback labels for a missing entity and cannot reconnect a deleted selection.
nonisolated struct SmartShelfReference: Codable, Hashable, Sendable {
  var kind: String
  var id: UUID?
  var brandID: BrandID?
  var name: String
}

nonisolated struct SmartShelfPackagingReference: Codable, Hashable, Sendable {
  var brandID: BrandID
  var familyID: String
  var variantID: UUID
}

nonisolated struct SmartShelfCriteria: Codable, Equatable, Sendable {
  static let currentVersion = 2
  var version = currentVersion
  var scope: BrandScope
  var query: String
  var brandIDs: [BrandID] = []
  var statuses: [String] = []
  var availabilities: [String] = []
  var buyAgain: String?
  var references: [SmartShelfReference] = []
  var minimumRating: Double = 0
  var dateDrankAfter: Date?
  var dateDrankBefore: Date?
  // Absent on v1 recipes; their inclusive After/whole-day Before semantics remain unchanged.
  var rollingDateRule: SmartShelfDateRule?
  var favouritesOnly = false
  var missingDataOnly = false
  var texture = "any"
  var story = "any"
  var packaging = "any"
  var exactPackaging: SmartShelfPackagingReference?
  var includesUntracked = true
  var sortField = CollectionSortField.dateDrank.rawValue
  var sortDirection = CollectionSortDirection.descending.rawValue

  func validated() throws -> Self {
    guard (1...Self.currentVersion).contains(version) else {
      throw SmartShelfError.invalid("This shelf needs a newer version of Sipped. Its saved definition is retained.")
    }
    guard scope != .allIncludingDisabled,
          scope.brandID.map({ !$0.rawValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) ?? true,
          brandIDs.allSatisfy({ !$0.rawValue.isEmpty }),
          minimumRating.isFinite, (0...5).contains(minimumRating),
          statuses.allSatisfy({ CanStatus(rawValue: $0) != nil }),
          availabilities.allSatisfy({ DrinkAvailability(rawValue: $0) != nil }),
          buyAgain.map({ BuyAgain(rawValue: $0) != nil }) ?? true,
          CollectionSortField(rawValue: sortField) != nil,
          CollectionSortDirection(rawValue: sortDirection) != nil,
          [texture, story, packaging].allSatisfy({ Self.presence($0) != nil }) else {
      throw SmartShelfError.invalid("This shelf contains unsupported criteria. Review its saved definition before using it.")
    }
    guard (version >= 2 || rollingDateRule == nil),
          rollingDateRule == nil || (dateDrankAfter == nil && dateDrankBefore == nil) else {
      throw SmartShelfError.invalid("Choose either rolling dates or custom dates for this shelf.")
    }
    guard !scalarFilter.hasInvalidDateRange else {
      throw SmartShelfError.invalid("The After date must be on or before the Before date.")
    }
    return self
  }

  func encoded() throws -> Data {
    _ = try validated()
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    return try encoder.encode(self)
  }

  static func decode(_ data: Data) throws -> Self {
    try JSONDecoder().decode(Self.self, from: data).validated()
  }

  // Only scalar fields are copied directly. Identity-bearing selections are resolved below and
  // the collection repository is told to retain them even when they currently match zero drinks.
  var scalarFilter: BrandCollectionFilter {
    BrandCollectionFilter(
      brandIDs: Set(brandIDs), statuses: Set(statuses.compactMap(CanStatus.init(rawValue:))),
      availabilities: Set(availabilities.compactMap(DrinkAvailability.init(rawValue:))),
      buyAgainRaw: buyAgain, minimumRating: minimumRating,
      dateDrankAfter: dateDrankAfter, dateDrankBefore: dateDrankBefore,
      rollingDateRule: rollingDateRule,
      favouritesOnly: favouritesOnly, missingDataOnly: missingDataOnly,
      textureFilter: Self.presence(texture) ?? .any, storyFilter: Self.presence(story) ?? .any,
      packagingVariantFilter: Self.presence(packaging) ?? .any,
      includesUntracked: includesUntracked,
      sortField: CollectionSortField(rawValue: sortField) ?? .dateDrank,
      sortDirection: CollectionSortDirection(rawValue: sortDirection) ?? .descending
    )
  }

  static func presence(_ value: String) -> BrandCollectionPresenceFilter? {
    switch value { case "any": .any; case "hasValue": .hasValue; case "hasNoValue": .hasNoValue; default: nil }
  }

  static func presenceName(_ value: BrandCollectionPresenceFilter) -> String {
    switch value { case .any: "any"; case .hasValue: "hasValue"; case .hasNoValue: "hasNoValue" }
  }
}

nonisolated enum SmartShelfError: LocalizedError, Equatable {
  case invalid(String)
  var errorDescription: String? { if case .invalid(let message) = self { message } else { nil } }
}

// Resolution uses small value snapshots, so neither managed objects nor media enter a recipe.
nonisolated struct SmartShelfReferenceEnvironment: Sendable {
  var preferences: BrandPreferencesDocument
  var tags: [SmartShelfReference]
  var contexts: [SmartShelfReference]
  var variants: [SmartShelfPackagingReference]
  var catalogueFacts: Set<SmartShelfReference>
  var catalogueBrandIDs: Set<BrandID>
  var wishlistEnabled: Bool

  func capture(scope: BrandScope, query: String, filter: BrandCollectionFilter) throws -> SmartShelfCriteria {
    var recipe = SmartShelfCriteria(scope: scope, query: query)
    recipe.brandIDs = filter.brandIDs.sorted { $0.rawValue < $1.rawValue }
    recipe.statuses = filter.statuses.map(\.rawValue).sorted()
    recipe.availabilities = filter.availabilities.map(\.rawValue).sorted()
    recipe.buyAgain = filter.buyAgainRaw
    recipe.minimumRating = filter.minimumRating
    recipe.dateDrankAfter = filter.dateDrankAfter
    recipe.dateDrankBefore = filter.dateDrankBefore
    recipe.rollingDateRule = filter.rollingDateRule
    recipe.favouritesOnly = filter.favouritesOnly
    recipe.missingDataOnly = filter.missingDataOnly
    recipe.texture = SmartShelfCriteria.presenceName(filter.textureFilter)
    recipe.story = SmartShelfCriteria.presenceName(filter.storyFilter)
    recipe.packaging = SmartShelfCriteria.presenceName(filter.packagingVariantFilter)
    recipe.includesUntracked = filter.includesUntracked
    recipe.sortField = filter.sortField.rawValue
    recipe.sortDirection = filter.sortDirection.rawValue
    for (kind, tokens) in [("flavour", filter.flavourTokens), ("edition", filter.editionTokens)] {
      for token in tokens.sorted(by: { $0.id < $1.id }) {
        // Resolve the displayed spelling against equivalent saved names without guessing when
        // more than one durable tag identity could represent the combined filter choice.
        let matches = tags.filter {
          $0.kind == kind && $0.brandID == token.brandID
            && BrandCollectionFilterNames.key($0.name) == BrandCollectionFilterNames.key(token.name)
        }
        guard matches.count <= 1 else {
          throw SmartShelfError.invalid("The \(kind) “\(token.name)” has ambiguous identities. Resolve its duplicate tags before saving.")
        }
        if let match = matches.first {
          recipe.references.append(match)
        } else {
          let facts = catalogueFacts.filter {
            $0.kind == "catalogue-\(kind)" && $0.brandID == token.brandID
              && BrandCollectionFilterNames.key($0.name) == BrandCollectionFilterNames.key(token.name)
          }
          guard facts.count == 1, let fact = facts.first else {
            throw SmartShelfError.invalid("“\(token.name)” has no durable tag or catalogue identity. It cannot be saved yet.")
          }
          recipe.references.append(fact)
        }
      }
    }
    for name in BrandCollectionFilterNames.options(Array(filter.specialTagNames)) {
      let matches = tags.filter {
        $0.kind == "special" && $0.brandID == nil
          && BrandCollectionFilterNames.key($0.name) == BrandCollectionFilterNames.key(name)
      }
      guard matches.count == 1, let match = matches.first else {
        throw SmartShelfError.invalid("The special tag “\(name)” cannot be identified safely. Review it before saving.")
      }
      recipe.references.append(match)
    }
    for name in BrandCollectionFilterNames.options(Array(filter.contextTagNames)) {
      // A single filter choice can represent case variants across saved context presets.
      let matches = contexts.filter { BrandCollectionFilterNames.key($0.name) == BrandCollectionFilterNames.key(name) }
      guard !matches.isEmpty else {
        throw SmartShelfError.invalid("“\(name)” is a historical context value without a saved Mood or Occasion identity. Remove that criterion before saving.")
      }
      // The current collection matches both fields by name. Preserve each matching kind/UUID
      // explicitly so a rename can follow its preset without rebinding a removed one by name.
      recipe.references.append(contentsOf: matches.sorted { $0.kind < $1.kind })
    }
    if let id = filter.exactPackagingVariantID {
      let matches = variants.filter { $0.variantID == id }
      guard matches.count == 1 else {
        throw SmartShelfError.invalid("The exact packaging variant is unavailable or ambiguous.")
      }
      recipe.exactPackaging = matches[0]
    }
    let resolved = resolve(try recipe.validated())
    guard resolved.issues.isEmpty else { throw SmartShelfError.invalid(resolved.issues.joined(separator: "\n")) }
    return recipe
  }

  func resolve(_ recipe: SmartShelfCriteria) -> SmartShelfResolution {
    var filter = recipe.scalarFilter
    var issues: [String] = []
    var labels: [String] = []
    func unavailable(_ brandID: BrandID) -> Bool {
      preferences.preference(for: brandID)?.isEnabled != true
    }
    if let id = recipe.scope.brandID, unavailable(id) {
      issues.append("The saved brand is deleted, disabled or waiting for data. Choose a brand explicitly to repair this shelf.")
    }
    for id in recipe.brandIDs where unavailable(id) {
      issues.append("Selected brand \(preferences.displayName(for: id, registry: .supported)) is unavailable.")
      filter.brandIDs.remove(id)
    }
    for reference in recipe.references {
      let resolved: SmartShelfReference?
      switch reference.kind {
      case "flavour", "edition", "special":
        let matches = tags.filter { $0.id == reference.id && $0.kind == reference.kind && $0.brandID == reference.brandID }
        resolved = matches.count == 1 ? matches[0] : nil
      case "mood", "occasion":
        let matches = contexts.filter { $0.id == reference.id && $0.kind == reference.kind }
        resolved = matches.count == 1 ? matches[0] : nil
      case "catalogue-flavour", "catalogue-edition":
        resolved = catalogueFacts.contains(reference) ? reference : nil
      default:
        resolved = nil
      }
      guard let resolved, resolved.brandID.map({ !unavailable($0) }) ?? true else {
        issues.append("\(reference.kind.capitalized) “\(reference.name)” is missing, unsupported or waiting for data.")
        labels.append("\(reference.name) (unavailable)")
        continue
      }
      labels.append(resolved.name)
      switch resolved.kind {
      case "flavour", "catalogue-flavour":
        if let brand = resolved.brandID { filter.flavourTokens.insert(.init(brandID: brand, name: resolved.name)) }
      case "edition", "catalogue-edition":
        if let brand = resolved.brandID { filter.editionTokens.insert(.init(brandID: brand, name: resolved.name)) }
      case "special": filter.specialTagNames.insert(resolved.name)
      case "mood", "occasion": filter.contextTagNames.insert(resolved.name)
      default: break
      }
    }
    if let reference = recipe.exactPackaging {
      if variants.contains(reference), !unavailable(reference.brandID) {
        filter.exactPackagingVariantID = reference.variantID
      } else { issues.append("The exact packaging variant is deleted or waiting for data.") }
    }
    if filter.statuses.contains(.wishlist), !wishlistEnabled {
      issues.append("Wishlist features are disabled. Enable them or explicitly remove the Wishlist criterion.")
      filter.statuses.remove(.wishlist)
    }
    let scoped = preferences.orderedBrands.filter {
      $0.isEnabled && (recipe.scope.brandID == nil || recipe.scope.brandID == $0.id)
        && (recipe.brandIDs.isEmpty || recipe.brandIDs.contains($0.id))
    }
    if recipe.texture != "any", !scoped.contains(where: { preferences.displaySettings(for: $0.id).showsCanTexture }) {
      issues.append("Can Texture is unavailable in this scope.")
      filter.textureFilter = .any
    }
    if recipe.story != "any", !scoped.contains(where: { preferences.displaySettings(for: $0.id).showsStories }) {
      issues.append("Can Stories are unavailable in this scope.")
      filter.storyFilter = .any
    }
    if (!recipe.availabilities.isEmpty || !recipe.includesUntracked),
       !scoped.contains(where: { catalogueBrandIDs.contains($0.id) }) {
      issues.append("The catalogue criteria are waiting for an available catalogue.")
      filter.availabilities = []
      filter.includesUntracked = true
    }
    // The repaired filter is a preview only until the person explicitly accepts the listed
    // removals. Normal application requires an empty issue list and never uses this fallback.
    return SmartShelfResolution(filter: filter, issues: issues, referenceLabels: labels)
  }

  func scopeName(_ scope: BrandScope) -> String {
    switch scope {
    case .brand(let id): preferences.displayName(for: id, registry: .supported)
    case .allEnabled: "All Enabled Brands"
    case .allIncludingDisabled: "All Brands Including Disabled"
    }
  }

  func summary(_ recipe: SmartShelfCriteria, dates: SmartShelfDateContext = .init()) -> String {
    let resolution = resolve(recipe)
    var parts = recipe.query.isEmpty ? [] : ["Search: \(recipe.query)"]
    if !recipe.brandIDs.isEmpty { parts.append("Brands: " + recipe.brandIDs.map { scopeName(.brand($0)) }.joined(separator: ", ")) }
    parts += recipe.statuses + recipe.availabilities + resolution.referenceLabels
    if let buyAgain = recipe.buyAgain { parts.append("Buy Again: \(buyAgain)") }
    if recipe.minimumRating > 0 { parts.append("\(recipe.minimumRating.formatted())+ stars") }
    if recipe.favouritesOnly { parts.append("Favourites") }
    if recipe.missingDataOnly { parts.append("Missing data") }
    for (label, value) in [("Texture", recipe.texture), ("Story", recipe.story), ("Packaging", recipe.packaging)] where value != "any" {
      parts.append("\(label): \(value == "hasValue" ? "present" : "absent")")
    }
    if recipe.exactPackaging != nil { parts.append("Exact packaging variant") }
    if !recipe.includesUntracked { parts.append("Tracked drinks only") }
    if let rule = recipe.rollingDateRule {
      parts.append(dates.summary(for: rule))
    } else {
      // Name every mode in the review, including the deliberate removal of all date restrictions.
      parts.append(recipe.dateDrankAfter != nil || recipe.dateDrankBefore != nil ? "Custom dates" : "Any time")
      if let date = recipe.dateDrankAfter { parts.append("After \(date.formatted(date: .abbreviated, time: .omitted))") }
      if let date = recipe.dateDrankBefore { parts.append("Through \(date.formatted(date: .abbreviated, time: .omitted))") }
    }
    parts.append("\(CollectionSortField(rawValue: recipe.sortField)?.displayName ?? recipe.sortField), \(recipe.sortDirection)")
    return parts.joined(separator: " • ")
  }
}

nonisolated struct SmartShelfResolution: Equatable, Sendable {
  var filter: BrandCollectionFilter
  var issues: [String]
  var referenceLabels: [String]
}
