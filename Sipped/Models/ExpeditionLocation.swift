import Foundation

// Stable location identities keep expedition behaviour independent from user-facing names and pack titles.
nonisolated enum ExpeditionLocationKind: String, Codable, Sendable {
    case country
    case region
}

nonisolated struct ExpeditionLocation: Identifiable, Hashable, Codable, Sendable {
    let id: String
    let displayName: String
    let kind: ExpeditionLocationKind
    let parentRegionID: String?
    let aliases: [String]
}

// Matching has an explicit neutral and unknown state so malformed legacy data never becomes an away claim.
nonisolated enum ExpeditionHomeRelationship: String, Equatable, Sendable {
    case unset
    case exactHome
    case withinHomeRegion
    case away
    case unknown
}

nonisolated enum ExpeditionLocationCatalogue {
    // Region membership is app-owned and deterministic rather than inferred from translated display text.
    private static let regionMembers: [String: Set<String>] = [
        "region:africa": Set(["DZ", "AO", "BJ", "BW", "BF", "BI", "CV", "CM", "CF", "TD", "KM", "CG", "CD", "CI", "DJ", "EG", "GQ", "ER", "SZ", "ET", "GA", "GM", "GH", "GN", "GW", "KE", "LS", "LR", "LY", "MG", "MW", "ML", "MR", "MU", "MA", "MZ", "NA", "NE", "NG", "RW", "ST", "SN", "SC", "SL", "SO", "ZA", "SS", "SD", "TZ", "TG", "TN", "UG", "ZM", "ZW"]),
        "region:asia": Set(["AF", "AM", "AZ", "BD", "BT", "BN", "KH", "CN", "GE", "IN", "ID", "JP", "KZ", "KG", "LA", "MY", "MV", "MN", "MM", "NP", "KP", "KR", "PK", "PH", "SG", "LK", "TJ", "TH", "TL", "TM", "UZ", "VN"]),
        "region:europe": Set(["AL", "AD", "AT", "BY", "BE", "BA", "BG", "HR", "CY", "CZ", "DK", "EE", "FI", "FR", "DE", "GR", "HU", "IS", "IE", "IT", "XK", "LV", "LI", "LT", "LU", "MT", "MD", "MC", "ME", "NL", "MK", "NO", "PL", "PT", "RO", "RU", "SM", "RS", "SK", "SI", "ES", "SE", "CH", "TR", "UA", "GB", "VA"]),
        "region:middle-east": Set(["BH", "CY", "EG", "IR", "IQ", "IL", "JO", "KW", "LB", "OM", "PS", "QA", "SA", "SY", "TR", "AE", "YE"]),
        "region:north-america": Set(["CA", "MX", "US"]),
        "region:latin-america-caribbean": Set(["AG", "AR", "BS", "BB", "BZ", "BO", "BR", "CL", "CO", "CR", "CU", "DM", "DO", "EC", "SV", "GD", "GT", "GY", "HT", "HN", "JM", "NI", "PA", "PY", "PE", "KN", "LC", "VC", "SR", "TT", "UY", "VE"]),
        "region:oceania": Set(["AU", "FJ", "KI", "MH", "FM", "NR", "NZ", "PW", "PG", "WS", "SB", "TO", "TV", "VU"])
    ]

    private static let regions: [ExpeditionLocation] = [
        .init(id: "region:africa", displayName: "Africa", kind: .region, parentRegionID: nil, aliases: []),
        .init(id: "region:asia", displayName: "Asia", kind: .region, parentRegionID: nil, aliases: []),
        .init(id: "region:europe", displayName: "Europe", kind: .region, parentRegionID: nil, aliases: ["European"]),
        .init(id: "region:middle-east", displayName: "Middle East", kind: .region, parentRegionID: nil, aliases: ["Middle Eastern"]),
        .init(id: "region:north-america", displayName: "North America", kind: .region, parentRegionID: nil, aliases: []),
        .init(id: "region:latin-america-caribbean", displayName: "Latin America and the Caribbean", kind: .region, parentRegionID: nil, aliases: ["Latin America", "South America", "Caribbean"]),
        .init(id: "region:oceania", displayName: "Oceania", kind: .region, parentRegionID: nil, aliases: ["Australasia"])
    ]

    private static let countryAliases: [String: [String]] = [
        "GB": ["UK", "Great Britain", "Britain"],
        "US": ["USA", "U.S.A.", "United States of America"],
        "KR": ["South Korea"],
        "KP": ["North Korea"],
        "RU": ["Russia"],
        "VN": ["Vietnam"]
    ]

    static let allLocations: [ExpeditionLocation] = {
        let locale = Locale(identifier: "en_GB")
        let countries = Locale.Region.isoRegions.compactMap { region -> ExpeditionLocation? in
            let code = region.identifier.uppercased()
            guard code.count == 2, let name = locale.localizedString(forRegionCode: code) else { return nil }
            let parent = regionMembers.first(where: { $0.value.contains(code) })?.key
            return ExpeditionLocation(
                id: "country:\(code)",
                displayName: name,
                kind: .country,
                parentRegionID: parent,
                aliases: countryAliases[code] ?? []
            )
        }
        return (regions + countries).sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }()

    private static let byID = Dictionary(uniqueKeysWithValues: allLocations.map { ($0.id, $0) })

    static func location(id: String?) -> ExpeditionLocation? {
        guard let id else { return nil }
        return byID[id]
    }

    static func resolve(_ legacyValue: String?) -> ExpeditionLocation? {
        guard let value = legacyValue?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        if let stable = byID[value] { return stable }
        let needle = normalized(value)
        return allLocations.first { location in
            normalized(location.displayName) == needle || location.aliases.contains { normalized($0) == needle }
        }
    }

    static func selectableLocations(from geographyValues: [String?], retaining selectedID: String?) -> [ExpeditionLocation] {
        // Resolving imported values here keeps the picker finite while retaining a previously valid choice.
        var locations = Set(geographyValues.compactMap(resolve))
        if let selected = location(id: selectedID) { locations.insert(selected) }
        return locations.sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }

    static func relationship(expedition: ExpeditionLocation?, home: ExpeditionLocation?) -> ExpeditionHomeRelationship {
        guard let home else { return .unset }
        guard let expedition else { return .unknown }
        if expedition.id == home.id { return .exactHome }
        if expedition.kind == .country, home.kind == .region, expedition.parentRegionID == home.id { return .withinHomeRegion }
        if expedition.kind == .region, home.kind == .country, home.parentRegionID == expedition.id { return .withinHomeRegion }
        if expedition.kind == .country, home.kind == .country,
           let expeditionRegion = expedition.parentRegionID, expeditionRegion == home.parentRegionID {
            return .withinHomeRegion
        }
        return .away
    }

    private static func normalized(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_GB"))
            .lowercased()
            .filter { $0.isLetter || $0.isNumber }
    }
}

