#if DEBUG || SIPPED_PERFORMANCE_VALIDATION
import Foundation
import SwiftData

// Issue #198 uses one documented synthetic dataset contract across UI timing, persistence,
// backup, Expedition and correctness checks. The entire file is absent from ordinary Release
// builds; a device validation build must opt in with SIPPED_PERFORMANCE_VALIDATION explicitly.
nonisolated struct SippedRealisticPerformanceFixtureSpecification: Equatable, Sendable {
    static let seed = 0x0198_2026
    static let supportedCanCounts = [1, 100, 1_000, 5_000]
    static let identifierPrefix = "realistic-performance-"

    let canCount: Int

    init?(fixtureIdentifier: String?) {
        guard let fixtureIdentifier,
              fixtureIdentifier.hasPrefix(Self.identifierPrefix),
              let canCount = Int(fixtureIdentifier.dropFirst(Self.identifierPrefix.count)),
              Self.supportedCanCounts.contains(canCount) else { return nil }
        self.canCount = canCount
    }

    init?(canCount: Int) {
        guard Self.supportedCanCounts.contains(canCount) else { return nil }
        self.canCount = canCount
    }

    var fixtureIdentifier: String { "\(Self.identifierPrefix)\(canCount)" }
    var brandCount: Int { 4 }
    var flavourCountPerBrand: Int { 24 }
    var editionCountPerBrand: Int { 12 }
    var specialTagCount: Int { 24 }
    var tagCount: Int {
        brandCount * (flavourCountPerBrand + editionCountPerBrand) + specialTagCount
    }
    var expeditionPackCount: Int {
        switch canCount {
        case 1: 1
        case 100: 4
        default: 5
        }
    }
    var expeditionItemCount: Int { canCount }
    var associationCount: Int { (canCount + 1) / 2 }

    func brandOffset(forCanAt index: Int) -> Int {
        // Ten-record cycles keep exact enabled/hidden/disabled proportions reproducible at scale:
        // 50% Aurora, 30% Summit, 10% hidden Northstar and 10% disabled Longwave.
        switch index % 10 {
        case 0..<5: 0
        case 5..<8: 1
        case 8: 2
        default: 3
        }
    }

    func photoKind(forCanAt index: Int) -> SippedRealisticPerformancePhotoKind {
        // The 100+ fixtures contain 70% no photo, 20% thumbnail and 10% large-photo records.
        // The single-record boundary intentionally uses a large image to exercise the full path.
        switch index % 10 {
        case 0: .large
        case 1, 2: .thumbnail
        default: .none
        }
    }
}

nonisolated enum SippedRealisticPerformancePhotoKind: String, Codable, Sendable {
    case none
    case thumbnail
    case large
}

// The installer is MainActor-bound because SwiftData model objects never leave their owning
// context. All identities and content derive from the specification rather than random state.
@MainActor
enum SippedRealisticPerformanceFixture {
    static let brandIDs = [
        "11111111-1111-4111-8111-111111111111",
        "22222222-2222-4222-8222-222222222222",
        "33333333-3333-4333-8333-333333333333",
        "99999999-9999-4999-8999-999999999999",
    ]

