import CryptoKit
import Foundation
import SwiftData

nonisolated struct CollectionExport: Codable, Sendable {
    var version: Int
    var exportDate: Date
    var cans: [CanExport]
    var tagNutrition: [TagNutritionExport]
    var expeditions: ExpeditionBackupPayload?
    // Optional Codable fields let validation report a controlled unsupported-backup error for an
    // incomplete document. Current exports always write explicit scope metadata.
    var backupScope: BackupExportScope?
    var personalisation: BackupPersonalisation?
    var achievementNotificationHistory: AchievementNotificationHistoryDocument?
    // V16 adds stable drink-family, packaging-variant and per-record assignment data. Older
    // readable archives decode nil and leave every restored physical record unassigned.
    var packagingVariants: PackagingVariantBackupPayload?
    // V19 carries independent shelf mutations; nil in older ZIPs means no shelf intent.
    var smartShelves: [SmartShelfMutationValue]? = nil

    enum CodingKeys: String, CodingKey {
        case version, exportDate, cans, tagNutrition, expeditions
        case backupScope, personalisation, achievementNotificationHistory, packagingVariants, smartShelves
    }

    init(
        version: Int,
        exportDate: Date,
        cans: [CanExport],
        tagNutrition: [TagNutritionExport] = [],
        expeditions: ExpeditionBackupPayload? = nil,
        backupScope: BackupExportScope? = nil,
        personalisation: BackupPersonalisation? = nil,
        achievementNotificationHistory: AchievementNotificationHistoryDocument? = nil,
        packagingVariants: PackagingVariantBackupPayload? = nil,
        smartShelves: [SmartShelfMutationValue]? = nil
    ) {
        self.version = version
        self.exportDate = exportDate
        self.cans = cans
        self.tagNutrition = tagNutrition
        self.expeditions = expeditions
        self.backupScope = backupScope
        self.personalisation = personalisation
        self.achievementNotificationHistory = achievementNotificationHistory
        self.packagingVariants = packagingVariants
        self.smartShelves = smartShelves
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(Int.self, forKey: .version)
        exportDate = try c.decode(Date.self, forKey: .exportDate)
        cans = try c.decode([CanExport].self, forKey: .cans)
        tagNutrition = try c.decodeIfPresent([TagNutritionExport].self, forKey: .tagNutrition) ?? []
        expeditions = try c.decodeIfPresent(ExpeditionBackupPayload.self, forKey: .expeditions)
        backupScope = try c.decodeIfPresent(BackupExportScope.self, forKey: .backupScope)
        personalisation = try c.decodeIfPresent(BackupPersonalisation.self, forKey: .personalisation)
        achievementNotificationHistory = try c.decodeIfPresent(
            AchievementNotificationHistoryDocument.self,
            forKey: .achievementNotificationHistory
        )
        smartShelves = try c.decodeIfPresent([SmartShelfMutationValue].self, forKey: .smartShelves)
        packagingVariants = try c.decodeIfPresent(
            PackagingVariantBackupPayload.self,
            forKey: .packagingVariants
        )
    }
}

nonisolated struct TagNutritionExport: Codable, Equatable, Sendable {
    // V14 round-trips the immutable CloudKit identity and mutation clock. Older v13 archives
    // decode these as nil and continue through the legacy merge-only path.
    var syncID: UUID? = nil
    var createdAt: Date? = nil
    var updatedAt: Date? = nil
    var revision: Int64? = nil
    var name: String
    var kind: String
    var caffeineMilligrams: Int?
    var taurineMilligrams: Int?
    var sugarGrams: Int?
    var completionTotal: Int?
    // V13 stores the stable raw identifier and deliberately permits nil for global tag scopes.
    var brandIDRaw: String? = nil

    // The prefix keeps legacy name-based choices distinct from choices attached to a sync ID.
    var restoreID: String { syncID.map { "sync|\($0.uuidString)" } ?? "legacy|\(restoreKey)" }
    var restoreKey: String {
        SippedV4IdentityCanonicalizer.tagKey(kindRaw: kind, brandIDRaw: brandIDRaw, name: name)
    }

    func hasSameDefinition(as other: Self) -> Bool {
        // ZIPs round timestamps to whole seconds. Compare editable values without mutation metadata
        // so an exact re-import leaves the local clock intact.
        name == other.name && kind == other.kind && brandIDRaw == other.brandIDRaw
            && caffeineMilligrams == other.caffeineMilligrams
            && taurineMilligrams == other.taurineMilligrams && sugarGrams == other.sugarGrams
            && completionTotal == other.completionTotal
    }
}

nonisolated struct CanExport: Codable, Equatable, Sendable {
    // backupID remains part of the user-facing backup contract, but V14 never uses it as the sole
    // cross-device identity because distinct tracking records can legitimately share it.
    var syncID: UUID?
    var createdAt: Date?
    var updatedAt: Date?
    var revision: Int64?
    var photoRevision: UUID?
    // V13 restores require this durable identity. The Codable field stays optional so a malformed
    // archive reaches the validator and produces a controlled, user-facing restore error.
    var id: UUID?
    // Brand identity remains optional in the Codable shape so validation can report a controlled
    // error. V13 restore requires a non-empty value before touching the live store.
    var brandIDRaw: String?
    var catalogueDrinkIDRaw: String?
    // Optional arrays preserve the persisted distinction between an unset legacy value and an
    // explicitly empty user-managed value rather than normalising either during export.
    var aliases: [String]?
    var manuallyStoredBarcodes: [String]?
    var name: String
    var flavourTags: [String]
    var editionTags: [String]
    var specialTags: [String]
    var status: String
    var buyAgain: String?
    var rating: Double
    var tasteRating: Double?
    var canDesignRating: Double?
    var chaosRating: Double?
    var emotionalAttachmentRating: Double?
    var notes: String
    var story: String
    // Optional decoding keeps pre-V3 version 13 backups valid with migration-compatible defaults.
    var hasStory: Bool
    var hasTexture: Bool
    var dateAdded: Date
    var dateBought: Date?
    var dateDrank: Date?
    var customPrice: Double?
    var customCaffeineMilligrams: Int?
    var customTaurineMilligrams: Int?
    var customSugarGrams: Int?
    var customSizeMilliliters: Int?
    var isFavourite: Bool
    var shelfNames: [String]
    var contextTags: [String]
    var occasionTag: String?
    var moodTag: String?
    var occasionTags: [String]
    var moodTags: [String]
    var temperature: String?
    var size: String?
    var photoFilename: String?
    var photoBase64: String?
    // V17 stores the complete ordered gallery. Older readable versions decode nil and continue
    // through photoFilename/photoBase64 as one primary image.
    var photos: [CanPhotoAttachmentExport]?
    // V18 stores the private audio attachment as a ZIP member plus its stable mutation metadata.
    // Older readable versions decode nil and leave any existing voice note untouched on merge.
    var voiceNote: CanVoiceNoteExport?

    enum CodingKeys: String, CodingKey {
        case syncID, createdAt, updatedAt, revision, photoRevision
        case id, brandIDRaw, catalogueDrinkIDRaw, aliases, manuallyStoredBarcodes
        case name, flavourTags, editionTags, specialTags, status, buyAgain, rating
        case tasteRating, canDesignRating, chaosRating, emotionalAttachmentRating
        case notes, story, hasStory, hasTexture
        case dateAdded, dateBought, dateDrank, customPrice, customCaffeineMilligrams, customTaurineMilligrams, customSugarGrams, customSizeMilliliters, isFavourite, shelfNames, contextTags, occasionTag, moodTag, occasionTags, moodTags, temperature, size, photoFilename, photoBase64, photos, voiceNote
    }

    init(syncID: UUID? = nil, createdAt: Date? = nil, updatedAt: Date? = nil,
         revision: Int64? = nil, photoRevision: UUID? = nil,
         id: UUID?, brandIDRaw: String?,
         catalogueDrinkIDRaw: String? = nil, aliases: [String]? = nil,
         manuallyStoredBarcodes: [String]? = nil, name: String, flavourTags: [String],
         editionTags: [String], specialTags: [String], status: String,
         buyAgain: String?, rating: Double, tasteRating: Double?, canDesignRating: Double?,
         chaosRating: Double?, emotionalAttachmentRating: Double?, notes: String, story: String,
         hasStory: Bool = true, hasTexture: Bool = false, dateAdded: Date,
         dateBought: Date?, dateDrank: Date?, customPrice: Double?, customCaffeineMilligrams: Int?, customTaurineMilligrams: Int?, customSugarGrams: Int?, customSizeMilliliters: Int?, isFavourite: Bool, shelfNames: [String],
        contextTags: [String], occasionTag: String?, moodTag: String?, occasionTags: [String] = [], moodTags: [String] = [], temperature: String?, size: String?, photoFilename: String?, photoBase64: String?, photos: [CanPhotoAttachmentExport]? = nil, voiceNote: CanVoiceNoteExport? = nil) {
        self.syncID = syncID
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.revision = revision
        self.photoRevision = photoRevision
        self.id = id
        self.brandIDRaw = brandIDRaw
        self.catalogueDrinkIDRaw = catalogueDrinkIDRaw
        self.aliases = aliases
        self.manuallyStoredBarcodes = manuallyStoredBarcodes
        self.name = name
        self.flavourTags = flavourTags
        self.editionTags = editionTags
        self.specialTags = specialTags
        self.status = status
        self.buyAgain = buyAgain
        self.rating = rating
        self.tasteRating = tasteRating
        self.canDesignRating = canDesignRating
        self.chaosRating = chaosRating
        self.emotionalAttachmentRating = emotionalAttachmentRating
        self.notes = notes
        self.story = story
        self.hasStory = hasStory
        self.hasTexture = hasTexture
        self.dateAdded = dateAdded
        self.dateBought = dateBought
        self.dateDrank = dateDrank
        self.customPrice = customPrice
        self.customCaffeineMilligrams = customCaffeineMilligrams
        self.customTaurineMilligrams = customTaurineMilligrams
        self.customSugarGrams = customSugarGrams
        self.customSizeMilliliters = customSizeMilliliters
        self.isFavourite = isFavourite
        self.shelfNames = shelfNames
        self.contextTags = contextTags
        self.occasionTag = occasionTag
        self.moodTag = moodTag
        self.occasionTags = occasionTags
        self.moodTags = moodTags
        self.temperature = temperature
        self.size = size
        self.photoFilename = photoFilename
        self.photoBase64 = photoBase64
        self.photos = photos
        self.voiceNote = voiceNote
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        syncID = try c.decodeIfPresent(UUID.self, forKey: .syncID)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt)
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt)
        revision = try c.decodeIfPresent(Int64.self, forKey: .revision)
        photoRevision = try c.decodeIfPresent(UUID.self, forKey: .photoRevision)
        id = try c.decodeIfPresent(UUID.self, forKey: .id)
        brandIDRaw = try c.decodeIfPresent(String.self, forKey: .brandIDRaw)
        catalogueDrinkIDRaw = try c.decodeIfPresent(String.self, forKey: .catalogueDrinkIDRaw)
        aliases = try c.decodeIfPresent([String].self, forKey: .aliases)
        manuallyStoredBarcodes = try c.decodeIfPresent([String].self, forKey: .manuallyStoredBarcodes)
        name = try c.decode(String.self, forKey: .name)
        flavourTags = try c.decodeIfPresent([String].self, forKey: .flavourTags) ?? []
        editionTags = try c.decodeIfPresent([String].self, forKey: .editionTags) ?? []
        specialTags = try c.decodeIfPresent([String].self, forKey: .specialTags) ?? []
        status = try c.decode(String.self, forKey: .status)
        buyAgain = try c.decodeIfPresent(String.self, forKey: .buyAgain)
        rating = try c.decodeIfPresent(Double.self, forKey: .rating) ?? 0
        tasteRating = try c.decodeIfPresent(Double.self, forKey: .tasteRating)
        canDesignRating = try c.decodeIfPresent(Double.self, forKey: .canDesignRating)
        chaosRating = try c.decodeIfPresent(Double.self, forKey: .chaosRating)
        emotionalAttachmentRating = try c.decodeIfPresent(Double.self, forKey: .emotionalAttachmentRating)
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        // Backups created before stories were introduced remain valid and simply restore an empty story.
        story = try c.decodeIfPresent(String.self, forKey: .story) ?? ""
        hasStory = try c.decodeIfPresent(Bool.self, forKey: .hasStory) ?? true
        hasTexture = try c.decodeIfPresent(Bool.self, forKey: .hasTexture) ?? false
        dateAdded = try c.decode(Date.self, forKey: .dateAdded)
        dateBought = try c.decodeIfPresent(Date.self, forKey: .dateBought)
        dateDrank = try c.decodeIfPresent(Date.self, forKey: .dateDrank)
        customPrice = try c.decodeIfPresent(Double.self, forKey: .customPrice)
        customCaffeineMilligrams = try c.decodeIfPresent(Int.self, forKey: .customCaffeineMilligrams)
        customTaurineMilligrams = try c.decodeIfPresent(Int.self, forKey: .customTaurineMilligrams)
        customSugarGrams = try c.decodeIfPresent(Int.self, forKey: .customSugarGrams)
        customSizeMilliliters = try c.decodeIfPresent(Int.self, forKey: .customSizeMilliliters)
        isFavourite = try c.decodeIfPresent(Bool.self, forKey: .isFavourite) ?? false
        shelfNames = try c.decodeIfPresent([String].self, forKey: .shelfNames) ?? []
        contextTags = try c.decodeIfPresent([String].self, forKey: .contextTags) ?? []
        occasionTag = try c.decodeIfPresent(String.self, forKey: .occasionTag)
        moodTag = try c.decodeIfPresent(String.self, forKey: .moodTag)
        // Version 11 and older stored one value; the arrays provide a lossless migration path.
        occasionTags = try c.decodeIfPresent([String].self, forKey: .occasionTags) ?? occasionTag.map { [$0] } ?? []
        moodTags = try c.decodeIfPresent([String].self, forKey: .moodTags) ?? moodTag.map { [$0] } ?? []
        temperature = try c.decodeIfPresent(String.self, forKey: .temperature)
        size = try c.decodeIfPresent(String.self, forKey: .size)
        photoFilename = try c.decodeIfPresent(String.self, forKey: .photoFilename)
        photoBase64 = try c.decodeIfPresent(String.self, forKey: .photoBase64)
        photos = try c.decodeIfPresent([CanPhotoAttachmentExport].self, forKey: .photos)
        voiceNote = try c.decodeIfPresent(CanVoiceNoteExport.self, forKey: .voiceNote)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(syncID, forKey: .syncID)
        try c.encodeIfPresent(createdAt, forKey: .createdAt)
        try c.encodeIfPresent(updatedAt, forKey: .updatedAt)
        try c.encodeIfPresent(revision, forKey: .revision)
        try c.encodeIfPresent(photoRevision, forKey: .photoRevision)
        try c.encodeIfPresent(id, forKey: .id)
        try c.encodeIfPresent(brandIDRaw, forKey: .brandIDRaw)
        try c.encodeIfPresent(catalogueDrinkIDRaw, forKey: .catalogueDrinkIDRaw)
        try c.encodeIfPresent(aliases, forKey: .aliases)
        try c.encodeIfPresent(manuallyStoredBarcodes, forKey: .manuallyStoredBarcodes)
        try c.encode(name, forKey: .name)
        try c.encode(flavourTags, forKey: .flavourTags)
        try c.encode(editionTags, forKey: .editionTags)
        try c.encode(specialTags, forKey: .specialTags)
        try c.encode(status, forKey: .status)
        try c.encodeIfPresent(buyAgain, forKey: .buyAgain)
        try c.encode(rating, forKey: .rating)
        try c.encodeIfPresent(tasteRating, forKey: .tasteRating)
        try c.encodeIfPresent(canDesignRating, forKey: .canDesignRating)
        try c.encodeIfPresent(chaosRating, forKey: .chaosRating)
        try c.encodeIfPresent(emotionalAttachmentRating, forKey: .emotionalAttachmentRating)
        try c.encode(notes, forKey: .notes)
        try c.encode(story, forKey: .story)
        try c.encode(hasStory, forKey: .hasStory)
        try c.encode(hasTexture, forKey: .hasTexture)
        try c.encode(dateAdded, forKey: .dateAdded)
        try c.encodeIfPresent(dateBought, forKey: .dateBought)
        try c.encodeIfPresent(dateDrank, forKey: .dateDrank)
        try c.encodeIfPresent(customPrice, forKey: .customPrice)
        try c.encodeIfPresent(customCaffeineMilligrams, forKey: .customCaffeineMilligrams)
        try c.encodeIfPresent(customTaurineMilligrams, forKey: .customTaurineMilligrams)
        try c.encodeIfPresent(customSugarGrams, forKey: .customSugarGrams)
        try c.encodeIfPresent(customSizeMilliliters, forKey: .customSizeMilliliters)
        try c.encode(isFavourite, forKey: .isFavourite)
        try c.encode(shelfNames, forKey: .shelfNames)
        try c.encode(contextTags, forKey: .contextTags)
        try c.encodeIfPresent(occasionTag, forKey: .occasionTag)
        try c.encodeIfPresent(moodTag, forKey: .moodTag)
        try c.encode(occasionTags, forKey: .occasionTags)
        try c.encode(moodTags, forKey: .moodTags)
        try c.encodeIfPresent(temperature, forKey: .temperature)
        try c.encodeIfPresent(size, forKey: .size)
        try c.encodeIfPresent(photoFilename, forKey: .photoFilename)
        try c.encodeIfPresent(photoBase64, forKey: .photoBase64)
        try c.encodeIfPresent(photos, forKey: .photos)
        try c.encodeIfPresent(voiceNote, forKey: .voiceNote)
    }
}

nonisolated struct CanPhotoAttachmentExport: Codable, Equatable, Sendable {
    var syncID: UUID
    var revision: UUID
    var order: Int
    var isPrimary: Bool
    var createdAt: Date
    var updatedAt: Date
    var mutationRevision: Int64
    var filename: String?
    var base64: String?
}

nonisolated struct CanVoiceNoteExport: Codable, Equatable, Sendable {
    var revision: UUID
    var mutationRevision: Int64
    var durationMilliseconds: Int64
    var isRemoved: Bool
    var filename: String?
    var base64: String?
}

enum CollectionExporter {
    // Normal user exports advance independently from the pre-migration V1 safety archive, whose
    // frozen private Codable shapes continue to write exactly version 12.
    nonisolated static let currentVersion = 19
    // V13 remains the merge-only legacy contract, while v14 carries the first complete V4
    // mutation clocks. V15 changes Expedition identity semantics, V16 adds packaging variants,
    // V17 adds galleries, V18 adds private voice notes, and V19 adds saved shelf recipes.
    nonisolated static let readableVersions: Set<Int> = [13, 14, 15, 16, 17, 18, currentVersion]

    nonisolated struct Snapshot: Sendable {
        var cans: [CanSnapshot]
        var tagNutrition: [TagNutritionExport]
        var expeditions: ExpeditionBackupPayload?
        var backupScope: BackupExportScope
        var personalisation: BackupPersonalisation?
        var achievementNotificationHistory: AchievementNotificationHistoryDocument?
        var packagingVariants: PackagingVariantBackupPayload?
        var smartShelves: [SmartShelfMutationValue] = []
    }

    nonisolated struct CanSnapshot: Sendable, Equatable {
        var syncID: UUID
        var createdAt: Date
        var updatedAt: Date
        var revision: Int64
        var photoRevision: UUID
        var id: UUID
        var brandIDRaw: String
        var catalogueDrinkIDRaw: String?
        var aliases: [String]?
        var manuallyStoredBarcodes: [String]?
        var name: String
        var flavourTags: [String]
        var editionTags: [String]
        var specialTags: [String]
        var status: String
        var buyAgain: String?
        var rating: Double
        var tasteRating: Double?
        var canDesignRating: Double?
        var chaosRating: Double?
        var emotionalAttachmentRating: Double?
        var notes: String
        var story: String
        var hasStory: Bool
        var hasTexture: Bool
        var dateAdded: Date
        var dateBought: Date?
        var dateDrank: Date?
        var customPrice: Double?
        var customCaffeineMilligrams: Int?
        var customTaurineMilligrams: Int?
        var customSugarGrams: Int?
        var customSizeMilliliters: Int?
        var isFavourite: Bool
        var shelfNames: [String]
        var contextTags: [String]
        var occasionTag: String?
        var moodTag: String?
        var occasionTags: [String]
        var moodTags: [String]
        var temperature: String?
        var size: String?
        var photoData: Data?
        var photos: [PhotoSnapshot] = []
        var voiceNote: VoiceNoteSnapshot? = nil
    }

    nonisolated struct PhotoSnapshot: Sendable, Equatable {
        var syncID: UUID
        var revision: UUID
        var order: Int
        var isPrimary: Bool
        var createdAt: Date
        var updatedAt: Date
        var mutationRevision: Int64
        var data: Data
    }

    nonisolated struct VoiceNoteSnapshot: Sendable, Equatable {
        var revision: UUID
        var mutationRevision: Int64
        var durationMilliseconds: Int64
        var isRemoved: Bool
        var data: Data?
    }

    nonisolated static func makeZipData(
        snapshot: Snapshot,
        version: Int = currentVersion
    ) throws -> Data {
        try makeZipData(
            snapshot: snapshot,
            version: version,
            cancellationCheck: {}
        )
    }

    nonisolated static func makeCancellableZipData(
        snapshot: Snapshot,
        version: Int = currentVersion
    ) throws -> Data {
        try makeZipData(
            snapshot: snapshot,
            version: version,
            cancellationCheck: { try Task.checkCancellation() }
        )
    }

    nonisolated private static func makeZipData(
        snapshot: Snapshot,
        version: Int,
        cancellationCheck: () throws -> Void
    ) throws -> Data {
        var imageEntries: [String: Data] = [:]
        var audioEntries: [String: Data] = [:]
        var exportCans: [CanExport] = []
        exportCans.reserveCapacity(snapshot.cans.count)
        for (index, can) in snapshot.cans.enumerated() {
            if index.isMultiple(of: 32) { try cancellationCheck() }
            let photoFilename: String?
            if version < 17, let photoData = can.photoData {
                // Legacy stores can contain more than one record with the same backup ID. Include
                // the content hash so those records receive distinct, deterministic ZIP paths
                // without rewriting the user's preserved identity. Identical photos safely share
                // one immutable entry instead of creating a duplicate archive path.
                let photoHash = SHA256.hash(data: photoData)
                    .map { String(format: "%02x", $0) }
                    .joined()
                let filename = "images/can-\(can.syncID.uuidString.lowercased())-\(photoHash).bin"
                if let existing = imageEntries[filename], existing != photoData {
                    // A SHA-256 collision must fail closed rather than attach the wrong image.
                    throw StoredZipArchive.ZipError.invalidArchive
                }
                imageEntries[filename] = photoData
                photoFilename = filename
            } else {
                photoFilename = nil
            }

            var export = canExport(for: can, photoFilename: photoFilename)
            if version >= 17 {
                let gallery = can.photos.isEmpty
                    ? legacyPhotoSnapshots(for: can)
                    : can.photos.sorted(by: photoSnapshotPrecedes)
                export.photos = try gallery.map { photo in
                    let photoHash = SHA256.hash(data: photo.data)
                        .map { String(format: "%02x", $0) }.joined()
                    let filename = "images/photo-\(photo.syncID.uuidString.lowercased())-\(photoHash).bin"
                    if let existing = imageEntries[filename], existing != photo.data {
                        throw StoredZipArchive.ZipError.invalidArchive
                    }
                    imageEntries[filename] = photo.data
                    return CanPhotoAttachmentExport(
                        syncID: photo.syncID,
                        revision: photo.revision,
                        order: photo.order,
                        isPrimary: photo.isPrimary,
                        createdAt: photo.createdAt,
                        updatedAt: photo.updatedAt,
                        mutationRevision: photo.mutationRevision,
                        filename: filename,
                        base64: nil
                    )
                }
            }
            if version >= 18, let voiceNote = can.voiceNote {
                let filename: String?
                var durationMilliseconds = voiceNote.isRemoved ? 0 : voiceNote.durationMilliseconds
                if let data = voiceNote.data, !voiceNote.isRemoved {
                    let validated = try CanVoiceNotePolicy.validated(
                        data: data,
                        duration: TimeInterval(voiceNote.durationMilliseconds) / 1_000
                    )
                    // Older recorder metadata can exceed the cap by the accepted timing tolerance.
                    // Export the policy's bounded duration so the archive is readable on restore.
                    durationMilliseconds = validated.1
                    let audioHash = SHA256.hash(data: validated.0)
                        .map { String(format: "%02x", $0) }.joined()
                    let path = "audio/voice-\(can.syncID.uuidString.lowercased())-\(audioHash).m4a"
                    if let existing = audioEntries[path], existing != validated.0 {
                        throw StoredZipArchive.ZipError.invalidArchive
                    }
                    audioEntries[path] = validated.0
                    filename = path
                } else {
                    filename = nil
                }
                export.voiceNote = CanVoiceNoteExport(
                    revision: voiceNote.revision,
                    mutationRevision: voiceNote.mutationRevision,
                    durationMilliseconds: durationMilliseconds,
                    isRemoved: voiceNote.isRemoved,
                    filename: filename,
                    base64: nil
                )
            } else {
                export.voiceNote = nil
            }
            if version < 14 {
                export.syncID = nil
                export.createdAt = nil
                export.updatedAt = nil
                export.revision = nil
                export.photoRevision = nil
            }
            exportCans.append(export)
        }

        let packagingPayload: PackagingVariantBackupPayload?
        if version >= 16 {
            guard let payload = snapshot.packagingVariants else {
                throw PackagingVariantBackupValidator.ValidationError.invalid(
                    "A version 16 or newer backup requires a packaging-variant payload."
                )
            }
            // Refuse to write an archive from a partially hydrated or malformed graph. Failing
            // here is safer than producing a ZIP that can never pass the restore preflight.
            try PackagingVariantBackupValidator.validate(payload, cans: exportCans)
            packagingPayload = payload
        } else {
            packagingPayload = nil
        }

        let tagNutrition = version >= 14 ? snapshot.tagNutrition : snapshot.tagNutrition.map {
            var tag = $0
            tag.syncID = nil
            tag.createdAt = nil
            tag.updatedAt = nil
            tag.revision = nil
            return tag
        }
        let expeditions = version >= 14
            ? snapshot.expeditions
            : snapshot.expeditions.map(strippingV14Metadata)
        let export = CollectionExport(
            version: version,
            exportDate: .now,
            cans: exportCans,
            tagNutrition: tagNutrition,
            expeditions: expeditions,
            backupScope: snapshot.backupScope,
            personalisation: snapshot.personalisation,
            achievementNotificationHistory: snapshot.achievementNotificationHistory,
            packagingVariants: packagingPayload,
            smartShelves: version >= 19 ? snapshot.smartShelves : nil
        )

        try SmartShelfBackup.validate(export.smartShelves, version: version, scope: snapshot.backupScope)
        var entries: [(name: String, data: Data)] = [
            ("collection.json", try makeJSONEncoder().encode(export))
        ]
        // Stable path ordering makes independently generated archives straightforward to diff.
        entries.append(contentsOf: imageEntries.keys.sorted().compactMap { name in
            imageEntries[name].map { (name, $0) }
        })
        entries.append(contentsOf: audioEntries.keys.sorted().compactMap { name in
            audioEntries[name].map { (name, $0) }
        })
        try cancellationCheck()
        return try StoredZipArchive.makeData(
            entries: entries,
            cancellationCheck: cancellationCheck
        )
    }

    nonisolated private static func strippingV14Metadata(
        _ source: ExpeditionBackupPayload
    ) -> ExpeditionBackupPayload {
        var payload = source
        payload.packs = payload.packs.map { pack in
            var pack = pack
            pack.createdAt = nil
            pack.updatedAt = nil
            pack.revision = nil
            pack.items = pack.items.map { item in
                var item = item
                item.syncID = nil
                item.createdAt = nil
                item.updatedAt = nil
                item.revision = nil
                return item
            }
            return pack
        }
        payload.associations = payload.associations.map { association in
            var association = association
            association.syncID = nil
            association.createdAt = nil
            association.revision = nil
            association.targetCanSyncID = nil
            return association
        }
        return payload
    }

