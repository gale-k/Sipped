import Combine
import Foundation
import Observation
import SwiftData

// SwiftUI keys its synchronisation task with this O(1) request. Save notifications advance the
// generation for inserts, deletions and detached-context updates, while the query counts also catch
// an unsaved membership edit without scanning every record during unrelated body evaluations.
nonisolated struct SettingsTaxonomySyncRequest: Hashable, Sendable {
    let generation: UInt64
    let canCount: Int
    let tagCount: Int
}

// NotificationCenter may deliver SwiftData saves on the context's own executor. Extract only
// stable, Sendable identities before hopping to MainActor; no context or model crosses actors.
nonisolated private struct SettingsTaxonomySaveEvent: Sendable {
    let contextIdentity: ObjectIdentifier?
    let containerIdentity: ObjectIdentifier?
    let inserted: Set<PersistentIdentifier>
    let updated: Set<PersistentIdentifier>
    let deleted: Set<PersistentIdentifier>
    let invalidatedAll: Bool
}

nonisolated struct SettingsTaxonomyTagScope: Hashable, Sendable {
    let kindRaw: String
    let brandIDRaw: String?
}

nonisolated struct SettingsTaxonomyTagUsageKey: Hashable, Sendable {
    let persistentModelID: PersistentIdentifier
    let kindRaw: String
}

nonisolated struct SettingsTaxonomyContextUsageKey: Hashable, Sendable {
    let kind: ContextTagKind
    let foldedName: String

    init(kind: ContextTagKind, name: String) {
        self.kind = kind
        // Case folding matches the existing case-insensitive comparison without stripping accents.
        foldedName = name.folding(options: .caseInsensitive, locale: nil)
    }
}

// The published result contains values and persistent identities only. Live SwiftData objects are
// rebound at the view boundary, so no model can cross an actor or outlive its current container.
nonisolated struct SettingsTaxonomyIndexSnapshot: Sendable {
    static let empty = SettingsTaxonomyIndexSnapshot(
        isReady: false,
        missingCanIDsByBrand: [:],
        tagIDsByScope: [:],
        tagUsageCounts: [:],
        contextUsageCounts: [:],
        ownedTagBrandIDs: []
    )

    let isReady: Bool
    private let missingCanIDsByBrand: [BrandID: [String: [PersistentIdentifier]]]
    private let tagIDsByScope: [SettingsTaxonomyTagScope: [PersistentIdentifier]]
    private let tagUsageCounts: [SettingsTaxonomyTagUsageKey: Int]
    private let contextUsageCounts: [SettingsTaxonomyContextUsageKey: Int]
    let ownedTagBrandIDs: Set<BrandID>

    fileprivate init(
        isReady: Bool,
        missingCanIDsByBrand: [BrandID: [String: [PersistentIdentifier]]],
        tagIDsByScope: [SettingsTaxonomyTagScope: [PersistentIdentifier]],
        tagUsageCounts: [SettingsTaxonomyTagUsageKey: Int],
        contextUsageCounts: [SettingsTaxonomyContextUsageKey: Int],
        ownedTagBrandIDs: Set<BrandID>
    ) {
        self.isReady = isReady
        self.missingCanIDsByBrand = missingCanIDsByBrand
        self.tagIDsByScope = tagIDsByScope
        self.tagUsageCounts = tagUsageCounts
        self.contextUsageCounts = contextUsageCounts
        self.ownedTagBrandIDs = ownedTagBrandIDs
    }

    func missingCanIDs(
        brandID: BrandID,
        category: MissingDataCategory
    ) -> [PersistentIdentifier] {
        missingCanIDsByBrand[brandID]?[category.rawValue] ?? []
    }

    func missingRows(
        brandID: BrandID,
        showsStories: Bool
    ) -> [(category: MissingDataCategory, count: Int)] {
        MissingDataCategory.availableCategories(showsStories: showsStories).map { category in
            (category, missingCanIDs(brandID: brandID, category: category).count)
        }
    }

    func tagIDs(kind: TagKind, brandID: BrandID?) -> [PersistentIdentifier] {
        let scope = SettingsTaxonomyTagScope(
            kindRaw: kind.rawValue,
            brandIDRaw: kind == .special ? nil : brandID?.rawValue
        )
        return tagIDsByScope[scope] ?? []
    }

    func usageCount(tagID: PersistentIdentifier, kind: TagKind) -> Int {
        tagUsageCounts[
            SettingsTaxonomyTagUsageKey(
                persistentModelID: tagID,
                kindRaw: kind.rawValue
            ),
            default: 0
        ]
    }

    func contextUsageCount(name: String, kind: ContextTagKind) -> Int {
        contextUsageCounts[SettingsTaxonomyContextUsageKey(kind: kind, name: name), default: 0]
    }
}