    static func brandPreferencesDocument() -> BrandPreferencesDocument {
        let createdAt = Date(timeIntervalSince1970: 1_700_000_000)
        return BrandPreferencesDocument(brands: [
            BrandPreference(
                brandIDRaw: brandIDs[0],
                isEnabled: true,
                isVisibleInFridge: true,
                logicalOrder: 0,
                showsCanTexture: false,
                showsStories: true,
                displayName: "Aurora Energy",
                colourHex: "#5B6BE8",
                createdAt: createdAt,
                updatedAt: createdAt
            ),
            BrandPreference(
                brandIDRaw: brandIDs[1],
                isEnabled: true,
                isVisibleInFridge: true,
                logicalOrder: 1,
                showsCanTexture: true,
                showsStories: false,
                displayName: "Summit Charge International Reserve Collection",
                colourHex: "#C75C2C",
                createdAt: createdAt,
                updatedAt: createdAt
            ),
            BrandPreference(
                brandIDRaw: brandIDs[2],
                isEnabled: true,
                isVisibleInFridge: false,
                logicalOrder: 2,
                showsCanTexture: false,
                showsStories: true,
                displayName: "Northstar Hidden Test Brand",
                colourHex: "#14866D",
                createdAt: createdAt,
                updatedAt: createdAt
            ),
            BrandPreference(
                brandIDRaw: brandIDs[3],
                isEnabled: false,
                isVisibleInFridge: false,
                logicalOrder: 3,
                showsCanTexture: false,
                showsStories: false,
                displayName: "Longwave Disabled Archive Brand",
                colourHex: "#607D8B",
                createdAt: createdAt,
                updatedAt: createdAt
            ),
        ])
    }

    static func contextCatalogueDocument() -> ContextTagCatalogueDocument {
        var presets: [ContextTagPreset] = []
        for index in 0..<24 {
            presets.append(ContextTagPreset(
                id: deterministicUUID(namespace: 0x198A, index: index),
                kind: .occasion,
                name: contextName(kind: "Occasion", index: index)
            ))
            presets.append(ContextTagPreset(
                id: deterministicUUID(namespace: 0x198B, index: index),
                kind: .mood,
                name: contextName(kind: "Mood", index: index)
            ))
        }
        return ContextTagCatalogueDocument(presets: presets)
    }

