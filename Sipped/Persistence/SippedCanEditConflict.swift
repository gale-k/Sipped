import Foundation

// These are the fields owned by CanFormView. Fields edited elsewhere, such as favourite state or
// shelf membership, are deliberately absent so a form save always preserves their latest value.
nonisolated enum SippedCanEditField: String, CaseIterable, Equatable, Hashable, Sendable {
  case name
  case aliases
  case manuallyStoredBarcodes
  case status
  case notes
  case hasStory
  case hasTexture
  case rating
  case tasteRating
  case canDesignRating
  case chaosRating
  case emotionalAttachmentRating
  case photo
  case voiceNote
  case dateAdded
  case dateBought
  case dateDrank
  case customPrice
  case customCaffeine
  case customTaurine
  case customSugar
  case customSize
  case occasionTags
  case moodTags
  case temperature
  case size
  case buyAgain
  case flavourTags
  case editionTags
  case specialTags

  var displayName: String {
    switch self {
    case .name: "Name"
    case .aliases: "Aliases"
    case .manuallyStoredBarcodes: "Barcodes"
    case .status: "Collection status"
    case .notes: "Notes"
    case .hasStory: "Can story"
    case .hasTexture: "Can texture"
    case .rating: "Rating"
    case .tasteRating: "Taste rating"
    case .canDesignRating: "Can design rating"
    case .chaosRating: "Chaos rating"
    case .emotionalAttachmentRating: "Emotional attachment"
    case .photo: "Photo"
    case .voiceNote: "Voice note"
    case .dateAdded: "Date added"
    case .dateBought: "Date bought"
    case .dateDrank: "Date drank"
    case .customPrice: "Price"
    case .customCaffeine: "Caffeine"
    case .customTaurine: "Taurine"
    case .customSugar: "Sugar"
    case .customSize: "Custom size"
    case .occasionTags: "Occasions"
    case .moodTags: "Moods"
    case .temperature: "Temperature"
    case .size: "Can size"
    case .buyAgain: "Buy again"
    case .flavourTags: "Flavours"
    case .editionTags: "Editions"
    case .specialTags: "Special tags"
    }
  }

  // These fields describe the underlying drink. Packaging-specific presentation, context and
  // physical tracking fields remain on each Can even when several records share one family.
  var isDrinkFamilyShared: Bool {
    switch self {
    case .name, .aliases, .rating, .tasteRating, .flavourTags:
      true
    default:
      false
    }
  }
}

// Photo bytes participate in conflict detection, while the revision token provides a compact,
// stable description for the review interface and keeps unchanged photos cheap to compare first.
nonisolated struct SippedCanEditPhoto: Equatable, Sendable {
  let revision: UUID
  let data: Data?
}