// One can snapshot contains only the fields that influence Settings taxonomy or Missing Data. The
// relationship IDs are sets because usage is once per drink, even if malformed legacy storage were
// ever to expose the same relationship more than once.
nonisolated struct SettingsTaxonomyCanValue: Hashable, Sendable {
    let persistentModelID: PersistentIdentifier
    let sortIdentity: String
    let brandID: BrandID
    let name: String
    let isDrank: Bool
    let hasPhoto: Bool
    let rating: Double
    let notesAreMissing: Bool
    let storyIsApplicable: Bool
    let storyIsMissing: Bool
    let moodKeys: Set<String>
    let occasionKeys: Set<String>
    let editionTagIDs: Set<PersistentIdentifier>
    let flavourTagIDs: Set<PersistentIdentifier>
    let specialTagIDs: Set<PersistentIdentifier>

    @MainActor
    init(can: Can, hasPhoto: Bool) {
        persistentModelID = can.persistentModelID
        sortIdentity = "\(can.syncID.uuidString)|\(String(describing: can.persistentModelID))"
        brandID = can.resolvedBrandID
        name = can.name
        isDrank = can.status == .drank
        self.hasPhoto = hasPhoto
        rating = can.rating
        notesAreMissing = can.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        storyIsApplicable = can.hasStory
        storyIsMissing = can.story.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        moodKeys = Set(can.displayMoodTags.map {
            $0.folding(options: .caseInsensitive, locale: nil)
        })
        occasionKeys = Set(can.displayOccasionTags.map {
            $0.folding(options: .caseInsensitive, locale: nil)
        })
        editionTagIDs = Set(can.editionTags.map(\.persistentModelID))
        flavourTagIDs = Set(can.flavourTags.map(\.persistentModelID))
        specialTagIDs = Set(can.specialTags.map(\.persistentModelID))
    }

    var missingCategoryRaws: Set<String> {
        guard isDrank else { return [] }
        var categories: Set<String> = []
        if !hasPhoto { categories.insert(MissingDataCategory.image.rawValue) }
        if flavourTagIDs.isEmpty { categories.insert(MissingDataCategory.flavourTags.rawValue) }
        if rating <= 0 { categories.insert(MissingDataCategory.rating.rawValue) }
        if editionTagIDs.isEmpty { categories.insert(MissingDataCategory.originMarket.rawValue) }
        if moodKeys.isEmpty && occasionKeys.isEmpty {
            categories.insert(MissingDataCategory.contextTags.rawValue)
        }
        if notesAreMissing { categories.insert(MissingDataCategory.notes.rawValue) }
        if storyIsApplicable && storyIsMissing {
            categories.insert(MissingDataCategory.story.rawValue)
        }
        return categories
    }
}

nonisolated struct SettingsTaxonomyTagValue: Hashable, Sendable {
    let persistentModelID: PersistentIdentifier
    let sortIdentity: String
    let name: String
    let kindRaw: String
    let brandIDRaw: String?

    @MainActor
    init(tag: Tag) {
        persistentModelID = tag.persistentModelID
        sortIdentity = "\(tag.syncID.uuidString)|\(String(describing: tag.persistentModelID))"
        name = tag.name
        kindRaw = tag.kind.rawValue
        brandIDRaw = tag.brandIDRaw
    }
}

nonisolated private struct SettingsTaxonomyMissingComponent: Hashable, Sendable {
    let brandID: BrandID
    let categoryRaw: String
}