nonisolated enum ExpeditionHomeBasePreference {
    static let storageKey = "expeditions.homeBaseLocationID"

    // Empty storage is the deliberate unset state; unsupported raw IDs remain untouched for future migration.
    static func resolvedLocation(rawIdentifier: String) -> ExpeditionLocation? {
        ExpeditionLocationCatalogue.location(id: rawIdentifier.isEmpty ? nil : rawIdentifier)
    }
}

nonisolated struct ExpeditionPresentation: Equatable, Sendable {
    let relationship: ExpeditionHomeRelationship
    let availabilityText: String
    let progressText: String
    let contextText: String
}

nonisolated enum ExpeditionPresentationFormatter {
    static func presentation(
        packType: ExpeditionPackType,
        geography: String?,
        homeIdentifier: String,
        missing: Int,
        wishlisted: Int,
        wishlistFeaturesEnabled: Bool = true
    ) -> ExpeditionPresentation {
        let expedition = packType.requiresGeography ? ExpeditionLocationCatalogue.resolve(geography) : nil
        let home = ExpeditionHomeBasePreference.resolvedLocation(rawIdentifier: homeIdentifier)
        let relationship: ExpeditionHomeRelationship
        if homeIdentifier.isEmpty {
            relationship = .unset
        } else if home == nil || (packType.requiresGeography && expedition == nil) {
            relationship = .unknown
        } else if packType.requiresGeography {
            relationship = ExpeditionLocationCatalogue.relationship(expedition: expedition, home: home)
        } else {
            relationship = .unset
        }

        let locationName = expedition?.displayName ?? geography?.trimmingCharacters(in: .whitespacesAndNewlines)
        let availability: String
        let context: String?
        switch relationship {
        case .exactHome:
            availability = "Available at home"
            context = nil
        case .withinHomeRegion:
            availability = "Available within your home region"
            context = locationName.map { "Available elsewhere in your home region: \($0)" } ?? "Available within your home region"
        case .away:
            availability = "Available away from home"
            context = locationName.map { "Explore the \($0) expedition" } ?? "Explore this expedition"
        case .unset, .unknown:
            availability = locationName.map { "Available in \($0)" } ?? "Expedition availability"
            context = "Explore this expedition"
        }
        return ExpeditionPresentation(
            relationship: relationship,
            availabilityText: availability,
            // The caller supplies the presentation-only missing total. Hiding the second phrase
            // removes wishlist terminology without changing expedition matches or saved links.
            progressText: wishlistFeaturesEnabled
                ? "\(missing) missing • \(wishlisted) wishlisted"
                : "\(missing) missing",
            contextText: context ?? ""
        )
    }
}
