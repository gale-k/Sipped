import SwiftUI
import SwiftData

struct TagPickerView: View {
    let kind: TagKind
    @Binding var selectedTags: [Tag]

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Tag.name) private var allTags: [Tag]
    @State private var newTagName: String = ""
    @FocusState private var isAddingTagFocused: Bool

    private var availableTags: [Tag] {
        allTags.filter { $0.kind == kind }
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
                FlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(selectedTags) { tag in
                        TagChip(name: tag.name, tint: kind.tint, isSelected: true, showsRemove: true) {
                            removeTag(tag)
                        }
                    }
                }
            }

            HStack(spacing: 8) {
                TextField("Add \(kind.displayName.lowercased())…", text: $newTagName)
                    .textFieldStyle(.roundedBorder)
                    .sippedNameInputTraits()
                    .submitLabel(.done)
                    .focused($isAddingTagFocused)
                    .onSubmit(addTypedTag)

                Button("Add", action: addTypedTag)
                    .buttonStyle(.borderedProminent)
                    .tint(Color.monsterGreen)
                    .disabled(newTagName.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            if !unselectedTags.isEmpty || !uncreatedSuggestedTagNames.isEmpty {
                Text("Tap to add")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                FlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(unselectedTags) { tag in
                        TagChip(name: tag.name, tint: kind.tint, isSelected: false, showsRemove: false) {
                            selectedTags.append(tag)
                        }
                    }
                    ForEach(uncreatedSuggestedTagNames, id: \.self) { name in
                        TagChip(name: name, tint: kind.tint, isSelected: false, showsRemove: false) {
                            addTag(named: name)
                        }
                    }
                }
            }
        }
        .padding(.vertical, 4)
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
        addTag(named: trimmed)
        newTagName = ""
    }

    private func addTag(named name: String) {
        isAddingTagFocused = false
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        if let existing = allTags.first(where: {
            $0.kind == kind && $0.name.compare(trimmed, options: .caseInsensitive) == .orderedSame
        }) {
            if !selectedTags.contains(where: { $0.persistentModelID == existing.persistentModelID }) {
                selectedTags.append(existing)
            }
        } else {
            let tag = Tag(name: trimmed, kind: kind)
            modelContext.insert(tag)
            selectedTags.append(tag)
        }
    }

    private func removeTag(_ tag: Tag) {
        isAddingTagFocused = false
        selectedTags.removeAll { $0.persistentModelID == tag.persistentModelID }
    }
}

struct TagChip: View {
    let name: String
    let tint: Color
    let isSelected: Bool
    let showsRemove: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 4) {
                Text(name)
                    .font(.subheadline.weight(.medium))
                if showsRemove {
                    Image(systemName: "xmark")
                        .font(.caption2.weight(.bold))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                Capsule().fill(isSelected ? tint.opacity(0.22) : Color.monsterCard)
            )
            .foregroundStyle(isSelected ? tint : Color.primary)
            .overlay(
                Capsule().stroke(isSelected ? tint.opacity(0.75) : tint.opacity(0.35), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

extension TagKind {
    var tint: Color {
        switch self {
        case .flavour: .flavourTag
        case .edition: .editionTag
        case .special: .statOrange
        }
    }
}