// This mutable accumulator is the index's implementation detail. Initial construction stages every
// value once, while later observers remove and add only one record's contributions before sorting
// the affected brand/category or tag-scope buckets.
nonisolated fileprivate struct SettingsTaxonomyMutableIndex: Sendable {
    private(set) var canValues: [PersistentIdentifier: SettingsTaxonomyCanValue] = [:]
    private(set) var tagValues: [PersistentIdentifier: SettingsTaxonomyTagValue] = [:]

    private var missingMembers: [BrandID: [String: Set<PersistentIdentifier>]] = [:]
    private var missingCanIDsByBrand: [BrandID: [String: [PersistentIdentifier]]] = [:]
    private var tagMembers: [SettingsTaxonomyTagScope: Set<PersistentIdentifier>] = [:]
    private var tagIDsByScope: [SettingsTaxonomyTagScope: [PersistentIdentifier]] = [:]
    private var tagUsageCounts: [SettingsTaxonomyTagUsageKey: Int] = [:]
    private var contextUsageCounts: [SettingsTaxonomyContextUsageKey: Int] = [:]
    private var ownedTagBrandCounts: [BrandID: Int] = [:]
    private var dirtyMissingComponents: Set<SettingsTaxonomyMissingComponent> = []
    private var dirtyTagScopes: Set<SettingsTaxonomyTagScope> = []

    @discardableResult
    mutating func replaceCan(
        _ value: SettingsTaxonomyCanValue?,
        for persistentID: PersistentIdentifier,
        finalizesImmediately: Bool
    ) -> Bool {
        let previous = canValues[persistentID]
        guard previous != value else { return false }
        if let previous { removeCanContributions(previous) }
        if let value {
            canValues[persistentID] = value
            addCanContributions(value)
        } else {
            canValues.removeValue(forKey: persistentID)
        }
        if finalizesImmediately { finalizeDirtyComponents() }
        return true
    }

    @discardableResult
    mutating func replaceTag(
        _ value: SettingsTaxonomyTagValue?,
        for persistentID: PersistentIdentifier,
        finalizesImmediately: Bool
    ) -> Bool {
        let previous = tagValues[persistentID]
        guard previous != value else { return false }
        if let previous { removeTagContributions(previous) }
        if let value {
            tagValues[persistentID] = value
            addTagContributions(value)
        } else {
            tagValues.removeValue(forKey: persistentID)
        }
        if finalizesImmediately { finalizeDirtyComponents() }
        return true
    }

    mutating func finalizeDirtyComponents() {
        // Incremental MainActor updates are tiny and cannot be cancelled, while the full builder
        // below supplies a cancellation closure between its potentially large sorted buckets.
        _ = finalizeDirtyComponents(shouldCancel: { false })
    }

    @discardableResult
    mutating func finalizeDirtyComponents(
        shouldCancel: @Sendable () -> Bool
    ) -> Bool {
        for component in dirtyMissingComponents {
            guard !shouldCancel() else { return false }
            var publishedByCategory = missingCanIDsByBrand[component.brandID, default: [:]]
            let members = missingMembers[component.brandID]?[component.categoryRaw] ?? []
            if members.isEmpty {
                publishedByCategory.removeValue(forKey: component.categoryRaw)
            } else {
                publishedByCategory[component.categoryRaw] = members.sorted(by: canComesFirst)
            }
            if publishedByCategory.isEmpty {
                missingCanIDsByBrand.removeValue(forKey: component.brandID)
            } else {
                missingCanIDsByBrand[component.brandID] = publishedByCategory
            }
        }
        dirtyMissingComponents.removeAll(keepingCapacity: true)

        for scope in dirtyTagScopes {
            guard !shouldCancel() else { return false }
            let members = tagMembers[scope] ?? []
            if members.isEmpty {
                tagIDsByScope.removeValue(forKey: scope)
            } else {
                tagIDsByScope[scope] = members.sorted(by: tagComesFirst)
            }
        }
        dirtyTagScopes.removeAll(keepingCapacity: true)
        return true
    }

    func snapshot(isReady: Bool) -> SettingsTaxonomyIndexSnapshot {
        SettingsTaxonomyIndexSnapshot(
            isReady: isReady,
            missingCanIDsByBrand: missingCanIDsByBrand,
            tagIDsByScope: tagIDsByScope,
            tagUsageCounts: tagUsageCounts,
            contextUsageCounts: contextUsageCounts,
            ownedTagBrandIDs: Set(ownedTagBrandCounts.keys)
        )
    }

    private mutating func addCanContributions(_ value: SettingsTaxonomyCanValue) {
        setMissingMembership(value, isPresent: true)
        adjustUsage(value.editionTagIDs, kindRaw: TagKind.edition.rawValue, delta: 1)
        adjustUsage(value.flavourTagIDs, kindRaw: TagKind.flavour.rawValue, delta: 1)
        adjustUsage(value.specialTagIDs, kindRaw: TagKind.special.rawValue, delta: 1)
        adjustContext(value.moodKeys, kind: .mood, delta: 1)
        adjustContext(value.occasionKeys, kind: .occasion, delta: 1)
    }

    private mutating func removeCanContributions(_ value: SettingsTaxonomyCanValue) {
        setMissingMembership(value, isPresent: false)
        adjustUsage(value.editionTagIDs, kindRaw: TagKind.edition.rawValue, delta: -1)
        adjustUsage(value.flavourTagIDs, kindRaw: TagKind.flavour.rawValue, delta: -1)
        adjustUsage(value.specialTagIDs, kindRaw: TagKind.special.rawValue, delta: -1)
        adjustContext(value.moodKeys, kind: .mood, delta: -1)
        adjustContext(value.occasionKeys, kind: .occasion, delta: -1)
    }

    private mutating func setMissingMembership(
        _ value: SettingsTaxonomyCanValue,
        isPresent: Bool
    ) {
        for categoryRaw in value.missingCategoryRaws {
            var byCategory = missingMembers[value.brandID, default: [:]]
            var members = byCategory[categoryRaw, default: []]
            if isPresent { members.insert(value.persistentModelID) }
            else { members.remove(value.persistentModelID) }
            if members.isEmpty { byCategory.removeValue(forKey: categoryRaw) }
            else { byCategory[categoryRaw] = members }
            if byCategory.isEmpty { missingMembers.removeValue(forKey: value.brandID) }
            else { missingMembers[value.brandID] = byCategory }
            dirtyMissingComponents.insert(
                SettingsTaxonomyMissingComponent(
                    brandID: value.brandID,
                    categoryRaw: categoryRaw
                )
            )
        }
    }

    private mutating func adjustUsage(
        _ tagIDs: Set<PersistentIdentifier>,
        kindRaw: String,
        delta: Int
    ) {
        for tagID in tagIDs {
            let key = SettingsTaxonomyTagUsageKey(
                persistentModelID: tagID,
                kindRaw: kindRaw
            )
            let next = tagUsageCounts[key, default: 0] + delta
            if next <= 0 { tagUsageCounts.removeValue(forKey: key) }
            else { tagUsageCounts[key] = next }
        }
    }

    private mutating func adjustContext(
        _ names: Set<String>,
        kind: ContextTagKind,
        delta: Int
    ) {
        for name in names {
            let key = SettingsTaxonomyContextUsageKey(kind: kind, name: name)
            let next = contextUsageCounts[key, default: 0] + delta
            if next <= 0 { contextUsageCounts.removeValue(forKey: key) }
            else { contextUsageCounts[key] = next }
        }
    }

    private mutating func addTagContributions(_ value: SettingsTaxonomyTagValue) {
        setTagMembership(value, isPresent: true)
        adjustOwnedBrand(value, delta: 1)
    }

    private mutating func removeTagContributions(_ value: SettingsTaxonomyTagValue) {
        setTagMembership(value, isPresent: false)
        adjustOwnedBrand(value, delta: -1)
    }

    private mutating func setTagMembership(
        _ value: SettingsTaxonomyTagValue,
        isPresent: Bool
    ) {
        let scope = SettingsTaxonomyTagScope(
            kindRaw: value.kindRaw,
            brandIDRaw: value.brandIDRaw
        )
        var members = tagMembers[scope, default: []]
        if isPresent { members.insert(value.persistentModelID) }
        else { members.remove(value.persistentModelID) }
        if members.isEmpty { tagMembers.removeValue(forKey: scope) }
        else { tagMembers[scope] = members }
        dirtyTagScopes.insert(scope)
    }

    private mutating func adjustOwnedBrand(_ value: SettingsTaxonomyTagValue, delta: Int) {
        guard value.kindRaw != TagKind.special.rawValue,
              let rawValue = value.brandIDRaw else { return }
        let brandID = BrandID(rawValue: rawValue)
        let next = ownedTagBrandCounts[brandID, default: 0] + delta
        if next <= 0 { ownedTagBrandCounts.removeValue(forKey: brandID) }
        else { ownedTagBrandCounts[brandID] = next }
    }

    private func canComesFirst(
        _ lhsID: PersistentIdentifier,
        _ rhsID: PersistentIdentifier
    ) -> Bool {
        guard let lhs = canValues[lhsID], let rhs = canValues[rhsID] else {
            return lhsID.hashValue < rhsID.hashValue
        }
        let comparison = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
        return comparison == .orderedSame
            ? lhs.sortIdentity < rhs.sortIdentity
            : comparison == .orderedAscending
    }

    private func tagComesFirst(
        _ lhsID: PersistentIdentifier,
        _ rhsID: PersistentIdentifier
    ) -> Bool {
        guard let lhs = tagValues[lhsID], let rhs = tagValues[rhsID] else {
            return lhsID.hashValue < rhsID.hashValue
        }
        let comparison = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
        return comparison == .orderedSame
            ? lhs.sortIdentity < rhs.sortIdentity
            : comparison == .orderedAscending
    }
}

