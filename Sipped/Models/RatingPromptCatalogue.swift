import Foundation

// Rating prompt categories mirror the fixed rating fields without becoming part of the persisted
// Can model. The custom case gives future user-defined categories a deliberately generic route.
nonisolated enum RatingPromptCategory: Hashable, Identifiable, Sendable {
  case main
  case taste
  case canDesign
  case chaosLevel
  case emotionalAttachment
  case custom(String)

  // This ordered list is the single source of truth for the categories currently shown by Sipped.
  static let fixedCategories: [RatingPromptCategory] = [
    .main,
    .taste,
    .canDesign,
    .chaosLevel,
    .emotionalAttachment,
  ]

  // Identifiable uses the enum value itself, so arbitrary custom names never become external UI
  // identifiers even though two future custom categories can still remain distinct in a ForEach.
  var id: RatingPromptCategory { self }

  var accessibilityIdentifierSuffix: String {
    switch self {
    case .main: "main"
    case .taste: "taste"
    case .canDesign: "can-design"
    // Keep the existing rating-control identifier suffix so current UI automation remains stable.
    case .chaosLevel: "chaos"
    case .emotionalAttachment: "emotional-attachment"
    case .custom: "custom"
    }
  }

  var displayName: String {
    switch self {
    case .main: String(localized: "Main Rating")
    case .taste: String(localized: "Taste")
    case .canDesign: String(localized: "Can Design")
    case .chaosLevel: String(localized: "Chaos Level")
    case .emotionalAttachment: String(localized: "Emotional Attachment")
    // User-defined names are presentation data and must remain verbatim rather than being treated
    // as localisation keys or analysed to guess what the category means.
    case .custom(let name): name
    }
  }
}

// Stable IDs decouple tests and future copy migrations from the visual order of each prompt set.
nonisolated struct RatingPrompt: Equatable, Hashable, Identifiable, Sendable {
  let id: String
  let localizationKey: String
  let question: String
}

// Anchors are optional descriptive context for an already-selected value. They never replace the
// star value and custom categories intentionally receive none because their semantics are unknown.
nonisolated struct RatingPromptAnchor: Equatable, Sendable {
  let localizationKey: String
  let text: String
}