// A value snapshot is detached from SwiftData. The form can therefore compare its original,
// locally staged and latest persisted values without retaining another mutable model reference.
nonisolated struct SippedCanEditValues: Equatable, Sendable {
  var name: String
  var aliases: [String]?
  var manuallyStoredBarcodes: [String]?
  var statusRaw: String
  var notes: String
  var hasStory: Bool
  var hasTexture: Bool
  var rating: Double
  var tasteRating: Double?
  var canDesignRating: Double?
  var chaosRating: Double?
  var emotionalAttachmentRating: Double?
  var photo: SippedCanEditPhoto
  var voiceNote: CanVoiceNoteValue?
  var dateAdded: Date
  var dateBought: Date?
  var dateDrank: Date?
  var customPrice: Double?
  var customCaffeineMilligrams: Int?
  var customTaurineMilligrams: Int?
  var customSugarGrams: Int?
  var customSizeMilliliters: Int?
  var occasionTags: [String]?
  var moodTags: [String]?
  var temperatureRaw: String?
  var sizeRaw: String?
  var buyAgainRaw: String?
  var flavourTagSyncIDs: [UUID]
  var editionTagSyncIDs: [UUID]
  var specialTagSyncIDs: [UUID]

  @MainActor
  init(can: Can) {
    self.init(can: can, voiceNote: nil)
  }

  init(can: Can, voiceNote: CanVoiceNoteValue?) {
    name = can.name
    aliases = can.aliases
    manuallyStoredBarcodes = can.manuallyStoredBarcodes
    statusRaw = can.statusRaw
    notes = can.notes
    hasStory = can.hasStory
    hasTexture = can.hasTexture
    rating = can.rating
    tasteRating = can.tasteRating
    canDesignRating = can.canDesignRating
    chaosRating = can.chaosRating
    emotionalAttachmentRating = can.emotionalAttachmentRating
    photo = SippedCanEditPhoto(revision: can.photoRevision, data: can.photoData)
    self.voiceNote = voiceNote
    dateAdded = can.dateAdded
    dateBought = can.dateBought
    dateDrank = can.dateDrank
    customPrice = can.customPrice
    customCaffeineMilligrams = can.customCaffeineMilligrams
    customTaurineMilligrams = can.customTaurineMilligrams
    customSugarGrams = can.customSugarGrams
    customSizeMilliliters = can.customSizeMilliliters
    occasionTags = can.occasionTags
    moodTags = can.moodTags
    temperatureRaw = can.temperatureRaw
    sizeRaw = can.sizeRaw
    buyAgainRaw = can.buyAgainRaw
    flavourTagSyncIDs = Self.sortedIDs(can.flavourTags)
    editionTagSyncIDs = Self.sortedIDs(can.editionTags)
    specialTagSyncIDs = Self.sortedIDs(can.specialTags)
  }

  // This memberwise-shaped initializer keeps form staging and focused tests readable while the
  // model-capturing initializer above remains the only route that touches SwiftData.
  init(
    name: String,
    aliases: [String]?,
    manuallyStoredBarcodes: [String]?,
    statusRaw: String,
    notes: String,
    hasStory: Bool = true,
    hasTexture: Bool,
    rating: Double,
    tasteRating: Double?,
    canDesignRating: Double?,
    chaosRating: Double?,
    emotionalAttachmentRating: Double?,
    photo: SippedCanEditPhoto,
    voiceNote: CanVoiceNoteValue? = nil,
    dateAdded: Date,
    dateBought: Date?,
    dateDrank: Date?,
    customPrice: Double?,
    customCaffeineMilligrams: Int?,
    customTaurineMilligrams: Int?,
    customSugarGrams: Int?,
    customSizeMilliliters: Int?,
    occasionTags: [String]?,
    moodTags: [String]?,
    temperatureRaw: String?,
    sizeRaw: String?,
    buyAgainRaw: String?,
    flavourTagSyncIDs: [UUID],
    editionTagSyncIDs: [UUID],
    specialTagSyncIDs: [UUID]
  ) {
    self.name = name
    self.aliases = aliases
    self.manuallyStoredBarcodes = manuallyStoredBarcodes
    self.statusRaw = statusRaw
    self.notes = notes
    self.hasStory = hasStory
    self.hasTexture = hasTexture
    self.rating = rating
    self.tasteRating = tasteRating
    self.canDesignRating = canDesignRating
    self.chaosRating = chaosRating
    self.emotionalAttachmentRating = emotionalAttachmentRating
    self.photo = photo
    self.voiceNote = voiceNote
    self.dateAdded = dateAdded
    self.dateBought = dateBought
    self.dateDrank = dateDrank
    self.customPrice = customPrice
    self.customCaffeineMilligrams = customCaffeineMilligrams
    self.customTaurineMilligrams = customTaurineMilligrams
    self.customSugarGrams = customSugarGrams
    self.customSizeMilliliters = customSizeMilliliters
    self.occasionTags = occasionTags
    self.moodTags = moodTags
    self.temperatureRaw = temperatureRaw
    self.sizeRaw = sizeRaw
    self.buyAgainRaw = buyAgainRaw
    self.flavourTagSyncIDs = Self.sortedIDs(flavourTagSyncIDs)
    self.editionTagSyncIDs = Self.sortedIDs(editionTagSyncIDs)
    self.specialTagSyncIDs = Self.sortedIDs(specialTagSyncIDs)
  }

  func displayValue(for field: SippedCanEditField) -> String {
    switch field {
    case .name: name
    case .aliases: Self.listDescription(aliases)
    case .manuallyStoredBarcodes: Self.listDescription(manuallyStoredBarcodes)
    case .status: statusRaw
    case .notes: notes.isEmpty ? "None" : notes
    case .hasStory: hasStory ? "Yes" : "No"
    case .hasTexture: hasTexture ? "Yes" : "No"
    case .rating: Self.numberDescription(rating)
    case .tasteRating: Self.optionalNumberDescription(tasteRating)
    case .canDesignRating: Self.optionalNumberDescription(canDesignRating)
    case .chaosRating: Self.optionalNumberDescription(chaosRating)
    case .emotionalAttachmentRating:
      Self.optionalNumberDescription(emotionalAttachmentRating)
    case .photo: photo.data == nil ? "No photo" : "Photo selected"
    case .voiceNote: voiceNote?.playableData == nil ? "No voice note" : "Voice note recorded"
    case .dateAdded: Self.dateDescription(dateAdded)
    case .dateBought: Self.optionalDateDescription(dateBought)
    case .dateDrank: Self.optionalDateDescription(dateDrank)
    case .customPrice: Self.optionalNumberDescription(customPrice)
    case .customCaffeine: Self.optionalIntegerDescription(customCaffeineMilligrams)
    case .customTaurine: Self.optionalIntegerDescription(customTaurineMilligrams)
    case .customSugar: Self.optionalIntegerDescription(customSugarGrams)
    case .customSize: Self.optionalIntegerDescription(customSizeMilliliters)
    case .occasionTags: Self.listDescription(occasionTags)
    case .moodTags: Self.listDescription(moodTags)
    case .temperature: temperatureRaw ?? "None"
    case .size: sizeRaw ?? "None"
    case .buyAgain: buyAgainRaw ?? "None"
    case .flavourTags: Self.countDescription(flavourTagSyncIDs, singular: "flavour")
    case .editionTags: Self.countDescription(editionTagSyncIDs, singular: "edition")
    case .specialTags: Self.countDescription(specialTagSyncIDs, singular: "special tag")
    }
  }

  // Returning fields in the enum's declaration order keeps patches, review copy and tests
  // deterministic. Each comparison is semantic: optional nil/empty distinctions and relationship
  // identities remain visible because they are part of the portable CloudKit data contract.
  func changedFields(comparedTo other: SippedCanEditValues) -> [SippedCanEditField] {
    SippedCanEditField.allCases.filter { hasDifferentValue(for: $0, than: other) }
  }

  func hasDifferentValue(
    for field: SippedCanEditField,
    than other: SippedCanEditValues
  ) -> Bool {
    switch field {
    case .name: name != other.name
    case .aliases: aliases != other.aliases
    case .manuallyStoredBarcodes:
      manuallyStoredBarcodes != other.manuallyStoredBarcodes
    case .status: statusRaw != other.statusRaw
    case .notes: notes != other.notes
    case .hasStory: hasStory != other.hasStory
    case .hasTexture: hasTexture != other.hasTexture
    case .rating: rating != other.rating
    case .tasteRating: tasteRating != other.tasteRating
    case .canDesignRating: canDesignRating != other.canDesignRating
    case .chaosRating: chaosRating != other.chaosRating
    case .emotionalAttachmentRating:
      emotionalAttachmentRating != other.emotionalAttachmentRating
    case .photo: photo != other.photo
    case .voiceNote: voiceNote != other.voiceNote
    case .dateAdded: dateAdded != other.dateAdded
    case .dateBought: dateBought != other.dateBought
    case .dateDrank: dateDrank != other.dateDrank
    case .customPrice: customPrice != other.customPrice
    case .customCaffeine:
      customCaffeineMilligrams != other.customCaffeineMilligrams
    case .customTaurine:
      customTaurineMilligrams != other.customTaurineMilligrams
    case .customSugar: customSugarGrams != other.customSugarGrams
    case .customSize: customSizeMilliliters != other.customSizeMilliliters
    case .occasionTags: occasionTags != other.occasionTags
    case .moodTags: moodTags != other.moodTags
    case .temperature: temperatureRaw != other.temperatureRaw
    case .size: sizeRaw != other.sizeRaw
    case .buyAgain: buyAgainRaw != other.buyAgainRaw
    case .flavourTags: flavourTagSyncIDs != other.flavourTagSyncIDs
    case .editionTags: editionTagSyncIDs != other.editionTagSyncIDs
    case .specialTags: specialTagSyncIDs != other.specialTagSyncIDs
    }
  }

  private static func sortedIDs(_ tags: [Tag]) -> [UUID] {
    sortedIDs(tags.map(\.syncID))
  }

  private static func sortedIDs(_ ids: [UUID]) -> [UUID] {
    ids.sorted { $0.uuidString.lowercased() < $1.uuidString.lowercased() }
  }

  private static func listDescription(_ values: [String]?) -> String {
    guard let values, !values.isEmpty else { return "None" }
    return values.joined(separator: ", ")
  }

  private static func numberDescription(_ value: Double) -> String {
    value.formatted(.number.precision(.fractionLength(0...2)))
  }

  private static func optionalNumberDescription(_ value: Double?) -> String {
    value.map(numberDescription) ?? "None"
  }

  private static func optionalIntegerDescription(_ value: Int?) -> String {
    value.map(String.init) ?? "None"
  }

  private static func dateDescription(_ value: Date) -> String {
    value.formatted(date: .abbreviated, time: .omitted)
  }

  private static func optionalDateDescription(_ value: Date?) -> String {
    value.map(dateDescription) ?? "None"
  }

  private static func countDescription(_ values: [UUID], singular: String) -> String {
    "\(values.count) \(singular)\(values.count == 1 ? "" : "s")"
  }
}