// The pure builder is shared by contract tests and benchmarks. Production normally constructs the
// same accumulator through the Root-owned observer store so later edits can apply record deltas.
nonisolated enum SettingsTaxonomyIndexBuilder {
    static func build(
        cans: [SettingsTaxonomyCanValue],
        tags: [SettingsTaxonomyTagValue]
    ) -> SettingsTaxonomyIndexSnapshot {
        // Public pure builds are synchronous by design; production uses the cancellable overload
        // so a discarded Settings presentation cannot continue a full pass in the background.
        makeMutableIndex(cans: cans, tags: tags).snapshot(isReady: true)
    }

    fileprivate static func makeMutableIndex(
        cans: [SettingsTaxonomyCanValue],
        tags: [SettingsTaxonomyTagValue]
    ) -> SettingsTaxonomyMutableIndex {
        guard let index = makeMutableIndex(
            cans: cans,
            tags: tags,
            shouldCancel: { false }
        ) else {
            preconditionFailure("An uncancellable taxonomy build cannot be cancelled.")
        }
        return index
    }

    fileprivate static func makeMutableIndex(
        cans: [SettingsTaxonomyCanValue],
        tags: [SettingsTaxonomyTagValue],
        shouldCancel: @Sendable () -> Bool
    ) -> SettingsTaxonomyMutableIndex? {
        var index = SettingsTaxonomyMutableIndex()
        for (offset, can) in cans.enumerated() {
            // Checking in bounded chunks keeps cancellation cheap without adding a branch to every
            // value contribution in the accepted 1,000-record fixture.
            if offset.isMultiple(of: 64), shouldCancel() { return nil }
            index.replaceCan(
                can,
                for: can.persistentModelID,
                finalizesImmediately: false
            )
        }
        for (offset, tag) in tags.enumerated() {
            if offset.isMultiple(of: 64), shouldCancel() { return nil }
            index.replaceTag(
                tag,
                for: tag.persistentModelID,
                finalizesImmediately: false
            )
        }
        guard index.finalizeDirtyComponents(shouldCancel: shouldCancel) else { return nil }
        return shouldCancel() ? nil : index
    }
}

