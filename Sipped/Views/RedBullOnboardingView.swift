import SwiftUI

struct RedBullOnboardingView: View {
  typealias CompletionHandler = (
    RedBullOnboardingDraft,
    String?,
    CataloguePack?,
    ExpeditionImportAnalysis?
  ) throws -> RedBullOnboardingCompletion

  @Environment(\.dismiss) private var dismiss
  @StateObject private var model: RedBullOnboardingModel
  @State private var hasLoaded = false
  @State private var completion: RedBullOnboardingCompletion?
  private let onComplete: CompletionHandler

  init(
    preference: BrandPreference?,
    layout: FridgeLayoutDocument,
    onComplete: @escaping CompletionHandler
  ) {
    _model = StateObject(
      wrappedValue: RedBullOnboardingModel(preference: preference, layout: layout)
    )
    self.onComplete = onComplete
  }

  var body: some View {
    NavigationStack {
      Group {
        switch model.phase {
        case .loading:
          ProgressView("Checking bundled catalogue…")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
          failureContent(message)
        case .complete:
          completionContent
        case .ready, .saving:
          onboardingContent
        }
      }
      .navigationTitle(model.phase == .complete ? "Red Bull Ready" : "Add Red Bull")
      .sippedInlineNavigationTitle()
      .toolbar { onboardingToolbar }
    }
    .frame(minWidth: 340, idealWidth: 600, minHeight: 520, idealHeight: 760)
    .interactiveDismissDisabled(model.phase == .saving)
    .task {
      // The model is intentionally ephemeral. Dismissal or process interruption before Done
      // discards it without touching preference, layout or collection storage.
      guard !hasLoaded else { return }
      hasLoaded = true
      model.load()
    }
  }

  private var onboardingContent: some View {
    VStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 6) {
        Text("Step \(stepNumber) of \(RedBullOnboardingStep.allCases.count)")
          .font(.caption.weight(.semibold))
          .foregroundStyle(SippedThemeColor.secondaryText)
        ProgressView(
          value: Double(stepNumber),
          total: Double(RedBullOnboardingStep.allCases.count)
        )
        .accessibilityLabel("Onboarding progress")
        .accessibilityValue(
          "Step \(stepNumber) of \(RedBullOnboardingStep.allCases.count), \(model.step.title)"
        )
      }
      .padding(.horizontal)
      .padding(.top, 12)