    static func install(
        specification: SippedRealisticPerformanceFixtureSpecification,
        in context: ModelContext,
        thumbnailPhotoData: Data?,
        largePhotoData: Data?
    ) {
        // Starting on 13 August 2016 keeps the complete 3,650-day permutation historical at the
        // issue's 13 August 2026 audit boundary instead of accidentally generating future logs.
        let createdAt = Date(timeIntervalSince1970: 1_471_046_400)
        let tags = makeTags(specification: specification, createdAt: createdAt)
        tags.all.forEach(context.insert)

        var cans: [Can] = []
        cans.reserveCapacity(specification.canCount)
        for index in 0..<specification.canCount {
            let brandOffset = specification.brandOffset(forCanAt: index)
            let brandID = brandIDs[brandOffset]
            let status: CanStatus = switch index % 3 {
            case 0: .drank
            case 1: .bought
            default: .wishlist
            }
            let loggedDate = createdAt.addingTimeInterval(
                Double((index * 37) % 3_650) * 86_400
            )
            let isDrank = status == .drank
            let photoKind = specification.photoKind(forCanAt: index)
            let can = Can(
                syncID: deterministicUUID(namespace: 0x198C, index: index),
                backupID: deterministicUUID(namespace: 0x198D, index: index),
                createdAt: loggedDate.addingTimeInterval(-172_800),
                updatedAt: loggedDate,
                revision: Int64((index % 17) + 1),
                name: canName(index: index),
                brandIDRaw: brandID,
                catalogueDrinkIDRaw: "issue-198-drink-\(index + 1)",
                aliases: [
                    "Synthetic Alias \(index + 1)",
                    "Seed \(SippedRealisticPerformanceFixtureSpecification.seed)",
                ],
                manuallyStoredBarcodes: [String(format: "019826%07d", index)],
                status: status,
                photoData: photoData(
                    for: photoKind,
                    thumbnailPhotoData: thumbnailPhotoData,
                    largePhotoData: largePhotoData
                ),
                photoRevision: deterministicUUID(namespace: 0x198E, index: index),
                dateAdded: loggedDate.addingTimeInterval(-86_400),
                dateBought: status == .wishlist ? nil : loggedDate.addingTimeInterval(-3_600),
                dateDrank: isDrank ? loggedDate : nil
            )
            // Assign the remaining dense payload in small statements so Swift's type checker does
            // not have to solve one several-dozen-argument generic model initialiser.
            can.buyAgain = isDrank
                ? BuyAgain.allCases[index % BuyAgain.allCases.count]
                : nil
            can.notes = index.isMultiple(of: 7) ? "" : longText(prefix: "Notes", index: index)
            can.story = index.isMultiple(of: 11) ? "" : longText(prefix: "Story", index: index)
            can.hasStory = !index.isMultiple(of: 11)
            can.hasTexture = index.isMultiple(of: 4)
            can.rating = isDrank ? Double((index % 10) + 1) / 2 : 0
            can.tasteRating = isDrank ? Double((index % 9) + 1) / 2 : nil
            can.canDesignRating = isDrank ? Double(((index + 2) % 9) + 1) / 2 : nil
            can.chaosRating = isDrank ? Double(((index + 4) % 9) + 1) / 2 : nil
            can.emotionalAttachmentRating = isDrank
                ? Double(((index + 6) % 9) + 1) / 2
                : nil
            can.customPrice = index.isMultiple(of: 3) ? nil : Double((index % 40) + 10) / 10
            can.customCaffeineMilligrams = index.isMultiple(of: 5) ? 80 + (index % 240) : nil
            can.customTaurineMilligrams = index.isMultiple(of: 7) ? 500 + (index % 2_500) : nil
            can.customSugarGrams = index.isMultiple(of: 9) ? index % 70 : nil
            can.customSizeMilliliters = index.isMultiple(of: 13) ? 330 : nil
            can.isFavourite = index.isMultiple(of: 8)
            can.shelfNames = ["Shelf \((index % 12) + 1)", "Archive \((index % 4) + 1)"]
            can.contextTags = [
                "synthetic",
                "seed-\(SippedRealisticPerformanceFixtureSpecification.seed)",
            ]
            can.occasionTags = [
                contextName(kind: "Occasion", index: index % 24),
                contextName(kind: "Occasion", index: (index + 7) % 24),
            ]
            can.moodTags = [
                contextName(kind: "Mood", index: index % 24),
                contextName(kind: "Mood", index: (index + 11) % 24),
            ]
            can.temperature = DrinkTemperature.allCases[
                index % DrinkTemperature.allCases.count
            ]
            can.size = CanSize.allCases[index % CanSize.allCases.count]
            let brandFlavours = tags.flavoursByBrand[brandOffset]
            let brandEditions = tags.editionsByBrand[brandOffset]
            can.flavourTags = [
                brandFlavours[index % brandFlavours.count],
                brandFlavours[(index + 5) % brandFlavours.count],
                brandFlavours[(index + 13) % brandFlavours.count],
            ]
            can.editionTags = [
                brandEditions[index % brandEditions.count],
                brandEditions[(index + 3) % brandEditions.count],
            ]
            can.specialTags = [
                tags.specials[index % tags.specials.count],
                tags.specials[(index + 9) % tags.specials.count],
            ]
            context.insert(can)
            cans.append(can)
        }

        installExpeditions(
            specification: specification,
            cans: cans,
            in: context,
            createdAt: createdAt
        )
    }

    private struct FixtureTags {
        let flavoursByBrand: [[Tag]]
        let editionsByBrand: [[Tag]]
        let specials: [Tag]

        var all: [Tag] {
            flavoursByBrand.flatMap { $0 } + editionsByBrand.flatMap { $0 } + specials
        }
    }

