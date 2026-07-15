import SwiftUI
import SwiftData

struct TagPickerView: View {
    let kind: TagKind
    @Binding var selectedTags: [Tag]
    let trackingContext: TrackingRecordContext
    // Forms can stage a new tag until their parent record saves, while standalone pickers
    // continue creating a global tag immediately.
    var onCreateTag: ((Tag) -> Void)? = nil

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Tag.name) private var allTags: [Tag]
    @State private var newTagName: String = ""
    @FocusState private var isAddingTagFocused: Bool
    @Namespace private var tagSelectionNamespace

    private var expectedBrandIDRaw: String? {
        BrandTrackingPolicy.tagBrandIDRaw(kind: kind, context: trackingContext)
    }

    private var availableTags: [Tag] {
        allTags.filter { $0.kind == kind && $0.brandIDRaw == expectedBrandIDRaw }
    }

    private var unselectedTags: [Tag] {
        let selectedIDs = Set(selectedTags.map(\.persistentModelID))
        return availableTags.filter { !selectedIDs.contains($0.persistentModelID) }
    }

    private var suggestedTagNames: [String] {
        kind == .special ? ["Special", "Limited", "Discontinued"] : []
    }

    private var uncreatedSuggestedTagNames: [String] {
        let knownNames = Set((availableTags + selectedTags).map { $0.name.lowercased() })
        return suggestedTagNames.filter { !knownNames.contains($0.lowercased()) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !selectedTags.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Selected")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.secondaryText)

                    FlowLayout(spacing: 6, lineSpacing: 6) {
                        ForEach(selectedTags) { tag in
                            TagChip(name: tag.name, tint: kind.tint, isSelected: true, showsRemove: true) {
                                withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                                    removeTag(tag)
                                }
                            }
                            // Matching IDs make an existing tag chip appear to fly between
                            // the available pool and the selected row instead of being redrawn.
                            .matchedGeometryEffect(id: tag.persistentModelID, in: tagSelectionNamespace)
                            .transition(.scale(scale: 0.72).combined(with: .opacity))
                            .zIndex(1)
                        }
                    }
                }
                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .topLeading)))
            }

            HStack(spacing: 8) {
                TextField("Add \(kind.displayName.lowercased())…", text: $newTagName)
                    .sippedTextFieldStyle()
                    .sippedNameInputTraits()
                    .submitLabel(.done)
                    .focused($isAddingTagFocused)
                    .onSubmit(addTypedTag)

                Button("Add", action: addTypedTag)
                    .sippedPrimaryAction()
                    .disabled(newTagName.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            if !unselectedTags.isEmpty || !uncreatedSuggestedTagNames.isEmpty {
                Text("Tap to add")
                    .font(.caption)
                    .foregroundStyle(SippedThemeColor.secondaryText)
                FlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(unselectedTags) { tag in
                        TagChip(name: tag.name, tint: kind.tint, isSelected: false, showsRemove: false) {
                            withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                                SippedHaptics.selection()
                                selectedTags.append(tag)
                            }
                        }
                        .matchedGeometryEffect(id: tag.persistentModelID, in: tagSelectionNamespace)
                        .transition(.scale(scale: 0.72).combined(with: .opacity))
                    }
                    ForEach(uncreatedSuggestedTagNames, id: \.self) { name in
                        TagChip(name: name, tint: kind.tint, isSelected: false, showsRemove: false) {
                            withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                                addTag(named: name)
                            }
                        }
                        .transition(.scale(scale: 0.72).combined(with: .opacity))
                    }
                }
            }
        }
        .padding(.vertical, 4)
        .animation(.spring(response: 0.32, dampingFraction: 0.82), value: selectedTags.map(\.persistentModelID))
        .onDisappear {
            isAddingTagFocused = false
        }
    }

    private func addTypedTag() {
        let trimmed = newTagName.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        // Drop focus before the chip layout changes so UIKit does not keep a
        // candidate session attached to a field SwiftUI is about to refresh.
        isAddingTagFocused = false
        withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
            addTag(named: trimmed)
        }
        newTagName = ""
    }

    private func addTag(named name: String) {
        isAddingTagFocused = false
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        if let existing = (allTags + selectedTags).first(where: {
            $0.kind == kind
                && $0.brandIDRaw == expectedBrandIDRaw
                && $0.name.compare(trimmed, options: .caseInsensitive) == .orderedSame
        }) {
            if !selectedTags.contains(where: { $0.persistentModelID == existing.persistentModelID }) {
                SippedHaptics.selection()
                selectedTags.append(existing)
            }
        } else {
            SippedHaptics.impact()
            // Brand-local taxonomy uses the form's immutable identity. Special tags remain global
            // and can therefore be reused without crossing flavour or edition vocabularies.
            let tag = Tag(
                name: trimmed,
                kind: kind,
                brandIDRaw: expectedBrandIDRaw
            )
            if let onCreateTag {
                // The caller owns persistence when a tag belongs to an unsaved parent form.
                onCreateTag(tag)
            } else {
                modelContext.insert(tag)
            }
            selectedTags.append(tag)
        }
    }

    private func removeTag(_ tag: Tag) {
        isAddingTagFocused = false
        SippedHaptics.selection()
        selectedTags.removeAll { $0.persistentModelID == tag.persistentModelID }
    }
}

struct TagChip: View {
    let name: String
    let tint: SippedThemeColor.Role
    let isSelected: Bool
    let showsRemove: Bool
    let onTap: () -> Void

    var body: some View {
        let semanticTint = SippedThemeColor(tint)
        Button(action: onTap) {
            HStack(spacing: 4) {
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.caption2.weight(.bold))
                }
                Text(name)
                    .font(.subheadline.weight(.medium))
                if showsRemove {
                    Image(systemName: "xmark")
                        .font(.caption2.weight(.bold))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minHeight: 38)
            .background(
                Capsule().fill(
                    isSelected
                        ? AnyShapeStyle(semanticTint)
                        : AnyShapeStyle(SippedThemeColor.card.opacity(0.92))
                )
            )
            .foregroundStyle(
                isSelected
                    ? AnyShapeStyle(SippedThemeColor.onAccent)
                    : AnyShapeStyle(SippedThemeColor.primaryText)
            )
            .overlay(
                Capsule().stroke(
                    isSelected
                        ? AnyShapeStyle(SippedThemeColor.onAccent.opacity(0.4))
                        : AnyShapeStyle(semanticTint.opacity(0.45)),
                    lineWidth: isSelected ? 1.5 : 1
                )
            )
            .shadow(color: semanticTint.opacity(isSelected ? 0.16 : 0), radius: 6, y: 2)
        }
        .buttonStyle(.plain)
    }
}

extension TagKind {
    var tint: SippedThemeColor.Role {
        switch self {
        case .flavour: .flavourTag
        case .edition: .editionTag
        case .special: .warning
        }
    }
}