    nonisolated static func writeExportFile(snapshot: Snapshot) throws -> URL {
        let data = try makeZipData(snapshot: snapshot)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "dd-MM-yyyy-HHmm"
        let timestamp = formatter.string(from: .now)
        let scopeSlug: String
        switch snapshot.backupScope.kind {
        case .completeApp:
            scopeSlug = "complete"
        case .selectedBrand:
            let rawValue = snapshot.backupScope.selectedBrandIDRaw ?? "brand"
            scopeSlug = rawValue.replacingOccurrences(of: "/", with: "-")
        case .preferencesOnly:
            scopeSlug = "preferences"
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("sipped-\(scopeSlug)-\(timestamp).zip")
        try data.write(to: url, options: .atomic)
        return url
    }

    static func makeSnapshot(
        from cans: [Can],
        tags: [Tag],
        photoAttachments: [CanPhotoAttachment] = [],
        voiceNoteAttachments: [CanVoiceNoteAttachment] = [],
        smartShelfMutations: [SmartShelfMutation] = [],
        expeditionPacks: [ExpeditionPack] = [],
        expeditionAssociations: [GlobalDrinkAssociation] = [],
        drinkFamilies: [DrinkFamily] = [],
        packagingVariants: [PackagingVariant] = [],
        packagingVariantLinks: [PackagingVariantLink] = [],
        selection: BackupExportSelection = .completeApp,
        brandPreferences: BrandPreferencesDocument? = nil,
        fridgeLayout: FridgeLayoutDocument? = nil,
        appSettings: BackupAppSettings? = nil,
        achievementNotificationHistory: AchievementNotificationHistoryDocument? = nil,
        defaults: UserDefaults = SippedProcessDefaults.current
    ) -> Snapshot {
        let projected = project(
            cans: cans,
            tags: tags,
            expeditionPacks: expeditionPacks,
            expeditionAssociations: expeditionAssociations,
            selection: selection
        )
        let personalisation = projectedPersonalisation(
            selection: selection,
            brandPreferences: brandPreferences,
            fridgeLayout: fridgeLayout,
            appSettings: appSettings,
            portableAppPreferences: (try? PortableAppPreferences.snapshot(
                defaults: defaults
            ))?.map(BackupPortableAppPreference.init)
        )
        // Notification delivery history is device-local in V4. The argument remains source
        // compatible for the frozen v13 safety path, but normal v14 snapshots never export it.
        _ = achievementNotificationHistory
        let projectedHistory: AchievementNotificationHistoryDocument? = nil

        // Snapshot SwiftData models on the main actor before export work moves to a background task.
        let photosByOwner = Dictionary(grouping: photoAttachments, by: \.ownerCanSyncID)
        let voiceNotesByOwner = Dictionary(grouping: voiceNoteAttachments, by: \.ownerCanSyncID)
        return Snapshot(
            cans: projected.cans
                .map { canSnapshot(
                    for: $0,
                    photos: photosByOwner[$0.syncID] ?? [],
                    voiceNote: voiceNotesByOwner[$0.syncID]?.max(by: voiceNoteModelPrecedes)
                ) }
                .sorted(by: canSnapshotPrecedes),
            // Tags are first-class collection data, including unused tags and their edition settings.
            tagNutrition: tagExports(from: projected.tags),
            expeditions: deterministicallySorted(
                ExpeditionStore.makeBackup(
                    packs: projected.expeditionPacks,
                    associations: projected.expeditionAssociations
                )
            ),
            backupScope: selection.scope,
            personalisation: personalisation,
            achievementNotificationHistory: projectedHistory,
            packagingVariants: packagingBackup(
                families: drinkFamilies,
                variants: packagingVariants,
                links: packagingVariantLinks,
                scopedCans: projected.cans,
                selection: selection
            ),
            smartShelves: SmartShelfBackup.projected(smartShelfMutations.map(SmartShelfStore.value), scope: selection.scope)
        )
    }

    @MainActor
    static func makeSnapshotResponsively(
        from cans: [Can],
        tags: [Tag],
        photoAttachments: [CanPhotoAttachment] = [],
        voiceNoteAttachments: [CanVoiceNoteAttachment] = [],
        smartShelfMutations: [SmartShelfMutation] = [],
        expeditionPacks: [ExpeditionPack] = [],
        expeditionAssociations: [GlobalDrinkAssociation] = [],
        drinkFamilies: [DrinkFamily] = [],
        packagingVariants: [PackagingVariant] = [],
        packagingVariantLinks: [PackagingVariantLink] = [],
        selection: BackupExportSelection = .completeApp,
        brandPreferences: BrandPreferencesDocument? = nil,
        fridgeLayout: FridgeLayoutDocument? = nil,
        appSettings: BackupAppSettings? = nil,
        achievementNotificationHistory: AchievementNotificationHistoryDocument? = nil,
        defaults: UserDefaults = SippedProcessDefaults.current,
        batchSize: Int = 24
    ) async throws -> Snapshot {
        let projected = project(
            cans: cans,
            tags: tags,
            expeditionPacks: expeditionPacks,
            expeditionAssociations: expeditionAssociations,
            selection: selection
        )
        // A complete recovery copy must include the original portable values or stop Replace.
        // A selected-brand archive deliberately excludes these app-wide preferences.
        let portablePreferences: [BackupPortableAppPreference]?
        if selection.selectedBrandID != nil {
            portablePreferences = nil
        } else {
            do {
                portablePreferences = try PortableAppPreferences.snapshot(defaults: defaults)
                    .map(BackupPortableAppPreference.init)
            } catch {
                throw SippedBackupRecoveryCheckpointError.unrestorable(error.localizedDescription)
            }
        }
        let personalisation = projectedPersonalisation(
            selection: selection,
            brandPreferences: brandPreferences,
            fridgeLayout: fridgeLayout,
            appSettings: appSettings,
            portableAppPreferences: portablePreferences
        )
        // Notification delivery history remains device-local in V4. Keep consuming this legacy
        // argument so responsive recovery snapshots have exactly the same contract as makeSnapshot.
        _ = achievementNotificationHistory

        let boundedBatchSize = max(1, batchSize)
        let photosByOwner = Dictionary(grouping: photoAttachments, by: \.ownerCanSyncID)
        let voiceNotesByOwner = Dictionary(grouping: voiceNoteAttachments, by: \.ownerCanSyncID)
        var canSnapshots: [CanSnapshot] = []
        canSnapshots.reserveCapacity(projected.cans.count)
        for (index, can) in projected.cans.enumerated() {
            canSnapshots.append(canSnapshot(
                for: can,
                photos: photosByOwner[can.syncID] ?? [],
                voiceNote: voiceNotesByOwner[can.syncID]?.max(by: voiceNoteModelPrecedes)
            ))
            if (index + 1).isMultiple(of: boundedBatchSize) {
                // SwiftData values are copied only on their owning actor; yielding between bounded
                // groups lets navigation and progress rendering continue during a large checkpoint.
                try Task.checkCancellation()
                await Task.yield()
            }
        }

        var tagNutrition: [TagNutritionExport] = []
        tagNutrition.reserveCapacity(projected.tags.count)
        for (index, tag) in projected.tags.enumerated() {
            tagNutrition.append(tagExport(from: tag))
            if (index + 1).isMultiple(of: boundedBatchSize) {
                try Task.checkCancellation()
                await Task.yield()
            }
        }
        let expeditions = try await ExpeditionStore.makeBackupResponsively(
            packs: projected.expeditionPacks,
            associations: projected.expeditionAssociations,
            batchSize: boundedBatchSize
        )
        try Task.checkCancellation()

        let capturedCans = canSnapshots
        let capturedTags = tagNutrition
        let backupScope = selection.scope
        let capturedShelves = SmartShelfBackup.projected(smartShelfMutations.map(SmartShelfStore.value), scope: backupScope)
        let capturedPackaging = packagingBackup(
            families: drinkFamilies,
            variants: packagingVariants,
            links: packagingVariantLinks,
            scopedCans: projected.cans,
            selection: selection
        )

        // Once every model has become a Sendable value, sorting no longer needs the MainActor.
        // Explicitly cancelling this worker preserves the pre-mutation cancellation guarantee.
        let sortingWorker = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            return Snapshot(
                cans: capturedCans.sorted(by: canSnapshotPrecedes),
                tagNutrition: sortedTagExports(capturedTags),
                expeditions: deterministicallySorted(expeditions),
                backupScope: backupScope,
                personalisation: personalisation,
                achievementNotificationHistory: nil,
                packagingVariants: capturedPackaging,
                smartShelves: capturedShelves
            )
        }
        return try await withTaskCancellationHandler(
            operation: { try await sortingWorker.value },
            onCancel: { sortingWorker.cancel() }
        )
    }

    private static func project(
        cans: [Can],
        tags: [Tag],
        expeditionPacks: [ExpeditionPack],
        expeditionAssociations: [GlobalDrinkAssociation],
        selection: BackupExportSelection
    ) -> (
        cans: [Can],
        tags: [Tag],
        expeditionPacks: [ExpeditionPack],
        expeditionAssociations: [GlobalDrinkAssociation]
    ) {
        switch selection {
        case .completeApp:
            return (cans, tags, expeditionPacks, expeditionAssociations)
        case .preferencesOnly:
            return ([], [], [], [])
        case .selectedBrand(let brandID):
            let selectedCans = cans.filter { $0.brandIDRaw == brandID.rawValue }
            let referencedSpecialTags = Set(
                selectedCans.flatMap(\.specialTags).map { normalisedTagKey($0.name) }
            )
            let selectedTags = tags.filter { tag in
                if tag.kind == .special {
                    return tag.brandIDRaw == nil
                        && referencedSpecialTags.contains(normalisedTagKey(tag.name))
                }
                return tag.brandIDRaw == brandID.rawValue
            }
            return (
                selectedCans,
                selectedTags,
                expeditionPacks.filter { $0.resolvedBrandID == brandID },
                expeditionAssociations.filter { association in
                    association.resolvedBrandID == brandID
                }
            )
        }
    }

    static func packagingBackup(
        families: [DrinkFamily],
        variants: [PackagingVariant],
        links: [PackagingVariantLink],
        scopedCans: [Can],
        selection: BackupExportSelection
    ) -> PackagingVariantBackupPayload {
        guard selection != .preferencesOnly else { return .empty }
        let scopedCanIDs = Set(scopedCans.map(\.syncID))
        let liveLinks = links.filter {
            $0.isLinked && !$0.requiresResolution && scopedCanIDs.contains($0.canSyncID)
        }

        let projectedFamilies: [DrinkFamily]
        let projectedVariants: [PackagingVariant]
        let projectedLinks: [PackagingVariantLink]
        switch selection {
        case .completeApp:
            // Complete backups retain active and archived user definitions, including an unused
            // definition that a collector may want to assign again after restore.
            projectedFamilies = families.filter { !$0.isTombstoned }
            projectedVariants = variants.filter { !$0.isTombstoned }
            projectedLinks = liveLinks
        case .selectedBrand(let brandID):
            // A brand backup carries only the graph reachable from physical records in scope. This
            // keeps other brands' definitions out while retaining stable IDs for future merging.
            let scopedLinks = liveLinks.filter { $0.brandIDRaw == brandID.rawValue }
            let variantIDs = Set(scopedLinks.map(\.variantID))
            let familyIDs = Set(scopedLinks.map(\.familyIDRaw))
            projectedFamilies = families.filter {
                !$0.isTombstoned && $0.brandIDRaw == brandID.rawValue
                    && familyIDs.contains($0.familyIDRaw)
            }
            projectedVariants = variants.filter {
                !$0.isTombstoned && $0.brandIDRaw == brandID.rawValue
                    && variantIDs.contains($0.syncID)
                    && familyIDs.contains($0.familyIDRaw)
            }
            projectedLinks = scopedLinks
        case .preferencesOnly:
            return .empty
        }

        let familyBackups = projectedFamilies.map(familyBackup(for:)).sorted {
            if $0.brandIDRaw != $1.brandIDRaw { return $0.brandIDRaw < $1.brandIDRaw }
            if $0.familyIDRaw != $1.familyIDRaw { return $0.familyIDRaw < $1.familyIDRaw }
            return $0.syncID.uuidString < $1.syncID.uuidString
        }
        let variantBackups = projectedVariants.map(variantBackup(for:)).sorted {
            if $0.familyIDRaw != $1.familyIDRaw { return $0.familyIDRaw < $1.familyIDRaw }
            if $0.logicalOrder != $1.logicalOrder { return $0.logicalOrder < $1.logicalOrder }
            return $0.syncID.uuidString < $1.syncID.uuidString
        }
        let linkBackups = projectedLinks.map(variantLinkBackup(for:)).sorted {
            if $0.brandIDRaw != $1.brandIDRaw { return $0.brandIDRaw < $1.brandIDRaw }
            if $0.canSyncID != $1.canSyncID {
                return $0.canSyncID.uuidString < $1.canSyncID.uuidString
            }
            return $0.syncID.uuidString < $1.syncID.uuidString
        }
        return PackagingVariantBackupPayload(
            families: familyBackups,
            variants: variantBackups,
            links: linkBackups
        )
    }

    // These scalar projections are shared by backup export and restore fingerprints so no
    // context-bound SwiftData object ever crosses into a detached ZIP or validation worker.
    nonisolated static func familyBackup(for family: DrinkFamily) -> DrinkFamilyBackup {
        DrinkFamilyBackup(
            syncID: family.syncID,
            familyIDRaw: family.familyIDRaw,
            brandIDRaw: family.brandIDRaw,
            catalogueDrinkIDRaw: family.catalogueDrinkIDRaw,
            displayName: family.displayName,
            sharedProfileIsSet: family.sharedProfileIsSet,
            sharedAliases: family.sharedAliases,
            sharedRating: family.sharedProfileIsSet ? family.sharedRating : nil,
            sharedTasteRating: family.sharedTasteRating,
            sharedFlavourTagSyncIDRaws: family.sharedFlavourTagSyncIDRaws,
            sharedStoryIsSet: family.sharedStory != nil,
            sharedStory: family.sharedStory,
            isArchived: family.isArchived,
            isDeleted: family.isTombstoned,
            createdAt: family.createdAt,
            updatedAt: family.updatedAt,
            revision: family.revision
        )
    }

    nonisolated static func variantBackup(for variant: PackagingVariant) -> PackagingVariantBackup {
        PackagingVariantBackup(
            syncID: variant.syncID,
            familyIDRaw: variant.familyIDRaw,
            brandIDRaw: variant.brandIDRaw,
            displayLabel: variant.displayLabel,
            releaseYear: variant.releaseYear,
            periodLabel: variant.periodLabel,
            market: variant.market,
            distinguishingNote: variant.distinguishingNote,
            logicalOrder: variant.logicalOrder,
            isArchived: variant.isArchived,
            isDeleted: variant.isTombstoned,
            createdAt: variant.createdAt,
            updatedAt: variant.updatedAt,
            revision: variant.revision
        )
    }

    nonisolated static func variantLinkBackup(
        for link: PackagingVariantLink
    ) -> PackagingVariantLinkBackup {
        PackagingVariantLinkBackup(
            syncID: link.syncID,
            canSyncID: link.canSyncID,
            variantID: link.variantID,
            familyIDRaw: link.familyIDRaw,
            brandIDRaw: link.brandIDRaw,
            isLinked: link.isLinked,
            requiresResolution: link.requiresResolution,
            createdAt: link.createdAt,
            updatedAt: link.updatedAt,
            revision: link.revision
        )
    }

    private static func projectedPersonalisation(
        selection: BackupExportSelection,
        brandPreferences: BrandPreferencesDocument?,
        fridgeLayout: FridgeLayoutDocument?,
        appSettings: BackupAppSettings?,
        portableAppPreferences: [BackupPortableAppPreference]?
    ) -> BackupPersonalisation? {
        switch selection {
        case .completeApp, .preferencesOnly:
            guard brandPreferences != nil || fridgeLayout != nil
                    || portableAppPreferences?.isEmpty == false else {
                return nil
            }
            // V14 exports the portable brand projection only. Navigation/startup state and the
            // mixed v13 app-settings document stay device-local and never enter a new archive.
            let portableBrands = brandPreferences.map {
                BrandPreferencesDocument(brands: $0.brands)
            }
            return BackupPersonalisation(
                brandPreferences: portableBrands,
                fridgeLayout: fridgeLayout,
                appSettings: nil,
                portableAppPreferences: portableAppPreferences
            )
        case .selectedBrand(let brandID):
            let scopedPreferences = brandPreferences.map { document in
                BrandPreferencesDocument(
                    brands: document.brands.filter { $0.brandIDRaw == brandID.rawValue }
                )
            }
            let scopedLayout = fridgeLayout.map { document in
                FridgeLayoutDocument(
                    layoutVersion: document.layoutVersion,
                    placements: document.placements.filter {
                        $0.brandIDRaw == brandID.rawValue
                    }
                )
            }
            guard scopedPreferences != nil || scopedLayout != nil else { return nil }
            // Global settings and navigation history are omitted because they cannot be attributed
            // to one brand. Per-brand theme, can-design, and secondary-colour choices remain in the
            // scoped entry because the complete preference value is portable by stable brand ID.
            return BackupPersonalisation(
                brandPreferences: scopedPreferences,
                fridgeLayout: scopedLayout,
                appSettings: nil,
                portableAppPreferences: nil
            )
        }
    }

    private static func normalisedTagKey(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).localizedLowercase
    }

    nonisolated private static func canSnapshotPrecedes(
        _ lhs: CanSnapshot,
        _ rhs: CanSnapshot
    ) -> Bool {
        if lhs.brandIDRaw != rhs.brandIDRaw { return lhs.brandIDRaw < rhs.brandIDRaw }
        return lhs.id.uuidString < rhs.id.uuidString
    }

    nonisolated private static func deterministicallySorted(
        _ source: ExpeditionBackupPayload
    ) -> ExpeditionBackupPayload {
        var payload = source
        payload.packs.sort { lhs, rhs in
            let lhsBrand = lhs.brandIDRaw ?? ""
            let rhsBrand = rhs.brandIDRaw ?? ""
            if lhsBrand != rhsBrand { return lhsBrand < rhsBrand }
            if lhs.packID != rhs.packID { return lhs.packID < rhs.packID }
            return lhs.instanceID.uuidString < rhs.instanceID.uuidString
        }
        payload.associations.sort { lhs, rhs in
            if lhs.brandIDRaw != rhs.brandIDRaw {
                return (lhs.brandIDRaw ?? "") < (rhs.brandIDRaw ?? "")
            }
            return lhs.globalDrinkKey < rhs.globalDrinkKey
        }
        return payload
    }

    private static func exportDateBought(for can: Can) -> Date? {
        can.displayDateBought
    }

    static func canSnapshot(
        for can: Can,
        photos: [CanPhotoAttachment] = [],
        voiceNote: CanVoiceNoteAttachment? = nil
    ) -> CanSnapshot {
        CanSnapshot(
            syncID: can.syncID,
            createdAt: can.createdAt,
            updatedAt: can.updatedAt,
            revision: can.revision,
            photoRevision: can.photoRevision,
            id: can.backupID,
            brandIDRaw: can.brandIDRaw,
            catalogueDrinkIDRaw: can.catalogueDrinkIDRaw,
            aliases: can.aliases,
            manuallyStoredBarcodes: can.manuallyStoredBarcodes,
            name: can.name,
            flavourTags: can.flavourTags.map(\.name),
            editionTags: can.editionTags.map(\.name),
            specialTags: can.specialTags.map(\.name),
            status: can.status.rawValue,
            // Status is a current shelf, not a destructive history boundary. Preserve dormant
            // consumption fields so Bought/Wishlist round trips remain reversible.
            buyAgain: can.buyAgain?.rawValue,
            rating: can.rating,
            tasteRating: can.tasteRating,
            canDesignRating: can.canDesignRating,
            chaosRating: can.chaosRating,
            emotionalAttachmentRating: can.emotionalAttachmentRating,
            notes: can.notes,
            story: can.story,
            hasStory: can.hasStory,
            hasTexture: can.hasTexture,
            dateAdded: can.dateAdded,
            dateBought: exportDateBought(for: can),
            dateDrank: can.dateDrank,
            customPrice: can.customPrice,
            customCaffeineMilligrams: can.customCaffeineMilligrams,
            customTaurineMilligrams: can.customTaurineMilligrams,
            customSugarGrams: can.customSugarGrams,
            customSizeMilliliters: can.customSizeMilliliters,
            isFavourite: can.isFavourite,
            shelfNames: can.displayShelfNames,
            contextTags: can.displayContextTags,
            occasionTag: can.occasionTag?.rawValue,
            moodTag: can.moodTag?.rawValue,
            occasionTags: can.displayOccasionTags,
            moodTags: can.displayMoodTags,
            temperature: can.temperature?.rawValue,
            size: can.displaySize.rawValue,
            photoData: can.photoData.map { Data($0) },
            photos: photos.sorted {
                if $0.order != $1.order { return $0.order < $1.order }
                return $0.syncID.uuidString < $1.syncID.uuidString
            }.map {
                PhotoSnapshot(
                    syncID: $0.syncID,
                    revision: $0.revision,
                    order: $0.order,
                    isPrimary: $0.isPrimary,
                    createdAt: $0.createdAt,
                    updatedAt: $0.updatedAt,
                    mutationRevision: $0.mutationRevision,
                    data: Data($0.photoData)
                )
            },
            voiceNote: voiceNote.map {
                VoiceNoteSnapshot(
                    revision: $0.revision,
                    mutationRevision: $0.mutationRevision,
                    durationMilliseconds: $0.durationMilliseconds,
                    isRemoved: $0.isRemoved,
                    data: $0.audioData.map { Data($0) }
                )
            }
        )
    }

    nonisolated private static func voiceNoteModelPrecedes(
        _ lhs: CanVoiceNoteAttachment,
        _ rhs: CanVoiceNoteAttachment
    ) -> Bool {
        if lhs.mutationRevision != rhs.mutationRevision {
            return lhs.mutationRevision < rhs.mutationRevision
        }
        if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt < rhs.updatedAt }
        return lhs.revision.uuidString < rhs.revision.uuidString
    }

    nonisolated static func storeFingerprintCanSnapshot(for can: Can) -> CanSnapshot {
        // Fingerprints read only persisted V4 fields, so the detached restore context and the
        // MainActor preview capture produce byte-for-byte comparable values. Relationship names
        // are sorted because CloudKit does not preserve to-many ordering; their persistent IDs are
        // compared separately by BackupRestoreFingerprintCan.
        CanSnapshot(
            syncID: can.syncID,
            createdAt: can.createdAt,
            updatedAt: can.updatedAt,
            revision: can.revision,
            photoRevision: can.photoRevision,
            id: can.backupID,
            brandIDRaw: can.brandIDRaw,
            catalogueDrinkIDRaw: can.catalogueDrinkIDRaw,
            aliases: can.aliases,
            manuallyStoredBarcodes: can.manuallyStoredBarcodes,
            name: can.name,
            flavourTags: (can.flavourTagRecords ?? []).map(\.name).sorted(),
            editionTags: (can.editionTagRecords ?? []).map(\.name).sorted(),
            specialTags: (can.specialTagRecords ?? []).map(\.name).sorted(),
            status: can.statusRaw,
            buyAgain: can.buyAgainRaw,
            rating: can.rating,
            tasteRating: can.tasteRating,
            canDesignRating: can.canDesignRating,
            chaosRating: can.chaosRating,
            emotionalAttachmentRating: can.emotionalAttachmentRating,
            notes: can.notes,
            story: can.story,
            hasStory: can.hasStory,
            hasTexture: can.hasTexture,
            dateAdded: can.dateAdded,
            dateBought: can.dateBought,
            dateDrank: can.dateDrank,
            customPrice: can.customPrice,
            customCaffeineMilligrams: can.customCaffeineMilligrams,
            customTaurineMilligrams: can.customTaurineMilligrams,
            customSugarGrams: can.customSugarGrams,
            customSizeMilliliters: can.customSizeMilliliters,
            isFavourite: can.isFavourite,
            shelfNames: can.shelfNames ?? [],
            contextTags: can.contextTags ?? [],
            occasionTag: can.occasionTagRaw,
            moodTag: can.moodTagRaw,
            occasionTags: can.occasionTags ?? can.occasionTagRaw.map { [$0] } ?? [],
            moodTags: can.moodTags ?? can.moodTagRaw.map { [$0] } ?? [],
            temperature: can.temperatureRaw,
            size: can.sizeRaw,
            photoData: can.photoData.map { Data($0) },
            photos: []
        )
    }

    nonisolated static func storeFingerprintTagSnapshot(for tag: Tag) -> TagNutritionExport {
        // Keep the persisted kindRaw rather than its UI fallback so even malformed legacy edits
        // invalidate a preview instead of being silently treated as the same flavour tag.
        TagNutritionExport(
            syncID: tag.syncID,
            createdAt: tag.createdAt,
            updatedAt: tag.updatedAt,
            revision: tag.revision,
            name: tag.name,
            kind: tag.kindRaw,
            caffeineMilligrams: tag.caffeineMilligrams,
            taurineMilligrams: tag.taurineMilligrams,
            sugarGrams: tag.sugarGrams,
            completionTotal: tag.completionTotal,
            brandIDRaw: tag.brandIDRaw
        )
    }

    nonisolated private static func makeJSONEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    nonisolated static func canExport(
        for can: CanSnapshot,
        photoFilename: String? = nil,
        includeInlinePhoto: Bool = false
    ) -> CanExport {
        // Use the immutable snapshot so background export never touches SwiftData-managed objects.
        CanExport(
            syncID: can.syncID,
            createdAt: can.createdAt,
            updatedAt: can.updatedAt,
            revision: can.revision,
            photoRevision: can.photoRevision,
            id: can.id,
            brandIDRaw: can.brandIDRaw,
            catalogueDrinkIDRaw: can.catalogueDrinkIDRaw,
            aliases: can.aliases,
            manuallyStoredBarcodes: can.manuallyStoredBarcodes,
            name: can.name,
            flavourTags: can.flavourTags,
            editionTags: can.editionTags,
            specialTags: can.specialTags,
            status: can.status,
            buyAgain: can.buyAgain,
            rating: can.rating,
            tasteRating: can.tasteRating,
            canDesignRating: can.canDesignRating,
            chaosRating: can.chaosRating,
            emotionalAttachmentRating: can.emotionalAttachmentRating,
            notes: can.notes,
            story: can.story,
            hasStory: can.hasStory,
            hasTexture: can.hasTexture,
            dateAdded: can.dateAdded,
            dateBought: can.dateBought,
            dateDrank: can.dateDrank,
            customPrice: can.customPrice,
            customCaffeineMilligrams: can.customCaffeineMilligrams,
            customTaurineMilligrams: can.customTaurineMilligrams,
            customSugarGrams: can.customSugarGrams,
            customSizeMilliliters: can.customSizeMilliliters,
            isFavourite: can.isFavourite,
            shelfNames: can.shelfNames,
            contextTags: can.contextTags,
            occasionTag: can.occasionTag,
            moodTag: can.moodTag,
            occasionTags: can.occasionTags,
            moodTags: can.moodTags,
            temperature: can.temperature,
            size: can.size,
            photoFilename: photoFilename,
            photoBase64: includeInlinePhoto ? can.photoData?.base64EncodedString() : nil,
            photos: nil,
            voiceNote: can.voiceNote.map {
                CanVoiceNoteExport(
                    revision: $0.revision,
                    mutationRevision: $0.mutationRevision,
                    durationMilliseconds: $0.durationMilliseconds,
                    isRemoved: $0.isRemoved,
                    filename: nil,
                    base64: includeInlinePhoto ? $0.data?.base64EncodedString() : nil
                )
            }
        )
    }

    nonisolated private static func photoSnapshotPrecedes(
        _ lhs: PhotoSnapshot,
        _ rhs: PhotoSnapshot
    ) -> Bool {
        if lhs.order != rhs.order { return lhs.order < rhs.order }
        return lhs.syncID.uuidString < rhs.syncID.uuidString
    }

    nonisolated private static func legacyPhotoSnapshots(for can: CanSnapshot) -> [PhotoSnapshot] {
        guard let data = can.photoData else { return [] }
        return [PhotoSnapshot(
            syncID: CanPhotoGalleryStore.legacyIdentity(canSyncID: can.syncID),
            revision: can.photoRevision,
            order: 0,
            isPrimary: true,
            createdAt: can.createdAt,
            updatedAt: can.updatedAt,
            mutationRevision: can.revision,
            data: data
        )]
    }

    private static func tagExports(from tags: [Tag]) -> [TagNutritionExport] {
        sortedTagExports(tags.map { tagExport(from: $0) })
    }

    private static func tagExport(from tag: Tag) -> TagNutritionExport {
        TagNutritionExport(
            syncID: tag.syncID,
            createdAt: tag.createdAt,
            updatedAt: tag.updatedAt,
            revision: tag.revision,
            name: tag.name,
            kind: tag.kind.rawValue,
            caffeineMilligrams: tag.caffeineMilligrams,
            taurineMilligrams: tag.taurineMilligrams,
            sugarGrams: tag.sugarGrams,
            completionTotal: tag.completionTotal,
            brandIDRaw: tag.brandIDRaw
        )
    }

    nonisolated private static func sortedTagExports(
        _ tags: [TagNutritionExport]
    ) -> [TagNutritionExport] {
        tags.sorted {
            if $0.kind != $1.kind { return $0.kind < $1.kind }
            if $0.brandIDRaw != $1.brandIDRaw {
                return ($0.brandIDRaw ?? "") < ($1.brandIDRaw ?? "")
            }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }
}

struct BackupRestoreConflictItem: Identifiable {
    // The durable record ID keeps conflict choices stable while SwiftUI redraws the preview.
    let id: UUID
    let existing: Can
    let incoming: CanExport
    let photoData: Data?

    init(id: UUID? = nil, existing: Can, incoming: CanExport, photoData: Data?) {
        self.id = id ?? incoming.syncID ?? incoming.id ?? existing.syncID
        self.existing = existing
        self.incoming = incoming
        self.photoData = photoData
    }
}

struct ExpeditionPackRestoreConflict: Identifiable {
    let id: UUID
    let existing: ExpeditionPack
    let incoming: ExpeditionPackBackup
}

// Tag previews need only the editable definition. The commit checks the matched owner again
// against a fresh context before applying any changes.
nonisolated struct BackupRestoreTagConflict: Identifiable, Sendable {
    let existing: TagNutritionExport
    let incoming: TagNutritionExport
    var id: String { incoming.restoreID }
}

// Archive parsing must never carry SwiftData models across actors. These snapshots keep the
// worker input value-only, while an opaque token lets the main actor reconnect preview conflicts
// to the exact live model after analysis finishes.
nonisolated struct BackupRestoreExistingCanSnapshot: Sendable {
    let token: UUID
    let value: CollectionExporter.CanSnapshot
}

nonisolated struct BackupRestoreExistingExpeditionPackSnapshot: Sendable {
    let token: UUID
    let value: ExpeditionPackBackup
}

nonisolated struct BackupRestoreAnalysisInput: Sendable {
    let cans: [BackupRestoreExistingCanSnapshot]
    let tags: [TagNutritionExport]
    let expeditionPacks: [BackupRestoreExistingExpeditionPackSnapshot]
    let expeditionAssociations: [ExpeditionAssociationBackup]
    let packagingVariants: PackagingVariantBackupPayload

    init(
        cans: [BackupRestoreExistingCanSnapshot],
        tags: [TagNutritionExport] = [],
        expeditionPacks: [BackupRestoreExistingExpeditionPackSnapshot],
        expeditionAssociations: [ExpeditionAssociationBackup],
        packagingVariants: PackagingVariantBackupPayload = .empty
    ) {
        self.cans = cans
        self.tags = tags
        self.expeditionPacks = expeditionPacks
        self.expeditionAssociations = expeditionAssociations
        self.packagingVariants = packagingVariants
    }
}

