import Foundation
import SwiftData

enum TagKind: String, Codable, CaseIterable, Identifiable {
    case flavour = "flavour"
    case edition = "edition"

    var id: String { rawValue }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let rawValue = try container.decode(String.self)

        switch rawValue {
        case Self.flavour.rawValue:
            self = .flavour
        case Self.edition.rawValue, "variety":
            self = .edition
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
        }
    }

    var pluralDisplayName: String {
        switch self {
        case .flavour: "Flavours"
        case .edition: "Editions"
        }
    }
}

@Model
final class Tag {
    var name: String
    var kind: TagKind

    init(name: String, kind: TagKind) {
        self.name = name
        self.kind = kind
    }
}