@MainActor
private final class SettingsTaxonomyCanObserver {
    private struct Capture {
        let value: SettingsTaxonomyCanValue
        let photoRevision: UUID
    }

    weak var owner: SettingsTaxonomyIndexStore?
    let can: Can
    let persistentID: PersistentIdentifier
    let installationGeneration: UInt64
    private(set) var value: SettingsTaxonomyCanValue?
    private var photoRevision: UUID?

    init(owner: SettingsTaxonomyIndexStore, can: Can, installationGeneration: UInt64) {
        self.owner = owner
        self.can = can
        persistentID = can.persistentModelID
        self.installationGeneration = installationGeneration
    }

    func install(hasPhoto: Bool) {
        let captured = capture(hasPhoto: hasPhoto)
        value = captured?.value
        photoRevision = captured?.photoRevision
    }

    private func capture(hasPhoto: Bool) -> Capture? {
        guard can.modelContext != nil, !can.isDeleted else { return nil }
        return withObservationTracking {
            let revision = can.photoRevision
            return Capture(
                value: SettingsTaxonomyCanValue(can: can, hasPhoto: hasPhoto),
                photoRevision: revision
            )
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.recordObservedMutation()
            }
        }
    }

    private func recordObservedMutation() {
        let previous = value
        // SwiftData invalidates persisted getters after deletion. The stable identity captured when
        // the observer was installed is sufficient to remove the old contribution safely.
        guard can.modelContext != nil, !can.isDeleted else {
            value = nil
            photoRevision = nil
            owner?.recordCanChange(
                observer: self,
                persistentID: persistentID,
                previous: previous,
                current: nil
            )
            return
        }
        let currentPhotoRevision = can.photoRevision
        // Only the record whose photo revision changed reads its external-storage value. All other
        // edits retain the SQL-derived presence bit and never fault image bytes into memory.
        let hasPhoto = currentPhotoRevision != photoRevision
            ? can.photoData != nil
            : previous?.hasPhoto ?? (can.photoData != nil)
        let captured = capture(hasPhoto: hasPhoto)
        value = captured?.value
        photoRevision = captured?.photoRevision
        owner?.recordCanChange(
            observer: self,
            persistentID: persistentID,
            previous: previous,
            current: value
        )
    }
}

@MainActor
private final class SettingsTaxonomyTagObserver {
    weak var owner: SettingsTaxonomyIndexStore?
    let tag: Tag
    let persistentID: PersistentIdentifier
    let installationGeneration: UInt64
    private(set) var value: SettingsTaxonomyTagValue?

    init(owner: SettingsTaxonomyIndexStore, tag: Tag, installationGeneration: UInt64) {
        self.owner = owner
        self.tag = tag
        persistentID = tag.persistentModelID
        self.installationGeneration = installationGeneration
    }