// A patch separates the fields the person actually changed from the complete form snapshot.
// Managed SwiftData/CloudKit can then export only those property mutations instead of replacing
// unrelated values that may already have changed on another device but not yet imported locally.
nonisolated struct SippedCanEditPatch: Equatable, Sendable {
  let values: SippedCanEditValues
  let fields: [SippedCanEditField]

  init(
    baseValues: SippedCanEditValues,
    draftValues: SippedCanEditValues,
    resolvedValues: SippedCanEditValues,
    currentValues: SippedCanEditValues
  ) {
    values = resolvedValues
    fields = draftValues.changedFields(comparedTo: baseValues).filter {
      resolvedValues.hasDifferentValue(for: $0, than: currentValues)
    }
  }

  var isEmpty: Bool {
    fields.isEmpty
  }

  var requiresStatusNormalisation: Bool {
    // These fields participate in Can's status invariants. Normalising a notes-only patch would
    // create unrelated property mutations and reintroduce the overwrite this patch prevents.
    !Set(fields).isDisjoint(with: [.status, .dateAdded, .dateBought, .buyAgain])
  }

  @MainActor
  func apply(to can: Can, tagsBySyncID: [UUID: Tag]) {
    for field in fields {
      switch field {
      case .name:
        can.name = values.name
      case .aliases:
        can.aliases = values.aliases
      case .manuallyStoredBarcodes:
        can.manuallyStoredBarcodes = values.manuallyStoredBarcodes
      case .status:
        can.statusRaw = values.statusRaw
      case .notes:
        can.notes = values.notes
      case .hasStory:
        can.hasStory = values.hasStory
      case .hasTexture:
        can.hasTexture = values.hasTexture
      case .rating:
        can.rating = values.rating
      case .tasteRating:
        can.tasteRating = values.tasteRating
      case .canDesignRating:
        can.canDesignRating = values.canDesignRating
      case .chaosRating:
        can.chaosRating = values.chaosRating
      case .emotionalAttachmentRating:
        can.emotionalAttachmentRating = values.emotionalAttachmentRating
      case .photo:
        // Photo data and its revision token form one logical field and must move atomically.
        can.photoData = values.photo.data
        can.photoRevision = values.photo.revision
      case .voiceNote:
        // The V9 attachment is committed by CanFormView in the same ModelContext transaction.
        break
      case .dateAdded:
        can.dateAdded = values.dateAdded
      case .dateBought:
        can.dateBought = values.dateBought
      case .dateDrank:
        can.dateDrank = values.dateDrank
      case .customPrice:
        can.customPrice = values.customPrice
      case .customCaffeine:
        can.customCaffeineMilligrams = values.customCaffeineMilligrams
      case .customTaurine:
        can.customTaurineMilligrams = values.customTaurineMilligrams
      case .customSugar:
        can.customSugarGrams = values.customSugarGrams
      case .customSize:
        can.customSizeMilliliters = values.customSizeMilliliters
      case .occasionTags:
        can.occasionTags = values.occasionTags
      case .moodTags:
        can.moodTags = values.moodTags
      case .temperature:
        can.temperatureRaw = values.temperatureRaw
      case .size:
        can.sizeRaw = values.sizeRaw
      case .buyAgain:
        can.buyAgainRaw = values.buyAgainRaw
      case .flavourTags:
        can.flavourTags = values.flavourTagSyncIDs.compactMap { tagsBySyncID[$0] }
      case .editionTags:
        can.editionTags = values.editionTagSyncIDs.compactMap { tagsBySyncID[$0] }
      case .specialTags:
        can.specialTags = values.specialTagSyncIDs.compactMap { tagsBySyncID[$0] }
      }
    }
  }
}

