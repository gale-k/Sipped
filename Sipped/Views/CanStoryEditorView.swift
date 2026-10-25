import SwiftData
import SwiftUI

struct CanStoryEditorView: View {
    let can: Can
    let family: DrinkFamily?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var story: String
    @State private var sharesAcrossPackagingVariants: Bool
    @State private var editSession: CanStoryEditSession
    @State private var conflictReview: CanStoryConflictReview?
    @State private var saveError: String?
    @FocusState private var isStoryFocused: Bool
    #if DEBUG
    @State private var injectedRemoteChange = false
    #endif

    init(
        can: Can,
        family: DrinkFamily? = nil
    ) {
        self.can = can
        self.family = family
        // A draft keeps Cancel non-destructive and prevents every keystroke from changing SwiftData.
        _story = State(initialValue: family?.sharedStory ?? can.story)
        _sharesAcrossPackagingVariants = State(initialValue: family?.sharedStory != nil)
        _editSession = State(initialValue: CanStoryEditSession(can: can, family: family))
    }

    private var trimmedStory: String {
        story.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var hasChanges: Bool {
        editSession.hasChanges(draft)
    }

    private var draft: CanStoryDraft {
        CanStoryDraft(story: story, sharesAcrossPackagingVariants: sharesAcrossPackagingVariants)
    }

    private var wordCount: Int {
        trimmedStory.split(whereSeparator: \.isWhitespace).count
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    storyHeader
                    if family != nil {
                        storySharingCard
                    }
                    storyWritingCard
                    writingHint
                }
                .sippedPrimaryContentLayout(topPadding: 18, bottomPadding: 18)
            }
            .scrollDismissesKeyboard(.interactively)
            .sippedScreenBackground()
            .sippedThemeResponsive()
            .navigationTitle(trimmedStory.isEmpty ? "Add Can Story" : "Edit Can Story")
            .sippedInlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .foregroundStyle(SippedThemeColor.accentText)
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .fontWeight(.bold)
                        .foregroundStyle(SippedThemeColor.accentText)
                        .disabled(!hasChanges)
                }
            }
            .task {
                // Focus after presentation so the editor is ready for immediate transcription.
                await Task.yield()
                isStoryFocused = true
            }
            .alert("Could not save story", isPresented: Binding(
                get: { saveError != nil },
                set: { if !$0 { saveError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(saveError ?? "Please try again.")
            }
            .sheet(item: $conflictReview) { review in
                CanStoryConflictReviewView(
                    review: review,
                    onKeepMine: { save(replacing: review.latest) },
                    onUseLatest: {
                        // Discarding the draft makes no model assignments, so even a newer save
                        // arriving during review remains intact when the editor closes.
                        CanStoryEditStore.refreshObservedStories(in: modelContext)
                        conflictReview = nil
                        dismiss()
                    },
                    onBack: { conflictReview = nil }
                )
            }
            .sippedNavBarStyle()
        }
    }

    private var storyHeader: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(SippedThemeColor.accent.opacity(0.14))
                    .frame(width: 78, height: 78)
                Circle()
                    .stroke(SippedThemeColor.accent.opacity(0.42), lineWidth: 1)
                    .frame(width: 78, height: 78)
                Image(systemName: "book.closed.fill")
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundStyle(SippedThemeColor.accentText)
            }

            Text(can.name)
                .font(.title2.weight(.bold))
                .foregroundStyle(SippedThemeColor.primaryText)
                .multilineTextAlignment(.center)

            Text("The tale printed on the back of the can")
                .font(.subheadline)
                .foregroundStyle(SippedThemeColor.secondaryText)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }

    private var storyWritingCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "quote.opening")
                .font(.title2.weight(.bold))
                .foregroundStyle(SippedThemeColor.accent.opacity(0.7))

            ZStack(alignment: .topLeading) {
                if story.isEmpty {
                    Text("Write the can's story here…")
                        .sippedStoryTextStyle(size: 19.5)
                        .foregroundStyle(SippedThemeColor.secondaryText.opacity(0.75))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 8)
                        .allowsHitTesting(false)
                }

                TextEditor(text: $story)
                    .focused($isStoryFocused)
                    .sippedStoryTextStyle(size: 19.5)
                    .foregroundStyle(SippedThemeColor.primaryText)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 260)
                    .tint(SippedThemeColor.accent)
                    .accessibilityLabel("Can story")
            }

            HStack {
                Text("\(wordCount) word\(wordCount == 1 ? "" : "s")")
                Spacer()
                Text("\(story.count) characters")
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(SippedThemeColor.secondaryText)
        }
        .padding(18)
        .background(
            SippedLinearGradient(
                colors: [SippedThemeColor.accent.opacity(0.1), SippedThemeColor.elevatedCard],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 22, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(SippedThemeColor.accent.opacity(0.38), lineWidth: 1)
        )
    }

    private var storySharingCard: some View {
        Toggle(isOn: $sharesAcrossPackagingVariants) {
            VStack(alignment: .leading, spacing: 5) {
                Label("Share across packaging variants", systemImage: "link")
                    .font(.headline)
                    .foregroundStyle(SippedThemeColor.primaryText)
                Text(
                    "Use one story for every linked package in this family. Turning sharing off keeps each current copy in place."
                )
                .font(.caption)
                .foregroundStyle(SippedThemeColor.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint(SippedThemeColor.accent)
        .padding(16)
        .background(
            SippedThemeColor.elevatedCard,
            in: RoundedRectangle(cornerRadius: 20, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(SippedThemeColor.accent.opacity(0.3), lineWidth: 1)
        )
        .accessibilityIdentifier("can-story.share-packaging-variants")
    }

    private var writingHint: some View {
        Label("Paragraph breaks and punctuation will appear exactly as written on the can profile.", systemImage: "sparkles")
            .font(.caption)
            .foregroundStyle(SippedThemeColor.secondaryText)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
    }

    private func save(replacing reviewed: CanStoryEditSnapshot? = nil) {
        do {
            #if DEBUG
            try injectRemoteChangeIfRequested()
            #endif
            let result = try CanStoryEditStore.save(
                session: editSession, draft: draft, replacing: reviewed, context: modelContext
            )
            switch result {
            case .conflict(let latest):
                isStoryFocused = false
                conflictReview = CanStoryConflictReview(draft: draft, latest: latest)
                return
            case .saved(let event):
                // Activity is recorded only after the entire story/family transaction commits.
                Task { try? await TrackingActivityStore.shared.record(event) }
            case .unchanged:
                break
            }
            conflictReview = nil
            isStoryFocused = false
            SippedHaptics.notification(.success)
            dismiss()
        } catch {
            conflictReview = nil
            saveError = error.localizedDescription
        }
    }

    #if DEBUG
    private func injectRemoteChangeIfRequested() throws {
        let environment = ProcessInfo.processInfo.environment
        guard !injectedRemoteChange, environment["SIPPED_UI_TESTING"] == "1",
              environment["SIPPED_TEST_SESSION_ID"] != nil,
              environment["SIPPED_TEST_BRAND_FIXTURE"] == "photo-navigation",
              environment["SIPPED_TEST_STORY_REMOTE_CHANGE"] == "overlap" else { return }
        // A deterministic local save after draft capture exercises the real review UI. This is
        // confined to an isolated Debug fixture and does not stand in for live CloudKit transport.
        injectedRemoteChange = true
        let transaction = ModelContext(modelContext.container)
        transaction.autosaveEnabled = false
        let syncID = editSession.syncID
        if let current = try transaction.fetch(FetchDescriptor<Can>(
            predicate: #Predicate { $0.syncID == syncID }
        )).first {
            current.story = "A newer saved story."
            try transaction.saveWithRollback()
        }
    }
    #endif
}

private struct CanStoryConflictReview: Identifiable {
    let id = UUID()
    let draft: CanStoryDraft
    let latest: CanStoryEditSnapshot
}

private struct CanStoryConflictReviewView: View {
    let review: CanStoryConflictReview
    let onKeepMine: () -> Void
    let onUseLatest: () -> Void
    let onBack: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("The saved story or sharing setting changed while you were editing. Review both versions before choosing which to keep.")
                        .foregroundStyle(.secondary)
                    version(title: "Mine", values: review.draft)
                    version(title: "Latest Saved", values: review.latest.values)
                    Button("Keep Mine", action: onKeepMine)
                        .buttonStyle(.borderedProminent)
                        .foregroundStyle(SippedThemeColor.onAccent)
                    Button("Use Latest", action: onUseLatest)
                        .buttonStyle(.bordered)
                }
                .sippedPrimaryContentLayout(topPadding: 20, bottomPadding: 20)
            }
            .sippedScreenBackground()
            .navigationTitle("Review Story Changes")
            .sippedInlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Back", action: onBack)
                }
            }
        }
        .sippedThemeTint()
        .sippedThemeResponsive()
        #if os(macOS)
        // Match the established conflict-review sheet's desktop reading space.
        .frame(width: 820, height: 620)
        #endif
    }

    private func version(title: String, values: CanStoryDraft) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            Text(values.story.isEmpty ? "No story" : values.story)
                .textSelection(.enabled)
            Text(values.sharesAcrossPackagingVariants ? "Shared across packaging variants" : "Package-specific story")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(SippedThemeColor.card, in: RoundedRectangle(cornerRadius: 14))
    }
}
