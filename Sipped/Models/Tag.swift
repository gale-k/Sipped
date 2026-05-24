import Foundation
import SwiftData

enum TagKind: String, Codable, CaseIterable, Identifiable {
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
    var flavourCans: [Can] = []
    var editionCans: [Can] = []
    var specialCans: [Can] = []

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

extension Can {
    var caffeineMilligrams: Int {
        Int((Double(editionTags.first?.caffeineMilligrams ?? Tag.defaultCaffeineMilligrams) * displaySize.caffeineMultiplier).rounded())
    }

    var taurineMilligrams: Int {
        Int((Double(editionTags.first?.taurineMilligrams ?? Tag.defaultTaurineMilligrams) * displaySize.caffeineMultiplier).rounded())
    }

    var sugarGrams: Int {
        customSugarGrams ?? Int((Double(editionTags.first?.sugarGrams ?? Tag.defaultSugarGrams) * displaySize.caffeineMultiplier).rounded())
    }
}
