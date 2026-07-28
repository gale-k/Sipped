import Foundation
import SwiftData

// SwiftData's generated persistence code needs to encode and decode tag kinds from a nonisolated context,
// so this type stays detached from the app's default MainActor isolation.
nonisolated enum TagKind: String, Codable, CaseIterable, Identifiable {
    case flavour = "flavour"
    case edition = "edition"
    case special = "special"

    var id: String { rawValue }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let rawValue = try container.decode(String.self)

        switch rawValue {
        case Self.flavour.rawValue:
            self = .flavour
        case Self.edition.rawValue, "variety":
            self = .edition
        case Self.special.rawValue:
            self = .special
        default:
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unknown tag kind: \(rawValue)"
            )
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    var displayName: String {
        switch self {
        case .flavour: "Flavour"
        case .edition: "Edition"
        case .special: "Special"
        }
    }

    var pluralDisplayName: String {
        switch self {
        case .flavour: "Flavours"
        case .edition: "Editions"
        case .special: "Special"
        }
    }
}

extension SippedSchemaV1 {
// Tag remains part of the immutable V1 schema while the typealias preserves all current call sites.
@Model
final class Tag {
    static let defaultCaffeineMilligrams = 160
    static let defaultTaurineMilligrams = 2000
    static let defaultSugarGrams = 55

    var name: String
    var kind: TagKind
    var caffeineMilligrams: Int?
    var taurineMilligrams: Int?
    var sugarGrams: Int?
    var completionTotal: Int?
    var flavourCans: [SippedSchemaV1.Can] = []
    var editionCans: [SippedSchemaV1.Can] = []
    var specialCans: [SippedSchemaV1.Can] = []

    init(
        name: String,
        kind: TagKind,
        caffeineMilligrams: Int? = nil,
        taurineMilligrams: Int? = nil,
        sugarGrams: Int? = nil,
        completionTotal: Int? = nil
    ) {
        self.name = name
        self.kind = kind
        self.caffeineMilligrams = caffeineMilligrams
        self.taurineMilligrams = taurineMilligrams
        self.sugarGrams = sugarGrams
        self.completionTotal = completionTotal
    }
}
}

// Live feature code uses V4 after the verified adoption cutover. Frozen migration code continues
// to name historical nested types explicitly and therefore cannot mutate the preserved V3 store.
typealias Tag = SippedSchemaV4.Tag