nonisolated struct BackupRestoreFingerprintCan: Equatable, Sendable {
    let persistentID: PersistentIdentifier
    let value: CollectionExporter.CanSnapshot
    let flavourTagPersistentIDs: Set<PersistentIdentifier>
    let editionTagPersistentIDs: Set<PersistentIdentifier>
    let specialTagPersistentIDs: Set<PersistentIdentifier>
}

nonisolated struct BackupRestoreFingerprintTag: Equatable, Sendable {
    let persistentID: PersistentIdentifier
    let value: TagNutritionExport
}

nonisolated struct BackupRestoreFingerprintPhoto: Equatable, Sendable {
    let persistentID: PersistentIdentifier
    let ownerCanSyncID: UUID
    let value: PreparedCanPhotoAttachment
}

nonisolated struct BackupRestoreFingerprintVoiceNote: Equatable, Sendable {
    let persistentID: PersistentIdentifier
    let ownerCanSyncID: UUID
    let value: CanVoiceNoteValue
}

nonisolated struct BackupRestoreFingerprintPack: Equatable, Sendable {
    let persistentID: PersistentIdentifier
    let value: ExpeditionPackBackup
    let isActive: Bool
}

nonisolated struct BackupRestoreFingerprintAssociation: Equatable, Sendable {
    let persistentID: PersistentIdentifier
    let value: ExpeditionAssociationBackup
    let targetCanPersistentID: PersistentIdentifier?
}

nonisolated struct BackupRestoreFingerprintFamily: Equatable, Sendable {
    let persistentID: PersistentIdentifier
    let value: DrinkFamilyBackup
}

nonisolated struct BackupRestoreFingerprintVariant: Equatable, Sendable {
    let persistentID: PersistentIdentifier
    let value: PackagingVariantBackup
}

nonisolated struct BackupRestoreFingerprintVariantLink: Equatable, Sendable {
    let persistentID: PersistentIdentifier
    let value: PackagingVariantLinkBackup
}

// The preview's complete durable source state travels with the eventual write plan. This catches
// unused-tag edits and cross-context changes that duplicate matching alone does not inspect.
nonisolated struct BackupRestoreStoreFingerprint: Sendable {
    let cans: [BackupRestoreFingerprintCan]
    let photos: [BackupRestoreFingerprintPhoto]
    let voiceNotes: [BackupRestoreFingerprintVoiceNote]
    let tags: [BackupRestoreFingerprintTag]
    let expeditionPacks: [BackupRestoreFingerprintPack]
    let expeditionAssociations: [BackupRestoreFingerprintAssociation]
    let drinkFamilies: [BackupRestoreFingerprintFamily]
    let packagingVariants: [BackupRestoreFingerprintVariant]
    let packagingVariantLinks: [BackupRestoreFingerprintVariantLink]
}

nonisolated struct PreparedBackupRestoreCan: Sendable {
    let incoming: CanExport
    let photoData: Data?
}

nonisolated struct PreparedCanPhotoAttachment: Equatable, Sendable {
    let syncID: UUID
    let revision: UUID
    let order: Int
    let isPrimary: Bool
    let createdAt: Date
    let updatedAt: Date
    let mutationRevision: Int64
    let data: Data
}

nonisolated struct PreparedBackupRestoreConflict: Sendable {
    let id: UUID
    let existingToken: UUID
    let incoming: CanExport
    let photoData: Data?
}

nonisolated struct PreparedExpeditionPackRestoreConflict: Sendable {
    let id: UUID
    let existingToken: UUID
    let incoming: ExpeditionPackBackup
}

nonisolated enum PackagingRestoreConflictKind: String, Sendable {
    case family = "Drink family"
    case variant = "Packaging variant"
    case assignment = "Physical drink assignment"
}

nonisolated struct PackagingRestoreConflict: Identifiable, Equatable, Sendable {
    let id: String
    let kind: PackagingRestoreConflictKind
    let title: String
    let existingDetail: String
    let incomingDetail: String
}

// This is the complete background-worker result. It deliberately contains no ModelContext,
// PersistentIdentifier, Can, Tag or ExpeditionPack references.
nonisolated struct PreparedBackupRestoreAnalysis: Sendable {
    let export: CollectionExport
    let scope: BackupExportScope
    let newCans: [PreparedBackupRestoreCan]
    let duplicates: [PreparedBackupRestoreConflict]
    let exactDuplicateCount: Int
    let tagConflicts: [BackupRestoreTagConflict]
    let expeditionPackConflicts: [PreparedExpeditionPackRestoreConflict]
    let exactExpeditionPackIDs: Set<UUID>
    let packagingConflicts: [PackagingRestoreConflict]
    let photoGalleriesByCanID: [UUID: [PreparedCanPhotoAttachment]]
    let voiceNotesByCanID: [UUID: CanVoiceNoteValue]
}

nonisolated struct BackupRestoreCommitReplacement: Sendable {
    let existingPersistentID: PersistentIdentifier
    let incoming: CanExport
    let photoData: Data?
}

// This is the complete durable-write request. It contains only values and persistent identifiers,
// so a detached worker can create, use and save its own ModelContext on one background executor.
nonisolated struct BackupRestoreCommitPlan: Sendable {
    let export: CollectionExport
    let scope: BackupExportScope
    let newCans: [PreparedBackupRestoreCan]
    let replacements: [BackupRestoreCommitReplacement]
    let expeditions: ExpeditionBackupPayload?
    let mode: BackupRestoreMode
    let sourceFingerprint: BackupRestoreStoreFingerprint?
    let replacingPackagingConflictIDs: Set<String>
    let photoGalleriesByCanID: [UUID: [PreparedCanPhotoAttachment]]
    let voiceNotesByCanID: [UUID: CanVoiceNoteValue]
    var replacingTagConflictIDs: Set<String> = []
}

nonisolated struct BackupRestoreAnalysisProgress: Equatable, Sendable {
    nonisolated enum Phase: String, Sendable {
        case readingArchive
        case validatingArchive
        case matchingDrinks
        case matchingExpeditions
    }

    let phase: Phase
    let completed: Int
    let total: Int
}

nonisolated enum BackupRestoreMode: String, CaseIterable, Identifiable, Sendable {
    case merge
    case replace

    var id: String { rawValue }
}

struct BackupRestoreAnalysis: Identifiable {
    let id = UUID()
    let export: CollectionExport
    let scope: BackupExportScope
    let newCans: [(CanExport, Data?)]
    let duplicates: [BackupRestoreConflictItem]
    let exactDuplicateCount: Int
    let tagConflicts: [BackupRestoreTagConflict]
    let expeditionPackConflicts: [ExpeditionPackRestoreConflict]
    let exactExpeditionPackIDs: Set<UUID>
    let packagingConflicts: [PackagingRestoreConflict]
    // Production analyses retain their source-store fingerprint so a long-lived preview can be
    // invalidated before commit. Tests and legacy in-process callers may omit it explicitly.
    let validationSession: BackupRestoreAnalysisSession?
    let sourceFingerprint: BackupRestoreStoreFingerprint?
    let photoGalleriesByCanID: [UUID: [PreparedCanPhotoAttachment]]
    let voiceNotesByCanID: [UUID: CanVoiceNoteValue]

    var exactExpeditionPackCount: Int { exactExpeditionPackIDs.count }

    init(
        export: CollectionExport,
        scope: BackupExportScope,
        newCans: [(CanExport, Data?)],
        duplicates: [BackupRestoreConflictItem],
        exactDuplicateCount: Int = 0,
        tagConflicts: [BackupRestoreTagConflict] = [],
        expeditionPackConflicts: [ExpeditionPackRestoreConflict] = [],
        exactExpeditionPackIDs: Set<UUID> = [],
        packagingConflicts: [PackagingRestoreConflict] = [],
        validationSession: BackupRestoreAnalysisSession? = nil,
        sourceFingerprint: BackupRestoreStoreFingerprint? = nil,
        photoGalleriesByCanID: [UUID: [PreparedCanPhotoAttachment]] = [:],
        voiceNotesByCanID: [UUID: CanVoiceNoteValue] = [:]
    ) {
        self.export = export
        self.scope = scope
        self.newCans = newCans
        self.duplicates = duplicates
        self.exactDuplicateCount = exactDuplicateCount
        self.tagConflicts = tagConflicts
        self.expeditionPackConflicts = expeditionPackConflicts
        self.exactExpeditionPackIDs = exactExpeditionPackIDs
        self.packagingConflicts = packagingConflicts
        self.validationSession = validationSession
        self.sourceFingerprint = sourceFingerprint
        self.photoGalleriesByCanID = photoGalleriesByCanID
        self.voiceNotesByCanID = voiceNotesByCanID
    }

    var includedBrandIDs: [BrandID] {
        let canIDs = export.cans.compactMap { $0.brandIDRaw.map(BrandID.init(rawValue:)) }
        let tagIDs = export.tagNutrition.compactMap {
            $0.brandIDRaw.map(BrandID.init(rawValue:))
        }
        let expeditionIDs = (export.expeditions?.packs.compactMap {
            $0.brandIDRaw.map(BrandID.init(rawValue:))
        } ?? []) + (export.expeditions?.associations.compactMap {
            $0.brandIDRaw.map(BrandID.init(rawValue:))
        } ?? [])
        let preferenceIDs = export.personalisation?.brandPreferences?.brands.map(\.id) ?? []
        let historyIDs = export.achievementNotificationHistory?.handledIdentities.compactMap {
            $0.brandIDRaw.map(BrandID.init(rawValue:))
        } ?? []
        let packagingIDs = (export.packagingVariants?.families.map {
            BrandID(rawValue: $0.brandIDRaw)
        } ?? []) + (export.packagingVariants?.variants.map {
            BrandID(rawValue: $0.brandIDRaw)
        } ?? []) + (export.packagingVariants?.links.map {
            BrandID(rawValue: $0.brandIDRaw)
        } ?? [])
        return Set(canIDs + tagIDs + expeditionIDs + preferenceIDs + historyIDs + packagingIDs)
            .sorted { $0.rawValue < $1.rawValue }
    }

    // Restore previews are rendered before their optional personalisation is committed. Prefer
    // the archived preference name so a valid user-created brand is never presented as unknown,
    // then fall back to the current device's saved display identity.
    func displayName(
        for brandID: BrandID,
        currentPreferences: BrandPreferencesDocument,
        registry: BrandRegistry = .supported
    ) -> String {
        if let archivedPreference = export.personalisation?.brandPreferences?.preference(for: brandID) {
            return archivedPreference.resolvedDisplayName(registry: registry)
        }
        return currentPreferences.displayName(for: brandID, registry: registry)
    }

    func validateCurrentStoreResponsively(
        cans: [Can],
        photoAttachments: [CanPhotoAttachment] = [],
        voiceNoteAttachments: [CanVoiceNoteAttachment] = [],
        expeditionPacks: [ExpeditionPack],
        expeditionAssociations: [GlobalDrinkAssociation],
        tags: [Tag] = [],
        drinkFamilies: [DrinkFamily] = [],
        packagingVariants: [PackagingVariant] = [],
        packagingVariantLinks: [PackagingVariantLink] = []
    ) async throws {
        try await validationSession?.validateResponsively(
            currentCans: cans,
            currentPhotoAttachments: photoAttachments,
            currentVoiceNoteAttachments: voiceNoteAttachments,
            currentExpeditionPacks: expeditionPacks,
            currentExpeditionAssociations: expeditionAssociations,
            currentTags: tags,
            currentDrinkFamilies: drinkFamilies,
            currentPackagingVariants: packagingVariants,
            currentPackagingVariantLinks: packagingVariantLinks
        )
    }

    func makeCommitPlan(
        replacingIDs: Set<UUID>,
        replacingExpeditionPackIDs: Set<UUID>,
        replacingPackagingConflictIDs: Set<String> = [],
        replacingTagConflictIDs: Set<String> = [],
        mode: BackupRestoreMode
    ) throws -> BackupRestoreCommitPlan {
        if mode == .replace, export.version < 14 {
            throw BackupRestorer.BackupRestoreError.unsupportedBackup(
                "Whole-scope replacement requires a version 14 or newer backup with stable sync identities."
            )
        }
        // Settings obtains this plan before publishing imported preferences. Reject unsafe values
        // here as well as on the worker, so failed preflight has no preference side effects.
        for can in export.cans + newCans.map(\.0) + duplicates.map(\.incoming) {
            try BackupRestorer.validateNutrition(can)
        }
        for tag in export.tagNutrition { try BackupRestorer.validateNutrition(tag) }
        let effectiveReplacingIDs = mode == .replace
            ? Set(duplicates.map(\.id))
            : replacingIDs
        let replacements = duplicates.compactMap { conflict -> BackupRestoreCommitReplacement? in
            guard effectiveReplacingIDs.contains(conflict.id) else { return nil }
            return BackupRestoreCommitReplacement(
                existingPersistentID: conflict.existing.persistentModelID,
                incoming: conflict.incoming,
                photoData: conflict.photoData
            )
        }

        var restoredExpeditions = export.expeditions
        if var payload = restoredExpeditions {
            let conflictIDs = Set(expeditionPackConflicts.map(\.id))
            let effectivePackIDs = mode == .replace
                ? conflictIDs
                : replacingExpeditionPackIDs
            payload.packs.removeAll { incoming in
                if exactExpeditionPackIDs.contains(incoming.instanceID) { return true }
                if conflictIDs.contains(incoming.instanceID) {
                    return !effectivePackIDs.contains(incoming.instanceID)
                }
                return false
            }
            let skippedConflictIDs = conflictIDs.subtracting(effectivePackIDs)
            if var activeByBrand = payload.activePackInstanceIDsByBrand {
                activeByBrand = activeByBrand.filter { !skippedConflictIDs.contains($0.value) }
                payload.activePackInstanceIDsByBrand = activeByBrand
            }
            if payload.activePackInstanceID.map(skippedConflictIDs.contains) == true {
                payload.activePackInstanceID = nil
            }
            restoredExpeditions = payload
        }

        return BackupRestoreCommitPlan(
            export: export,
            scope: scope,
            newCans: newCans.map {
                PreparedBackupRestoreCan(incoming: $0.0, photoData: $0.1)
            },
            replacements: replacements,
            expeditions: restoredExpeditions,
            mode: mode,
            sourceFingerprint: sourceFingerprint,
            replacingPackagingConflictIDs: mode == .replace
                ? Set(packagingConflicts.map(\.id))
                : replacingPackagingConflictIDs,
            photoGalleriesByCanID: photoGalleriesByCanID,
            voiceNotesByCanID: voiceNotesByCanID,
            replacingTagConflictIDs: replacingTagConflictIDs
        )
    }
}

// The session owns the actor boundary: live models are captured on MainActor, only immutable
// snapshots leave it, and a changed/deleted model invalidates the result instead of publishing a
// stale conflict preview.
struct BackupRestoreAnalysisSession {
    let input: BackupRestoreAnalysisInput
    private let canPersistentIDsByToken: [UUID: PersistentIdentifier]
    private let expeditionPackPersistentIDsByToken: [UUID: PersistentIdentifier]
    private let storeFingerprint: BackupRestoreStoreFingerprint

    init(
        existingCans: [Can],
        existingPhotoAttachments: [CanPhotoAttachment] = [],
        existingVoiceNoteAttachments: [CanVoiceNoteAttachment] = [],
        existingExpeditionPacks: [ExpeditionPack],
        existingExpeditionAssociations: [GlobalDrinkAssociation],
        existingTags: [Tag] = [],
        existingDrinkFamilies: [DrinkFamily] = [],
        existingPackagingVariants: [PackagingVariant] = [],
        existingPackagingVariantLinks: [PackagingVariantLink] = []
    ) {
        let photosByOwner = Dictionary(grouping: existingPhotoAttachments, by: \.ownerCanSyncID)
        let voiceNotesByOwner = Dictionary(grouping: existingVoiceNoteAttachments, by: \.ownerCanSyncID)
        var canSnapshots: [BackupRestoreExistingCanSnapshot] = []
        var canPersistentIDs: [UUID: PersistentIdentifier] = [:]
        var canFingerprints: [BackupRestoreFingerprintCan] = []
        canSnapshots.reserveCapacity(existingCans.count)
        canFingerprints.reserveCapacity(existingCans.count)
        for can in existingCans {
            let token = UUID()
            canSnapshots.append(BackupRestoreExistingCanSnapshot(
                token: token,
                value: CollectionExporter.canSnapshot(
                    for: can,
                    photos: photosByOwner[can.syncID] ?? [],
                    voiceNote: voiceNotesByOwner[can.syncID]?.max(by: Self.voiceNoteModelPrecedes)
                )
            ))
            canPersistentIDs[token] = can.persistentModelID
            canFingerprints.append(Self.fingerprint(for: can))
        }

        let expeditionBackup = ExpeditionStore.makeBackup(
            packs: existingExpeditionPacks,
            associations: existingExpeditionAssociations
        )
        var packSnapshots: [BackupRestoreExistingExpeditionPackSnapshot] = []
        var packPersistentIDs: [UUID: PersistentIdentifier] = [:]
        packSnapshots.reserveCapacity(existingExpeditionPacks.count)
        for (pack, backup) in zip(existingExpeditionPacks, expeditionBackup.packs) {
            let token = UUID()
            packSnapshots.append(BackupRestoreExistingExpeditionPackSnapshot(
                token: token,
                value: backup
            ))
            packPersistentIDs[token] = pack.persistentModelID
        }

        let tagFingerprints = existingTags.map(Self.fingerprint(for:))
        input = BackupRestoreAnalysisInput(
            cans: canSnapshots,
            tags: tagFingerprints.map(\.value),
            expeditionPacks: packSnapshots,
            expeditionAssociations: Self.sortedAssociationSnapshots(
                expeditionBackup.associations
            ),
            packagingVariants: CollectionExporter.packagingBackup(
                families: existingDrinkFamilies,
                variants: existingPackagingVariants,
                links: existingPackagingVariantLinks,
                scopedCans: existingCans,
                selection: .completeApp
            )
        )
        canPersistentIDsByToken = canPersistentIDs
        expeditionPackPersistentIDsByToken = packPersistentIDs
        storeFingerprint = BackupRestoreStoreFingerprint(
            cans: canFingerprints,
            photos: existingPhotoAttachments.map(Self.fingerprint(for:)),
            voiceNotes: existingVoiceNoteAttachments.map(Self.fingerprint(for:)),
            tags: tagFingerprints,
            expeditionPacks: zip(existingExpeditionPacks, expeditionBackup.packs).map {
                Self.fingerprint(for: $0.0, backup: $0.1)
            },
            expeditionAssociations: zip(
                existingExpeditionAssociations,
                expeditionBackup.associations
            ).map {
                Self.fingerprint(for: $0.0, backup: $0.1)
            },
            drinkFamilies: existingDrinkFamilies.map(Self.fingerprint(for:)),
            packagingVariants: existingPackagingVariants.map(Self.fingerprint(for:)),
            packagingVariantLinks: existingPackagingVariantLinks.map(Self.fingerprint(for:))
        )
    }

    static func capture(
        existingCans: [Can],
        existingPhotoAttachments: [CanPhotoAttachment] = [],
        existingVoiceNoteAttachments: [CanVoiceNoteAttachment] = [],
        existingExpeditionPacks: [ExpeditionPack],
        existingExpeditionAssociations: [GlobalDrinkAssociation],
        existingTags: [Tag] = [],
        existingDrinkFamilies: [DrinkFamily] = [],
        existingPackagingVariants: [PackagingVariant] = [],
        existingPackagingVariantLinks: [PackagingVariantLink] = [],
        batchSize: Int = 32
    ) async throws -> BackupRestoreAnalysisSession {
        // Yield between small MainActor batches. SwiftData remains isolated correctly, while a
        // large local collection cannot monopolise an animation frame just to make snapshots.
        let photosByOwner = Dictionary(grouping: existingPhotoAttachments, by: \.ownerCanSyncID)
        let voiceNotesByOwner = Dictionary(grouping: existingVoiceNoteAttachments, by: \.ownerCanSyncID)
        var canSnapshots: [BackupRestoreExistingCanSnapshot] = []
        var canPersistentIDs: [UUID: PersistentIdentifier] = [:]
        var canFingerprints: [BackupRestoreFingerprintCan] = []
        canSnapshots.reserveCapacity(existingCans.count)
        canFingerprints.reserveCapacity(existingCans.count)
        for (index, can) in existingCans.enumerated() {
            if index.isMultiple(of: max(batchSize, 1)) {
                try Task.checkCancellation()
                await Task.yield()
            }
            let token = UUID()
            canSnapshots.append(BackupRestoreExistingCanSnapshot(
                token: token,
                value: CollectionExporter.canSnapshot(
                    for: can,
                    photos: photosByOwner[can.syncID] ?? [],
                    voiceNote: voiceNotesByOwner[can.syncID]?.max(by: voiceNoteModelPrecedes)
                )
            ))
            canPersistentIDs[token] = can.persistentModelID
            canFingerprints.append(fingerprint(for: can))
        }

        var tagFingerprints: [BackupRestoreFingerprintTag] = []
        tagFingerprints.reserveCapacity(existingTags.count)
        for (index, tag) in existingTags.enumerated() {
            if index.isMultiple(of: max(batchSize, 1)) {
                try Task.checkCancellation()
                await Task.yield()
            }
            tagFingerprints.append(fingerprint(for: tag))
        }

        let expeditionBackup = try await ExpeditionStore.makeBackupResponsively(
            packs: existingExpeditionPacks,
            associations: existingExpeditionAssociations,
            batchSize: batchSize
        )
        var packSnapshots: [BackupRestoreExistingExpeditionPackSnapshot] = []
        var packPersistentIDs: [UUID: PersistentIdentifier] = [:]
        packSnapshots.reserveCapacity(existingExpeditionPacks.count)
        for (pack, backup) in zip(existingExpeditionPacks, expeditionBackup.packs) {
            let token = UUID()
            packSnapshots.append(BackupRestoreExistingExpeditionPackSnapshot(
                token: token,
                value: backup
            ))
            packPersistentIDs[token] = pack.persistentModelID
        }

        return BackupRestoreAnalysisSession(
            input: BackupRestoreAnalysisInput(
                cans: canSnapshots,
                tags: tagFingerprints.map(\.value),
                expeditionPacks: packSnapshots,
                expeditionAssociations: sortedAssociationSnapshots(
                    expeditionBackup.associations
                ),
                packagingVariants: CollectionExporter.packagingBackup(
                    families: existingDrinkFamilies,
                    variants: existingPackagingVariants,
                    links: existingPackagingVariantLinks,
                    scopedCans: existingCans,
                    selection: .completeApp
                )
            ),
            canPersistentIDsByToken: canPersistentIDs,
            expeditionPackPersistentIDsByToken: packPersistentIDs,
            storeFingerprint: BackupRestoreStoreFingerprint(
                cans: canFingerprints,
                photos: existingPhotoAttachments.map(fingerprint(for:)),
                voiceNotes: existingVoiceNoteAttachments.map(fingerprint(for:)),
                tags: tagFingerprints,
                expeditionPacks: zip(
                    existingExpeditionPacks,
                    expeditionBackup.packs
                ).map {
                    fingerprint(for: $0.0, backup: $0.1)
                },
                expeditionAssociations: zip(
                    existingExpeditionAssociations,
                    expeditionBackup.associations
                ).map {
                    fingerprint(for: $0.0, backup: $0.1)
                },
                drinkFamilies: existingDrinkFamilies.map(fingerprint(for:)),
                packagingVariants: existingPackagingVariants.map(fingerprint(for:)),
                packagingVariantLinks: existingPackagingVariantLinks.map(fingerprint(for:))
            )
        )
    }

    private init(
        input: BackupRestoreAnalysisInput,
        canPersistentIDsByToken: [UUID: PersistentIdentifier],
        expeditionPackPersistentIDsByToken: [UUID: PersistentIdentifier],
        storeFingerprint: BackupRestoreStoreFingerprint
    ) {
        self.input = input
        self.canPersistentIDsByToken = canPersistentIDsByToken
        self.expeditionPackPersistentIDsByToken = expeditionPackPersistentIDsByToken
        self.storeFingerprint = storeFingerprint
    }

    func materialize(
        _ prepared: PreparedBackupRestoreAnalysis,
        currentCans: [Can],
        currentPhotoAttachments: [CanPhotoAttachment] = [],
        currentVoiceNoteAttachments: [CanVoiceNoteAttachment] = [],
        currentExpeditionPacks: [ExpeditionPack],
        currentExpeditionAssociations: [GlobalDrinkAssociation],
        currentTags: [Tag] = [],
        currentDrinkFamilies: [DrinkFamily] = [],
        currentPackagingVariants: [PackagingVariant] = [],
        currentPackagingVariantLinks: [PackagingVariantLink] = []
    ) throws -> BackupRestoreAnalysis {
        try validate(
            currentCans: currentCans,
            currentPhotoAttachments: currentPhotoAttachments,
            currentVoiceNoteAttachments: currentVoiceNoteAttachments,
            currentExpeditionPacks: currentExpeditionPacks,
            currentExpeditionAssociations: currentExpeditionAssociations,
            currentTags: currentTags,
            currentDrinkFamilies: currentDrinkFamilies,
            currentPackagingVariants: currentPackagingVariants,
            currentPackagingVariantLinks: currentPackagingVariantLinks
        )
        return try materializeValidated(
            prepared,
            currentCans: currentCans,
            currentExpeditionPacks: currentExpeditionPacks
        )
    }

    func materializeResponsively(
        _ prepared: PreparedBackupRestoreAnalysis,
        currentCans: [Can],
        currentPhotoAttachments: [CanPhotoAttachment] = [],
        currentVoiceNoteAttachments: [CanVoiceNoteAttachment] = [],
        currentExpeditionPacks: [ExpeditionPack],
        currentExpeditionAssociations: [GlobalDrinkAssociation],
        currentTags: [Tag] = [],
        currentDrinkFamilies: [DrinkFamily] = [],
        currentPackagingVariants: [PackagingVariant] = [],
        currentPackagingVariantLinks: [PackagingVariantLink] = []
    ) async throws -> BackupRestoreAnalysis {
        try await validateResponsively(
            currentCans: currentCans,
            currentPhotoAttachments: currentPhotoAttachments,
            currentVoiceNoteAttachments: currentVoiceNoteAttachments,
            currentExpeditionPacks: currentExpeditionPacks,
            currentExpeditionAssociations: currentExpeditionAssociations,
            currentTags: currentTags,
            currentDrinkFamilies: currentDrinkFamilies,
            currentPackagingVariants: currentPackagingVariants,
            currentPackagingVariantLinks: currentPackagingVariantLinks
        )
        return try materializeValidated(
            prepared,
            currentCans: currentCans,
            currentExpeditionPacks: currentExpeditionPacks
        )
    }

    func validate(
        currentCans: [Can],
        currentPhotoAttachments: [CanPhotoAttachment] = [],
        currentVoiceNoteAttachments: [CanVoiceNoteAttachment] = [],
        currentExpeditionPacks: [ExpeditionPack],
        currentExpeditionAssociations: [GlobalDrinkAssociation],
        currentTags: [Tag] = [],
        currentDrinkFamilies: [DrinkFamily] = [],
        currentPackagingVariants: [PackagingVariant] = [],
        currentPackagingVariantLinks: [PackagingVariantLink] = []
    ) throws {
        let expeditionBackup = ExpeditionStore.makeBackup(
            packs: currentExpeditionPacks,
            associations: currentExpeditionAssociations
        )
        try validateFingerprint(
            currentCans: currentCans,
            currentPhotoAttachments: currentPhotoAttachments,
            currentVoiceNoteAttachments: currentVoiceNoteAttachments,
            currentTags: currentTags,
            currentExpeditionPacks: currentExpeditionPacks,
            currentExpeditionAssociations: currentExpeditionAssociations,
            expeditionBackup: expeditionBackup,
            currentDrinkFamilies: currentDrinkFamilies,
            currentPackagingVariants: currentPackagingVariants,
            currentPackagingVariantLinks: currentPackagingVariantLinks
        )
    }

