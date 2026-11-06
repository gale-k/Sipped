import SwiftData
import SwiftUI

// This section only projects definitions. It never evaluates drinks or builds result counts on
// Fridge, and sits outside the interchangeable cabinet/list presentations so every style has it.
struct PinnedSmartShelvesView: View {
  @Environment(\.modelContext) private var modelContext
  @EnvironmentObject private var preferences: BrandPreferencesController
  @Query private var mutations: [SmartShelfMutation]
  let open: (UUID) -> Void
  @State private var error: String?

  private var pins: [SmartShelfDefinition] {
    SmartShelfMerge.pinnedShelves(mutations.map(SmartShelfStore.value))
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      // Keep the section recognisable without giving its heading the weight of a full card title.
      Label("Pinned shelves", systemImage: "pin.fill")
        .font(.caption.weight(.semibold))
        .foregroundStyle(SippedThemeColor.secondaryText)
        .accessibilityLabel("Pinned Smart Shelves")
        .accessibilityAddTraits(.isHeader)
      if pins.isEmpty {
        Text("Pin a Smart Shelf from the collection’s Smart Shelves library to keep it here.")
          .font(.subheadline).foregroundStyle(SippedThemeColor.secondaryText)
      }
      ForEach(pins) { shelf in
        HStack(spacing: 0) {
          Button { open(shelf.id) } label: {
            VStack(alignment: .leading, spacing: 2) {
              if let recipe = shelf.criteria {
                let scope = BrandScopePresentation.displayName(for: recipe.scope,
                  preferences: preferences.document, registry: .supported)
                let detail = recipe.rollingDateRule.map { "\(scope) · \($0.title)" } ?? scope
                // Short names share a line with scope/date metadata. Longer text and accessibility
                // sizes wrap naturally instead of shrinking text or losing destination identity.
                ViewThatFits(in: .horizontal) {
                  HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(shelf.name)
                    Text(detail).font(.caption).foregroundStyle(SippedThemeColor.secondaryText)
                  }
                  .fixedSize()
                  VStack(alignment: .leading, spacing: 2) {
                    Text(shelf.name)
                    Text(detail).font(.caption).foregroundStyle(SippedThemeColor.secondaryText)
                  }
                  .fixedSize(horizontal: false, vertical: true)
                }
                if let brand = recipe.scope.brandID, preferences.document.preference(for: brand)?.isEnabled != true {
                  Label("Unavailable / Waiting for data", systemImage: "exclamationmark.circle").font(.caption)
                }
              } else {
                Text(shelf.name)
                Label("Needs review — newer definition", systemImage: "exclamationmark.circle").font(.caption)
              }
              if pins.filter({ $0.name == shelf.name }).count > 1 {
                // The short identity also distinguishes equal names saved within the same scope.
                Text("Shelf \(shelf.id.uuidString.prefix(8))").font(.caption)
              }
            }
            .font(.subheadline.weight(.semibold))
            // Compact visuals still retain the full 44-point opening target beside the menu.
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityIdentifier("smart-shelf.pin.\(shelf.id.uuidString)")
          .accessibilityHint("Opens the latest saved shelf definition")
          .accessibilityAction(named: "Move Up") { move(shelf.id, by: -1) }
          .accessibilityAction(named: "Move Down") { move(shelf.id, by: 1) }
          .accessibilityAction(named: "Unpin") { unpin(shelf.id) }
          Menu {
            Button("Move Up", systemImage: "arrow.up") { move(shelf.id, by: -1) }
              .disabled(pins.first?.id == shelf.id)
            Button("Move Down", systemImage: "arrow.down") { move(shelf.id, by: 1) }
              .disabled(pins.last?.id == shelf.id)
            Button("Unpin", systemImage: "pin.slash") { unpin(shelf.id) }
          } label: {
            Label("Pinned shelf actions", systemImage: "ellipsis.circle")
              .labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44)
          }
          .accessibilityLabel("Pinned actions for \(shelf.name)")
        }
      }
    }
    .foregroundStyle(SippedThemeColor.primaryText)
    .padding(.horizontal, 12)
    .padding(.vertical, 6)
    .sippedGlassCardStyle(cornerRadius: 18)
    .alert("Could not save pinned shelves", isPresented: Binding(
      get: { error != nil }, set: { if !$0 { error = nil } }
    )) { Button("OK", role: .cancel) {} } message: { Text(error ?? "") }
  }

  private func unpin(_ id: UUID) {
    do { try SmartShelfStore.setPinned(false, shelfID: id, in: modelContext) }
    catch { self.error = error.localizedDescription }
  }

  private func move(_ id: UUID, by offset: Int) {
    var ids = pins.map(\.id)
    guard let index = ids.firstIndex(of: id), ids.indices.contains(index + offset) else { return }
    ids.swapAt(index, index + offset)
    do { try SmartShelfStore.reorderPins(ids, in: modelContext) }
    catch { self.error = error.localizedDescription }
  }
}