    func install() {
        value = capture()
    }

    private func capture() -> SettingsTaxonomyTagValue? {
        guard tag.modelContext != nil, !tag.isDeleted else { return nil }
        return withObservationTracking {
            SettingsTaxonomyTagValue(tag: tag)
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.recordObservedMutation()
            }
        }
    }

    private func recordObservedMutation() {
        let previous = value
        value = capture()
        owner?.recordTagChange(
            observer: self,
            persistentID: persistentID,
            previous: previous,
            current: value
        )
    }
}

// RootView owns this store for the active model-container epoch. It survives Settings tab switches,
// keeps field observation armed while the tab is away, and publishes one immutable value snapshot.
@MainActor
final class SettingsTaxonomyIndexStore: ObservableObject {
    private struct Publication {
        let snapshot: SettingsTaxonomyIndexSnapshot
        let synchronizationGeneration: UInt64
    }

    private static let captureChunkSize = 40

    @Published private var publication = Publication(snapshot: .empty, synchronizationGeneration: 0)

    private let notificationCenter: NotificationCenter
    private var saveObserver: NSObjectProtocol?
    private weak var primaryContext: ModelContext?
    private var primaryContextIdentity: ObjectIdentifier?
    private var primaryContainerIdentity: ObjectIdentifier?
    private var mutableIndex = SettingsTaxonomyMutableIndex()
    private var canObservers: [PersistentIdentifier: SettingsTaxonomyCanObserver] = [:]
    private var tagObservers: [PersistentIdentifier: SettingsTaxonomyTagObserver] = [:]
    private var synchronizedRequest: SettingsTaxonomySyncRequest?
    private var isSynchronizing = false
    private var activeSynchronizationGeneration: UInt64?

    private(set) var indexedPassCount = 0
    private(set) var incrementalUpdateCount = 0

    var snapshot: SettingsTaxonomyIndexSnapshot { publication.snapshot }

    init(notificationCenter: NotificationCenter = .default) {
        self.notificationCenter = notificationCenter
        saveObserver = notificationCenter.addObserver(
            forName: ModelContext.didSave,
            object: nil,
            queue: nil
        ) { [weak self] notification in
            let event = Self.saveEvent(from: notification)
            Task { @MainActor [weak self] in
                self?.recordSave(event)
            }
        }
    }

    deinit {
        if let saveObserver {
            notificationCenter.removeObserver(saveObserver)
        }
    }

    func bindPrimaryContext(_ context: ModelContext) {
        let identity = ObjectIdentifier(context)
        guard primaryContextIdentity != identity else { return }
        let replacesExistingContext = primaryContextIdentity != nil
        primaryContext = context
        primaryContextIdentity = identity
        primaryContainerIdentity = ObjectIdentifier(context.container)
        if replacesExistingContext {
            // A changed context represents a new live view of the store. Never retain models or a
            // ready snapshot from the earlier context, even if both expose equal record counts.
            requestFullSynchronization()
        }
    }

    func synchronizationRequest(canCount: Int, tagCount: Int) -> SettingsTaxonomySyncRequest {
        SettingsTaxonomySyncRequest(
            generation: publication.synchronizationGeneration,
            canCount: canCount,
            tagCount: tagCount
        )
    }

    func needsSynchronization(for request: SettingsTaxonomySyncRequest) -> Bool {
        synchronizedRequest != request
    }

    func invalidateAfterExternalStoreCommit() {
        // Restore explicitly calls this after its main context has processed pending changes. The
        // global save observer supplies the same guarantee for CloudKit and other private contexts.
        requestFullSynchronization()
    }

    func can(for persistentID: PersistentIdentifier) -> Can? {
        guard let observer = canObservers[persistentID],
              observer.can.modelContext != nil,
              !observer.can.isDeleted else { return nil }
        return observer.can
    }

    func tag(for persistentID: PersistentIdentifier) -> Tag? {
        guard let observer = tagObservers[persistentID],
              observer.tag.modelContext != nil,
              !observer.tag.isDeleted else { return nil }
        return observer.tag
    }

