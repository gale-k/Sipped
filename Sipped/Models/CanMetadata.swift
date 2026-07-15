import SwiftUI

// These optional presets stay intentionally small so logging can remain a fast tap instead of a typing task.
protocol CanMetadataPreset: CaseIterable, Codable, Identifiable, Hashable, RawRepresentable where RawValue == String {
    var displayName: String { get }
    // Metadata presets expose semantic theme tokens so the form, details, and recommendations all
    // resolve their colours from the brand scope in which they are currently rendered.
    var tint: SippedThemeColor { get }
}

enum CanOccasion: String, Codable, CaseIterable, Identifiable, CanMetadataPreset {
    case study = "study"
    case coding = "coding"
    case gaming = "gaming"
    case travel = "travel"
    case tired = "tired"
    case treat = "treat"
    case work = "work"
    case workout = "workout"
    case social = "social"
    case relaxing = "relaxing"

    var id: String { rawValue }

    var displayName: String {
        rawValue.capitalized
    }

    var tint: SippedThemeColor {
        switch self {
        case .study: .rating
        case .coding: .accent
        case .gaming: .flavourTag
        case .travel: .warning
        case .tired: .danger
        case .treat: .success
        case .work: .editionTag
        case .workout: .warning
        case .social: .flavourTag
        case .relaxing: .accent
        }
    }
}

enum CanMood: String, Codable, CaseIterable, Identifiable, CanMetadataPreset {
    case excited = "excited"
    case sleepy = "sleepy"
    case focused = "focused"
    case stressed = "stressed"
    case cosy = "cosy"
    case chaotic = "chaotic"
    case calm = "calm"
    case bored = "bored"
    case celebratory = "celebratory"

    var id: String { rawValue }

    var displayName: String {
        rawValue.capitalized
    }

    var tint: SippedThemeColor {
        switch self {
        case .excited: .rating
        case .sleepy: .warning
        case .focused: .editionTag
        case .stressed: .danger
        case .cosy: .success
        case .chaotic: .flavourTag
        case .calm: .accent
        case .bored: .secondaryText
        case .celebratory: .rating
        }
    }
}
