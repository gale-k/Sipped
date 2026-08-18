import SwiftData
import SwiftUI

struct CanStoryEditorView: View {
    let can: Can
    let family: DrinkFamily?
    let packagingLinks: [PackagingVariantLink]

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var story: String
    @State private var sharesAcrossPackagingVariants: Bool
    @State private var saveError: String?
    @FocusState private var isStoryFocused: Bool

    init(
        can: Can,
        family: DrinkFamily? = nil,
        packagingLinks: [PackagingVariantLink] = []
    ) {
        self.can = can
        self.family = family
        self.packagingLinks = packagingLinks
        // A draft keeps Cancel non-destructive and prevents every keystroke from changing SwiftData.
        _story = State(initialValue: family?.sharedStory ?? can.story)
        _sharesAcrossPackagingVariants = State(initialValue: family?.sharedStory != nil)
    }

    private var trimmedStory: String {
        story.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var hasChanges: Bool {
        story != (family?.sharedStory ?? can.story)
            || sharesAcrossPackagingVariants != (family?.sharedStory != nil)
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
                    Button("Save", action: save)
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

    private func save() {
        do {
            try PackagingVariantStore.updateStory(
                story,
                for: can,
                family: family,
                shareAcrossVariants: sharesAcrossPackagingVariants,
                links: packagingLinks,
                context: modelContext
            )
            // Story visibility belongs to the brand. Saving text must not rewrite the retained
            // compatibility flag that older backups and app versions may still inspect.
            try modelContext.saveWithRollback()
            let event = TrackingActivityEvent(
                brandID: can.resolvedBrandID,
                backupID: can.backupID,
                kind: .edited,
                drinkNameSnapshot: can.name,
                statusRaw: can.status.rawValue
            )
            Task { try? await TrackingActivityStore.shared.record(event) }
            SippedHaptics.notification(.success)
            dismiss()
        } catch {
            saveError = error.localizedDescription
        }
    }
}