    private static func makeTags(
        specification: SippedRealisticPerformanceFixtureSpecification,
        createdAt: Date
    ) -> FixtureTags {
        var flavoursByBrand: [[Tag]] = []
        var editionsByBrand: [[Tag]] = []
        for (brandOffset, brandID) in brandIDs.enumerated() {
            let flavours = (0..<specification.flavourCountPerBrand).map { index in
                Tag(
                    syncID: deterministicUUID(
                        namespace: 0x1990 + brandOffset,
                        index: index
                    ),
                    createdAt: createdAt,
                    updatedAt: createdAt,
                    revision: 1,
                    name: taxonomyName(kind: "Flavour", brandOffset: brandOffset, index: index),
                    kind: .flavour,
                    brandIDRaw: brandID
                )
            }
            let editions = (0..<specification.editionCountPerBrand).map { index in
                Tag(
                    syncID: deterministicUUID(
                        namespace: 0x19A0 + brandOffset,
                        index: index
                    ),
                    createdAt: createdAt,
                    updatedAt: createdAt,
                    revision: 1,
                    name: taxonomyName(kind: "Edition", brandOffset: brandOffset, index: index),
                    kind: .edition,
                    brandIDRaw: brandID,
                    caffeineMilligrams: 80 + index * 20,
                    taurineMilligrams: 500 + index * 125,
                    sugarGrams: 5 + index * 3,
                    completionTotal: max(specification.canCount / 8, 1)
                )
            }
            flavoursByBrand.append(flavours)
            editionsByBrand.append(editions)
        }
        let specials = (0..<specification.specialTagCount).map { index in
            Tag(
                syncID: deterministicUUID(namespace: 0x19B0, index: index),
                createdAt: createdAt,
                updatedAt: createdAt,
                revision: 1,
                name: taxonomyName(kind: "Special", brandOffset: nil, index: index),
                kind: .special,
                brandIDRaw: nil
            )
        }
        return FixtureTags(
            flavoursByBrand: flavoursByBrand,
            editionsByBrand: editionsByBrand,
            specials: specials
        )
    }

    private static func installExpeditions(
        specification: SippedRealisticPerformanceFixtureSpecification,
        cans: [Can],
        in context: ModelContext,
        createdAt: Date
    ) {
        var packs: [ExpeditionPack] = []
        packs.reserveCapacity(specification.expeditionPackCount)
        for packIndex in 0..<specification.expeditionPackCount {
            let brandOffset = packIndex % brandIDs.count
            let pack = ExpeditionPack(
                syncID: deterministicUUID(namespace: 0x19C0, index: packIndex),
                createdAt: createdAt,
                updatedAt: createdAt,
                revision: 1,
                packID: "issue-198-pack-\(packIndex + 1)",
                brandIDRaw: brandIDs[brandOffset],
                packType: ExpeditionPackType.allCases[
                    packIndex % ExpeditionPackType.allCases.count
                ],
                title: "Synthetic Expedition Pack \(packIndex + 1)",
                countryOrRegion: packIndex.isMultiple(of: 2) ? "GB" : nil,
                lastUpdated: createdAt,
                sourceNotes: "Generated from issue #198 seed \(SippedRealisticPerformanceFixtureSpecification.seed).",
                customIcon: packIndex.isMultiple(of: 2) ? "map.fill" : nil,
                importedAt: createdAt,
                isActive: packIndex == 0
            )
            context.insert(pack)
            packs.append(pack)
        }

        var itemsByPack = Array(repeating: [ExpeditionItem](), count: packs.count)
        for itemIndex in 0..<specification.expeditionItemCount {
            let can = cans[itemIndex % cans.count]
            let brandOffset = brandIDs.firstIndex(of: can.brandIDRaw) ?? 0
            let packOffset: Int
            if packs.count > brandIDs.count,
               brandOffset == 0,
               itemIndex.isMultiple(of: 2) {
                // The upper-bound matrix uses the fifth pack as a second Aurora route while every
                // stored pack remains single-brand, as required by Expedition identity validation.
                packOffset = brandIDs.count
            } else {
                packOffset = min(brandOffset, packs.count - 1)
            }
            let item = ExpeditionItem(
                syncID: deterministicUUID(namespace: 0x19D0, index: itemIndex),
                createdAt: createdAt,
                updatedAt: createdAt,
                revision: 1,
                itemID: "item-\(itemIndex + 1)",
                globalDrinkKey: globalDrinkKey(for: can, itemIndex: itemIndex),
                brandIDRaw: can.brandIDRaw,
                canonicalName: can.name,
                brand: brandName(for: can.brandIDRaw),
                aliases: ["Expedition Alias \(itemIndex + 1)"],
                availability: itemIndex.isMultiple(of: 3) ? "Widely available" : "Regional",
                rarity: itemIndex.isMultiple(of: 10) ? "Rare" : "Common",
                priority: (itemIndex % 5) + 1,
                bestStores: ["Synthetic Shop \((itemIndex % 20) + 1)"],
                itemNotes: longText(prefix: "Expedition", index: itemIndex),
                originalOrder: itemIndex,
                pack: packs[packOffset]
            )
            context.insert(item)
            itemsByPack[packOffset].append(item)
        }
        for (index, pack) in packs.enumerated() {
            pack.items = itemsByPack[index]
        }

        for associationIndex in 0..<specification.associationCount {
            let itemIndex = associationIndex * 2
            let can = cans[itemIndex % cans.count]
            context.insert(GlobalDrinkAssociation(
                syncID: deterministicUUID(namespace: 0x19E0, index: associationIndex),
                createdAt: createdAt,
                updatedAt: createdAt,
                revision: 1,
                globalDrinkKey: globalDrinkKey(for: can, itemIndex: itemIndex),
                brandIDRaw: can.brandIDRaw,
                lastKnownDrinkName: can.name,
                source: .automatic,
                requiresResolution: false,
                targetCan: can
            ))
        }
    }