    func validateResponsively(
        currentCans: [Can],
        currentPhotoAttachments: [CanPhotoAttachment] = [],
        currentVoiceNoteAttachments: [CanVoiceNoteAttachment] = [],
        currentExpeditionPacks: [ExpeditionPack],
        currentExpeditionAssociations: [GlobalDrinkAssociation],
        currentTags: [Tag] = [],
        currentDrinkFamilies: [DrinkFamily] = [],
        currentPackagingVariants: [PackagingVariant] = [],
        currentPackagingVariantLinks: [PackagingVariantLink] = [],
        batchSize: Int = 32
    ) async throws {
        let currentCansByID = Dictionary(uniqueKeysWithValues: currentCans.map {
            ($0.persistentModelID, $0)
        })
        let currentPhotosByID = Dictionary(uniqueKeysWithValues: currentPhotoAttachments.map {
            ($0.persistentModelID, $0)
        })
        let currentVoiceNotesByID = Dictionary(uniqueKeysWithValues: currentVoiceNoteAttachments.map {
            ($0.persistentModelID, $0)
        })
        let currentTagsByID = Dictionary(uniqueKeysWithValues: currentTags.map {
            ($0.persistentModelID, $0)
        })
        let currentPacksByID = Dictionary(uniqueKeysWithValues: currentExpeditionPacks.map {
            ($0.persistentModelID, $0)
        })
        let currentAssociationsByID = Dictionary(uniqueKeysWithValues:
            currentExpeditionAssociations.map { ($0.persistentModelID, $0) }
        )
        let currentFamiliesByID = Dictionary(uniqueKeysWithValues:
            currentDrinkFamilies.map { ($0.persistentModelID, $0) }
        )
        let currentVariantsByID = Dictionary(uniqueKeysWithValues:
            currentPackagingVariants.map { ($0.persistentModelID, $0) }
        )
        let currentVariantLinksByID = Dictionary(uniqueKeysWithValues:
            currentPackagingVariantLinks.map { ($0.persistentModelID, $0) }
        )
        guard currentCans.count == storeFingerprint.cans.count,
              currentPhotoAttachments.count == storeFingerprint.photos.count,
              currentVoiceNoteAttachments.count == storeFingerprint.voiceNotes.count,
              currentTags.count == storeFingerprint.tags.count,
              currentExpeditionPacks.count == storeFingerprint.expeditionPacks.count,
              currentExpeditionAssociations.count
                == storeFingerprint.expeditionAssociations.count,
              currentDrinkFamilies.count == storeFingerprint.drinkFamilies.count,
              currentPackagingVariants.count == storeFingerprint.packagingVariants.count,
              currentPackagingVariantLinks.count
                == storeFingerprint.packagingVariantLinks.count else {
            throw BackupRestorer.BackupRestoreError.dataChangedDuringAnalysis
        }

        let boundedBatchSize = max(batchSize, 1)
        for (index, expected) in storeFingerprint.cans.enumerated() {
            guard let current = currentCansByID[expected.persistentID],
                  Self.fingerprint(for: current) == expected else {
                throw BackupRestorer.BackupRestoreError.dataChangedDuringAnalysis
            }
            if (index + 1).isMultiple(of: boundedBatchSize) {
                try Task.checkCancellation()
                await Task.yield()
            }
        }
        for expected in storeFingerprint.photos {
            guard let current = currentPhotosByID[expected.persistentID],
                  Self.fingerprint(for: current) == expected else {
                throw BackupRestorer.BackupRestoreError.dataChangedDuringAnalysis
            }
        }
        for expected in storeFingerprint.voiceNotes {
            guard let current = currentVoiceNotesByID[expected.persistentID],
                  Self.fingerprint(for: current) == expected else {
                throw BackupRestorer.BackupRestoreError.dataChangedDuringAnalysis
            }
        }
        for (index, expected) in storeFingerprint.tags.enumerated() {
            guard let current = currentTagsByID[expected.persistentID],
                  Self.fingerprint(for: current).value == expected.value else {
                throw BackupRestorer.BackupRestoreError.dataChangedDuringAnalysis
            }
            if (index + 1).isMultiple(of: boundedBatchSize) {
                try Task.checkCancellation()
                await Task.yield()
            }
        }
        let expeditionBackup = try await ExpeditionStore.makeBackupResponsively(
            packs: currentExpeditionPacks,
            associations: currentExpeditionAssociations,
            batchSize: boundedBatchSize
        )
        let packBackupsByID = Dictionary(uniqueKeysWithValues:
            zip(currentExpeditionPacks, expeditionBackup.packs).map {
                ($0.0.persistentModelID, $0.1)
            }
        )
        for expected in storeFingerprint.expeditionPacks {
            guard let current = currentPacksByID[expected.persistentID],
                  let backup = packBackupsByID[expected.persistentID],
                  Self.fingerprint(for: current, backup: backup) == expected else {
                throw BackupRestorer.BackupRestoreError.dataChangedDuringAnalysis
            }
        }
        let associationBackupsByID = Dictionary(uniqueKeysWithValues:
            zip(currentExpeditionAssociations, expeditionBackup.associations).map {
                ($0.0.persistentModelID, $0.1)
            }
        )
        for expected in storeFingerprint.expeditionAssociations {
            guard let current = currentAssociationsByID[expected.persistentID],
                  let backup = associationBackupsByID[expected.persistentID],
                  Self.fingerprint(for: current, backup: backup) == expected else {
                throw BackupRestorer.BackupRestoreError.dataChangedDuringAnalysis
            }
        }
        for expected in storeFingerprint.drinkFamilies {
            guard let current = currentFamiliesByID[expected.persistentID],
                  Self.fingerprint(for: current) == expected else {
                throw BackupRestorer.BackupRestoreError.dataChangedDuringAnalysis
            }
        }
        for expected in storeFingerprint.packagingVariants {
            guard let current = currentVariantsByID[expected.persistentID],
                  Self.fingerprint(for: current) == expected else {
                throw BackupRestorer.BackupRestoreError.dataChangedDuringAnalysis
            }
        }
        for expected in storeFingerprint.packagingVariantLinks {
            guard let current = currentVariantLinksByID[expected.persistentID],
                  Self.fingerprint(for: current) == expected else {
                throw BackupRestorer.BackupRestoreError.dataChangedDuringAnalysis
            }
        }
        try Task.checkCancellation()
    }

    private func validateFingerprint(
        currentCans: [Can],
        currentPhotoAttachments: [CanPhotoAttachment],
        currentVoiceNoteAttachments: [CanVoiceNoteAttachment],
        currentTags: [Tag],
        currentExpeditionPacks: [ExpeditionPack],
        currentExpeditionAssociations: [GlobalDrinkAssociation],
        expeditionBackup: ExpeditionBackupPayload,
        currentDrinkFamilies: [DrinkFamily],
        currentPackagingVariants: [PackagingVariant],
        currentPackagingVariantLinks: [PackagingVariantLink]
    ) throws {
        let currentCansByID = Dictionary(uniqueKeysWithValues:
            currentCans.map { ($0.persistentModelID, $0) }
        )
        let currentPhotosByID = Dictionary(uniqueKeysWithValues:
            currentPhotoAttachments.map { ($0.persistentModelID, $0) }
        )
        let currentVoiceNotesByID = Dictionary(uniqueKeysWithValues:
            currentVoiceNoteAttachments.map { ($0.persistentModelID, $0) }
        )
        let currentTagsByID = Dictionary(uniqueKeysWithValues:
            currentTags.map { ($0.persistentModelID, $0) }
        )
        let currentPacksByID = Dictionary(uniqueKeysWithValues:
            currentExpeditionPacks.map { ($0.persistentModelID, $0) }
        )
        let currentAssociationsByID = Dictionary(uniqueKeysWithValues:
            currentExpeditionAssociations.map { ($0.persistentModelID, $0) }
        )
        let currentFamiliesByID = Dictionary(uniqueKeysWithValues:
            currentDrinkFamilies.map { ($0.persistentModelID, $0) }
        )
        let currentVariantsByID = Dictionary(uniqueKeysWithValues:
            currentPackagingVariants.map { ($0.persistentModelID, $0) }
        )
        let currentVariantLinksByID = Dictionary(uniqueKeysWithValues:
            currentPackagingVariantLinks.map { ($0.persistentModelID, $0) }
        )
        guard currentCans.count == storeFingerprint.cans.count,
              currentPhotoAttachments.count == storeFingerprint.photos.count,
              currentVoiceNoteAttachments.count == storeFingerprint.voiceNotes.count,
              currentTags.count == storeFingerprint.tags.count,
              currentExpeditionPacks.count == storeFingerprint.expeditionPacks.count,
              currentExpeditionAssociations.count
                == storeFingerprint.expeditionAssociations.count,
              currentDrinkFamilies.count == storeFingerprint.drinkFamilies.count,
              currentPackagingVariants.count == storeFingerprint.packagingVariants.count,
              currentPackagingVariantLinks.count
                == storeFingerprint.packagingVariantLinks.count else {
            throw BackupRestorer.BackupRestoreError.dataChangedDuringAnalysis
        }
        for expected in storeFingerprint.cans {
            guard let current = currentCansByID[expected.persistentID],
                  Self.fingerprint(for: current) == expected else {
                throw BackupRestorer.BackupRestoreError.dataChangedDuringAnalysis
            }
        }
        for expected in storeFingerprint.photos {
            guard let current = currentPhotosByID[expected.persistentID],
                  Self.fingerprint(for: current) == expected else {
                throw BackupRestorer.BackupRestoreError.dataChangedDuringAnalysis
            }
        }
        for expected in storeFingerprint.voiceNotes {
            guard let current = currentVoiceNotesByID[expected.persistentID],
                  Self.fingerprint(for: current) == expected else {
                throw BackupRestorer.BackupRestoreError.dataChangedDuringAnalysis
            }
        }
        for expected in storeFingerprint.tags {
            guard let current = currentTagsByID[expected.persistentID],
                  Self.fingerprint(for: current).value == expected.value else {
                throw BackupRestorer.BackupRestoreError.dataChangedDuringAnalysis
            }
        }
        let packBackupsByID = Dictionary(uniqueKeysWithValues:
            zip(currentExpeditionPacks, expeditionBackup.packs).map {
                ($0.0.persistentModelID, $0.1)
            }
        )
        for expected in storeFingerprint.expeditionPacks {
            guard let current = currentPacksByID[expected.persistentID],
                  let backup = packBackupsByID[expected.persistentID],
                  Self.fingerprint(for: current, backup: backup) == expected else {
                throw BackupRestorer.BackupRestoreError.dataChangedDuringAnalysis
            }
        }
        let associationBackupsByID = Dictionary(uniqueKeysWithValues:
            zip(currentExpeditionAssociations, expeditionBackup.associations).map {
                ($0.0.persistentModelID, $0.1)
            }
        )
        for expected in storeFingerprint.expeditionAssociations {
            guard let current = currentAssociationsByID[expected.persistentID],
                  let backup = associationBackupsByID[expected.persistentID],
                  Self.fingerprint(for: current, backup: backup) == expected else {
                throw BackupRestorer.BackupRestoreError.dataChangedDuringAnalysis
            }
        }
        for expected in storeFingerprint.drinkFamilies {
            guard let current = currentFamiliesByID[expected.persistentID],
                  Self.fingerprint(for: current) == expected else {
                throw BackupRestorer.BackupRestoreError.dataChangedDuringAnalysis
            }
        }
        for expected in storeFingerprint.packagingVariants {
            guard let current = currentVariantsByID[expected.persistentID],
                  Self.fingerprint(for: current) == expected else {
                throw BackupRestorer.BackupRestoreError.dataChangedDuringAnalysis
            }
        }
        for expected in storeFingerprint.packagingVariantLinks {
            guard let current = currentVariantLinksByID[expected.persistentID],
                  Self.fingerprint(for: current) == expected else {
                throw BackupRestorer.BackupRestoreError.dataChangedDuringAnalysis
            }
        }
    }

    private func materializeValidated(
        _ prepared: PreparedBackupRestoreAnalysis,
        currentCans: [Can],
        currentExpeditionPacks: [ExpeditionPack]
    ) throws -> BackupRestoreAnalysis {
        let currentCansByID = Dictionary(uniqueKeysWithValues: currentCans.map {
            ($0.persistentModelID, $0)
        })
        let currentPacksByID = Dictionary(uniqueKeysWithValues: currentExpeditionPacks.map {
            ($0.persistentModelID, $0)
        })

        let duplicates = try prepared.duplicates.map { conflict in
            guard let persistentID = canPersistentIDsByToken[conflict.existingToken],
                  let existing = currentCansByID[persistentID] else {
                throw BackupRestorer.BackupRestoreError.dataChangedDuringAnalysis
            }
            return BackupRestoreConflictItem(
                id: conflict.id,
                existing: existing,
                incoming: conflict.incoming,
                photoData: conflict.photoData
            )
        }
        let expeditionConflicts = try prepared.expeditionPackConflicts.map { conflict in
            guard let persistentID = expeditionPackPersistentIDsByToken[conflict.existingToken],
                  let existing = currentPacksByID[persistentID] else {
                throw BackupRestorer.BackupRestoreError.dataChangedDuringAnalysis
            }
            return ExpeditionPackRestoreConflict(
                id: conflict.id,
                existing: existing,
                incoming: conflict.incoming
            )
        }
        return BackupRestoreAnalysis(
            export: prepared.export,
            scope: prepared.scope,
            newCans: prepared.newCans.map { ($0.incoming, $0.photoData) },
            duplicates: duplicates,
            exactDuplicateCount: prepared.exactDuplicateCount,
            tagConflicts: prepared.tagConflicts,
            expeditionPackConflicts: expeditionConflicts,
            exactExpeditionPackIDs: prepared.exactExpeditionPackIDs,
            packagingConflicts: prepared.packagingConflicts,
            validationSession: self,
            sourceFingerprint: storeFingerprint,
            photoGalleriesByCanID: prepared.photoGalleriesByCanID,
            voiceNotesByCanID: prepared.voiceNotesByCanID
        )
    }

    nonisolated fileprivate static func fingerprint(
        for can: Can
    ) -> BackupRestoreFingerprintCan {
        BackupRestoreFingerprintCan(
            persistentID: can.persistentModelID,
            value: CollectionExporter.storeFingerprintCanSnapshot(for: can),
            flavourTagPersistentIDs: Set(
                (can.flavourTagRecords ?? []).map(\.persistentModelID)
            ),
            editionTagPersistentIDs: Set(
                (can.editionTagRecords ?? []).map(\.persistentModelID)
            ),
            specialTagPersistentIDs: Set(
                (can.specialTagRecords ?? []).map(\.persistentModelID)
            )
        )
    }

    nonisolated fileprivate static func fingerprint(
        for tag: Tag
    ) -> BackupRestoreFingerprintTag {
        BackupRestoreFingerprintTag(
            persistentID: tag.persistentModelID,
            value: CollectionExporter.storeFingerprintTagSnapshot(for: tag)
        )
    }

    nonisolated fileprivate static func fingerprint(
        for photo: CanPhotoAttachment
    ) -> BackupRestoreFingerprintPhoto {
        BackupRestoreFingerprintPhoto(
            persistentID: photo.persistentModelID,
            ownerCanSyncID: photo.ownerCanSyncID,
            value: PreparedCanPhotoAttachment(
                syncID: photo.syncID,
                revision: photo.revision,
                order: photo.order,
                isPrimary: photo.isPrimary,
                createdAt: photo.createdAt,
                updatedAt: photo.updatedAt,
                mutationRevision: photo.mutationRevision,
                data: Data(photo.photoData)
            )
        )
    }

    nonisolated fileprivate static func fingerprint(
        for note: CanVoiceNoteAttachment
    ) -> BackupRestoreFingerprintVoiceNote {
        BackupRestoreFingerprintVoiceNote(
            persistentID: note.persistentModelID,
            ownerCanSyncID: note.ownerCanSyncID,
            value: CanVoiceNoteValue(
                revision: note.revision,
                mutationRevision: note.mutationRevision,
                data: note.audioData.map { Data($0) },
                durationMilliseconds: note.durationMilliseconds,
                isRemoved: note.isRemoved
            )
        )
    }

    nonisolated private static func voiceNoteModelPrecedes(
        _ lhs: CanVoiceNoteAttachment,
        _ rhs: CanVoiceNoteAttachment
    ) -> Bool {
        if lhs.mutationRevision != rhs.mutationRevision {
            return lhs.mutationRevision < rhs.mutationRevision
        }
        if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt < rhs.updatedAt }
        return lhs.revision.uuidString < rhs.revision.uuidString
    }

    nonisolated fileprivate static func fingerprint(
        for pack: ExpeditionPack,
        backup: ExpeditionPackBackup
    ) -> BackupRestoreFingerprintPack {
        BackupRestoreFingerprintPack(
            persistentID: pack.persistentModelID,
            value: backup,
            isActive: pack.isActive
        )
    }

    nonisolated fileprivate static func fingerprint(
        for association: GlobalDrinkAssociation,
        backup: ExpeditionAssociationBackup
    ) -> BackupRestoreFingerprintAssociation {
        BackupRestoreFingerprintAssociation(
            persistentID: association.persistentModelID,
            value: backup,
            targetCanPersistentID: association.targetCanRecord?.persistentModelID
        )
    }

    nonisolated fileprivate static func fingerprint(
        for family: DrinkFamily
    ) -> BackupRestoreFingerprintFamily {
        BackupRestoreFingerprintFamily(
            persistentID: family.persistentModelID,
            value: CollectionExporter.familyBackup(for: family)
        )
    }

    nonisolated fileprivate static func fingerprint(
        for variant: PackagingVariant
    ) -> BackupRestoreFingerprintVariant {
        BackupRestoreFingerprintVariant(
            persistentID: variant.persistentModelID,
            value: CollectionExporter.variantBackup(for: variant)
        )
    }

    nonisolated fileprivate static func fingerprint(
        for link: PackagingVariantLink
    ) -> BackupRestoreFingerprintVariantLink {
        BackupRestoreFingerprintVariantLink(
            persistentID: link.persistentModelID,
            value: CollectionExporter.variantLinkBackup(for: link)
        )
    }

    private static func sortedAssociationSnapshots(
        _ associations: [ExpeditionAssociationBackup]
    ) -> [ExpeditionAssociationBackup] {
        // Sort by immutable sync identity so CloudKit/query ordering cannot invalidate an otherwise
        // unchanged analysis session.
        associations.sorted {
            ($0.syncID?.uuidString ?? $0.globalDrinkKey)
                < ($1.syncID?.uuidString ?? $1.globalDrinkKey)
        }
    }
}