    func synchronize(
        cans: [Can],
        tags: [Tag],
        photoRecordIDs: Set<PersistentIdentifier>,
        request: SettingsTaxonomySyncRequest
    ) async {
        // SwiftUI can replace a task while a chunked capture is yielding. Serialising requests keeps
        // peak memory bounded; cancellation and generation checks prevent an obsolete pass publishing.
        while isSynchronizing {
            guard !Task.isCancelled else { return }
            await Task.yield()
        }

        guard !Task.isCancelled,
              request.generation == publication.synchronizationGeneration,
              request.canCount == cans.count,
              request.tagCount == tags.count,
              needsSynchronization(for: request) else { return }
        isSynchronizing = true
        activeSynchronizationGeneration = request.generation
        defer {
            if activeSynchronizationGeneration == request.generation {
                activeSynchronizationGeneration = nil
            }
            isSynchronizing = false
        }

        var stagedCanObservers: [PersistentIdentifier: SettingsTaxonomyCanObserver] = [:]
        var stagedTagObservers: [PersistentIdentifier: SettingsTaxonomyTagObserver] = [:]
        var stagedCanValues: [SettingsTaxonomyCanValue] = []
        var stagedTagValues: [SettingsTaxonomyTagValue] = []
        stagedCanValues.reserveCapacity(cans.count)
        stagedTagValues.reserveCapacity(tags.count)

        for start in stride(from: 0, to: cans.count, by: Self.captureChunkSize) {
            guard !Task.isCancelled,
                  request.generation == publication.synchronizationGeneration else { return }
            let end = min(start + Self.captureChunkSize, cans.count)
            for can in cans[start..<end] {
                let persistentID = can.persistentModelID
                let observer = SettingsTaxonomyCanObserver(
                    owner: self,
                    can: can,
                    installationGeneration: request.generation
                )
                observer.install(hasPhoto: photoRecordIDs.contains(persistentID))
                stagedCanObservers[persistentID] = observer
                if let value = observer.value { stagedCanValues.append(value) }
            }
            await Task.yield()
        }

        for start in stride(from: 0, to: tags.count, by: Self.captureChunkSize) {
            guard !Task.isCancelled,
                  request.generation == publication.synchronizationGeneration else { return }
            let end = min(start + Self.captureChunkSize, tags.count)
            for tag in tags[start..<end] {
                let persistentID = tag.persistentModelID
                let observer = SettingsTaxonomyTagObserver(
                    owner: self,
                    tag: tag,
                    installationGeneration: request.generation
                )
                observer.install()
                stagedTagObservers[persistentID] = observer
                if let value = observer.value { stagedTagValues.append(value) }
            }
            await Task.yield()
        }

        guard !Task.isCancelled,
              request.generation == publication.synchronizationGeneration else { return }
        // Sorting and dictionary/set construction are pure value work. Run the single indexed pass
        // away from MainActor after the chunked model capture, then generation-check before publish.
        let capturedCanValues = stagedCanValues
        let capturedTagValues = stagedTagValues
        let stagedIndex = await withTaskGroup(
            of: SettingsTaxonomyMutableIndex?.self,
            returning: SettingsTaxonomyMutableIndex?.self
        ) { group in
            // A task-group child remains off MainActor for pure value work while inheriting parent
            // cancellation. The builder checks that flag throughout contribution and sort phases.
            group.addTask(priority: .userInitiated) {
                SettingsTaxonomyIndexBuilder.makeMutableIndex(
                    cans: capturedCanValues,
                    tags: capturedTagValues,
                    shouldCancel: { Task.isCancelled }
                )
            }
            return await group.next() ?? nil
        }
        guard let stagedIndex,
              !Task.isCancelled,
              request.generation == publication.synchronizationGeneration else { return }
        mutableIndex = stagedIndex
        canObservers = stagedCanObservers
        tagObservers = stagedTagObservers
        indexedPassCount += 1
        synchronizedRequest = request
        publishSnapshot()
    }

    fileprivate func recordCanChange(
        observer: SettingsTaxonomyCanObserver,
        persistentID: PersistentIdentifier,
        previous: SettingsTaxonomyCanValue?,
        current: SettingsTaxonomyCanValue?
    ) {
        guard canObservers[persistentID] === observer else {
            invalidateStagedMutationIfNeeded(generation: observer.installationGeneration)
            return
        }
        // An external save makes every observer from the installed generation provisional. A late
        // callback may rearm itself, but it cannot republish the old index or re-enable mutations.
        guard observer.installationGeneration == publication.synchronizationGeneration,
              synchronizedRequest?.generation == publication.synchronizationGeneration else {
            return
        }
        guard previous != current else { return }
        let changed = mutableIndex.replaceCan(
            current,
            for: persistentID,
            finalizesImmediately: !isSynchronizing
        )
        guard changed else { return }
        if current == nil { canObservers.removeValue(forKey: persistentID) }
        if isSynchronizing {
            // A field changed after the new pass began. Advance the generation so that pass cannot
            // publish values captured on opposite sides of the edit.
            requestFullSynchronization()
        } else {
            incrementalUpdateCount += 1
            publishSnapshot()
        }
    }