    private static func photoData(
        for kind: SippedRealisticPerformancePhotoKind,
        thumbnailPhotoData: Data?,
        largePhotoData: Data?
    ) -> Data? {
        switch kind {
        case .none: nil
        case .thumbnail: thumbnailPhotoData
        case .large: largePhotoData
        }
    }

    private static func canName(index: Int) -> String {
        let base = "Synthetic Performance Drink \(String(format: "%05d", index + 1))"
        guard index.isMultiple(of: 17) else { return base }
        return base + " — Extra Long Citrus Raspberry Vanilla International Reserve"
    }

    private static func taxonomyName(kind: String, brandOffset: Int?, index: Int) -> String {
        let scope = brandOffset.map { " Brand \($0 + 1)" } ?? ""
        let base = "\(kind)\(scope) \(String(format: "%02d", index + 1))"
        return index.isMultiple(of: 11)
            ? base + " Extra Long Synthetic Classification Name"
            : base
    }

    private static func contextName(kind: String, index: Int) -> String {
        let base = "\(kind) \(String(format: "%02d", index + 1))"
        return index.isMultiple(of: 9) ? base + " Extended Synthetic Context" : base
    }

    private static func longText(prefix: String, index: Int) -> String {
        "\(prefix) \(index + 1): deterministic synthetic content for scale validation, "
            + "relationship traversal, wrapping, filtering and backup round-trip proof."
    }

    private static func brandName(for brandIDRaw: String) -> String {
        brandPreferencesDocument().brands.first { $0.brandIDRaw == brandIDRaw }?.displayName
            ?? "Synthetic Brand"
    }

    private static func globalDrinkKey(for can: Can, itemIndex: Int) -> String {
        // Expedition v2 structurally encodes its owner before the colon; using the exact UUID
        // brand ID keeps all four synthetic custom-brand packs valid through backup validation.
        "\(can.brandIDRaw.lowercased()):drink-\(itemIndex + 1)"
    }

    nonisolated static func deterministicUUID(namespace: Int, index: Int) -> UUID {
        // A fixed namespace plus index produces stable model identity across every clean fixture.
        UUID(uuidString: String(
            format: "%08X-1980-4000-8000-%012llX",
            namespace,
            UInt64(index)
        ))!
    }
}
#endif