nonisolated enum BackupRestorer {
    enum BackupRestoreError: LocalizedError {
        case unreadableFile
        case unsupportedBackup(String)
        case invalidFormat(String)
        case missingCollectionJSON
        case dataChangedDuringAnalysis

        var errorDescription: String? {
            switch self {
            case .unreadableFile: "Couldn't read the selected file."
            case .unsupportedBackup(let detail): "Unsupported backup: \(detail)"
            case .invalidFormat(let detail): "Invalid file format: \(detail)"
            case .missingCollectionJSON: "The zip archive doesn't contain collection.json."
            case .dataChangedDuringAnalysis:
                "Your collection changed while Sipped was checking the backup. Select it again to refresh the preview."
            }
        }
    }

    private static func analyseTagConflicts(
        incoming: [TagNutritionExport], existing: [TagNutritionExport], scope: BackupExportScope
    ) throws -> [BackupRestoreTagConflict] {
        let existingByID = Dictionary(grouping: existing, by: \.syncID)
        let existingByKey = Dictionary(grouping: existing, by: \.restoreKey)
        var seen: [String: TagNutritionExport] = [:]
        var conflicts: [BackupRestoreTagConflict] = []

        for archived in incoming {
            if scope.kind == .selectedBrand {
                let expectedOwner = archived.kind == TagKind.special.rawValue ? nil : scope.selectedBrandIDRaw
                guard archived.brandIDRaw == expectedOwner else {
                    throw BackupRestoreError.invalidFormat("A selected-brand backup contains an invalid tag scope.")
                }
            }
            if let previous = seen[archived.restoreID] {
                guard previous.hasSameDefinition(as: archived) else {
                    throw BackupRestoreError.invalidFormat("The backup has conflicting definitions for one tag.")
                }
                continue
            }
            seen[archived.restoreID] = archived
            let candidates = archived.syncID == nil
                ? existingByKey[archived.restoreKey] ?? [] : existingByID[archived.syncID] ?? []
            // A tag can keep its ID when moved to another brand. Validate the matched row's
            // current owner too, before presenting the preview or mutating either brand.
            guard scope.kind != .selectedBrand || candidates.allSatisfy({ $0.brandIDRaw == archived.brandIDRaw }) else {
                throw BackupRestoreError.invalidFormat(
                    "A tag named \(archived.name) now belongs to another brand. This backup cannot change that tag."
                )
            }
            guard candidates.count <= 1 else {
                throw BackupRestoreError.invalidFormat("A saved tag has an ambiguous identity. Resolve duplicate tags before restoring.")
            }
            if let local = candidates.first, !local.hasSameDefinition(as: archived) {
                conflicts.append(BackupRestoreTagConflict(existing: local, incoming: archived))
            }
        }
        return conflicts
    }

    nonisolated private final class TagRestoreState {
        private let context: ModelContext
        private var tagCache: [String: Tag] = [:]
        private var tagsBySyncID: [UUID: Tag] = [:]

        init(context: ModelContext, existingTags: [Tag]) {
            self.context = context
            for tag in existingTags {
                let key = SippedV4IdentityCanonicalizer.tagKey(
                    kindRaw: tag.kindRaw, brandIDRaw: tag.brandIDRaw, name: tag.name
                )
                tagCache[key] = tagCache[key] ?? tag
                // Preflight rejects ambiguous matched identities. Unrelated duplicates must not
                // make an otherwise valid selected-brand restore trap while indexing the store.
                tagsBySyncID[tag.syncID] = tagsBySyncID[tag.syncID] ?? tag
            }
        }

        func findOrCreate(name: String, kindRaw: String, brandIDRaw: String?) -> Tag {
            let key = SippedV4IdentityCanonicalizer.tagKey(
                kindRaw: kindRaw, brandIDRaw: brandIDRaw, name: name
            )
            if let existing = tagCache[key] { return existing }
            let tag = Tag(
                name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                kindRaw: kindRaw,
                brandIDRaw: brandIDRaw
            )
            context.insert(tag)
            tagCache[key] = tag
            return tag
        }

        func apply(_ exportedTag: TagNutritionExport, replacesExisting: Bool) {
            let key = exportedTag.restoreKey
            let existing = exportedTag.syncID == nil
                ? tagCache[key] : exportedTag.syncID.flatMap { tagsBySyncID[$0] }
            let tag: Tag
            if let existing {
                // A skipped rename of a tag in this scope still connects incoming drinks to the
                // retained local tag. A skipped owner or kind change cannot create that alias.
                if existing.brandIDRaw == exportedTag.brandIDRaw && existing.kindRaw == exportedTag.kind {
                    tagCache[key] = existing
                }
                guard replacesExisting,
                      !exportedTag.hasSameDefinition(as: CollectionExporter.storeFingerprintTagSnapshot(for: existing)) else {
                    return
                }
                tag = existing
                tagCache[key] = tag
            } else {
                tag = Tag(
                    syncID: exportedTag.syncID ?? UUID(),
                    createdAt: exportedTag.createdAt ?? .now,
                    updatedAt: exportedTag.updatedAt ?? .now,
                    revision: exportedTag.revision ?? 0,
                    name: exportedTag.name.trimmingCharacters(in: .whitespacesAndNewlines),
                    kindRaw: exportedTag.kind,
                    brandIDRaw: exportedTag.brandIDRaw
                )
                context.insert(tag)
                tagsBySyncID[tag.syncID] = tag
                tagCache[key] = tag
            }
            tag.name = exportedTag.name.trimmingCharacters(in: .whitespacesAndNewlines)
            tag.kindRaw = exportedTag.kind
            tag.brandIDRaw = exportedTag.brandIDRaw
            tag.caffeineMilligrams = exportedTag.caffeineMilligrams
            tag.taurineMilligrams = exportedTag.taurineMilligrams
            tag.sugarGrams = exportedTag.sugarGrams
            tag.completionTotal = exportedTag.completionTotal
            if let createdAt = exportedTag.createdAt { tag.createdAt = createdAt }
            if let updatedAt = exportedTag.updatedAt { tag.updatedAt = updatedAt }
            if let revision = exportedTag.revision { tag.revision = revision }
        }
    }

    @MainActor
    static func analyze(
        at url: URL,
        existingCans: [Can],
        existingPhotoAttachments: [CanPhotoAttachment] = [],
        existingVoiceNoteAttachments: [CanVoiceNoteAttachment] = [],
        existingExpeditionPacks: [ExpeditionPack] = [],
        existingExpeditionAssociations: [GlobalDrinkAssociation] = [],
        existingTags: [Tag] = [],
        existingDrinkFamilies: [DrinkFamily] = [],
        existingPackagingVariants: [PackagingVariant] = [],
        existingPackagingVariantLinks: [PackagingVariantLink] = []
    ) throws -> BackupRestoreAnalysis {
        let session = BackupRestoreAnalysisSession(
            existingCans: existingCans,
            existingPhotoAttachments: existingPhotoAttachments,
            existingVoiceNoteAttachments: existingVoiceNoteAttachments,
            existingExpeditionPacks: existingExpeditionPacks,
            existingExpeditionAssociations: existingExpeditionAssociations,
            existingTags: existingTags,
            existingDrinkFamilies: existingDrinkFamilies,
            existingPackagingVariants: existingPackagingVariants,
            existingPackagingVariantLinks: existingPackagingVariantLinks
        )
        let prepared = try prepareAnalysis(at: url, input: session.input)
        return try session.materialize(
            prepared,
            currentCans: existingCans,
            currentPhotoAttachments: existingPhotoAttachments,
            currentVoiceNoteAttachments: existingVoiceNoteAttachments,
            currentExpeditionPacks: existingExpeditionPacks,
            currentExpeditionAssociations: existingExpeditionAssociations,
            currentTags: existingTags,
            currentDrinkFamilies: existingDrinkFamilies,
            currentPackagingVariants: existingPackagingVariants,
            currentPackagingVariantLinks: existingPackagingVariantLinks
        )
    }

    // All expensive file I/O, ZIP verification, JSON decoding, validation and duplicate matching
    // operate exclusively on Sendable values, so callers can safely run this function in a
    // detached task without crossing a SwiftData model or ModelContext boundary.
    static func prepareAnalysis(
        at url: URL,
        input: BackupRestoreAnalysisInput,
        progress: @escaping @Sendable (BackupRestoreAnalysisProgress) -> Void = { _ in }
    ) throws -> PreparedBackupRestoreAnalysis {
        try Task.checkCancellation()
        let parsed = try parseBackupArchive(at: url)
        progress(BackupRestoreAnalysisProgress(
            phase: .readingArchive,
            completed: 1,
            total: 1
        ))
        var export = parsed.export
        guard let explicitScope = export.backupScope else {
            throw BackupRestoreError.unsupportedBackup(
                "Only explicitly scoped Sipped v13 through v19 ZIP backups can be restored."
            )
        }
        let scope: BackupExportScope
        do { scope = try explicitScope.validated() }
        catch { throw BackupRestoreError.invalidFormat(error.localizedDescription) }
        try SmartShelfBackup.validate(export.smartShelves, version: export.version, scope: scope)
        do { _ = try export.personalisation?.validated() }
        catch { throw BackupRestoreError.invalidFormat(error.localizedDescription) }
        if let history = export.achievementNotificationHistory {
            do { _ = try AchievementNotificationHistory.validatedBackupDocument(history) }
            catch { throw BackupRestoreError.invalidFormat(error.localizedDescription) }
        }
        if export.version >= 16 {
            guard let packagingVariants = export.packagingVariants else {
                throw BackupRestoreError.invalidFormat(
                    "A version 16 backup is missing its packaging-variant payload."
                )
            }
            do {
                try PackagingVariantBackupValidator.validate(
                    packagingVariants,
                    cans: export.cans
                )
            } catch {
                throw BackupRestoreError.invalidFormat(error.localizedDescription)
            }
        } else {
            // Old formats never assign variants, even if a hand-edited document adds a future key.
            export.packagingVariants = nil
        }
        // V13 keeps its legacy backup-ID merge path. V14 additionally requires the immutable V4
        // identity and mutation metadata needed for deterministic cross-device reconciliation.
        let validationTotal = max(export.cans.count + export.tagNutrition.count, 1)
        var validatedRecordCount = 0
        for canExport in export.cans {
            if validatedRecordCount.isMultiple(of: 32) {
                try Task.checkCancellation()
                progress(BackupRestoreAnalysisProgress(
                    phase: .validatingArchive,
                    completed: validatedRecordCount,
                    total: validationTotal
                ))
            }
            try validate(
                canExport,
                requiresStableID: true,
                backupVersion: export.version
            )
            validatedRecordCount += 1
        }
        for tag in export.tagNutrition {
            if validatedRecordCount.isMultiple(of: 32) {
                try Task.checkCancellation()
                progress(BackupRestoreAnalysisProgress(
                    phase: .validatingArchive,
                    completed: validatedRecordCount,
                    total: validationTotal
                ))
            }
            try validate(tag, backupVersion: export.version)
            validatedRecordCount += 1
        }
        progress(BackupRestoreAnalysisProgress(
            phase: .validatingArchive,
            completed: validationTotal,
            total: validationTotal
        ))
        // V13 and v14 stored one brand identity in both the owner field and structured key. Preserve
        // their narrow Monster inference, but never copy source provenance into a v15 owner UUID.
        if export.version <= 14 {
            applyCurrentBackupBrandIdentity(to: &export)
        }
        try validateExpeditionBrandIDs(
            export.expeditions,
            requiresExplicitBrandIDs: true,
            backupVersion: export.version,
            cans: export.cans
        )
        try validateExpeditionAssignmentsAgainstExistingStore(
            export.expeditions,
            existingPacks: input.expeditionPacks.map(\.value),
            existingAssociations: input.expeditionAssociations
        )

        var existingByID: [UUID: [BackupRestoreExistingCanSnapshot]] = [:]
        for can in input.cans {
            let identity = export.version >= 14 ? can.value.syncID : can.value.id
            existingByID[identity, default: []].append(can)
        }

        var validatedPhotoData: [Data?] = []
        var photoGalleriesByCanID: [UUID: [PreparedCanPhotoAttachment]] = [:]
        var voiceNotesByCanID: [UUID: CanVoiceNoteValue] = [:]
        var newCans: [PreparedBackupRestoreCan] = []
        var duplicates: [PreparedBackupRestoreConflict] = []
        var exactDuplicateCount = 0

        validatedPhotoData.reserveCapacity(export.cans.count)
        for (index, canExport) in export.cans.enumerated() {
            if index.isMultiple(of: 32) { try Task.checkCancellation() }
            let decodedGallery = try referencedPhotoGallery(for: canExport, entries: parsed.entries)
            let primaryData: Data?
            if let galleryPrimary = decodedGallery.first(where: \.isPrimary)?.data {
                primaryData = galleryPrimary
            } else {
                primaryData = try referencedPhotoData(for: canExport, entries: parsed.entries)
            }
            validatedPhotoData.append(primaryData)
            if let identity = canExport.syncID ?? canExport.id {
                // Older archives become a one-photo gallery without altering their primary bytes.
                let gallery = decodedGallery.isEmpty && primaryData != nil
                    ? [PreparedCanPhotoAttachment(
                        syncID: CanPhotoGalleryStore.legacyIdentity(canSyncID: identity),
                        revision: canExport.photoRevision ?? UUID(),
                        order: 0,
                        isPrimary: true,
                        createdAt: canExport.createdAt ?? canExport.dateAdded,
                        updatedAt: canExport.updatedAt ?? canExport.dateAdded,
                        mutationRevision: canExport.revision ?? 0,
                        data: primaryData!
                    )]
                    : decodedGallery
                photoGalleriesByCanID[identity] = gallery
                if export.version >= 18,
                   let voiceNote = try referencedVoiceNote(for: canExport, entries: parsed.entries) {
                    voiceNotesByCanID[identity] = voiceNote
                    // Canonical in-memory form removes archive paths so duplicate comparison is
                    // based on metadata and bytes, independent of where the ZIP stored the asset.
                    export.cans[index].voiceNote = CanVoiceNoteExport(
                        revision: voiceNote.revision,
                        mutationRevision: voiceNote.mutationRevision,
                        durationMilliseconds: voiceNote.durationMilliseconds,
                        isRemoved: voiceNote.isRemoved,
                        filename: nil,
                        base64: voiceNote.data?.base64EncodedString()
                    )
                } else if export.version < 18 {
                    export.cans[index].voiceNote = nil
                }
            }
        }

        // Existing stores can contain preserved duplicate IDs. Restore matches exact records
        // one-to-one, but it never permits the same incoming ID to cross brand boundaries.
        var incomingBrandByID: [UUID: String] = [:]
        for canExport in export.cans {
            let identity = export.version >= 14 ? canExport.syncID : canExport.id
            guard let id = identity, let brandIDRaw = canExport.brandIDRaw else {
                throw BackupRestoreError.invalidFormat(
                    "A version \(export.version) can is missing its stable identity."
                )
            }
            if let existingBrand = incomingBrandByID[id], existingBrand != brandIDRaw {
                throw BackupRestoreError.invalidFormat(
                    "A tracking record ID is used by more than one brand in the backup."
                )
            }
            incomingBrandByID[id] = brandIDRaw
        }
        let incomingIdentities = export.cans.compactMap {
            export.version >= 14 ? $0.syncID : $0.id
        }
        let incomingCountsByID = Dictionary(grouping: incomingIdentities, by: { $0 })
            .mapValues(\.count)
        var matchedExistingTokens: Set<UUID> = []

        for (index, photoData) in validatedPhotoData.enumerated() {
            if index.isMultiple(of: 32) {
                try Task.checkCancellation()
                progress(BackupRestoreAnalysisProgress(
                    phase: .matchingDrinks,
                    completed: index,
                    total: max(validatedPhotoData.count, 1)
                ))
            }
            let canExport = export.cans[index]
            let identity = export.version >= 14 ? canExport.syncID : canExport.id
            guard let id = identity else {
                throw BackupRestoreError.invalidFormat(
                    "A version \(export.version) can is missing its stable ID."
                )
            }
            let existing: BackupRestoreExistingCanSnapshot?
            if let candidates = existingByID[id], !candidates.isEmpty {
                guard candidates.allSatisfy({ $0.value.brandIDRaw == canExport.brandIDRaw }) else {
                    throw BackupRestoreError.invalidFormat(
                        "A tracking record ID conflicts with an existing record in another brand."
                    )
                }

                let unmatched = candidates.filter {
                    !matchedExistingTokens.contains($0.token)
                }
                if let exact = unmatched.first(where: {
                    isExactDuplicate(
                        existing: $0.value,
                        incoming: canExport,
                        photoData: photoData,
                        photoGallery: photoGalleriesByCanID[id] ?? []
                    )
                }) {
                    // Match malformed duplicate IDs one-to-one by complete record and image
                    // content. This recognises a freshly exported archive without guessing which
                    // changed duplicate should replace which local object.
                    matchedExistingTokens.insert(exact.token)
                    exactDuplicateCount += 1
                    continue
                }

                if unmatched.isEmpty {
                    // The archive contains another record sharing a preserved duplicate ID.
                    // Merge-only restore keeps it rather than collapsing two user records.
                    existing = nil
                } else if candidates.count == 1, incomingCountsByID[id] == 1 {
                    existing = unmatched[0]
                    matchedExistingTokens.insert(unmatched[0].token)
                } else {
                    throw BackupRestoreError.invalidFormat(
                        "Changed records share one tracking ID and require recovery before restore."
                    )
                }
            } else {
                existing = nil
            }
            if let existing {
                if isExactDuplicate(
                    existing: existing.value,
                    incoming: canExport,
                    photoData: photoData,
                    photoGallery: photoGalleriesByCanID[id] ?? []
                ) {
                    exactDuplicateCount += 1
                } else {
                    duplicates.append(PreparedBackupRestoreConflict(
                        id: id,
                        existingToken: existing.token,
                        incoming: canExport,
                        photoData: photoData
                    ))
                }
            } else {
                newCans.append(PreparedBackupRestoreCan(
                    incoming: canExport,
                    photoData: photoData
                ))
            }
        }
        progress(BackupRestoreAnalysisProgress(
            phase: .matchingDrinks,
            completed: max(validatedPhotoData.count, 1),
            total: max(validatedPhotoData.count, 1)
        ))

        try Task.checkCancellation()
        try validateScopeConsistency(export: export, scope: scope)
        let tagConflicts = try analyseTagConflicts(
            incoming: export.tagNutrition, existing: input.tags, scope: scope
        )
        progress(BackupRestoreAnalysisProgress(
            phase: .matchingExpeditions,
            completed: 0,
            total: max(export.expeditions?.packs.count ?? 0, 1)
        ))
        let expeditionAnalysis = try analyseExpeditionPacks(
            export.expeditions?.packs ?? [],
            existingPacks: input.expeditionPacks
        )
        let packagingConflicts = try analysePackagingConflicts(
            incoming: export.packagingVariants,
            backupVersion: export.version,
            incomingCans: export.cans,
            existing: input.packagingVariants,
            existingCans: input.cans.map(\.value)
        )
        progress(BackupRestoreAnalysisProgress(
            phase: .matchingExpeditions,
            completed: max(export.expeditions?.packs.count ?? 0, 1),
            total: max(export.expeditions?.packs.count ?? 0, 1)
        ))
        return PreparedBackupRestoreAnalysis(
            export: export,
            scope: scope,
            newCans: newCans,
            duplicates: duplicates,
            exactDuplicateCount: exactDuplicateCount,
            tagConflicts: tagConflicts,
            expeditionPackConflicts: expeditionAnalysis.conflicts,
            exactExpeditionPackIDs: expeditionAnalysis.exactIDs,
            packagingConflicts: packagingConflicts,
            photoGalleriesByCanID: photoGalleriesByCanID,
            voiceNotesByCanID: voiceNotesByCanID
        )
    }

    nonisolated private static func analysePackagingConflicts(
        incoming: PackagingVariantBackupPayload?,
        backupVersion: Int,
        incomingCans: [CanExport],
        existing: PackagingVariantBackupPayload,
        existingCans: [CollectionExporter.CanSnapshot]
    ) throws -> [PackagingRestoreConflict] {
        // V13 has no immutable Can sync identity, so it cannot safely claim an existing variant
        // assignment. Newly inserted legacy records remain unassigned and replace-mode handling
        // clears the selected scope explicitly during commit.
        guard backupVersion >= 14 else { return [] }
        let incoming = incoming ?? .empty
        let existingFamilies = canonicalFamilies(existing.families)
        let existingVariants = canonicalVariants(existing.variants)
        let existingLinks = canonicalLinks(existing.links)
        var conflicts: [PackagingRestoreConflict] = []

        let existingFamilyBySyncID = Dictionary(
            grouping: existing.families,
            by: \.syncID
        ).compactMapValues(canonicalFamily)
        for family in incoming.families {
            if let sameSyncID = existingFamilyBySyncID[family.syncID],
               sameSyncID.familyIDRaw != family.familyIDRaw {
                throw BackupRestoreError.invalidFormat(
                    "A drink-family sync ID identifies different stable families."
                )
            }
            guard let local = existingFamilies[family.familyIDRaw] else { continue }
            guard local.brandIDRaw == family.brandIDRaw,
                  local.catalogueDrinkIDRaw == family.catalogueDrinkIDRaw else {
                throw BackupRestoreError.invalidFormat(
                    "A drink family conflicts with existing brand or catalogue ownership."
                )
            }
            if !sameFamilyDefinition(local, family) {
                conflicts.append(PackagingRestoreConflict(
                    id: packagingFamilyConflictID(family.familyIDRaw),
                    kind: .family,
                    title: family.displayName,
                    existingDetail: familyDetail(local),
                    incomingDetail: familyDetail(family)
                ))
            }
        }

        for variant in incoming.variants {
            guard let local = existingVariants[variant.syncID] else { continue }
            guard local.familyIDRaw == variant.familyIDRaw,
                  local.brandIDRaw == variant.brandIDRaw else {
                throw BackupRestoreError.invalidFormat(
                    "A packaging variant conflicts with existing family or brand ownership."
                )
            }
            if !sameVariantDefinition(local, variant) {
                conflicts.append(PackagingRestoreConflict(
                    id: packagingVariantConflictID(variant.syncID),
                    kind: .variant,
                    title: variant.displayLabel,
                    existingDetail: variantDetail(local),
                    incomingDetail: variantDetail(variant)
                ))
            }
        }

        let incomingCanIDs = Set(incomingCans.compactMap(\.syncID))
        let existingCanIDs = Set(existingCans.map(\.syncID))
        let incomingLinks = canonicalLinks(incoming.links)
        for canID in incomingCanIDs.intersection(existingCanIDs).sorted(by: uuidPrecedes) {
            let local = existingLinks[canID]
            let restored = incomingLinks[canID]
            guard local?.variantID != restored?.variantID
                    || local?.familyIDRaw != restored?.familyIDRaw else { continue }
            conflicts.append(PackagingRestoreConflict(
                id: packagingAssignmentConflictID(canID),
                kind: .assignment,
                title: "Record \(canID.uuidString.lowercased())",
                existingDetail: assignmentDetail(local, variants: existingVariants),
                incomingDetail: assignmentDetail(restored, variants: canonicalVariants(incoming.variants))
            ))
        }
        return conflicts.sorted {
            if $0.kind.rawValue != $1.kind.rawValue { return $0.kind.rawValue < $1.kind.rawValue }
            return $0.id < $1.id
        }
    }

    nonisolated private static func canonicalFamilies(
        _ families: [DrinkFamilyBackup]
    ) -> [String: DrinkFamilyBackup] {
        Dictionary(grouping: families, by: \.familyIDRaw).compactMapValues { group in
            canonicalFamily(group)
        }
    }

    nonisolated private static func canonicalFamily(
        _ group: [DrinkFamilyBackup]
    ) -> DrinkFamilyBackup? {
        group.max {
            if $0.revision != $1.revision { return $0.revision < $1.revision }
            if $0.updatedAt != $1.updatedAt { return $0.updatedAt < $1.updatedAt }
            return $0.syncID.uuidString < $1.syncID.uuidString
        }
    }

    nonisolated private static func canonicalVariants(
        _ variants: [PackagingVariantBackup]
    ) -> [UUID: PackagingVariantBackup] {
        Dictionary(grouping: variants, by: \.syncID).compactMapValues { group in
            group.max {
                if $0.revision != $1.revision { return $0.revision < $1.revision }
                if $0.updatedAt != $1.updatedAt { return $0.updatedAt < $1.updatedAt }
                return $0.displayLabel < $1.displayLabel
            }
        }
    }

    nonisolated private static func canonicalLinks(
        _ links: [PackagingVariantLinkBackup]
    ) -> [UUID: PackagingVariantLinkBackup] {
        Dictionary(grouping: links.filter(\.isLinked), by: \.canSyncID).compactMapValues { group in
            group.max {
                if $0.revision != $1.revision { return $0.revision < $1.revision }
                if $0.updatedAt != $1.updatedAt { return $0.updatedAt < $1.updatedAt }
                return $0.syncID.uuidString < $1.syncID.uuidString
            }
        }
    }

    nonisolated private static func sameFamilyDefinition(
        _ lhs: DrinkFamilyBackup,
        _ rhs: DrinkFamilyBackup
    ) -> Bool {
        let sharedProfileMatches = lhs.sharedProfileIsSet == nil || rhs.sharedProfileIsSet == nil
            || (
                lhs.sharedProfileIsSet == rhs.sharedProfileIsSet
                    && lhs.sharedAliases == rhs.sharedAliases
                    && lhs.sharedRating == rhs.sharedRating
                    && lhs.sharedTasteRating == rhs.sharedTasteRating
                    && lhs.sharedFlavourTagSyncIDRaws == rhs.sharedFlavourTagSyncIDRaws
            )
        let sharedStoryMatches = lhs.sharedStoryIsSet == nil || rhs.sharedStoryIsSet == nil
            || (
                lhs.sharedStoryIsSet == rhs.sharedStoryIsSet
                    && lhs.sharedStory == rhs.sharedStory
            )
        // Early v16 archives have no shared-profile keys. Treating absence as a wildcard preserves
        // newer family data instead of presenting a destructive conflict for values never archived.
        return lhs.familyIDRaw == rhs.familyIDRaw
            && lhs.brandIDRaw == rhs.brandIDRaw
            && lhs.catalogueDrinkIDRaw == rhs.catalogueDrinkIDRaw
            && lhs.displayName == rhs.displayName
            && sharedProfileMatches
            && sharedStoryMatches
            && lhs.isArchived == rhs.isArchived
            && lhs.isDeleted == rhs.isDeleted
    }

    nonisolated private static func sameVariantDefinition(
        _ lhs: PackagingVariantBackup,
        _ rhs: PackagingVariantBackup
    ) -> Bool {
        lhs.syncID == rhs.syncID
            && lhs.familyIDRaw == rhs.familyIDRaw
            && lhs.brandIDRaw == rhs.brandIDRaw
            && lhs.displayLabel == rhs.displayLabel
            && lhs.releaseYear == rhs.releaseYear
            && lhs.periodLabel == rhs.periodLabel
            && lhs.market == rhs.market
            && lhs.distinguishingNote == rhs.distinguishingNote
            && lhs.logicalOrder == rhs.logicalOrder
            && lhs.isArchived == rhs.isArchived
            && lhs.isDeleted == rhs.isDeleted
    }

    nonisolated private static func familyDetail(_ family: DrinkFamilyBackup) -> String {
        family.isArchived ? "\(family.displayName) (archived)" : family.displayName
    }

    nonisolated private static func variantDetail(_ variant: PackagingVariantBackup) -> String {
        let period = variant.releaseYear.map(String.init)
            ?? variant.periodLabel?.trimmingCharacters(in: .whitespacesAndNewlines)
        let metadata = [period, variant.market, variant.distinguishingNote]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let suffix = metadata.isEmpty ? "" : " — \(metadata.joined(separator: ", "))"
        return variant.displayLabel + suffix + (variant.isArchived ? " (archived)" : "")
    }

    nonisolated private static func assignmentDetail(
        _ link: PackagingVariantLinkBackup?,
        variants: [UUID: PackagingVariantBackup]
    ) -> String {
        guard let link else { return "Not specified" }
        return variants[link.variantID]?.displayLabel
            ?? "Variant \(link.variantID.uuidString.lowercased())"
    }

    nonisolated private static func packagingFamilyConflictID(_ familyIDRaw: String) -> String {
        "family:\(familyIDRaw)"
    }

    nonisolated private static func packagingVariantConflictID(_ variantID: UUID) -> String {
        "variant:\(variantID.uuidString.lowercased())"
    }

    nonisolated private static func packagingAssignmentConflictID(_ canID: UUID) -> String {
        "assignment:\(canID.uuidString.lowercased())"
    }

    nonisolated private static func uuidPrecedes(_ lhs: UUID, _ rhs: UUID) -> Bool {
        lhs.uuidString < rhs.uuidString
    }

    @discardableResult
    @MainActor
    static func restore(
        _ analysis: BackupRestoreAnalysis,
        replacingIDs: Set<UUID>,
        replacingExpeditionPackIDs: Set<UUID> = [],
        replacingPackagingConflictIDs: Set<String> = [],
        replacingTagConflictIDs: Set<String> = [],
        mode: BackupRestoreMode = .merge,
        context: ModelContext,
        existingTags _: [Tag]
    ) throws -> Int {
        if mode == .replace, analysis.export.version < 14 {
            // Reject a legacy destructive request before inspecting its destination context. This
            // preserves the historical v13 contract even when a caller supplies a short-lived V4
            // test/recovery container with no V5 packaging entities.
            throw BackupRestoreError.unsupportedBackup(
                "Whole-scope replacement requires a version 14 or newer backup with stable sync identities."
            )
        }
        // In-process callers can construct an analysis without archive preflight. Recheck every
        // nutrition payload before tag updates or replacement deletes can mutate the destination.
        for can in analysis.export.cans + analysis.newCans.map(\.0) + analysis.duplicates.map(\.incoming) {
            try validateNutrition(can)
        }
        for tag in analysis.export.tagNutrition { try validate(tag, backupVersion: analysis.export.version) }
        // The compatibility entry point shares the worker's owner preflight even for callers
        // that constructed an analysis themselves or omitted tags at preview time.
        let currentTags = try context.fetch(FetchDescriptor<Tag>())
        _ = try analyseTagConflicts(
            incoming: analysis.export.tagNutrition,
            existing: currentTags.map(CollectionExporter.storeFingerprintTagSnapshot(for:)),
            scope: analysis.scope
        )
        // The synchronous compatibility API also rejects forged analyses before touching tags or
        // deleting records. The app's Settings flow uses the detached preflight below instead.
        try validateVoiceNotes(
            cans: analysis.export.cans + analysis.newCans.map(\.0) + analysis.duplicates.map(\.incoming),
            version: analysis.export.version,
            notes: analysis.voiceNotesByCanID
        )
        try SmartShelfBackup.validate(analysis.export.smartShelves, version: analysis.export.version, scope: analysis.scope)
        try SmartShelfStore.preflight(analysis.export.smartShelves ?? [], in: context)
        let supportsPackaging = contextSupportsPackaging(context)
        let existingFamilies = supportsPackaging
            ? try context.fetch(FetchDescriptor<DrinkFamily>()) : []
        let existingVariants = supportsPackaging
            ? try context.fetch(FetchDescriptor<PackagingVariant>()) : []
        let existingVariantLinks = supportsPackaging
            ? try context.fetch(FetchDescriptor<PackagingVariantLink>()) : []
        if !supportsPackaging,
           analysis.export.packagingVariants.map({
               !$0.families.isEmpty || !$0.variants.isEmpty || !$0.links.isEmpty
           }) == true {
            throw BackupRestoreError.invalidFormat(
                "The destination store does not support packaging variants."
            )
        }
        try validateExistingPackagingGraph(
            incoming: analysis.export.packagingVariants,
            existingFamilies: existingFamilies,
            existingVariants: existingVariants,
            existingLinks: existingVariantLinks
        )
        if mode == .replace {
            try deleteRecordsAbsentFromReplacement(analysis, context: context)
        }
        let tagState = TagRestoreState(context: context, existingTags: currentTags)
        // The archive carries every tag, including ones which are not currently attached to a can.
        for exportedTag in analysis.export.tagNutrition {
            tagState.apply(
                exportedTag,
                replacesExisting: mode == .replace || replacingTagConflictIDs.contains(exportedTag.restoreID)
            )
        }

        var count = 0
        for (canExport, photoData) in analysis.newCans {
            let restoredCan = try buildCan(
                canExport,
                photoData: photoData,
                tagResolver: { tagState.findOrCreate(name: $0, kindRaw: $1.rawValue, brandIDRaw: $2) }
            )
            context.insert(restoredCan)
            let identity = canExport.syncID ?? canExport.id
            if let identity, let gallery = analysis.photoGalleriesByCanID[identity] {
                try applyPreparedPhotoGallery(gallery, ownerCanSyncID: restoredCan.syncID, context: context)
            }
            if analysis.export.version >= 18 {
                try applyPreparedVoiceNote(
                    analysis.voiceNotesByCanID[identity ?? restoredCan.syncID],
                    ownerCanSyncID: restoredCan.syncID,
                    context: context
                )
            }
            count += 1
        }

        let effectiveReplacingIDs = mode == .replace
            ? Set(analysis.duplicates.map(\.id))
            : replacingIDs
        for item in analysis.duplicates where effectiveReplacingIDs.contains(item.id) {
            try applyExport(
                item.incoming,
                photoData: item.photoData,
                to: item.existing,
                tagResolver: { tagState.findOrCreate(name: $0, kindRaw: $1.rawValue, brandIDRaw: $2) }
            )
            let identity = item.incoming.syncID ?? item.incoming.id
            if let identity, let gallery = analysis.photoGalleriesByCanID[identity] {
                try applyPreparedPhotoGallery(
                    gallery,
                    ownerCanSyncID: item.existing.syncID,
                    context: context
                )
            }
            if analysis.export.version >= 18 {
                try applyPreparedVoiceNote(
                    identity.flatMap { analysis.voiceNotesByCanID[$0] },
                    ownerCanSyncID: item.existing.syncID,
                    context: context
                )
            }
            count += 1
        }

        // Restore expedition state after inserting collection records so links can reconnect by backupID.
        if let expeditions = expeditionPayload(
            for: analysis,
            replacingExpeditionPackIDs: replacingExpeditionPackIDs,
            mode: mode
        ) {
            try ExpeditionStore.restore(expeditions, context: context)
        }

        try applyPackagingBackup(
            export: analysis.export,
            scope: analysis.scope,
            mode: mode,
            replacingConflictIDs: mode == .replace
                ? Set(analysis.packagingConflicts.map(\.id))
                : replacingPackagingConflictIDs,
            context: context
        )

        try SmartShelfBackup.restore(analysis.export.smartShelves, in: context)
        return count
    }

    nonisolated static func validateVoiceNotesInBackground(
        _ plan: BackupRestoreCommitPlan
    ) async throws {
        // Settings must finish audio preflight before publishing any imported preferences/history.
        let worker = Task.detached(priority: .userInitiated) {
            try validateVoiceNotes(
                cans: plan.export.cans + plan.newCans.map(\.incoming) + plan.replacements.map(\.incoming),
                version: plan.export.version,
                notes: plan.voiceNotesByCanID
            )
        }
        try await withTaskCancellationHandler {
            try await worker.value
            try Task.checkCancellation()
        } onCancel: { worker.cancel() }
    }

    nonisolated private static func validateVoiceNotes(
        cans: [CanExport],
        version: Int,
        notes: [UUID: CanVoiceNoteValue]
    ) throws {
        var validatedIDs: Set<UUID> = []
        for can in cans {
            try Task.checkCancellation()
            guard let descriptor = can.voiceNote else {
                if let id = can.syncID ?? can.id, notes[id] != nil {
                    throw BackupRestoreError.invalidFormat("An unreviewed voice note was staged for a record.")
                }
                continue
            }
            guard version >= 18, let id = can.syncID ?? can.id, let note = notes[id],
                  note.revision == descriptor.revision,
                  note.mutationRevision >= 0, note.mutationRevision == descriptor.mutationRevision,
                  note.isRemoved == descriptor.isRemoved,
                  note.durationMilliseconds == descriptor.durationMilliseconds else {
                throw BackupRestoreError.invalidFormat("A staged voice note differs from the backup.")
            }
            if descriptor.isRemoved {
                guard note.data == nil, note.durationMilliseconds == 0,
                      descriptor.filename == nil, descriptor.base64 == nil else {
                    throw BackupRestoreError.invalidFormat("A removed voice note still contains audio or a duration.")
                }
            } else {
                guard let data = note.data,
                      descriptor.base64.map({ Data(base64Encoded: $0) == data }) ?? true else {
                    throw BackupRestoreError.invalidFormat("A voice note has no matching readable audio data.")
                }
                // Descriptors appear in both the envelope and staged writes. Check every metadata
                // match but decode each immutable asset only once during this preflight.
                if !validatedIDs.contains(id) {
                    do {
                        let validated = try CanVoiceNotePolicy.validated(
                            data: data, duration: note.duration
                        )
                        guard validated.1 == note.durationMilliseconds else {
                            throw CanVoiceNoteError.tooLong
                        }
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        throw BackupRestoreError.invalidFormat(error.localizedDescription)
                    }
                }
            }
            validatedIDs.insert(id)
        }
        // An omitted descriptor/map entry must not turn a rejected replacement into a tombstone,
        // and an extra staged asset must not add unreviewed audio to a record.
        guard validatedIDs == Set(notes.keys) else {
            throw BackupRestoreError.invalidFormat("The staged voice notes differ from the backup.")
        }
    }

    static func commitInBackground(
        _ plan: BackupRestoreCommitPlan,
        container: ModelContainer,
        portablePreferences: PortableAppPreferenceChanges? = nil,
        batchSize: Int = 32,
        progress: @escaping @Sendable (Int, Int) -> Void = { _, _ in },
        willSave: @escaping @Sendable () -> Void = {},
        shouldAbort: @escaping @Sendable () -> Bool = { false }
    ) async throws -> Int {
        // The context is born, mutated and saved inside one detached task. No context-bound model
        // crosses executors, and the live store sees only SwiftData's final atomic save.
        let worker = Task.detached(priority: .userInitiated) {
            try commit(
                plan,
                container: container,
                portablePreferences: portablePreferences,
                batchSize: batchSize,
                progress: progress,
                willSave: willSave,
                shouldAbort: shouldAbort
            )
        }
        return try await worker.value
    }

    nonisolated private static func commit(
        _ plan: BackupRestoreCommitPlan,
        container: ModelContainer,
        portablePreferences: PortableAppPreferenceChanges?,
        batchSize: Int,
        progress: @escaping @Sendable (Int, Int) -> Void,
        willSave: @escaping @Sendable () -> Void,
        shouldAbort: @escaping @Sendable () -> Bool
    ) throws -> Int {
        guard !shouldAbort() else {
            throw BackupRestoreError.dataChangedDuringAnalysis
        }
        // Public callers can construct an analysis without prepareAnalysis. Re-run the portable
        // value contract on the worker so the raw V4 mutation path never accepts values that the
        // typed synchronous restore would reject.
        try validateCommitValues(plan)
        let context = ModelContext(container)
        context.autosaveEnabled = false
        do {
            try SmartShelfStore.preflight(plan.export.smartShelves ?? [], in: context)
            let existingCans = try context.fetch(FetchDescriptor<Can>())
            let existingCansByID = Dictionary(uniqueKeysWithValues: existingCans.map {
                ($0.persistentModelID, $0)
            })
            let existingTags = try context.fetch(FetchDescriptor<Tag>())
            _ = try analyseTagConflicts(
                incoming: plan.export.tagNutrition,
                existing: existingTags.map(CollectionExporter.storeFingerprintTagSnapshot(for:)),
                scope: plan.scope
            )
            let supportsPackaging = contextSupportsPackaging(context)
            let existingFamilies = supportsPackaging
                ? try context.fetch(FetchDescriptor<DrinkFamily>()) : []
            let existingVariants = supportsPackaging
                ? try context.fetch(FetchDescriptor<PackagingVariant>()) : []
            let existingVariantLinks = supportsPackaging
                ? try context.fetch(FetchDescriptor<PackagingVariantLink>()) : []
            if !supportsPackaging,
               plan.export.packagingVariants.map({
                   !$0.families.isEmpty || !$0.variants.isEmpty || !$0.links.isEmpty
               }) == true {
                throw BackupRestoreError.invalidFormat(
                    "The destination store does not support packaging variants."
                )
            }
            try validateExistingPackagingGraph(
                incoming: plan.export.packagingVariants,
                existingFamilies: existingFamilies,
                existingVariants: existingVariants,
                existingLinks: existingVariantLinks
            )
            if let sourceFingerprint = plan.sourceFingerprint {
                try validateStoreFingerprint(
                    sourceFingerprint,
                    context: context,
                    existingCans: existingCans,
                    existingTags: existingTags
                )
            }
            guard !shouldAbort() else {
                throw BackupRestoreError.dataChangedDuringAnalysis
            }
            let deletions = plan.mode == .replace
                ? try replacementDeletions(
                    for: plan,
                    context: context,
                    existingCans: existingCans,
                    existingTags: existingTags
                )
                : (cans: [], tags: [], packs: [], associations: [])
            let deletionWork = deletions.cans.count
                + deletions.tags.count
                + deletions.packs.count
                + deletions.associations.count

            let expeditionWork = plan.expeditions.map { payload in
                payload.packs.count
                    + payload.packs.reduce(0) { $0 + $1.items.count }
                    + payload.associations.count
            } ?? 0
            let packagingWork = plan.export.packagingVariants.map { payload in
                payload.families.count + payload.variants.count
                    + max(payload.links.count, plan.export.cans.count)
            } ?? (plan.mode == .replace ? existingVariantLinks.filter(\.isLinked).count : 0)
            let total = max(
                plan.export.tagNutrition.count
                    + plan.newCans.count
                    + plan.replacements.count
                    + deletionWork
                    + expeditionWork
                    + packagingWork,
                1
            )
            let boundedBatchSize = max(batchSize, 1)
            var completed = 0
            var restoredCount = 0
            func reportMutation() {
                completed += 1
                if completed.isMultiple(of: boundedBatchSize) {
                    progress(min(completed, total), total)
                }
            }
            progress(0, total)

            // Replacement deletions are part of the displayed total. Computing the candidates
            // first keeps progress at zero until their exact scope and count are known.
            for can in deletions.cans {
                try applyPreparedPhotoGallery([], ownerCanSyncID: can.syncID, context: context)
                try deleteVoiceNoteRows(for: can.syncID, context: context)
                context.delete(can)
                reportMutation()
            }
            for tag in deletions.tags {
                context.delete(tag)
                reportMutation()
            }
            for pack in deletions.packs {
                context.delete(pack)
                reportMutation()
            }
            for association in deletions.associations {
                context.delete(association)
                reportMutation()
            }

            let tagState = TagRestoreState(
                context: context,
                existingTags: existingTags
            )
            for exportedTag in plan.export.tagNutrition {
                tagState.apply(
                    exportedTag,
                    replacesExisting: plan.mode == .replace || plan.replacingTagConflictIDs.contains(exportedTag.restoreID)
                )
                reportMutation()
            }
            for incoming in plan.newCans {
                let restoredCan = try buildBackgroundCan(
                    incoming.incoming,
                    photoData: incoming.photoData,
                    tagState: tagState
                )
                context.insert(restoredCan)
                let identity = incoming.incoming.syncID ?? incoming.incoming.id
                if let identity, let gallery = plan.photoGalleriesByCanID[identity] {
                    try applyPreparedPhotoGallery(
                        gallery,
                        ownerCanSyncID: restoredCan.syncID,
                        context: context
                    )
                }
                if plan.export.version >= 18 {
                    try applyPreparedVoiceNote(
                        identity.flatMap { plan.voiceNotesByCanID[$0] },
                        ownerCanSyncID: restoredCan.syncID,
                        context: context
                    )
                }
                restoredCount += 1
                reportMutation()
            }
            for replacement in plan.replacements {
                guard let existing = existingCansByID[replacement.existingPersistentID] else {
                    throw BackupRestoreError.dataChangedDuringAnalysis
                }
                try applyBackgroundExport(
                    replacement.incoming,
                    photoData: replacement.photoData,
                    to: existing,
                    tagState: tagState,
                    invalidatesThumbnail: true
                )
                let identity = replacement.incoming.syncID ?? replacement.incoming.id
                if let identity, let gallery = plan.photoGalleriesByCanID[identity] {
                    try applyPreparedPhotoGallery(
                        gallery,
                        ownerCanSyncID: existing.syncID,
                        context: context
                    )
                }
                if plan.export.version >= 18 {
                    try applyPreparedVoiceNote(
                        identity.flatMap { plan.voiceNotesByCanID[$0] },
                        ownerCanSyncID: existing.syncID,
                        context: context
                    )
                }
                restoredCount += 1
                reportMutation()
            }

            if let expeditions = plan.expeditions {
                try ExpeditionStore.restore(
                    expeditions,
                    context: context,
                    progress: reportMutation
                )
            }
            try applyPackagingBackup(
                export: plan.export,
                scope: plan.scope,
                mode: plan.mode,
                replacingConflictIDs: plan.replacingPackagingConflictIDs,
                context: context,
                progress: reportMutation
            )
            guard !shouldAbort() else {
                throw BackupRestoreError.dataChangedDuringAnalysis
            }
            try SmartShelfBackup.restore(plan.export.smartShelves, in: context)
            // Portability and collection restore share one durable save. Failed or rejected
            // restores never publish a provisional managed preference that iCloud could import.
            try portablePreferences?.stage(in: context)
            willSave()
            guard !shouldAbort() else {
                throw BackupRestoreError.dataChangedDuringAnalysis
            }
            // Restores are authoritative collection mutations too. Reusing the shared commit
            // boundary refreshes widgets only after this background transaction succeeds.
            try context.saveWithRollback()
            progress(total, total)
            return restoredCount
        } catch {
            context.rollback()
            throw error
        }
    }

    nonisolated private static func validateCommitValues(
        _ plan: BackupRestoreCommitPlan
    ) throws {
        guard CollectionExporter.readableVersions.contains(plan.export.version) else {
            throw BackupRestoreError.unsupportedBackup(
                "Version \(plan.export.version) cannot be restored. Sipped restores versions 13 through 19 ZIP backups."
            )
        }
        guard let archivedScope = plan.export.backupScope else {
            throw BackupRestoreError.unsupportedBackup(
                "Only explicitly scoped Sipped v13 through v19 ZIP backups can be restored."
            )
        }
        do {
            guard try archivedScope.validated() == plan.scope.validated() else {
                throw BackupRestoreError.invalidFormat(
                    "The restore scope changed after backup analysis."
                )
            }
            _ = try plan.export.personalisation?.validated()
        } catch let error as BackupRestoreError {
            throw error
        } catch {
            throw BackupRestoreError.invalidFormat(error.localizedDescription)
        }
        if let history = plan.export.achievementNotificationHistory {
            do { _ = try AchievementNotificationHistory.validatedBackupDocument(history) }
            catch { throw BackupRestoreError.invalidFormat(error.localizedDescription) }
        }
        for can in plan.export.cans {
            try validate(
                can,
                requiresStableID: true,
                backupVersion: plan.export.version
            )
        }
        for tag in plan.export.tagNutrition {
            try validate(tag, backupVersion: plan.export.version)
        }
        // Recheck the immutable audio before creating a context, including direct commit callers
        // that bypassed ZIP analysis and Settings' preference-safe detached preflight.
        try validateVoiceNotes(
            cans: plan.export.cans + plan.newCans.map(\.incoming) + plan.replacements.map(\.incoming),
            version: plan.export.version,
            notes: plan.voiceNotesByCanID
        )
        // Validate the actual staged writes as well as their archive envelope. This keeps the
        // background commit safe even when an in-process caller supplies a handcrafted plan.
        for can in plan.newCans.map(\.incoming) + plan.replacements.map(\.incoming) {
            try validateNutrition(can)
        }
        if plan.export.version >= 16 {
            guard let packagingVariants = plan.export.packagingVariants else {
                throw BackupRestoreError.invalidFormat(
                    "A version 16 backup is missing its packaging-variant payload."
                )
            }
            do {
                try PackagingVariantBackupValidator.validate(
                    packagingVariants,
                    cans: plan.export.cans
                )
            } catch {
                throw BackupRestoreError.invalidFormat(error.localizedDescription)
            }
        } else if plan.export.packagingVariants != nil {
            throw BackupRestoreError.invalidFormat(
                "A legacy backup cannot supply packaging-variant assignments."
            )
        }
        try SmartShelfBackup.validate(plan.export.smartShelves, version: plan.export.version, scope: plan.scope)
        try validateScopeConsistency(export: plan.export, scope: plan.scope)
    }

    nonisolated private static func validateStoreFingerprint(
        _ expected: BackupRestoreStoreFingerprint,
        context: ModelContext,
        existingCans: [Can],
        existingTags: [Tag]
    ) throws {
        let existingPacks = try context.fetch(FetchDescriptor<ExpeditionPack>())
        let existingAssociations = try context.fetch(
            FetchDescriptor<GlobalDrinkAssociation>()
        )
        let supportsPackaging = contextSupportsPackaging(context)
        let existingFamilies = supportsPackaging
            ? try context.fetch(FetchDescriptor<DrinkFamily>()) : []
        let existingVariants = supportsPackaging
            ? try context.fetch(FetchDescriptor<PackagingVariant>()) : []
        let existingVariantLinks = supportsPackaging
            ? try context.fetch(FetchDescriptor<PackagingVariantLink>()) : []
        let existingPhotos = contextSupportsPhotoGallery(context)
            ? try context.fetch(FetchDescriptor<CanPhotoAttachment>()) : []
        let existingVoiceNotes = contextSupportsVoiceNotes(context)
            ? try context.fetch(FetchDescriptor<CanVoiceNoteAttachment>()) : []
        guard existingCans.count == expected.cans.count,
              existingPhotos.count == expected.photos.count,
              existingTags.count == expected.tags.count,
              existingPacks.count == expected.expeditionPacks.count,
              existingAssociations.count == expected.expeditionAssociations.count,
              existingFamilies.count == expected.drinkFamilies.count,
              existingVariants.count == expected.packagingVariants.count,
              existingVoiceNotes.count == expected.voiceNotes.count,
              existingVariantLinks.count == expected.packagingVariantLinks.count else {
            throw BackupRestoreError.dataChangedDuringAnalysis
        }

        let cansByID = Dictionary(uniqueKeysWithValues:
            existingCans.map { ($0.persistentModelID, $0) }
        )
        for fingerprint in expected.cans {
            guard let can = cansByID[fingerprint.persistentID],
                  BackupRestoreAnalysisSession.fingerprint(for: can) == fingerprint else {
                throw BackupRestoreError.dataChangedDuringAnalysis
            }
        }

        let tagsByID = Dictionary(uniqueKeysWithValues:
            existingTags.map { ($0.persistentModelID, $0) }
        )
        for fingerprint in expected.tags {
            guard let tag = tagsByID[fingerprint.persistentID],
                  BackupRestoreAnalysisSession.fingerprint(for: tag) == fingerprint else {
                throw BackupRestoreError.dataChangedDuringAnalysis
            }
        }
        let photosByID = Dictionary(uniqueKeysWithValues: existingPhotos.map {
            ($0.persistentModelID, $0)
        })
        for fingerprint in expected.photos {
            guard let photo = photosByID[fingerprint.persistentID],
                  BackupRestoreAnalysisSession.fingerprint(for: photo) == fingerprint else {
                throw BackupRestoreError.dataChangedDuringAnalysis
            }
        }
        let voiceNotesByID = Dictionary(uniqueKeysWithValues: existingVoiceNotes.map {
            ($0.persistentModelID, $0)
        })
        for fingerprint in expected.voiceNotes {
            guard let note = voiceNotesByID[fingerprint.persistentID],
                  BackupRestoreAnalysisSession.fingerprint(for: note) == fingerprint else {
                throw BackupRestoreError.dataChangedDuringAnalysis
            }
        }

        let expeditionBackup = ExpeditionStore.makeBackup(
            packs: existingPacks,
            associations: existingAssociations
        )
        let packsByID = Dictionary(uniqueKeysWithValues:
            zip(existingPacks, expeditionBackup.packs).map {
                ($0.0.persistentModelID, ($0.0, $0.1))
            }
        )
        for fingerprint in expected.expeditionPacks {
            guard let (pack, backup) = packsByID[fingerprint.persistentID],
                  BackupRestoreAnalysisSession.fingerprint(
                    for: pack,
                    backup: backup
                  ) == fingerprint else {
                throw BackupRestoreError.dataChangedDuringAnalysis
            }
        }

        let associationsByID = Dictionary(uniqueKeysWithValues:
            zip(existingAssociations, expeditionBackup.associations).map {
                ($0.0.persistentModelID, ($0.0, $0.1))
            }
        )
        for fingerprint in expected.expeditionAssociations {
            guard let (association, backup) = associationsByID[fingerprint.persistentID],
                  BackupRestoreAnalysisSession.fingerprint(
                    for: association,
                    backup: backup
                  ) == fingerprint else {
                throw BackupRestoreError.dataChangedDuringAnalysis
            }
        }
        let familiesByID = Dictionary(uniqueKeysWithValues: existingFamilies.map {
            ($0.persistentModelID, $0)
        })
        for fingerprint in expected.drinkFamilies {
            guard let family = familiesByID[fingerprint.persistentID],
                  BackupRestoreAnalysisSession.fingerprint(for: family) == fingerprint else {
                throw BackupRestoreError.dataChangedDuringAnalysis
            }
        }
        let variantsByID = Dictionary(uniqueKeysWithValues: existingVariants.map {
            ($0.persistentModelID, $0)
        })
        for fingerprint in expected.packagingVariants {
            guard let variant = variantsByID[fingerprint.persistentID],
                  BackupRestoreAnalysisSession.fingerprint(for: variant) == fingerprint else {
                throw BackupRestoreError.dataChangedDuringAnalysis
            }
        }
        let variantLinksByID = Dictionary(uniqueKeysWithValues: existingVariantLinks.map {
            ($0.persistentModelID, $0)
        })
        for fingerprint in expected.packagingVariantLinks {
            guard let link = variantLinksByID[fingerprint.persistentID],
                  BackupRestoreAnalysisSession.fingerprint(for: link) == fingerprint else {
                throw BackupRestoreError.dataChangedDuringAnalysis
            }
        }
    }

    nonisolated private static func validateExistingPackagingGraph(
        incoming: PackagingVariantBackupPayload?,
        existingFamilies: [DrinkFamily],
        existingVariants: [PackagingVariant],
        existingLinks: [PackagingVariantLink]
    ) throws {
        guard let incoming else { return }

        for family in incoming.families {
            if existingFamilies.contains(where: {
                $0.syncID == family.syncID && $0.familyIDRaw != family.familyIDRaw
            }) {
                throw BackupRestoreError.invalidFormat(
                    "A drink-family sync ID identifies different stable families."
                )
            }
            if existingFamilies.contains(where: {
                $0.familyIDRaw == family.familyIDRaw
                    && ($0.brandIDRaw != family.brandIDRaw
                        || $0.catalogueDrinkIDRaw != family.catalogueDrinkIDRaw)
            }) {
                throw BackupRestoreError.invalidFormat(
                    "A drink family conflicts with existing brand or catalogue ownership."
                )
            }
        }
        for variant in incoming.variants where existingVariants.contains(where: {
            $0.syncID == variant.syncID
                && ($0.familyIDRaw != variant.familyIDRaw
                    || $0.brandIDRaw != variant.brandIDRaw)
        }) {
            throw BackupRestoreError.invalidFormat(
                "A packaging variant conflicts with existing family or brand ownership."
            )
        }
        for link in incoming.links where existingLinks.contains(where: {
            $0.syncID == link.syncID && $0.canSyncID != link.canSyncID
        }) {
            throw BackupRestoreError.invalidFormat(
                "A packaging assignment sync ID targets different physical records."
            )
        }
    }

    nonisolated private static func applyPackagingBackup(
        export: CollectionExport,
        scope: BackupExportScope,
        mode: BackupRestoreMode,
        replacingConflictIDs: Set<String>,
        context: ModelContext,
        progress: () -> Void = {}
    ) throws {
        guard contextSupportsPackaging(context) else { return }
        var families = try context.fetch(FetchDescriptor<DrinkFamily>())
        var variants = try context.fetch(FetchDescriptor<PackagingVariant>())
        var links = try context.fetch(FetchDescriptor<PackagingVariantLink>())
        let now = Date.now

        func recordLinkTombstone(_ link: PackagingVariantLink) {
            guard link.isLinked || link.requiresResolution else { return }
            link.isLinked = false
            link.requiresResolution = false
            link.revision += 1
            link.updatedAt = now
            progress()
        }

        func isInScope(brandIDRaw: String) -> Bool {
            switch scope.kind {
            case .completeApp: true
            case .selectedBrand: brandIDRaw == scope.selectedBrandIDRaw
            case .preferencesOnly: false
            }
        }

        guard export.version >= 16, let payload = export.packagingVariants else {
            // Legacy backups contain no assignment intent. Merge preserves an existing assignment
            // unless the preview explicitly replaces that v14/v15 assignment conflict; whole-scope
            // replacement makes every surviving physical record unassigned.
            if mode == .replace {
                for link in links where link.isLinked && isInScope(brandIDRaw: link.brandIDRaw) {
                    recordLinkTombstone(link)
                }
            } else if export.version >= 14 {
                for canID in export.cans.compactMap(\.syncID)
                where replacingConflictIDs.contains(packagingAssignmentConflictID(canID)) {
                    for link in links where link.canSyncID == canID && link.isLinked {
                        recordLinkTombstone(link)
                    }
                }
            }
            return
        }

        let familyBackups = canonicalFamilies(payload.families)
        let variantBackups = canonicalVariants(payload.variants)
        for incoming in payload.families {
            let candidates = families.filter { $0.familyIDRaw == incoming.familyIDRaw }
            let existing = candidates.max(by: packagingFamilyModelPrecedes)
            if let existing {
                let local = CollectionExporter.familyBackup(for: existing)
                let hasConflict = !sameFamilyDefinition(local, incoming)
                let replaces = !hasConflict
                    || replacingConflictIDs.contains(packagingFamilyConflictID(incoming.familyIDRaw))
                guard replaces else { continue }
                guard hasConflict || incoming.revision > existing.revision else { continue }
                existing.brandIDRaw = incoming.brandIDRaw
                existing.catalogueDrinkIDRaw = incoming.catalogueDrinkIDRaw
                existing.displayName = incoming.displayName
                if let sharedProfileIsSet = incoming.sharedProfileIsSet {
                    // Early v16 archives predate the shared-profile keys. Absence means the
                    // archive has no opinion, so a newer local V6 profile must survive even when
                    // the older archive carries a higher family revision for other metadata.
                    existing.sharedProfileIsSet = sharedProfileIsSet
                    existing.sharedAliases = incoming.sharedAliases
                    existing.sharedRating = incoming.sharedRating ?? 0
                    existing.sharedTasteRating = incoming.sharedTasteRating
                    existing.sharedFlavourTagSyncIDRaws = incoming.sharedFlavourTagSyncIDRaws
                }
                if let sharedStoryIsSet = incoming.sharedStoryIsSet {
                    // Missing keys in an early v16 archive have no opinion. Current archives carry
                    // an explicit flag so they can intentionally enable or disable story sharing.
                    existing.sharedStory = sharedStoryIsSet ? (incoming.sharedStory ?? "") : nil
                }
                existing.isArchived = incoming.isArchived
                existing.isTombstoned = incoming.isDeleted
                existing.createdAt = incoming.createdAt
                existing.updatedAt = incoming.updatedAt
                existing.revision = incoming.revision
                progress()
            } else {
                let inserted = DrinkFamily(
                    syncID: incoming.syncID,
                    familyIDRaw: incoming.familyIDRaw,
                    brandIDRaw: incoming.brandIDRaw,
                    catalogueDrinkIDRaw: incoming.catalogueDrinkIDRaw,
                    displayName: incoming.displayName,
                    sharedProfileIsSet: incoming.sharedProfileIsSet ?? false,
                    sharedAliases: incoming.sharedAliases,
                    sharedRating: incoming.sharedRating ?? 0,
                    sharedTasteRating: incoming.sharedTasteRating,
                    sharedFlavourTagSyncIDRaws: incoming.sharedFlavourTagSyncIDRaws,
                    sharedStory: incoming.sharedStoryIsSet == true
                        ? (incoming.sharedStory ?? "") : nil,
                    isArchived: incoming.isArchived,
                    isTombstoned: incoming.isDeleted,
                    createdAt: incoming.createdAt,
                    updatedAt: incoming.updatedAt,
                    revision: incoming.revision
                )
                context.insert(inserted)
                families.append(inserted)
                progress()
            }
        }

        for incoming in payload.variants {
            let candidates = variants.filter { $0.syncID == incoming.syncID }
            let existing = candidates.max(by: packagingVariantModelPrecedes)
            if let existing {
                let local = CollectionExporter.variantBackup(for: existing)
                let hasConflict = !sameVariantDefinition(local, incoming)
                let replaces = !hasConflict
                    || replacingConflictIDs.contains(packagingVariantConflictID(incoming.syncID))
                guard replaces else { continue }
                guard hasConflict || incoming.revision > existing.revision else { continue }
                existing.familyIDRaw = incoming.familyIDRaw
                existing.brandIDRaw = incoming.brandIDRaw
                existing.displayLabel = incoming.displayLabel
                existing.releaseYear = incoming.releaseYear
                existing.periodLabel = incoming.periodLabel
                existing.market = incoming.market
                existing.distinguishingNote = incoming.distinguishingNote
                existing.logicalOrder = incoming.logicalOrder
                existing.isArchived = incoming.isArchived
                existing.isTombstoned = incoming.isDeleted
                existing.createdAt = incoming.createdAt
                existing.updatedAt = incoming.updatedAt
                existing.revision = incoming.revision
                progress()
            } else {
                let inserted = PackagingVariant(
                    syncID: incoming.syncID,
                    familyIDRaw: incoming.familyIDRaw,
                    brandIDRaw: incoming.brandIDRaw,
                    displayLabel: incoming.displayLabel,
                    releaseYear: incoming.releaseYear,
                    periodLabel: incoming.periodLabel,
                    market: incoming.market,
                    distinguishingNote: incoming.distinguishingNote,
                    logicalOrder: incoming.logicalOrder,
                    isArchived: incoming.isArchived,
                    isTombstoned: incoming.isDeleted,
                    createdAt: incoming.createdAt,
                    updatedAt: incoming.updatedAt,
                    revision: incoming.revision
                )
                context.insert(inserted)
                variants.append(inserted)
                progress()
            }
        }

        let incomingCanIDs = Set(export.cans.compactMap(\.syncID))
        let incomingLinks = canonicalLinks(payload.links)
        for canID in incomingCanIDs.sorted(by: uuidPrecedes) {
            let local = links.filter { $0.canSyncID == canID && $0.isLinked }
                .max(by: packagingLinkModelPrecedes)
            let incoming = incomingLinks[canID]
            let differs = local?.variantID != incoming?.variantID
                || local?.familyIDRaw != incoming?.familyIDRaw
            if differs,
               !replacingConflictIDs.contains(packagingAssignmentConflictID(canID)),
               mode != .replace,
               local != nil {
                continue
            }

            guard let incoming else {
                for link in links where link.canSyncID == canID && link.isLinked {
                    recordLinkTombstone(link)
                }
                continue
            }

            // Preserve an already-converged local link identity during merge. A changed or new
            // assignment uses the archived sync ID so replace restores the portable graph exactly.
            let target = links.first(where: { $0.syncID == incoming.syncID })
                ?? (!differs ? local : nil)
                ?? PackagingVariantLink(
                    syncID: incoming.syncID,
                    canSyncID: incoming.canSyncID,
                    variantID: incoming.variantID,
                    familyIDRaw: incoming.familyIDRaw,
                    brandIDRaw: incoming.brandIDRaw,
                    isLinked: incoming.isLinked,
                    requiresResolution: false,
                    createdAt: incoming.createdAt,
                    updatedAt: incoming.updatedAt,
                    revision: incoming.revision
                )
            if target.modelContext == nil {
                context.insert(target)
                links.append(target)
                progress()
            } else if target.syncID == incoming.syncID || differs {
                target.canSyncID = incoming.canSyncID
                target.variantID = incoming.variantID
                target.familyIDRaw = incoming.familyIDRaw
                target.brandIDRaw = incoming.brandIDRaw
                target.isLinked = true
                target.requiresResolution = false
                target.createdAt = incoming.createdAt
                target.updatedAt = incoming.updatedAt
                target.revision = incoming.revision
                progress()
            }
            for duplicate in links where duplicate !== target
                && duplicate.canSyncID == canID && duplicate.isLinked {
                recordLinkTombstone(duplicate)
            }
        }

        try reconcileRestoredSharedProfiles(
            families: families,
            links: links,
            context: context,
            at: now,
            progress: progress
        )

        if mode == .replace {
            // Deleted or out-of-archive physical records cannot retain a live scalar assignment.
            for link in links where link.isLinked && isInScope(brandIDRaw: link.brandIDRaw)
                && !incomingCanIDs.contains(link.canSyncID) {
                recordLinkTombstone(link)
            }
        }

        guard mode == .replace, scope.kind == .completeApp else { return }
        let incomingFamilyIDs = Set(familyBackups.keys)
        let incomingVariantIDs = Set(variantBackups.keys)
        for variant in variants where !incomingVariantIDs.contains(variant.syncID)
            && !variant.isTombstoned {
            variant.isArchived = true
            variant.isTombstoned = !links.contains {
                $0.isLinked && $0.variantID == variant.syncID
            }
            variant.revision += 1
            variant.updatedAt = now
            progress()
        }
        for family in families where !incomingFamilyIDs.contains(family.familyIDRaw)
            && !family.isTombstoned {
            family.isArchived = true
            family.isTombstoned = !links.contains {
                $0.isLinked && $0.familyIDRaw == family.familyIDRaw
            }
            family.revision += 1
            family.updatedAt = now
            progress()
        }
    }

    nonisolated private static func reconcileRestoredSharedProfiles(
        families: [DrinkFamily],
        links: [PackagingVariantLink],
        context: ModelContext,
        at date: Date,
        progress: () -> Void
    ) throws {
        let cans = try context.fetch(FetchDescriptor<Can>())
        let cansByID = Dictionary(
            cans.map { ($0.syncID, $0) },
            uniquingKeysWith: { current, _ in current }
        )
        let tagsByID = Dictionary(
            try context.fetch(FetchDescriptor<Tag>()).map { ($0.syncID, $0) },
            uniquingKeysWith: { current, _ in current }
        )

        for family in families where !family.isTombstoned {
            let linkedCans = links.filter {
                $0.isLinked && !$0.requiresResolution && $0.familyIDRaw == family.familyIDRaw
            }.compactMap { cansByID[$0.canSyncID] }
            guard !linkedCans.isEmpty else { continue }

            if !family.sharedProfileIsSet,
               let source = linkedCans.min(by: {
                   if $0.dateAdded != $1.dateAdded { return $0.dateAdded < $1.dateAdded }
                   return $0.syncID.uuidString.lowercased()
                       < $1.syncID.uuidString.lowercased()
               }) {
                // Early v16 archives predate family profiles. Seed them inside the restore
                // transaction so the interface never observes divergent linked taste values.
                family.sharedProfileIsSet = true
                family.sharedAliases = source.aliases
                family.sharedRating = source.rating
                family.sharedTasteRating = source.tasteRating
                family.sharedFlavourTagSyncIDRaws = source.flavourTags.map {
                    $0.syncID.uuidString.lowercased()
                }.sorted()
                family.revision += 1
                family.updatedAt = date
                progress()
            }

            let flavourIDs = (family.sharedFlavourTagSyncIDRaws ?? []).compactMap(
                UUID.init(uuidString:)
            )
            if flavourIDs.count == (family.sharedFlavourTagSyncIDRaws ?? []).count,
               flavourIDs.allSatisfy({ tagsByID[$0] != nil }) {
                let sharedFlavours = flavourIDs.compactMap { tagsByID[$0] }
                for can in linkedCans {
                    let differs = can.name != family.displayName
                        || can.aliases != family.sharedAliases
                        || can.rating != family.sharedRating
                        || can.tasteRating != family.sharedTasteRating
                        || Set(can.flavourTags.map(\.syncID)) != Set(flavourIDs)
                    guard differs else { continue }
                    can.name = family.displayName
                    can.aliases = family.sharedAliases
                    can.rating = family.sharedRating
                    can.tasteRating = family.sharedTasteRating
                    can.flavourTags = sharedFlavours
                    can.recordMutation(at: date)
                    progress()
                }
            }
            if let sharedStory = family.sharedStory {
                for can in linkedCans where can.story != sharedStory {
                    // The family revision is the shared-story clock, matching the live editor's
                    // established behaviour of not advancing each Can's general edit revision.
                    can.story = sharedStory
                    progress()
                }
            }
        }
    }

    nonisolated private static func packagingFamilyModelPrecedes(
        _ lhs: DrinkFamily,
        _ rhs: DrinkFamily
    ) -> Bool {
        if lhs.revision != rhs.revision { return lhs.revision < rhs.revision }
        if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt < rhs.updatedAt }
        return lhs.syncID.uuidString < rhs.syncID.uuidString
    }

    nonisolated private static func packagingVariantModelPrecedes(
        _ lhs: PackagingVariant,
        _ rhs: PackagingVariant
    ) -> Bool {
        if lhs.revision != rhs.revision { return lhs.revision < rhs.revision }
        if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt < rhs.updatedAt }
        return lhs.displayLabel < rhs.displayLabel
    }

    nonisolated private static func packagingLinkModelPrecedes(
        _ lhs: PackagingVariantLink,
        _ rhs: PackagingVariantLink
    ) -> Bool {
        if lhs.revision != rhs.revision { return lhs.revision < rhs.revision }
        if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt < rhs.updatedAt }
        return lhs.syncID.uuidString < rhs.syncID.uuidString
    }

    nonisolated private static func contextSupportsPackaging(_ context: ModelContext) -> Bool {
        let entities = context.container.schema.entitiesByName
        return entities["DrinkFamily"] != nil
            && entities["PackagingVariant"] != nil
            && entities["PackagingVariantLink"] != nil
    }

    nonisolated private static func contextSupportsPhotoGallery(_ context: ModelContext) -> Bool {
        context.container.schema.entitiesByName["PhotoAttachment"] != nil
    }

    nonisolated private static func contextSupportsVoiceNotes(_ context: ModelContext) -> Bool {
        context.container.schema.entitiesByName["VoiceNoteAttachment"] != nil
    }

    nonisolated private static func applyPreparedPhotoGallery(
        _ gallery: [PreparedCanPhotoAttachment],
        ownerCanSyncID: UUID,
        context: ModelContext
    ) throws {
        // Historical V4-V7 test and recovery contexts deliberately lack the V8 entity. Their Can
        // primary cache still restores exactly; V8 destinations additionally restore every row.
        guard contextSupportsPhotoGallery(context) else { return }
        let descriptor = FetchDescriptor<CanPhotoAttachment>(
            predicate: #Predicate<CanPhotoAttachment> { photo in
                photo.ownerCanSyncID == ownerCanSyncID
            }
        )
        for existing in try context.fetch(descriptor) {
            context.delete(existing)
        }
        for photo in gallery.sorted(by: { $0.order < $1.order }) {
            context.insert(CanPhotoAttachment(
                syncID: photo.syncID,
                ownerCanSyncID: ownerCanSyncID,
                photoData: photo.data,
                revision: photo.revision,
                order: photo.order,
                isPrimary: photo.isPrimary,
                createdAt: photo.createdAt,
                updatedAt: photo.updatedAt,
                mutationRevision: photo.mutationRevision
            ))
        }
    }

    nonisolated private static func applyPreparedVoiceNote(
        _ value: CanVoiceNoteValue?,
        ownerCanSyncID: UUID,
        context: ModelContext
    ) throws {
        guard contextSupportsVoiceNotes(context) else { return }
        let descriptor = FetchDescriptor<CanVoiceNoteAttachment>(
            predicate: #Predicate<CanVoiceNoteAttachment> { note in
                note.ownerCanSyncID == ownerCanSyncID
            }
        )
        let rows = try context.fetch(descriptor)
        let latest = rows.max(by: voiceNoteModelPrecedes)
        let identity = CanVoiceNotePolicy.stableIdentity(canSyncID: ownerCanSyncID)
        let stable = rows.first(where: { $0.syncID == identity })
        let resolved: CanVoiceNoteValue
        if let value {
            let latestValue = latest.map {
                CanVoiceNoteValue(
                    revision: $0.revision,
                    mutationRevision: $0.mutationRevision,
                    data: $0.audioData.map { Data($0) },
                    durationMilliseconds: $0.durationMilliseconds,
                    isRemoved: $0.isRemoved
                )
            }
            if let latest, latestValue != value,
               value.mutationRevision <= latest.mutationRevision {
                // Explicit restore replacement is a new local mutation. Rebasing prevents an
                // older delayed CloudKit asset with the previous clock from winning afterwards.
                resolved = CanVoiceNoteValue(
                    revision: UUID(),
                    mutationRevision: latest.mutationRevision + 1,
                    data: value.data,
                    durationMilliseconds: value.durationMilliseconds,
                    isRemoved: value.isRemoved
                )
            } else {
                resolved = value
            }
        } else if let latest {
            if latest.isRemoved {
                resolved = CanVoiceNoteValue(
                    revision: latest.revision,
                    mutationRevision: latest.mutationRevision,
                    data: nil,
                    durationMilliseconds: 0,
                    isRemoved: true
                )
            } else {
                // A v18 replacement with no audio is an explicit deletion. Persisting a tombstone
                // prevents a delayed CloudKit asset from resurrecting the removed recording.
                resolved = CanVoiceNoteValue(
                    revision: UUID(),
                    mutationRevision: latest.mutationRevision + 1,
                    data: nil,
                    durationMilliseconds: 0,
                    isRemoved: true
                )
            }
        } else {
            return
        }
        let target = stable ?? CanVoiceNoteAttachment(
            syncID: identity,
            ownerCanSyncID: ownerCanSyncID,
            audioData: resolved.data,
            durationMilliseconds: resolved.durationMilliseconds,
            revision: resolved.revision,
            mutationRevision: resolved.mutationRevision,
            isRemoved: resolved.isRemoved
        )
        for duplicate in rows where duplicate !== target { context.delete(duplicate) }
        if target.modelContext == nil { context.insert(target) }
        target.audioData = resolved.isRemoved ? nil : resolved.data
        target.durationMilliseconds = resolved.isRemoved ? 0 : resolved.durationMilliseconds
        target.revision = resolved.revision
        target.mutationRevision = resolved.mutationRevision
        target.isRemoved = resolved.isRemoved
        target.updatedAt = .now
    }

    nonisolated private static func deleteVoiceNoteRows(
        for ownerCanSyncID: UUID,
        context: ModelContext
    ) throws {
        guard contextSupportsVoiceNotes(context) else { return }
        let descriptor = FetchDescriptor<CanVoiceNoteAttachment>(
            predicate: #Predicate<CanVoiceNoteAttachment> { note in
                note.ownerCanSyncID == ownerCanSyncID
            }
        )
        for row in try context.fetch(descriptor) { context.delete(row) }
    }

    nonisolated private static func voiceNoteModelPrecedes(
        _ lhs: CanVoiceNoteAttachment,
        _ rhs: CanVoiceNoteAttachment
    ) -> Bool {
        if lhs.mutationRevision != rhs.mutationRevision {
            return lhs.mutationRevision < rhs.mutationRevision
        }
        if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt < rhs.updatedAt }
        return lhs.revision.uuidString < rhs.revision.uuidString
    }

    nonisolated private static func buildBackgroundCan(
        _ export: CanExport,
        photoData: Data?,
        tagState: TagRestoreState
    ) throws -> Can {
        guard let brandIDRaw = export.brandIDRaw else {
            throw BackupRestoreError.invalidFormat("A can is missing its stable brand ID.")
        }
        guard let backupID = export.id else {
            throw BackupRestoreError.invalidFormat("A can is missing its stable ID.")
        }
        let can = Can(
            syncID: export.syncID ?? UUID(),
            backupID: backupID,
            createdAt: export.createdAt ?? export.dateAdded,
            updatedAt: export.updatedAt ?? export.dateAdded,
            revision: export.revision ?? 0,
            name: "",
            brandIDRaw: brandIDRaw
        )
        try applyBackgroundExport(
            export,
            photoData: photoData,
            to: can,
            tagState: tagState,
            invalidatesThumbnail: false
        )
        // Setting photo bytes uses the normal mutation API, so restore the archived metadata
        // afterwards. This keeps newly inserted photo-bearing cans identical to the synchronous
        // restore path instead of recording the restore itself as a new user edit.
        can.createdAt = export.createdAt ?? export.dateAdded
        can.updatedAt = export.updatedAt ?? export.dateAdded
        can.revision = export.revision ?? 0
        return can
    }

    nonisolated private static func applyBackgroundExport(
        _ export: CanExport,
        photoData: Data?,
        to can: Can,
        tagState: TagRestoreState,
        invalidatesThumbnail: Bool
    ) throws {
        guard let brandIDRaw = export.brandIDRaw else {
            throw BackupRestoreError.invalidFormat("A can is missing its stable brand ID.")
        }
        can.backupID = export.id ?? can.backupID
        if let createdAt = export.createdAt { can.createdAt = createdAt }
        if let updatedAt = export.updatedAt { can.updatedAt = updatedAt }
        if let revision = export.revision { can.revision = revision }
        can.brandIDRaw = brandIDRaw
        can.catalogueDrinkIDRaw = export.catalogueDrinkIDRaw
        can.aliases = export.aliases
        can.manuallyStoredBarcodes = export.manuallyStoredBarcodes
        can.name = export.name.trimmingCharacters(in: .whitespacesAndNewlines)
        can.statusRaw = export.status
        can.buyAgainRaw = export.buyAgain ?? (export.status == "Drank" ? "Unsure" : nil)
        can.notes = export.notes
        can.story = export.story
        can.hasStory = export.hasStory
        can.hasTexture = export.hasTexture
        can.rating = export.rating
        can.tasteRating = export.tasteRating
        can.canDesignRating = export.canDesignRating
        can.chaosRating = export.chaosRating
        can.emotionalAttachmentRating = export.emotionalAttachmentRating
        if can.replacePhotoData(with: photoData), invalidatesThumbnail {
            ThumbnailCache.invalidate(for: can.persistentModelID)
        }
        if let photoRevision = export.photoRevision { can.photoRevision = photoRevision }
        can.dateAdded = export.dateAdded
        can.dateBought = export.dateBought
        can.dateDrank = export.dateDrank
        can.customPrice = export.customPrice
        can.customCaffeineMilligrams = export.customCaffeineMilligrams
        can.customTaurineMilligrams = export.customTaurineMilligrams
        can.customSugarGrams = export.customSugarGrams
        can.customSizeMilliliters = export.customSizeMilliliters
        can.isFavourite = export.isFavourite
        can.shelfNames = export.shelfNames
        can.contextTags = export.contextTags
        can.occasionTagRaw = export.occasionTag
        can.moodTagRaw = export.moodTag
        can.occasionTags = uniqueContextValues(export.occasionTags)
        can.moodTags = uniqueContextValues(export.moodTags)
        can.temperatureRaw = export.temperature
        can.sizeRaw = export.size ?? "500ml"
        can.flavourTagRecords = export.flavourTags.map {
            tagState.findOrCreate(name: $0, kindRaw: "flavour", brandIDRaw: brandIDRaw)
        }
        can.editionTagRecords = export.editionTags.map {
            tagState.findOrCreate(name: $0, kindRaw: "edition", brandIDRaw: brandIDRaw)
        }
        can.specialTagRecords = export.specialTags.map {
            tagState.findOrCreate(name: $0, kindRaw: "special", brandIDRaw: nil)
        }
        // Status normalisation is expressed in raw persisted values so this worker never reaches
        // UI-facing enum metadata from its background executor.
        if export.status == "Drank" || export.status == "Bought", can.dateBought == nil {
            can.dateBought = can.dateAdded
        }
    }

    nonisolated private static func uniqueContextValues(_ values: [String]) -> [String] {
        var seen: Set<String> = []
        return values.compactMap { value in
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            return seen.insert(trimmed.localizedLowercase).inserted ? trimmed : nil
        }
    }

    nonisolated private static func replacementDeletions(
        for plan: BackupRestoreCommitPlan,
        context: ModelContext,
        existingCans: [Can],
        existingTags: [Tag]
    ) throws -> (
        cans: [Can],
        tags: [Tag],
        packs: [ExpeditionPack],
        associations: [GlobalDrinkAssociation]
    ) {
        let incomingCanIDs = Set(plan.export.cans.compactMap(\.syncID))
        let incomingTagIDs = Set(plan.export.tagNutrition.compactMap(\.syncID))
        let incomingPackIDs = Set(plan.export.expeditions?.packs.map(\.instanceID) ?? [])
        let incomingAssociationIDs = Set(
            plan.export.expeditions?.associations.compactMap(\.syncID) ?? []
        )
        let selectedBrandIDRaw = plan.scope.selectedBrandIDRaw
        func isInScope(brandIDRaw: String?) -> Bool {
            switch plan.scope.kind {
            case .completeApp: true
            case .selectedBrand: brandIDRaw == selectedBrandIDRaw
            case .preferencesOnly: false
            }
        }

        return (
            cans: existingCans.filter {
                isInScope(brandIDRaw: $0.brandIDRaw)
                    && !incomingCanIDs.contains($0.syncID)
            },
            tags: existingTags.filter {
                isInScope(brandIDRaw: $0.brandIDRaw)
                    && (plan.scope.kind == .completeApp || $0.kindRaw != "special")
                    && !incomingTagIDs.contains($0.syncID)
            },
            packs: try context.fetch(FetchDescriptor<ExpeditionPack>()).filter {
                isInScope(brandIDRaw: $0.brandIDRaw)
                    && !incomingPackIDs.contains($0.syncID)
            },
            associations: try context.fetch(
                FetchDescriptor<GlobalDrinkAssociation>()
            ).filter {
                isInScope(brandIDRaw: $0.brandIDRaw)
                    && !incomingAssociationIDs.contains($0.syncID)
            }
        )
    }

    @MainActor
    private static func expeditionPayload(
        for analysis: BackupRestoreAnalysis,
        replacingExpeditionPackIDs: Set<UUID>,
        mode: BackupRestoreMode
    ) -> ExpeditionBackupPayload? {
        guard var expeditions = analysis.export.expeditions else { return nil }
        let conflictIDs = Set(analysis.expeditionPackConflicts.map(\.id))
        let effectivePackIDs = mode == .replace
            ? conflictIDs
            : replacingExpeditionPackIDs
        // Exact packs and skipped conflicts keep their healthy local rows. New packs and
        // explicitly selected same-brand replacements are the only pack bodies restored.
        expeditions.packs.removeAll { incoming in
            if analysis.exactExpeditionPackIDs.contains(incoming.instanceID) { return true }
            if conflictIDs.contains(incoming.instanceID) {
                return !effectivePackIDs.contains(incoming.instanceID)
            }
            return false
        }
        let skippedConflictIDs = conflictIDs.subtracting(effectivePackIDs)
        if var activeByBrand = expeditions.activePackInstanceIDsByBrand {
            activeByBrand = activeByBrand.filter { !skippedConflictIDs.contains($0.value) }
            expeditions.activePackInstanceIDsByBrand = activeByBrand
        }
        if expeditions.activePackInstanceID.map(skippedConflictIDs.contains) == true {
            expeditions.activePackInstanceID = nil
        }
        return expeditions
    }

    @MainActor
    private static func deleteRecordsAbsentFromReplacement(
        _ analysis: BackupRestoreAnalysis,
        context: ModelContext
    ) throws {
        let incomingCanIDs = Set(analysis.export.cans.compactMap(\.syncID))
        let incomingTagIDs = Set(analysis.export.tagNutrition.compactMap(\.syncID))
        let incomingPackIDs = Set(analysis.export.expeditions?.packs.map(\.instanceID) ?? [])
        let incomingAssociationIDs = Set(
            analysis.export.expeditions?.associations.compactMap(\.syncID) ?? []
        )
        let selectedBrandIDRaw = analysis.scope.selectedBrandIDRaw

        func isInScope(brandIDRaw: String?) -> Bool {
            switch analysis.scope.kind {
            case .completeApp:
                return true
            case .selectedBrand:
                return brandIDRaw == selectedBrandIDRaw
            case .preferencesOnly:
                return false
            }
        }

        // Deleting from the managed context intentionally creates CloudKit deletions. The caller
        // must first create a verified local recovery checkpoint and obtain destructive consent.
        for can in try context.fetch(FetchDescriptor<Can>())
        where isInScope(brandIDRaw: can.brandIDRaw) && !incomingCanIDs.contains(can.syncID) {
            try applyPreparedPhotoGallery([], ownerCanSyncID: can.syncID, context: context)
            try deleteVoiceNoteRows(for: can.syncID, context: context)
            context.delete(can)
        }
        for tag in try context.fetch(FetchDescriptor<Tag>())
        where isInScope(brandIDRaw: tag.brandIDRaw)
            && (analysis.scope.kind == .completeApp || tag.kind != .special)
            && !incomingTagIDs.contains(tag.syncID) {
            context.delete(tag)
        }
        for pack in try context.fetch(FetchDescriptor<ExpeditionPack>())
        where isInScope(brandIDRaw: pack.brandIDRaw) && !incomingPackIDs.contains(pack.syncID) {
            context.delete(pack)
        }
        for association in try context.fetch(FetchDescriptor<GlobalDrinkAssociation>())
        where isInScope(brandIDRaw: association.brandIDRaw)
            && !incomingAssociationIDs.contains(association.syncID) {
            context.delete(association)
        }
    }

    private static func parseBackupArchive(
        at url: URL
    ) throws -> (
        export: CollectionExport,
        entries: [String: Data]
    ) {
        // A ZIP container is the provenance boundary for current backups. Raw JSON is rejected
        // before decoding even if its shape is
        // similar to collection.json.
        guard url.pathExtension.localizedCaseInsensitiveCompare("zip") == .orderedSame else {
            throw BackupRestoreError.unsupportedBackup(
                "Select a Sipped v13 through v19 ZIP backup. JSON and older collection files are no longer supported."
            )
        }
        if let fileSize = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
           fileSize > StoredZipArchive.maximumArchiveSize {
            throw BackupRestoreError.invalidFormat("The ZIP backup is too large.")
        }
        let fileData: Data
        do { fileData = try Data(contentsOf: url) }
        catch { throw BackupRestoreError.unreadableFile }

        let entries: [String: Data]
        let exportData: Data
        do {
            entries = try StoredZipArchive.readEntries(
                from: fileData,
                cancellationCheck: { try Task.checkCancellation() }
            )
            guard let jsonData = entries["collection.json"] else {
                throw BackupRestoreError.missingCollectionJSON
            }
            exportData = jsonData
        } catch let error as BackupRestoreError {
            throw error
        } catch is CancellationError {
            // Cancellation is an expected control-flow result, not evidence of a corrupt ZIP.
            throw CancellationError()
        } catch {
            throw BackupRestoreError.invalidFormat(error.localizedDescription)
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let export: CollectionExport
        do { export = try decoder.decode(CollectionExport.self, from: exportData) }
        catch {
            // DecodingError descriptions include implementation detail and can echo arbitrary
            // archive content. Convert them to a concise, safe location the person can act on.
            throw BackupRestoreError.invalidFormat(
                formattedDecodingFailure(error, archiveMember: "collection.json")
            )
        }

        guard CollectionExporter.readableVersions.contains(export.version) else {
            throw BackupRestoreError.unsupportedBackup(
                "Version \(export.version) cannot be restored. Sipped restores versions 13 through 19 ZIP backups."
            )
        }
        return (export, entries)
    }

    private static func formattedDecodingFailure(
        _ error: Error,
        archiveMember: String
    ) -> String {
        let member = safeArchiveMemberName(archiveMember)
        guard let decodingError = error as? DecodingError else {
            return "\(member) could not be read as a Sipped backup."
        }

        let codingPath: [CodingKey]
        let issue: String
        switch decodingError {
        case .dataCorrupted(let context):
            codingPath = context.codingPath
            issue = "contains invalid data"
        case .keyNotFound(let key, let context):
            codingPath = context.codingPath + [key]
            issue = "is missing required data"
        case .typeMismatch(_, let context):
            codingPath = context.codingPath
            issue = "contains a value of the wrong type"
        case .valueNotFound(_, let context):
            codingPath = context.codingPath
            issue = "contains a missing required value"
        @unknown default:
            return "\(member) could not be read as a Sipped backup."
        }

        let path = safeCodingPath(codingPath)
        let record = codingPath.compactMap(\.intValue).first.map { " (record \($0 + 1))" } ?? ""
        return "\(member) \(issue) at \(path)\(record)."
    }

    private static func safeArchiveMemberName(_ archiveMember: String) -> String {
        // The member is supplied by this importer, but retain only a known safe filename in case
        // a future caller passes an archive path with unexpected or user-controlled segments.
        URL(fileURLWithPath: archiveMember).lastPathComponent == "collection.json"
            ? "collection.json"
            : "the collection data"
    }

    private static func safeCodingPath(_ codingPath: [CodingKey]) -> String {
        guard !codingPath.isEmpty else { return "the backup root" }
        let components = codingPath.map { key -> String in
            if let index = key.intValue { return "[\(index)]" }
            let safeName = key.stringValue.filter { character in
                character.isLetter || character.isNumber || character == "_"
            }
            return safeName.isEmpty ? "field" : safeName
        }
        return components.reduce(into: "") { path, component in
            path += component.hasPrefix("[") || path.isEmpty ? component : ".\(component)"
        }
    }

    private static func isExactDuplicate(
        existing: CollectionExporter.CanSnapshot,
        incoming: CanExport,
        photoData: Data?,
        photoGallery: [PreparedCanPhotoAttachment]
    ) -> Bool {
        let existingExport = CollectionExporter.canExport(
            for: existing,
            includeInlinePhoto: true
        )
        var comparableExisting = existingExport
        // Presence of the v17 field selects gallery-aware equality; older versions continue to
        // compare only their established primary-photo contract.
        comparableExisting.photos = incoming.photos == nil ? nil : []
        if incoming.syncID == nil {
            // A v13 archive predates V4 mutation metadata. Ignore only those absent successor
            // fields so a legacy archive exported from the same values remains an exact match.
            comparableExisting.syncID = nil
            comparableExisting.createdAt = nil
            comparableExisting.updatedAt = nil
            comparableExisting.revision = nil
            comparableExisting.photoRevision = nil
        }
        var existingGallery = existing.photos.map {
            PreparedCanPhotoAttachment(
                syncID: $0.syncID,
                revision: $0.revision,
                order: $0.order,
                isPrimary: $0.isPrimary,
                createdAt: $0.createdAt,
                updatedAt: $0.updatedAt,
                mutationRevision: $0.mutationRevision,
                data: $0.data
            )
        }
        if existingGallery.isEmpty, let legacyPhotoData = existing.photoData {
            // Callers that have not yet queried V8 attachments still provide the established
            // mirrored primary cache. Reconstruct its deterministic migration row so re-importing
            // a freshly written v17 backup remains an exact no-op during the upgrade boundary.
            existingGallery = [PreparedCanPhotoAttachment(
                syncID: CanPhotoGalleryStore.legacyIdentity(canSyncID: existing.syncID),
                revision: existing.photoRevision,
                order: 0,
                isPrimary: true,
                createdAt: existing.createdAt,
                updatedAt: existing.updatedAt,
                mutationRevision: existing.revision,
                data: legacyPhotoData
            )]
        }
        return canonicalised(
            comparableExisting,
            photoData: existing.photoData,
            photoGallery: existingGallery
        ) == canonicalised(incoming, photoData: photoData, photoGallery: photoGallery)
    }

    private static func analyseExpeditionPacks(
        _ incomingPacks: [ExpeditionPackBackup],
        existingPacks: [BackupRestoreExistingExpeditionPackSnapshot]
    ) throws -> (conflicts: [PreparedExpeditionPackRestoreConflict], exactIDs: Set<UUID>) {
        let existingByID = Dictionary(grouping: existingPacks, by: { $0.value.instanceID })
        var seenIncomingIDs: Set<UUID> = []
        var conflicts: [PreparedExpeditionPackRestoreConflict] = []
        var exactIDs: Set<UUID> = []

        for incoming in incomingPacks {
            guard seenIncomingIDs.insert(incoming.instanceID).inserted else {
                throw BackupRestoreError.invalidFormat(
                    "The backup contains the same expedition pack identity more than once."
                )
            }
            guard let matches = existingByID[incoming.instanceID] else { continue }
            guard matches.count == 1, let existing = matches.first else {
                throw BackupRestoreError.invalidFormat(
                    "An expedition pack ID matches more than one local pack and requires recovery."
                )
            }
            guard existing.value.brandIDRaw == incoming.brandIDRaw else {
                throw BackupRestoreError.invalidFormat(
                    "An expedition pack ID conflicts with an existing pack in another brand."
                )
            }
            if isExactExpeditionPack(existing: existing.value, incoming: incoming) {
                exactIDs.insert(incoming.instanceID)
            } else {
                conflicts.append(PreparedExpeditionPackRestoreConflict(
                    id: incoming.instanceID,
                    existingToken: existing.token,
                    incoming: incoming
                ))
            }
        }
        return (conflicts, exactIDs)
    }

    private static func isExactExpeditionPack(
        existing: ExpeditionPackBackup,
        incoming: ExpeditionPackBackup
    ) -> Bool {
        var existingBackup = existing
        var incomingBackup = incoming
        existingBackup.lastUpdated = archivePrecision(existingBackup.lastUpdated)
        existingBackup.importedAt = archivePrecision(existingBackup.importedAt)
        incomingBackup.lastUpdated = archivePrecision(incomingBackup.lastUpdated)
        incomingBackup.importedAt = archivePrecision(incomingBackup.importedAt)
        existingBackup.items.sort(by: expeditionItemPrecedes)
        incomingBackup.items.sort(by: expeditionItemPrecedes)
        return existingBackup == incomingBackup
    }

    nonisolated private static func expeditionItemPrecedes(
        _ lhs: ExpeditionItemBackup,
        _ rhs: ExpeditionItemBackup
    ) -> Bool {
        if lhs.originalOrder != rhs.originalOrder { return lhs.originalOrder < rhs.originalOrder }
        return lhs.itemID < rhs.itemID
    }

    private static func canonicalised(
        _ source: CanExport,
        photoData: Data?,
        photoGallery: [PreparedCanPhotoAttachment] = []
    ) -> CanExport {
        var value = source
        // Relationship order is an implementation detail, while every user-visible value and
        // image byte remains part of equality. Nil/empty metadata is deliberately kept distinct.
        value.flavourTags.sort()
        value.editionTags.sort()
        value.specialTags.sort()
        value.shelfNames.sort()
        value.contextTags.sort()
        value.occasionTags.sort()
        value.moodTags.sort()
        value.aliases?.sort()
        value.manuallyStoredBarcodes?.sort()
        value.photoFilename = nil
        value.photoBase64 = photoData?.base64EncodedString()
        if source.photos != nil {
            value.photos = photoGallery.sorted { $0.order < $1.order }.map {
                CanPhotoAttachmentExport(
                    syncID: $0.syncID,
                    revision: $0.revision,
                    order: $0.order,
                    isPrimary: $0.isPrimary,
                    createdAt: archivePrecision($0.createdAt),
                    updatedAt: archivePrecision($0.updatedAt),
                    mutationRevision: $0.mutationRevision,
                    filename: nil,
                    base64: $0.data.base64EncodedString()
                )
            }
        }
        // V1-V13 ISO-8601 dates are stored at whole-second precision. Normalising the live value
        // prevents a record exported by this device from appearing changed solely due to a lost
        // subsecond component when the same archive is read back.
        value.dateAdded = archivePrecision(value.dateAdded)
        value.dateBought = value.dateBought.map(archivePrecision)
        value.dateDrank = value.dateDrank.map(archivePrecision)
        value.createdAt = value.createdAt.map(archivePrecision)
        value.updatedAt = value.updatedAt.map(archivePrecision)
        return value
    }

    nonisolated private static func archivePrecision(_ date: Date) -> Date {
        Date(timeIntervalSince1970: floor(date.timeIntervalSince1970))
    }

    private static func validateScopeConsistency(
        export: CollectionExport,
        scope: BackupExportScope
    ) throws {
        switch scope.kind {
        case .preferencesOnly:
            guard export.cans.isEmpty,
                  export.tagNutrition.isEmpty,
                  export.expeditions?.packs.isEmpty ?? true,
                  export.expeditions?.associations.isEmpty ?? true,
                  export.packagingVariants?.families.isEmpty ?? true,
                  export.packagingVariants?.variants.isEmpty ?? true,
                  export.packagingVariants?.links.isEmpty ?? true,
                  export.achievementNotificationHistory == nil,
                  export.personalisation != nil else {
                throw BackupRestoreError.invalidFormat(
                    "A preferences-only backup contains collection or history data."
                )
            }
        case .completeApp:
            return
        case .selectedBrand:
            guard let selectedBrandIDRaw = scope.selectedBrandIDRaw else {
                throw BackupRestoreError.invalidFormat("A selected-brand backup has no brand ID.")
            }
            guard export.cans.allSatisfy({ $0.brandIDRaw == selectedBrandIDRaw }) else {
                throw BackupRestoreError.invalidFormat("A selected-brand backup contains another brand.")
            }
            guard export.tagNutrition.allSatisfy({ tag in
                tag.kind == TagKind.special.rawValue
                    ? tag.brandIDRaw == nil
                    : tag.brandIDRaw == selectedBrandIDRaw
            }) else {
                throw BackupRestoreError.invalidFormat("A selected-brand backup contains an invalid tag scope.")
            }
            if let expeditions = export.expeditions {
                guard expeditions.packs.allSatisfy({ $0.brandIDRaw == selectedBrandIDRaw }),
                      expeditions.associations.allSatisfy({ $0.brandIDRaw == selectedBrandIDRaw }) else {
                    throw BackupRestoreError.invalidFormat(
                        "A selected-brand backup contains another brand's expedition data."
                    )
                }
            }
            if let packaging = export.packagingVariants {
                guard packaging.families.allSatisfy({
                    $0.brandIDRaw == selectedBrandIDRaw
                }), packaging.variants.allSatisfy({
                    $0.brandIDRaw == selectedBrandIDRaw
                }), packaging.links.allSatisfy({
                    $0.brandIDRaw == selectedBrandIDRaw
                }) else {
                    throw BackupRestoreError.invalidFormat(
                        "A selected-brand backup contains another brand's packaging data."
                    )
                }
            }
            if let history = export.achievementNotificationHistory {
                guard history.handledIdentities.allSatisfy({ identity in
                    identity.scopeRaw == AchievementNotificationIdentity.brandScopeRawValue
                        && identity.brandIDRaw == selectedBrandIDRaw
                }) else {
                    throw BackupRestoreError.invalidFormat(
                        "A selected-brand backup contains global or another brand's history."
                    )
                }
            }
            if let preferences = export.personalisation?.brandPreferences {
                guard preferences.brands.allSatisfy({ $0.brandIDRaw == selectedBrandIDRaw }) else {
                    throw BackupRestoreError.invalidFormat(
                        "A selected-brand backup contains another brand's preferences."
                    )
                }
            }
            if let layout = export.personalisation?.fridgeLayout {
                guard layout.placements.allSatisfy({ $0.brandIDRaw == selectedBrandIDRaw }) else {
                    throw BackupRestoreError.invalidFormat(
                        "A selected-brand backup contains another brand's fridge placement."
                    )
                }
            }
            guard export.personalisation?.appSettings == nil else {
                throw BackupRestoreError.invalidFormat(
                    "A selected-brand backup contains global app settings."
                )
            }
        }
    }

    @MainActor
    private static func buildCan(
        _ export: CanExport,
        photoData: Data?,
        tagResolver: (String, TagKind, String?) -> Tag
    ) throws -> Can {
        let status = try status(from: export.status)
        guard let brandIDRaw = export.brandIDRaw else {
            throw BackupRestoreError.invalidFormat("A can is missing its stable brand ID.")
        }
        guard let backupID = export.id else {
            throw BackupRestoreError.invalidFormat("A can is missing its stable ID.")
        }
        let can = Can(
            syncID: export.syncID ?? UUID(),
            name: export.name.trimmingCharacters(in: .whitespacesAndNewlines),
            backupID: backupID,
            createdAt: export.createdAt,
            updatedAt: export.updatedAt,
            revision: export.revision ?? 0,
            brandIDRaw: brandIDRaw,
            catalogueDrinkIDRaw: export.catalogueDrinkIDRaw,
            aliases: export.aliases,
            manuallyStoredBarcodes: export.manuallyStoredBarcodes,
            status: status,
            buyAgain: try buyAgain(from: export.buyAgain, status: status),
            notes: export.notes,
            story: export.story,
            hasStory: export.hasStory,
            hasTexture: export.hasTexture,
            rating: export.rating,
            tasteRating: export.tasteRating,
            canDesignRating: export.canDesignRating,
            chaosRating: export.chaosRating,
            emotionalAttachmentRating: export.emotionalAttachmentRating,
            photoData: photoData,
            photoRevision: export.photoRevision ?? UUID(),
            dateAdded: export.dateAdded,
            dateBought: export.dateBought,
            dateDrank: export.dateDrank,
            customPrice: export.customPrice,
            customCaffeineMilligrams: export.customCaffeineMilligrams,
            customTaurineMilligrams: export.customTaurineMilligrams,
            customSugarGrams: export.customSugarGrams,
            customSizeMilliliters: export.customSizeMilliliters,
            isFavourite: export.isFavourite,
            shelfNames: export.shelfNames,
            contextTags: export.contextTags,
            occasionTag: try occasion(from: export.occasionTag),
            moodTag: try mood(from: export.moodTag),
            occasionTags: export.occasionTags,
            moodTags: export.moodTags,
            temperature: try temperature(from: export.temperature, status: status),
            size: try size(from: export.size),
            flavourTags: export.flavourTags.map { tagResolver($0, .flavour, brandIDRaw) },
            editionTags: export.editionTags.map { tagResolver($0, .edition, brandIDRaw) },
            specialTags: export.specialTags.map { tagResolver($0, .special, nil) }
        )
        can.normalizeForStatus()
        return can
    }

    @MainActor
    private static func applyExport(
        _ export: CanExport,
        photoData: Data?,
        to can: Can,
        tagResolver: (String, TagKind, String?) -> Tag
    ) throws {
        let status = try status(from: export.status)
        guard let brandIDRaw = export.brandIDRaw else {
            throw BackupRestoreError.invalidFormat("A can is missing its stable brand ID.")
        }
        can.backupID = export.id ?? can.backupID
        // syncID is immutable and the analysis matched this exact V14 row before replacement.
        // Mutation metadata is restored verbatim so another device can reconcile idempotently.
        if let createdAt = export.createdAt { can.createdAt = createdAt }
        if let updatedAt = export.updatedAt { can.updatedAt = updatedAt }
        if let revision = export.revision { can.revision = revision }
        can.brandIDRaw = brandIDRaw
        can.catalogueDrinkIDRaw = export.catalogueDrinkIDRaw
        can.aliases = export.aliases
        can.manuallyStoredBarcodes = export.manuallyStoredBarcodes
        can.name = export.name.trimmingCharacters(in: .whitespacesAndNewlines)
        can.status = status
        can.buyAgain = try buyAgain(from: export.buyAgain, status: status)
        can.notes = export.notes
        can.story = export.story
        can.hasStory = export.hasStory
        can.hasTexture = export.hasTexture
        can.rating = export.rating
        can.tasteRating = export.tasteRating
        can.canDesignRating = export.canDesignRating
        can.chaosRating = export.chaosRating
        can.emotionalAttachmentRating = export.emotionalAttachmentRating
        if can.replacePhotoData(with: photoData) {
            // Restored replacements receive a fresh cache revision and discard obsolete variants.
            ThumbnailCache.invalidate(for: can.persistentModelID)
        }
        if let photoRevision = export.photoRevision { can.photoRevision = photoRevision }
        can.dateAdded = export.dateAdded
        can.dateBought = export.dateBought
        can.dateDrank = export.dateDrank
        can.customPrice = export.customPrice
        can.customCaffeineMilligrams = export.customCaffeineMilligrams
        can.customTaurineMilligrams = export.customTaurineMilligrams
        can.customSugarGrams = export.customSugarGrams
        can.customSizeMilliliters = export.customSizeMilliliters
        can.isFavourite = export.isFavourite
        can.displayShelfNames = export.shelfNames
        can.displayContextTags = export.contextTags
        can.occasionTag = try occasion(from: export.occasionTag)
        can.moodTag = try mood(from: export.moodTag)
        can.displayOccasionTags = export.occasionTags
        can.displayMoodTags = export.moodTags
        can.temperature = try temperature(from: export.temperature, status: status)
        can.displaySize = try size(from: export.size)
        can.flavourTags = export.flavourTags.map { tagResolver($0, .flavour, brandIDRaw) }
        can.editionTags = export.editionTags.map { tagResolver($0, .edition, brandIDRaw) }
        can.specialTags = export.specialTags.map { tagResolver($0, .special, nil) }
        can.normalizeForStatus()
    }

    private static func applyCurrentBackupBrandIdentity(to export: inout CollectionExport) {
        guard var expeditions = export.expeditions else { return }
        for packIndex in expeditions.packs.indices {
            for itemIndex in expeditions.packs[packIndex].items.indices {
                if expeditions.packs[packIndex].items[itemIndex].brandIDRaw == nil {
                    // Some current v13 backups can contain V1 expedition rows preserved by the V2
                    // migration. Their exact historical global-key prefix is sufficient identity
                    // evidence even though the enclosing current backup is no longer version 12.
                    let key = expeditions.packs[packIndex].items[itemIndex].globalDrinkKey
                    expeditions.packs[packIndex].items[itemIndex].brandIDRaw =
                        LegacyBrandCompatibility.provenBrandID(fromGlobalDrinkKey: key)?.rawValue
                }
            }

            if expeditions.packs[packIndex].brandIDRaw == nil {
                let itemBrands = expeditions.packs[packIndex].items.map(\.brandIDRaw)
                let provenBrands = Set(itemBrands.compactMap { $0 })
                // Empty, mixed-brand and partially unproven packs keep nil rather than borrowing
                // identity from the pack title, country or old display-brand strings.
                if !itemBrands.isEmpty, itemBrands.allSatisfy({ $0 != nil }), provenBrands.count == 1 {
                    expeditions.packs[packIndex].brandIDRaw = provenBrands.first
                }
            }
        }
        for index in expeditions.associations.indices where expeditions.associations[index].brandIDRaw == nil {
            let key = expeditions.associations[index].globalDrinkKey
            expeditions.associations[index].brandIDRaw =
                LegacyBrandCompatibility.provenBrandID(fromGlobalDrinkKey: key)?.rawValue
        }
        export.expeditions = expeditions
    }

    private static func validateOptionalBrandID(_ rawValue: String?, field: String) throws {
        guard let rawValue else { return }
        // Unknown raw values are accepted byte-for-byte; only an empty identifier is unusable.
        guard !rawValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw BackupRestoreError.invalidFormat("A \(field) contains an empty brand ID.")
        }
    }

    private static func validateExpeditionBrandIDs(
        _ payload: ExpeditionBackupPayload?,
        requiresExplicitBrandIDs: Bool,
        backupVersion: Int,
        cans: [CanExport]
    ) throws {
        guard let payload else { return }
        // Build duplicate-preserving identity groups once. Every association previously scanned
        // the complete archive, turning a large restore's ownership validation quadratic.
        let cansBySyncID = Dictionary(grouping: cans, by: \.syncID)
        let cansByBackupID = Dictionary(grouping: cans, by: \.id)

        // V15 keeps the local owner in brandIDRaw while the structured key carries portable source
        // provenance. These inverse maps enforce the durable one-to-one assignment without adding
        // another field to the backup document.
        var ownerBySourceBrandIDRaw: [String: String] = [:]
        var sourceByOwnerBrandIDRaw: [String: String] = [:]

        for pack in payload.packs {
            if backupVersion >= 14,
               pack.createdAt == nil || pack.updatedAt == nil || pack.revision == nil {
                throw BackupRestoreError.invalidFormat(
                    "A version \(backupVersion) expedition pack is missing mutation metadata."
                )
            }
            try validateOptionalBrandID(pack.brandIDRaw, field: "pack")
            if requiresExplicitBrandIDs, pack.brandIDRaw == nil {
                throw BackupRestoreError.invalidFormat(
                    "A scoped expedition pack is missing its brand ID."
                )
            }

            var packSourceBrandIDs: Set<String> = []
            for item in pack.items {
                if backupVersion >= 14,
                   item.syncID == nil || item.createdAt == nil
                    || item.updatedAt == nil || item.revision == nil {
                    throw BackupRestoreError.invalidFormat(
                        "A version \(backupVersion) expedition item is missing its stable sync identity."
                    )
                }
                try validateOptionalBrandID(item.brandIDRaw, field: "expedition item")
                if requiresExplicitBrandIDs, item.brandIDRaw == nil {
                    throw BackupRestoreError.invalidFormat(
                        "A scoped expedition item is missing its brand ID."
                    )
                }
                if let packBrandIDRaw = pack.brandIDRaw,
                   let itemBrandIDRaw = item.brandIDRaw,
                   packBrandIDRaw != itemBrandIDRaw {
                    // Every backup version scopes the item to its enclosing local pack owner.
                    throw BackupRestoreError.invalidFormat(
                        "An expedition pack brand does not match one of its item brands."
                    )
                }

                if backupVersion >= 15 {
                    guard let sourceBrandIDRaw = expeditionSourceBrandIDRaw(
                        from: item.globalDrinkKey
                    ) else {
                        throw BackupRestoreError.invalidFormat(
                            "A version 15 expedition item has no valid source brand in its global drink key."
                        )
                    }
                    packSourceBrandIDs.insert(sourceBrandIDRaw)
                } else {
                    // V13/v14 used brandIDRaw for both ownership and structured-key provenance.
                    try validateStructuredKeyBrand(
                        globalDrinkKey: item.globalDrinkKey,
                        explicitBrandIDRaw: item.brandIDRaw,
                        field: "expedition item"
                    )
                }
            }

            if backupVersion >= 15 {
                guard let ownerBrandIDRaw = pack.brandIDRaw else { continue }
                guard let sourceBrandIDRaw = packSourceBrandIDs.first,
                      packSourceBrandIDs.count == 1 else {
                    let detail = packSourceBrandIDs.isEmpty
                        ? "has no items from which to prove its source brand"
                        : "contains more than one source brand"
                    throw BackupRestoreError.invalidFormat(
                        "A version 15 expedition pack \(detail)."
                    )
                }
                try registerExpeditionBrandPairing(
                    sourceBrandIDRaw: sourceBrandIDRaw,
                    ownerBrandIDRaw: ownerBrandIDRaw,
                    ownerBySourceBrandIDRaw: &ownerBySourceBrandIDRaw,
                    sourceByOwnerBrandIDRaw: &sourceByOwnerBrandIDRaw
                )
            }
        }

        for association in payload.associations {
            if backupVersion >= 14,
               association.syncID == nil || association.createdAt == nil
                || association.revision == nil {
                throw BackupRestoreError.invalidFormat(
                    "A version \(backupVersion) drink association is missing its stable sync identity."
                )
            }
            try validateOptionalBrandID(association.brandIDRaw, field: "drink association")
            if requiresExplicitBrandIDs, association.brandIDRaw == nil {
                throw BackupRestoreError.invalidFormat(
                    "A scoped drink association is missing its brand ID."
                )
            }

            if backupVersion >= 15 {
                guard let ownerBrandIDRaw = association.brandIDRaw,
                      let sourceBrandIDRaw = expeditionSourceBrandIDRaw(
                        from: association.globalDrinkKey
                      ) else {
                    throw BackupRestoreError.invalidFormat(
                        "A version 15 drink association has no valid source brand in its global drink key."
                    )
                }
                try registerExpeditionBrandPairing(
                    sourceBrandIDRaw: sourceBrandIDRaw,
                    ownerBrandIDRaw: ownerBrandIDRaw,
                    ownerBySourceBrandIDRaw: &ownerBySourceBrandIDRaw,
                    sourceByOwnerBrandIDRaw: &sourceByOwnerBrandIDRaw
                )
                try validateAssociationTargetOwner(
                    association,
                    ownerBrandIDRaw: ownerBrandIDRaw,
                    cansBySyncID: cansBySyncID,
                    cansByBackupID: cansByBackupID
                )
            } else {
                try validateStructuredKeyBrand(
                    globalDrinkKey: association.globalDrinkKey,
                    explicitBrandIDRaw: association.brandIDRaw,
                    field: "drink association"
                )
            }
        }

        if let activeByBrand = payload.activePackInstanceIDsByBrand {
            for (brandIDRaw, instanceID) in activeByBrand {
                try validateOptionalBrandID(brandIDRaw, field: "active expedition selection")
                guard payload.packs.contains(where: {
                    $0.instanceID == instanceID && $0.brandIDRaw == brandIDRaw
                }) else {
                    throw BackupRestoreError.invalidFormat(
                        "An active expedition selection does not match its pack brand."
                    )
                }
            }
        }
    }

    private static func expeditionSourceBrandIDRaw(from globalDrinkKey: String) -> String? {
        guard let encodedBrandID = LegacyBrandCompatibility.structurallyEncodedBrandID(
            fromGlobalDrinkKey: globalDrinkKey
        ) else {
            return nil
        }
        // The original `monster:` keys and current `monster-energy:` keys are the only intentional
        // source alias. All other raw identifiers remain byte-exact and case-sensitive.
        return encodedBrandID.rawValue == "monster"
            ? BrandID.monsterEnergy.rawValue
            : encodedBrandID.rawValue
    }

    private static func validateExpeditionAssignmentsAgainstExistingStore(
        _ incoming: ExpeditionBackupPayload?,
        existingPacks: [ExpeditionPackBackup],
        existingAssociations: [ExpeditionAssociationBackup]
    ) throws {
        guard let incoming, !incoming.packs.isEmpty || !incoming.associations.isEmpty else { return }

        // Backup merge must respect an assignment already proven by either a local pack or a saved
        // link. Validate the combined ledger before preview so restore cannot create a conflict that
        // the ordinary importer would reject before mutation.
        var ownerBySourceBrandIDRaw: [String: String] = [:]
        var sourceByOwnerBrandIDRaw: [String: String] = [:]
        func register(sourceBrandIDRaw: String, ownerBrandIDRaw: String) throws {
            try registerExpeditionBrandPairing(
                sourceBrandIDRaw: sourceBrandIDRaw,
                ownerBrandIDRaw: ownerBrandIDRaw,
                ownerBySourceBrandIDRaw: &ownerBySourceBrandIDRaw,
                sourceByOwnerBrandIDRaw: &sourceByOwnerBrandIDRaw
            )
        }

        for pack in existingPacks {
            guard let ownerBrandIDRaw = pack.brandIDRaw,
                  !ownerBrandIDRaw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !pack.items.isEmpty,
                  pack.items.allSatisfy({ $0.brandIDRaw == ownerBrandIDRaw }) else {
                throw BackupRestoreError.invalidFormat(
                    "Stored expedition data contains an incomplete local owner assignment."
                )
            }
            let sourceBrandIDs = Set(pack.items.compactMap {
                expeditionSourceBrandIDRaw(from: $0.globalDrinkKey)
            })
            guard sourceBrandIDs.count == 1,
                  pack.items.allSatisfy({
                      expeditionSourceBrandIDRaw(from: $0.globalDrinkKey) != nil
                  }),
                  let sourceBrandIDRaw = sourceBrandIDs.first else {
                throw BackupRestoreError.invalidFormat(
                    "Stored expedition data contains an empty, mixed, or unproven source assignment."
                )
            }
            try register(
                sourceBrandIDRaw: sourceBrandIDRaw,
                ownerBrandIDRaw: ownerBrandIDRaw
            )
        }

        for association in existingAssociations {
            // Free-form repair links remain locally scoped but cannot prove portable source identity.
            guard let sourceBrandIDRaw = expeditionSourceBrandIDRaw(
                from: association.globalDrinkKey
            ) else { continue }
            guard let ownerBrandIDRaw = association.brandIDRaw,
                  !ownerBrandIDRaw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw BackupRestoreError.invalidFormat(
                    "Stored expedition links contain an incomplete local owner assignment."
                )
            }
            try register(
                sourceBrandIDRaw: sourceBrandIDRaw,
                ownerBrandIDRaw: ownerBrandIDRaw
            )
        }

        for pack in incoming.packs {
            guard let ownerBrandIDRaw = pack.brandIDRaw,
                  let sourceBrandIDRaw = pack.items.first.flatMap({
                      expeditionSourceBrandIDRaw(from: $0.globalDrinkKey)
                  }) else { continue }
            try register(
                sourceBrandIDRaw: sourceBrandIDRaw,
                ownerBrandIDRaw: ownerBrandIDRaw
            )
        }
        for association in incoming.associations {
            guard let ownerBrandIDRaw = association.brandIDRaw,
                  let sourceBrandIDRaw = expeditionSourceBrandIDRaw(
                      from: association.globalDrinkKey
                  ) else { continue }
            try register(
                sourceBrandIDRaw: sourceBrandIDRaw,
                ownerBrandIDRaw: ownerBrandIDRaw
            )
        }
    }

    private static func registerExpeditionBrandPairing(
        sourceBrandIDRaw: String,
        ownerBrandIDRaw: String,
        ownerBySourceBrandIDRaw: inout [String: String],
        sourceByOwnerBrandIDRaw: inout [String: String]
    ) throws {
        if let existingOwner = ownerBySourceBrandIDRaw[sourceBrandIDRaw],
           existingOwner != ownerBrandIDRaw {
            throw BackupRestoreError.invalidFormat(
                "An expedition source brand is assigned to more than one local owner."
            )
        }
        if let existingSource = sourceByOwnerBrandIDRaw[ownerBrandIDRaw],
           existingSource != sourceBrandIDRaw {
            throw BackupRestoreError.invalidFormat(
                "A local expedition owner is assigned to more than one source brand."
            )
        }
        ownerBySourceBrandIDRaw[sourceBrandIDRaw] = ownerBrandIDRaw
        sourceByOwnerBrandIDRaw[ownerBrandIDRaw] = sourceBrandIDRaw
    }

    private static func validateAssociationTargetOwner(
        _ association: ExpeditionAssociationBackup,
        ownerBrandIDRaw: String,
        cansBySyncID: [UUID?: [CanExport]],
        cansByBackupID: [UUID?: [CanExport]]
    ) throws {
        let targetCandidates: [CanExport]
        if let targetCanSyncID = association.targetCanSyncID {
            // V14+ sync identity is authoritative even if the legacy backup ID is duplicated.
            targetCandidates = cansBySyncID[targetCanSyncID] ?? []
        } else if let targetDrinkBackupID = association.targetDrinkBackupID {
            targetCandidates = cansByBackupID[targetDrinkBackupID] ?? []
        } else {
            targetCandidates = []
        }

        guard targetCandidates.isEmpty || targetCandidates.contains(where: {
            $0.brandIDRaw == ownerBrandIDRaw
        }) else {
            throw BackupRestoreError.invalidFormat(
                "A drink association owner does not match its target can owner."
            )
        }
    }

    private static func validateStructuredKeyBrand(
        globalDrinkKey: String,
        explicitBrandIDRaw: String?,
        field: String
    ) throws {
        if explicitBrandIDRaw == BrandID.monsterEnergy.rawValue,
           LegacyBrandCompatibility.provenBrandID(fromGlobalDrinkKey: globalDrinkKey) == .monsterEnergy {
            // `monster:` is the exact historical predecessor of `monster-energy:`. Once inferred,
            // compare it as the same stable brand without weakening validation for any other key.
            return
        }
        guard let keyBrand = LegacyBrandCompatibility.structurallyEncodedBrandID(
            fromGlobalDrinkKey: globalDrinkKey
        ), let explicitBrandIDRaw else {
            return
        }
        guard keyBrand.rawValue == explicitBrandIDRaw else {
            throw BackupRestoreError.invalidFormat(
                "An \(field) brand does not match its global drink key."
            )
        }
    }

    private static func validate(_ export: CanExport, requiresStableID: Bool, backupVersion: Int) throws {
        guard !export.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw BackupRestoreError.invalidFormat("A can has no name.")
        }
        guard !requiresStableID || export.id != nil else {
            throw BackupRestoreError.invalidFormat("A version \(backupVersion) can is missing its stable ID.")
        }
        // A v13 restore must never infer brand ownership from a drink's name or history. Reject the
        // record at the provenance boundary so callers receive a precise, actionable error.
        guard !requiresStableID || export.brandIDRaw != nil else {
            throw BackupRestoreError.invalidFormat("A version \(backupVersion) can is missing its stable brand ID.")
        }
        try validateOptionalBrandID(export.brandIDRaw, field: "can")
        if let catalogueDrinkIDRaw = export.catalogueDrinkIDRaw,
           catalogueDrinkIDRaw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw BackupRestoreError.invalidFormat("A can contains an empty catalogue drink ID.")
        }
        _ = try status(from: export.status)
        try validateOptionalRawValue(
            export.size,
            allowed: ["250ml", "500ml", "Mega Can"],
            field: "can size"
        )
        try validateOptionalRawValue(
            export.buyAgain,
            allowed: ["Would Buy Again", "Wouldn't Buy Again", "Unsure"],
            field: "buy-again value"
        )
        try validateOptionalRawValue(
            export.temperature,
            allowed: ["Cold", "Room Temp", "Iced"],
            field: "temperature"
        )
        try validateOptionalRawValue(
            export.occasionTag,
            allowed: [
                "study", "coding", "gaming", "travel", "tired", "treat", "work",
                "workout", "social", "relaxing"
            ],
            field: "occasion"
        )
        try validateOptionalRawValue(
            export.moodTag,
            allowed: [
                "excited", "sleepy", "focused", "stressed", "cosy", "chaotic", "calm",
                "bored", "celebratory"
            ],
            field: "mood"
        )
        guard export.customPrice.map({ $0.isFinite && $0 >= 0 }) ?? true else {
            throw BackupRestoreError.invalidFormat("A can contains an invalid custom price.")
        }
        for value in [export.rating, export.tasteRating, export.canDesignRating, export.chaosRating, export.emotionalAttachmentRating] {
            guard value.map({ $0.isFinite && (0...5).contains($0) }) ?? true else {
                throw BackupRestoreError.invalidFormat("A can contains a rating outside the 0 to 5 range.")
            }
        }
        try validateNutrition(export)
        guard export.customSizeMilliliters.map({ $0 > 0 }) ?? true else {
            throw BackupRestoreError.invalidFormat("A can contains an invalid custom size.")
        }
        // Empty relationship names cannot be repaired through the normal tag editor after restore.
        let relationshipNames = export.flavourTags + export.editionTags + export.specialTags
        guard relationshipNames.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
            throw BackupRestoreError.invalidFormat("A can contains a tag with no name.")
        }
        if backupVersion >= 14 {
            guard export.syncID != nil,
                  export.createdAt != nil,
                  export.updatedAt != nil,
                  export.revision != nil,
                  export.photoRevision != nil else {
                throw BackupRestoreError.invalidFormat(
                    "A version 14 can is missing its CloudKit sync identity or mutation metadata."
                )
            }
        }
        if backupVersion >= 17 {
            guard let photos = export.photos else {
                throw BackupRestoreError.invalidFormat(
                    "A version 17 can is missing its photo-gallery payload."
                )
            }
            guard photos.count <= CanPhotoGalleryPolicy.maximumPhotoCount else {
                throw BackupRestoreError.invalidFormat("A can contains more than 8 photos.")
            }
            guard Set(photos.map(\.syncID)).count == photos.count else {
                throw BackupRestoreError.invalidFormat("A can contains duplicate photo identities.")
            }
            guard photos.map(\.order).sorted() == Array(photos.indices) else {
                throw BackupRestoreError.invalidFormat("A can photo gallery has invalid ordering.")
            }
            let primaryCount = photos.count(where: \.isPrimary)
            guard primaryCount == (photos.isEmpty ? 0 : 1) else {
                throw BackupRestoreError.invalidFormat(
                    "A non-empty can photo gallery must contain exactly one primary photo."
                )
            }
            guard photos.allSatisfy({ $0.mutationRevision >= 0 && $0.updatedAt >= $0.createdAt }) else {
                throw BackupRestoreError.invalidFormat("A can photo contains invalid mutation metadata.")
            }
        }
        if backupVersion < 18, export.voiceNote != nil {
            throw BackupRestoreError.invalidFormat(
                "A version \(backupVersion) backup cannot contain a voice note."
            )
        }
        if let voiceNote = export.voiceNote {
            guard voiceNote.mutationRevision >= 0 else {
                throw BackupRestoreError.invalidFormat(
                    "A voice note contains invalid mutation metadata."
                )
            }
            if voiceNote.isRemoved {
                guard voiceNote.durationMilliseconds == 0 else {
                    throw BackupRestoreError.invalidFormat(
                        "A removed voice note contains a duration."
                    )
                }
            } else {
                guard voiceNote.durationMilliseconds > 0,
                      voiceNote.durationMilliseconds <= Int64(
                        (CanVoiceNotePolicy.maximumDuration * 1_000).rounded()
                      ) else {
                    throw BackupRestoreError.invalidFormat(
                        "A voice note has an invalid duration."
                    )
                }
            }
        }
    }

    private static func validate(
        _ tag: TagNutritionExport,
        backupVersion: Int
    ) throws {
        let kind = try tagKind(from: tag.kind)
        guard !tag.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw BackupRestoreError.invalidFormat("A tag has no name.")
        }
        try validateNutrition(tag)
        guard tag.completionTotal.map({ $0 > 0 }) ?? true else {
            throw BackupRestoreError.invalidFormat(
                "A tag contains an invalid completion total."
            )
        }
        try validateOptionalBrandID(tag.brandIDRaw, field: "tag")
        // Collection tags belong to a brand, while special tags remain globally scoped.
        if kind == .special, tag.brandIDRaw != nil {
            throw BackupRestoreError.invalidFormat(
                "A version 13 special tag must remain global."
            )
        }
        if kind != .special, tag.brandIDRaw == nil {
            throw BackupRestoreError.invalidFormat(
                "A version 13 flavour or edition tag is missing its brand scope."
            )
        }
        if backupVersion >= 14,
           tag.syncID == nil || tag.createdAt == nil
            || tag.updatedAt == nil || tag.revision == nil {
            throw BackupRestoreError.invalidFormat(
                "A version 14 tag is missing its CloudKit sync identity or mutation metadata."
            )
        }
    }

    // Drinks and detached Edition defaults share the manual-entry contract in every readable
    // backup version. Reject the whole import; never clamp or silently discard archive evidence.
    fileprivate static func validateNutrition(_ can: CanExport) throws {
        try validateNutrition(
            [(.caffeine, can.customCaffeineMilligrams), (.taurine, can.customTaurineMilligrams), (.sugar, can.customSugarGrams)],
            owner: "A can"
        )
    }

    fileprivate static func validateNutrition(_ tag: TagNutritionExport) throws {
        try validateNutrition(
            [(.caffeine, tag.caffeineMilligrams), (.taurine, tag.taurineMilligrams), (.sugar, tag.sugarGrams)],
            owner: "A tag"
        )
    }

    private static func validateNutrition(_ values: [(NutritionMetric, Int?)], owner: String) throws {
        for (metric, value) in values where !metric.isValid(value) {
            let reason = (value ?? 0) < 0 ? "negative nutrition value" : "nutrition value outside the supported range"
            throw BackupRestoreError.invalidFormat("\(owner) contains a \(reason). \(metric.inputMessage)")
        }
    }

    private static func validateOptionalRawValue(
        _ rawValue: String?,
        allowed: Set<String>,
        field: String
    ) throws {
        guard let rawValue, !allowed.contains(rawValue) else { return }
        throw BackupRestoreError.invalidFormat("Unknown \(field) '\(rawValue)'.")
    }

    private static func referencedPhotoData(for export: CanExport, entries: [String: Data]) throws -> Data? {
        if let filename = export.photoFilename {
            guard filename.hasPrefix("images/"),
                  !filename.contains(".."),
                  !filename.hasPrefix("/") else {
                throw BackupRestoreError.invalidFormat("A can contains an unsafe photo attachment path.")
            }
            guard let data = entries[filename] else {
                throw BackupRestoreError.invalidFormat("A can references a photo that is missing from the ZIP.")
            }
            return data
        }
        if let base64 = export.photoBase64 {
            guard let data = Data(base64Encoded: base64) else {
                throw BackupRestoreError.invalidFormat("A can contains invalid photo data.")
            }
            return data
        }
        return nil
    }

    private static func referencedPhotoGallery(
        for export: CanExport,
        entries: [String: Data]
    ) throws -> [PreparedCanPhotoAttachment] {
        guard let photos = export.photos else { return [] }
        return try photos.sorted { $0.order < $1.order }.map { photo in
            let data: Data
            if let filename = photo.filename {
                guard filename.hasPrefix("images/"),
                      !filename.contains(".."),
                      !filename.hasPrefix("/"),
                      let stored = entries[filename] else {
                    throw BackupRestoreError.invalidFormat(
                        "A can photo references a missing or unsafe ZIP attachment."
                    )
                }
                data = stored
            } else if let base64 = photo.base64, let inline = Data(base64Encoded: base64) {
                data = inline
            } else {
                throw BackupRestoreError.invalidFormat("A can photo has no readable image data.")
            }
            return PreparedCanPhotoAttachment(
                syncID: photo.syncID,
                revision: photo.revision,
                order: photo.order,
                isPrimary: photo.isPrimary,
                createdAt: photo.createdAt,
                updatedAt: photo.updatedAt,
                mutationRevision: photo.mutationRevision,
                data: data
            )
        }
    }

    private static func referencedVoiceNote(
        for export: CanExport,
        entries: [String: Data]
    ) throws -> CanVoiceNoteValue? {
        guard let note = export.voiceNote else { return nil }
        let data: Data?
        if let filename = note.filename {
            guard filename.hasPrefix("audio/"),
                  filename.hasSuffix(".m4a"),
                  !filename.contains(".."),
                  !filename.hasPrefix("/"),
                  let stored = entries[filename] else {
                throw BackupRestoreError.invalidFormat(
                    "A voice note references a missing or unsafe ZIP attachment."
                )
            }
            data = stored
        } else if let base64 = note.base64, let inline = Data(base64Encoded: base64) {
            data = inline
        } else {
            data = nil
        }

        if note.isRemoved {
            guard data == nil, note.durationMilliseconds == 0 else {
                throw BackupRestoreError.invalidFormat(
                    "A removed voice note still contains audio or a duration."
                )
            }
        } else {
            guard let data else {
                throw BackupRestoreError.invalidFormat("A voice note has no readable audio data.")
            }
            do {
                _ = try CanVoiceNotePolicy.validated(
                    data: data,
                    duration: TimeInterval(note.durationMilliseconds) / 1_000
                )
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw BackupRestoreError.invalidFormat(error.localizedDescription)
            }
        }
        return CanVoiceNoteValue(
            revision: note.revision,
            mutationRevision: note.mutationRevision,
            data: note.isRemoved ? nil : data,
            durationMilliseconds: note.isRemoved ? 0 : note.durationMilliseconds,
            isRemoved: note.isRemoved
        )
    }

    private static func status(from rawValue: String) throws -> CanStatus {
        guard let value = CanStatus(rawValue: rawValue) else {
            throw BackupRestoreError.invalidFormat("Unknown can status '\(rawValue)'.")
        }
        return value
    }

    private static func tagKind(from rawValue: String) throws -> TagKind {
        guard let value = TagKind(rawValue: rawValue) else {
            throw BackupRestoreError.invalidFormat("Unknown tag kind '\(rawValue)'.")
        }
        return value
    }

    @MainActor
    private static func size(from rawValue: String?) throws -> CanSize {
        guard let rawValue else { return .ml500 }
        guard let value = CanSize(rawValue: rawValue) else {
            throw BackupRestoreError.invalidFormat("Unknown can size '\(rawValue)'.")
        }
        return value
    }

    @MainActor
    private static func buyAgain(from rawValue: String?, status: CanStatus) throws -> BuyAgain? {
        guard let rawValue else { return status == .drank ? .unsure : nil }
        guard let value = BuyAgain(rawValue: rawValue) else {
            throw BackupRestoreError.invalidFormat("Unknown buy-again value '\(rawValue)'.")
        }
        return value
    }

    @MainActor
    private static func temperature(from rawValue: String?, status: CanStatus) throws -> DrinkTemperature? {
        guard let rawValue else { return nil }
        guard let value = DrinkTemperature(rawValue: rawValue) else {
            throw BackupRestoreError.invalidFormat("Unknown temperature '\(rawValue)'.")
        }
        return value
    }

    @MainActor
    private static func occasion(from rawValue: String?) throws -> CanOccasion? {
        guard let rawValue else { return nil }
        guard let value = CanOccasion(rawValue: rawValue) else {
            throw BackupRestoreError.invalidFormat("Unknown occasion '\(rawValue)'.")
        }
        return value
    }

    @MainActor
    private static func mood(from rawValue: String?) throws -> CanMood? {
        guard let rawValue else { return nil }
        guard let value = CanMood(rawValue: rawValue) else {
            throw BackupRestoreError.invalidFormat("Unknown mood '\(rawValue)'.")
        }
        return value
    }
}