    fileprivate func recordTagChange(
        observer: SettingsTaxonomyTagObserver,
        persistentID: PersistentIdentifier,
        previous: SettingsTaxonomyTagValue?,
        current: SettingsTaxonomyTagValue?
    ) {
        guard tagObservers[persistentID] === observer else {
            invalidateStagedMutationIfNeeded(generation: observer.installationGeneration)
            return
        }
        guard observer.installationGeneration == publication.synchronizationGeneration,
              synchronizedRequest?.generation == publication.synchronizationGeneration else {
            return
        }
        guard previous != current else { return }
        let changed = mutableIndex.replaceTag(
            current,
            for: persistentID,
            finalizesImmediately: !isSynchronizing
        )
        guard changed else { return }
        if current == nil { tagObservers.removeValue(forKey: persistentID) }
        if isSynchronizing {
            requestFullSynchronization()
        } else {
            incrementalUpdateCount += 1
            publishSnapshot()
        }
    }

    private func invalidateStagedMutationIfNeeded(generation: UInt64) {
        guard activeSynchronizationGeneration == generation else { return }
        requestFullSynchronization()
    }

    private func recordSave(_ event: SettingsTaxonomySaveEvent) {
        // Recovery and test containers can coexist with the same schema. Only a context attached to
        // the currently mounted container represents a revision of this Root-owned index.
        guard event.containerIdentity == primaryContainerIdentity else { return }
        let canEntityName = Schema.entityName(for: Can.self)
        let tagEntityName = Schema.entityName(for: Tag.self)
        let isRelevant: (PersistentIdentifier) -> Bool = { identifier in
            identifier.entityName == canEntityName || identifier.entityName == tagEntityName
        }
        let inserted = event.inserted.filter(isRelevant)
        let updated = event.updated.filter(isRelevant)
        let deleted = event.deleted.filter(isRelevant)
        guard event.invalidatedAll || !inserted.isEmpty || !updated.isEmpty || !deleted.isEmpty else {
            return
        }

        if event.contextIdentity == primaryContextIdentity {
            // Existing primary-context rows are covered by fine-grained Observation callbacks. A
            // membership change still needs one new complete pass to install/remove observers.
            if event.invalidatedAll || !inserted.isEmpty || !deleted.isEmpty {
                requestFullSynchronization()
            }
            return
        }

        // Restore and CloudKit reconciliation write through separate contexts, whose registered
        // objects cannot be trusted to emit field Observation callbacks in this context.
        primaryContext?.processPendingChanges()
        requestFullSynchronization()
    }

    private func requestFullSynchronization() {
        // One logical restore can emit both didSave and an explicit post-commit checkpoint. Coalesce
        // signals while no pass is running; a signal during capture still advances the generation so
        // the in-flight values cannot publish.
        guard publication.snapshot.isReady || isSynchronizing else { return }
        let nextGeneration = publication.synchronizationGeneration &+ 1
        synchronizedRequest = nil
        publication = Publication(
            snapshot: .empty,
            synchronizationGeneration: nextGeneration
        )
    }

    private nonisolated static func saveEvent(from notification: Notification) -> SettingsTaxonomySaveEvent {
        let userInfo = notification.userInfo ?? [:]

        func value(for key: ModelContext.NotificationKey) -> Any? {
            userInfo[key] ?? userInfo[key.rawValue]
        }

        func identifiers(for key: ModelContext.NotificationKey) -> Set<PersistentIdentifier> {
            if let identifiers = value(for: key) as? Set<PersistentIdentifier> {
                return identifiers
            }
            if let identifiers = value(for: key) as? [PersistentIdentifier] {
                return Set(identifiers)
            }
            return []
        }

        let invalidatedValue = value(for: .invalidatedAllIdentifiers)
        let invalidatedAll = (invalidatedValue as? Bool) == true
            || !(invalidatedValue as? Set<PersistentIdentifier> ?? []).isEmpty
            || !(invalidatedValue as? [PersistentIdentifier] ?? []).isEmpty
        return SettingsTaxonomySaveEvent(
            contextIdentity: (notification.object as? ModelContext).map(ObjectIdentifier.init),
            containerIdentity: (notification.object as? ModelContext).map {
                ObjectIdentifier($0.container)
            },
            inserted: identifiers(for: .insertedIdentifiers),
            updated: identifiers(for: .updatedIdentifiers),
            deleted: identifiers(for: .deletedIdentifiers),
            invalidatedAll: invalidatedAll
        )
    }

    private func publishSnapshot() {
        publication = Publication(
            snapshot: mutableIndex.snapshot(isReady: true),
            synchronizationGeneration: publication.synchronizationGeneration
        )
    }
}
