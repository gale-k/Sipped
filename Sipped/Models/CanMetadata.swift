import SwiftUI

// These optional presets stay intentionally small so logging can remain a fast tap instead of a typing task.
protocol CanMetadataPreset: CaseIterable, Codable, Identifiable, Hashable, RawRepresentable where RawValue == String {
    var displayName: String { get }
    var tint: Color { get }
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

    var tint: Color {
        switch self {
        case .study: .statYellow
        case .coding: .monsterGreen
        case .gaming: .flavourTag
        case .travel: .statOrange
        case .tired: .statRed
        case .treat: .successGreen
        case .work: .editionTag
        case .workout: .statOrange
        case .social: .flavourTag
        case .relaxing: .monsterGreen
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

    var tint: Color {
        switch self {
        case .excited: .statYellow
        case .sleepy: .statOrange
        case .focused: .editionTag
        case .stressed: .statRed
        case .cosy: .successGreen
        case .chaotic: .flavourTag
        case .calm: .monsterGreen
        case .bored: .monsterSecondaryText
        case .celebratory: .statYellow
        }
    }
}