// All copy is curated, bundled and deterministic. No record data, notes, media, cloud state or
// activity history enters this catalogue, so asking for help always works offline.
nonisolated enum RatingPromptCatalogue {
  static func prompts(for category: RatingPromptCategory) -> [RatingPrompt] {
    switch category {
    case .main:
      [
        prompt(
          id: "main.first-impression",
          localizationKey: "What is your overall first impression?",
          question: String(localized: "What is your overall first impression?")
        ),
        prompt(
          id: "main.whole-experience",
          localizationKey: "How well does the whole experience come together?",
          question: String(localized: "How well does the whole experience come together?")
        ),
        prompt(
          id: "main.lingering-view",
          localizationKey: "Does your rating still feel right after the aftertaste?",
          question: String(localized: "Does your rating still feel right after the aftertaste?")
        ),
      ]
    case .taste:
      [
        prompt(
          id: "taste.balance",
          localizationKey: "How balanced do the flavours feel?",
          question: String(localized: "How balanced do the flavours feel?")
        ),
        prompt(
          id: "taste.first-sip",
          localizationKey: "What stands out in the first sip?",
          question: String(localized: "What stands out in the first sip?")
        ),
        prompt(
          id: "taste.aftertaste",
          localizationKey: "How does the aftertaste affect your view?",
          question: String(localized: "How does the aftertaste affect your view?")
        ),
      ]
    case .canDesign:
      [
        prompt(
          id: "can-design.identity",
          localizationKey: "How clearly does the artwork express the drink's identity?",
          question: String(localized: "How clearly does the artwork express the drink's identity?")
        ),
        prompt(
          id: "can-design.distinctiveness",
          localizationKey: "How distinctive does the can look beside similar drinks?",
          question: String(localized: "How distinctive does the can look beside similar drinks?")
        ),
        prompt(
          id: "can-design.composition",
          localizationKey: "Do the colours, type and layout work well together?",
          question: String(localized: "Do the colours, type and layout work well together?")
        ),
      ]
    case .chaosLevel:
      [
        prompt(
          id: "chaos.surprise",
          localizationKey: "How surprising or unpredictable does this drink feel?",
          question: String(localized: "How surprising or unpredictable does this drink feel?")
        ),
        prompt(
          id: "chaos.expectation",
          localizationKey: "How far does it depart from what you expected?",
          question: String(localized: "How far does it depart from what you expected?")
        ),
        prompt(
          id: "chaos.intent",
          localizationKey: "Does its intensity feel deliberate or simply busy?",
          question: String(localized: "Does its intensity feel deliberate or simply busy?")
        ),
      ]
    case .emotionalAttachment:
      [
        prompt(
          id: "emotional-attachment.memory",
          localizationKey: "What personal feeling does this drink bring back?",
          question: String(localized: "What personal feeling does this drink bring back?")
        ),
        prompt(
          id: "emotional-attachment.memorability",
          localizationKey: "How memorable does this drink feel to you?",
          question: String(localized: "How memorable does this drink feel to you?")
        ),
        prompt(
          id: "emotional-attachment.connection",
          localizationKey: "Would you feel a connection to it beyond the flavour?",
          question: String(localized: "Would you feel a connection to it beyond the flavour?")
        ),
      ]
    case .custom(let name):
      [
        prompt(
          id: "custom.personal-meaning",
          localizationKey: "What matters most to you when considering %@?",
          question: String(localized: "What matters most to you when considering \(name)?")
        ),
        prompt(
          id: "custom.change",
          localizationKey: "What would move your %@ rating up or down?",
          question: String(localized: "What would move your \(name) rating up or down?")
        ),
        prompt(
          id: "custom.response",
          localizationKey: "Which part of %@ most shapes your response?",
          question: String(localized: "Which part of \(name) most shapes your response?")
        ),
      ]
    }
  }

  static func anchor(
    for category: RatingPromptCategory,
    rating: Double
  ) -> RatingPromptAnchor? {
    // Unset values have no interpretation. The three broad bands keep copy concise while the exact
    // half-star value remains visible and authoritative in the existing control.
    guard rating > 0 else { return nil }
    let band: AnchorBand = rating <= 1.5 ? .lower : (rating <= 3.5 ? .middle : .upper)

    switch (category, band) {
    case (.main, .lower):
      return anchor(
        localizationKey: "The overall experience is not working for you.",
        text: String(localized: "The overall experience is not working for you.")
      )
    case (.main, .middle):
      return anchor(
        localizationKey: "The overall experience feels mixed to you.",
        text: String(localized: "The overall experience feels mixed to you.")
      )
    case (.main, .upper):
      return anchor(
        localizationKey: "The overall experience feels especially strong to you.",
        text: String(localized: "The overall experience feels especially strong to you.")
      )
    case (.taste, .lower):
      return anchor(
        localizationKey: "The flavour balance is not working for you.",
        text: String(localized: "The flavour balance is not working for you.")
      )
    case (.taste, .middle):
      return anchor(
        localizationKey: "Your response to the flavours feels mixed.",
        text: String(localized: "Your response to the flavours feels mixed.")
      )
    case (.taste, .upper):
      return anchor(
        localizationKey: "The flavours work especially well for you.",
        text: String(localized: "The flavours work especially well for you.")
      )
    case (.canDesign, .lower):
      return anchor(
        localizationKey: "The visual design is not working for you.",
        text: String(localized: "The visual design is not working for you.")
      )
    case (.canDesign, .middle):
      return anchor(
        localizationKey: "Your response to the visual design feels mixed.",
        text: String(localized: "Your response to the visual design feels mixed.")
      )
    case (.canDesign, .upper):
      return anchor(
        localizationKey: "The visual design stands out positively for you.",
        text: String(localized: "The visual design stands out positively for you.")
      )
    case (.chaosLevel, .lower):
      return anchor(
        localizationKey: "This feels calm and familiar to you.",
        text: String(localized: "This feels calm and familiar to you.")
      )
    case (.chaosLevel, .middle):
      return anchor(
        localizationKey: "This feels moderately surprising to you.",
        text: String(localized: "This feels moderately surprising to you.")
      )
    case (.chaosLevel, .upper):
      return anchor(
        localizationKey: "This feels highly unpredictable to you.",
        text: String(localized: "This feels highly unpredictable to you.")
      )
    case (.emotionalAttachment, .lower):
      return anchor(
        localizationKey: "This holds little personal connection for you.",
        text: String(localized: "This holds little personal connection for you.")
      )
    case (.emotionalAttachment, .middle):
      return anchor(
        localizationKey: "This holds some personal connection for you.",
        text: String(localized: "This holds some personal connection for you.")
      )
    case (.emotionalAttachment, .upper):
      return anchor(
        localizationKey: "This holds a strong personal connection for you.",
        text: String(localized: "This holds a strong personal connection for you.")
      )
    case (.custom, _):
      return nil
    }
  }

  // Tests inspect these source keys directly so a missing string-catalogue entry is caught even
  // when the development language would otherwise fall back to the English literal at runtime.
  static var allPromptLocalizationKeys: Set<String> {
    let fixed = RatingPromptCategory.fixedCategories.flatMap { prompts(for: $0) }
    return Set((fixed + prompts(for: .custom("Category"))).map(\.localizationKey))
  }

  static var allAnchorLocalizationKeys: Set<String> {
    Set(
      RatingPromptCategory.fixedCategories.flatMap { category in
        [0.5, 2.5, 4.5].compactMap { anchor(for: category, rating: $0)?.localizationKey }
      }
    )
  }

  // The feature's controls and accessibility-only formats are checked beside prompt content so
  // runtime String values cannot accidentally bypass string-catalogue extraction.
  static let allInterfaceLocalizationKeys: Set<String> = [
    "Another prompt",
    "Another rating prompt",
    "Can Design",
    "Chaos Level",
    "Choose which rating the optional question should consider.",
    "Emotional Attachment",
    "Help me rate this",
    "Hide rating help",
    "Hides the optional rating question.",
    "Main Rating",
    "Prompt for",
    "Rating prompt category",
    "Rating prompt for %@: %@",
    "Shows one optional question without changing your ratings.",
    "Shows the next question without changing your rating.",
    "Taste",
  ]

  private enum AnchorBand {
    case lower
    case middle
    case upper
  }

  private static func prompt(
    id: String,
    localizationKey: String,
    question: String
  ) -> RatingPrompt {
    RatingPrompt(id: id, localizationKey: localizationKey, question: question)
  }

  private static func anchor(
    localizationKey: String,
    text: String
  ) -> RatingPromptAnchor {
    RatingPromptAnchor(localizationKey: localizationKey, text: text)
  }
}