nonisolated struct SippedCanEditMerge: Equatable, Sendable {
  let valuesKeepingMine: SippedCanEditValues
  let remoteValues: SippedCanEditValues
  let conflictingFields: [SippedCanEditField]
  let didObserveRemoteChange: Bool
}

nonisolated enum SippedCanEditEvaluation: Equatable, Sendable {
  case deleted
  case ready(SippedCanEditMerge)
}

nonisolated enum SippedCanEditPersistenceError: LocalizedError, Equatable {
  case ambiguousStableIdentity

  var errorDescription: String? {
    switch self {
    case .ambiguousStableIdentity:
      "Sipped found more than one stored can with this sync identity. Let iCloud finish reconciling, then try again."
    }
  }
}

// A session captures the immutable sync identity and the exact revision/value base visible when
// editing began. It implements a conventional three-way merge without using backupID as identity.
nonisolated struct SippedCanEditSession: Equatable, Sendable {
  let syncID: UUID
  let baseRevision: Int64
  let baseValues: SippedCanEditValues

  @MainActor
  init(can: Can) {
    self.init(can: can, voiceNote: nil)
  }

  init(can: Can, voiceNote: CanVoiceNoteValue?) {
    syncID = can.syncID
    baseRevision = can.revision
    baseValues = SippedCanEditValues(can: can, voiceNote: voiceNote)
  }

  init(syncID: UUID, baseRevision: Int64, baseValues: SippedCanEditValues) {
    self.syncID = syncID
    self.baseRevision = baseRevision
    self.baseValues = baseValues
  }

  func evaluate(
    currentRevision: Int64?,
    currentValues: SippedCanEditValues?,
    draftValues: SippedCanEditValues
  ) -> SippedCanEditEvaluation {
    guard let currentRevision, let currentValues else { return .deleted }

    var conflicts: [SippedCanEditField] = []
    let merged = SippedCanEditValues(
      name: merge(baseValues.name, draftValues.name, currentValues.name, .name, &conflicts),
      aliases: merge(
        baseValues.aliases,
        draftValues.aliases,
        currentValues.aliases,
        .aliases,
        &conflicts
      ),
      manuallyStoredBarcodes: merge(
        baseValues.manuallyStoredBarcodes,
        draftValues.manuallyStoredBarcodes,
        currentValues.manuallyStoredBarcodes,
        .manuallyStoredBarcodes,
        &conflicts
      ),
      statusRaw: merge(
        baseValues.statusRaw,
        draftValues.statusRaw,
        currentValues.statusRaw,
        .status,
        &conflicts
      ),
      notes: merge(baseValues.notes, draftValues.notes, currentValues.notes, .notes, &conflicts),
      hasStory: merge(
        baseValues.hasStory,
        draftValues.hasStory,
        currentValues.hasStory,
        .hasStory,
        &conflicts
      ),
      hasTexture: merge(
        baseValues.hasTexture,
        draftValues.hasTexture,
        currentValues.hasTexture,
        .hasTexture,
        &conflicts
      ),
      rating: merge(
        baseValues.rating,
        draftValues.rating,
        currentValues.rating,
        .rating,
        &conflicts
      ),
      tasteRating: merge(
        baseValues.tasteRating,
        draftValues.tasteRating,
        currentValues.tasteRating,
        .tasteRating,
        &conflicts
      ),
      canDesignRating: merge(
        baseValues.canDesignRating,
        draftValues.canDesignRating,
        currentValues.canDesignRating,
        .canDesignRating,
        &conflicts
      ),
      chaosRating: merge(
        baseValues.chaosRating,
        draftValues.chaosRating,
        currentValues.chaosRating,
        .chaosRating,
        &conflicts
      ),
      emotionalAttachmentRating: merge(
        baseValues.emotionalAttachmentRating,
        draftValues.emotionalAttachmentRating,
        currentValues.emotionalAttachmentRating,
        .emotionalAttachmentRating,
        &conflicts
      ),
      photo: merge(
        baseValues.photo,
        draftValues.photo,
        currentValues.photo,
        .photo,
        &conflicts
      ),
      voiceNote: merge(
        baseValues.voiceNote,
        draftValues.voiceNote,
        currentValues.voiceNote,
        .voiceNote,
        &conflicts
      ),
      dateAdded: merge(
        baseValues.dateAdded,
        draftValues.dateAdded,
        currentValues.dateAdded,
        .dateAdded,
        &conflicts
      ),
      dateBought: merge(
        baseValues.dateBought,
        draftValues.dateBought,
        currentValues.dateBought,
        .dateBought,
        &conflicts
      ),
      dateDrank: merge(
        baseValues.dateDrank,
        draftValues.dateDrank,
        currentValues.dateDrank,
        .dateDrank,
        &conflicts
      ),
      customPrice: merge(
        baseValues.customPrice,
        draftValues.customPrice,
        currentValues.customPrice,
        .customPrice,
        &conflicts
      ),
      customCaffeineMilligrams: merge(
        baseValues.customCaffeineMilligrams,
        draftValues.customCaffeineMilligrams,
        currentValues.customCaffeineMilligrams,
        .customCaffeine,
        &conflicts
      ),
      customTaurineMilligrams: merge(
        baseValues.customTaurineMilligrams,
        draftValues.customTaurineMilligrams,
        currentValues.customTaurineMilligrams,
        .customTaurine,
        &conflicts
      ),
      customSugarGrams: merge(
        baseValues.customSugarGrams,
        draftValues.customSugarGrams,
        currentValues.customSugarGrams,
        .customSugar,
        &conflicts
      ),
      customSizeMilliliters: merge(
        baseValues.customSizeMilliliters,
        draftValues.customSizeMilliliters,
        currentValues.customSizeMilliliters,
        .customSize,
        &conflicts
      ),
      occasionTags: merge(
        baseValues.occasionTags,
        draftValues.occasionTags,
        currentValues.occasionTags,
        .occasionTags,
        &conflicts
      ),
      moodTags: merge(
        baseValues.moodTags,
        draftValues.moodTags,
        currentValues.moodTags,
        .moodTags,
        &conflicts
      ),
      temperatureRaw: merge(
        baseValues.temperatureRaw,
        draftValues.temperatureRaw,
        currentValues.temperatureRaw,
        .temperature,
        &conflicts
      ),
      sizeRaw: merge(
        baseValues.sizeRaw,
        draftValues.sizeRaw,
        currentValues.sizeRaw,
        .size,
        &conflicts
      ),
      buyAgainRaw: merge(
        baseValues.buyAgainRaw,
        draftValues.buyAgainRaw,
        currentValues.buyAgainRaw,
        .buyAgain,
        &conflicts
      ),
      flavourTagSyncIDs: merge(
        baseValues.flavourTagSyncIDs,
        draftValues.flavourTagSyncIDs,
        currentValues.flavourTagSyncIDs,
        .flavourTags,
        &conflicts
      ),
      editionTagSyncIDs: merge(
        baseValues.editionTagSyncIDs,
        draftValues.editionTagSyncIDs,
        currentValues.editionTagSyncIDs,
        .editionTags,
        &conflicts
      ),
      specialTagSyncIDs: merge(
        baseValues.specialTagSyncIDs,
        draftValues.specialTagSyncIDs,
        currentValues.specialTagSyncIDs,
        .specialTags,
        &conflicts
      )
    )

    return .ready(
      SippedCanEditMerge(
        valuesKeepingMine: merged,
        remoteValues: currentValues,
        conflictingFields: conflicts,
        didObserveRemoteChange:
          currentRevision != baseRevision || currentValues != baseValues
      )
    )
  }

  // A conflict keeps the local field in the prepared result; callers expose the decision before
  // applying it. Non-overlapping remote fields are merged automatically in the same pass.
  private func merge<Value: Equatable>(
    _ base: Value,
    _ local: Value,
    _ remote: Value,
    _ field: SippedCanEditField,
    _ conflicts: inout [SippedCanEditField]
  ) -> Value {
    let changedLocally = local != base
    let changedRemotely = remote != base
    if changedLocally, changedRemotely, local != remote {
      conflicts.append(field)
      return local
    }
    if changedLocally { return local }
    return remote
  }
}