      ScrollView {
        VStack(alignment: .leading, spacing: 20) {
          stepContent
        }
        .frame(maxWidth: 620, alignment: .leading)
        .padding()
      }
    }
    .sippedScreenBackground()
    .disabled(model.phase == .saving)
    .overlay {
      if model.phase == .saving {
        ProgressView("Saving Red Bull setup…")
          .padding(20)
          .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
      }
    }
  }

  @ViewBuilder
  private var stepContent: some View {
    switch model.step {
    case .welcome:
      onboardingHeader(
        monogram: "RB",
        title: "Track Red Bull in Sipped",
        message: "This short setup keeps catalogue facts, your collection and fridge choices separate."
      )
      infoCard(
        title: "Nothing is created yet",
        systemImage: "checkmark.shield.fill",
        message: "You can review every choice. Cancel leaves Red Bull disabled and creates no drink records."
      )

    case .catalogue:
      onboardingHeader(
        monogram: "25",
        title: "UK current-range catalogue",
        message: "A source-dated offline catalogue is bundled with this version of Sipped."
      )
      if let catalogue = model.catalogue {
        infoCard(
          title: "\(catalogue.drinks.count) factual products",
          systemImage: "books.vertical.fill",
          message: "Source snapshot: \(catalogue.sourceDate). Catalogue entries are definitions only; enabling them creates no collection rows."
        )
        VStack(alignment: .leading, spacing: 8) {
          ForEach(catalogue.drinks.prefix(6)) { drink in
            Label(drink.factualName, systemImage: "cylinder.fill")
          }
          if catalogue.drinks.count > 6 {
            Text("Plus \(catalogue.drinks.count - 6) more products")
              .font(.footnote.weight(.semibold))
              .foregroundStyle(SippedThemeColor.secondaryText)
          }
        }
        .accessibilityElement(children: .contain)
      }
      infoCard(
        title: "Original Sipped visuals",
        systemImage: "paintbrush.pointed.fill",
        message: "The catalogue uses neutral can silhouettes, text and accessible colour accents. It includes no copied product imagery, logos or marketing copy."
      )

    case .fridge:
      onboardingHeader(
        monogram: "F",
        title: "Choose fridge visibility",
        message: "Red Bull stays accessible when enabled even if you keep it out of the fridge."
      )
      Toggle("Show Red Bull in the fridge", isOn: $model.draft.showInFridge)
        .font(.headline)
        .accessibilityHint("Visibility does not create or delete collection data.")
      if case .hiddenBecauseFull = model.initialPlacementResolution {
        infoCard(
          title: "Fridge is currently full",
          systemImage: "refrigerator",
          message: "Red Bull will be enabled but hidden. You can make space later in Edit Fridge."
        )
      } else {
        infoCard(
          title: model.draft.showInFridge ? "Next safe position" : "Enabled but hidden",
          systemImage: model.draft.showInFridge ? "square.grid.2x2.fill" : "eye.slash.fill",
          message: model.draft.showInFridge
            ? "Sipped will reuse a valid previous position or choose the first available logical slot."
            : "Your choice can be changed later without affecting catalogue or personal data."
        )
      }

    case .theme:
      onboardingHeader(
        monogram: "T",
        title: "Choose a theme preference",
        message: "Theme choice never changes brand identity or drink data."
      )
      themeChoiceButton(
        title: "Use global app theme",
        subtitle: "Recommended default until you choose otherwise.",
        choice: .global
      )
      themeChoiceButton(
        title: "Use Red Bull recommendation",
        subtitle: themeTitle(model.recommendedThemeRawID),
        choice: .recommended
      )
      if case .preserveUnknown(let rawID) = model.draft.themeChoice {
        themeChoiceButton(
          title: "Keep saved theme",
          subtitle: "Unavailable in this version · \(rawID)",
          choice: .preserveUnknown(rawID)
        )
      }
      ForEach(model.compatibleThemes) { theme in
        themeChoiceButton(
          title: theme.title,
          subtitle: "Compatible base theme",
          choice: .specific(theme.rawValue)
        )
      }
      if case .preserveUnknown = model.draft.themeChoice {
        Label("The unavailable saved theme will be preserved unless you choose a replacement.", systemImage: "externaldrive.fill")
          .font(.footnote)
          .foregroundStyle(SippedThemeColor.secondaryText)
      }

    case .expedition:
      onboardingHeader(
        monogram: "UK",
        title: "Optional UK checklist",
        message: "This Sipped-owned expedition mirrors the bundled 25-product snapshot. It is not an official Red Bull checklist."
      )
      Toggle(
        "Install UK current-range checklist",
        isOn: Binding(
          get: { model.draft.includeUKExpedition },
          set: { model.setIncludeUKExpedition($0) }
        )
      )
      .font(.headline)
      .disabled(model.expeditionAnalysis == nil)
      if let error = model.optionalExpeditionErrorMessage {
        infoCard(
          title: "Checklist unavailable",
          systemImage: "exclamationmark.triangle.fill",
          message: "\(error) You can still enable Red Bull with its catalogue."
        )
      } else {
        infoCard(
          title: "Explicitly optional",
          systemImage: "checklist",
          message: "Installing the checklist creates expedition rows only. It never creates drinks in your collection."
        )
      }

    case .review:
      onboardingHeader(
        monogram: "✓",
        title: "Review Red Bull setup",
        message: "Done validates every bundled file again and publishes brand enablement last."
      )
      reviewRow("Brand", value: "Red Bull")
      reviewRow("Catalogue", value: "\(model.catalogue?.drinks.count ?? 0) UK products")
      reviewRow("Fridge", value: model.draft.showInFridge ? "Show if space is available" : "Keep hidden")
      reviewRow("Theme", value: selectedThemeTitle)
      reviewRow(
        "UK checklist",
        value: model.draft.includeUKExpedition ? "Install" : "Not now"
      )
      infoCard(
        title: "Your data remains yours",
        systemImage: "externaldrive.fill",
        message: "Done also saves any changes already staged in Brands & Fridge. Disabling Red Bull later preserves collection, history, images, ratings, expedition progress, theme and position data. It does not replay achievements or notifications."
      )
    }
  }

  @ToolbarContentBuilder
  private var onboardingToolbar: some ToolbarContent {
    if model.phase == .complete {
      ToolbarItem(placement: .confirmationAction) {
        Button("Close") { dismiss() }
      }
    } else {
      ToolbarItem(placement: .cancellationAction) {
        Button("Cancel") { dismiss() }
          .disabled(model.phase == .saving)
      }
      if model.phase == .ready, model.step != .welcome {
        ToolbarItem(placement: .navigation) {
          Button("Back") { model.moveBack() }
        }
      }
      if model.phase == .ready {
        ToolbarItem(placement: .confirmationAction) {
          if model.step == .review {
            Button("Done") { completeOnboarding() }
              .fontWeight(.semibold)
          } else {
            Button("Next") { model.moveForward() }
              .fontWeight(.semibold)
          }
        }
      }
    }
  }

  private func failureContent(_ message: String) -> some View {
    ContentUnavailableView {
      Label("Couldn’t finish setup", systemImage: "exclamationmark.triangle.fill")
    } description: {
      Text(message)
    } actions: {
      Button("Retry") { model.retry() }
      Button("Cancel", role: .cancel) { dismiss() }
    }
    .sippedScreenBackground()
  }

  private var completionContent: some View {
    ContentUnavailableView {
      Label("Red Bull is enabled", systemImage: "checkmark.circle.fill")
    } description: {
      if case .hiddenBecauseFull = completion?.placementResolution {
        Text("Your fridge was full, so Red Bull is enabled and safely kept hidden for now.")
      } else {
        Text("Your catalogue and choices are ready. No collection drink records were created.")
      }
    } actions: {
      Button("Close") { dismiss() }
        .buttonStyle(.borderedProminent)
    }
    .sippedScreenBackground()
  }

  private func onboardingHeader(monogram: String, title: String, message: String) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(monogram)
        .font(.system(.title2, design: .rounded, weight: .black))
        .foregroundStyle(.white)
        .frame(width: 58, height: 58)
        .background(Color(red: 0.25, green: 0.38, blue: 0.62), in: RoundedRectangle(cornerRadius: 18))
        .accessibilityHidden(true)
      Text(title)
        .font(.largeTitle.bold())
        .accessibilityAddTraits(.isHeader)
      Text(message)
        .font(.body)
        .foregroundStyle(SippedThemeColor.secondaryText)
    }
  }

  private func infoCard(title: String, systemImage: String, message: String) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Label(title, systemImage: systemImage)
        .font(.headline)
      Text(message)
        .font(.subheadline)
        .foregroundStyle(SippedThemeColor.secondaryText)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding()
    .background(SippedThemeColor.card, in: RoundedRectangle(cornerRadius: 18))
  }

  private func themeChoiceButton(
    title: String,
    subtitle: String,
    choice: RedBullOnboardingThemeChoice
  ) -> some View {
    Button {
      model.setThemeChoice(choice)
    } label: {
      HStack(spacing: 12) {
        Image(systemName: model.draft.themeChoice == choice ? "checkmark.circle.fill" : "circle")
          .foregroundStyle(SippedThemeColor.accent)
        VStack(alignment: .leading, spacing: 2) {
          Text(title)
            .foregroundStyle(SippedThemeColor.primaryText)
          Text(subtitle)
            .font(.caption)
            .foregroundStyle(SippedThemeColor.secondaryText)
        }
        Spacer()
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityValue(model.draft.themeChoice == choice ? "Selected" : "Not selected")
  }

  private func reviewRow(_ title: String, value: String) -> some View {
    LabeledContent(title, value: value)
      .padding(.vertical, 4)
  }

  private func completeOnboarding() {
    model.beginSaving()
    do {
      completion = try onComplete(
        model.draft,
        model.resolvedThemeRawID(),
        model.catalogue,
        model.expeditionAnalysis
      )
      model.finishSaving()
    } catch {
      model.failSaving(error)
    }
  }

  private var stepNumber: Int {
    (RedBullOnboardingStep.allCases.firstIndex(of: model.step) ?? 0) + 1
  }

  private var selectedThemeTitle: String {
    switch model.draft.themeChoice {
    case .global: "Global app theme"
    case .recommended: "Recommended · \(themeTitle(model.recommendedThemeRawID))"
    case .specific(let rawID): themeTitle(rawID)
    case .preserveUnknown(let rawID): "Keep saved theme · \(rawID)"
    }
  }

  private func themeTitle(_ rawID: String) -> String {
    SippedAppTheme(rawValue: rawID)?.title ?? rawID
  }
}