// The form owns one transient session. SwiftUI redraws reuse its selected stable IDs, and only an
// explicit advance operation changes the prompt shown for a category.
nonisolated struct RatingPromptSession: Equatable, Sendable {
  private(set) var isExpanded = false
  private(set) var focusedCategory: RatingPromptCategory = .main
  private var selectedPromptIDs: [RatingPromptCategory: String] = [:]

  mutating func toggleExpanded() {
    isExpanded.toggle()
  }

  mutating func focus(_ category: RatingPromptCategory) {
    focusedCategory = category
  }

  func selectedPrompt() -> RatingPrompt {
    let prompts = RatingPromptCatalogue.prompts(for: focusedCategory)
    guard let selectedID = selectedPromptIDs[focusedCategory],
      let selected = prompts.first(where: { $0.id == selectedID })
    else {
      // Every catalogue set is validated by tests as non-empty, so this first prompt is the stable
      // deterministic default whenever a category has not yet been advanced in this form.
      return prompts[0]
    }
    return selected
  }

  @discardableResult
  mutating func advance() -> RatingPrompt {
    let prompts = RatingPromptCatalogue.prompts(for: focusedCategory)
    let currentID = selectedPrompt().id
    let currentIndex = prompts.firstIndex(where: { $0.id == currentID }) ?? 0
    let next = prompts[(currentIndex + 1) % prompts.count]
    selectedPromptIDs[focusedCategory] = next.id
    return next
  }
}
