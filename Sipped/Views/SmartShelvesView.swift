import Observation
import SwiftData
import SwiftUI

// The working view is deliberately transient. Only the explicit save/update actions write an
// event; editing, dismissing a sheet, opening a drink and returning cannot rewrite a shelf.
@MainActor @Observable final class SmartShelfSession {
  var source: SmartShelfMutationValue?
  var working: SmartShelfCriteria?
  var captureError: String?
  var scopeOverride: BrandScope?
  var requestedShelfID: UUID?
  var generation = 0

  var isActive: Bool { source != nil || requestedShelfID != nil }
  var isModified: Bool { captureError != nil || working != source?.definition?.criteria }

  func apply(_ row: SmartShelfMutationValue) {
    requestedShelfID = nil
    source = row
    working = row.definition?.criteria
    scopeOverride = working?.scope
    captureError = working == nil ? "This shelf needs a newer version of Sipped. Its definition is retained." : nil
    generation &+= 1
  }

  func clear() {
    requestedShelfID = nil
    source = nil
    working = nil
    captureError = nil
    generation &+= 1
  }

  func recipeForSaving(environment: SmartShelfReferenceEnvironment, query: String) throws -> SmartShelfCriteria {
    guard var working, captureError == nil else {
      throw SmartShelfError.invalid(captureError ?? "The saved definition is not available yet.")
    }
    // Save as New may retain a deleted shelf's working recipe, but it must still validate every
    // reference. Capturing its partially resolved live filter would silently lose missing rules.
    let issues = environment.resolve(working).issues
    guard issues.isEmpty else { throw SmartShelfError.invalid(issues.joined(separator: "\n")) }
    working.query = query
    return try working.validated()
  }

  func issues(environment: SmartShelfReferenceEnvironment, rows: [SmartShelfMutationValue]) -> [String] {
    guard let source else {
      return requestedShelfID == nil ? [] : ["This Smart Shelf is unavailable or waiting for its saved definition. No broader collection is shown."]
    }
    if SmartShelfMerge.winners(rows).first(where: { $0.shelfID == source.shelfID })?.isDeleted == true {
      return ["This Smart Shelf was deleted. Save as New to keep the working recipe, or clear this view."]
    }
    if let captureError { return [captureError] }
    guard let working else { return ["Waiting for the saved definition."] }
    return environment.resolve(working).issues
  }
}

// Names are validated in the shared store contract. Cancel dismisses the local text draft without
// a write; a failed commit leaves the sheet open and the previously saved definition untouched.
struct SmartShelfNameSheet: View {
  @Environment(\.dismiss) private var dismiss
  let title: String
  let scopeName: String
  let summary: String
  let save: (String) throws -> Void
  @State var name: String = ""
  @State private var error: String?

  var body: some View {
    NavigationStack {
      Form {
        Section("Name") {
          TextField("Smart Shelf name", text: $name)
            .accessibilityIdentifier("smart-shelf.name")
          if let error { Text(error).foregroundStyle(SippedThemeColor.dangerText) }
        }
        .listRowBackground(SippedThemeColor.card)
        Section("Saved view") {
          Text(scopeName).font(.headline)
          Text(summary)
          Text("The shelf will always use your current collection. Saving stores this name and search privately.")
            .font(.footnote).foregroundStyle(SippedThemeColor.secondaryText)
        }
        .listRowBackground(SippedThemeColor.card)
      }
      #if os(macOS)
      .formStyle(.grouped)
      #endif
      // Native Form backgrounds otherwise conceal the collection's selected theme.
      .scrollContentBackground(.hidden)
      .foregroundStyle(SippedThemeColor.primaryText)
      .sippedScreenBackground()
      .navigationTitle(title)
      .sippedInlineNavigationTitle()
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") {
            do { try save(SmartShelfDefinition.validatedName(name)); dismiss() }
            catch { self.error = error.localizedDescription }
          }
          .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
          .accessibilityIdentifier("smart-shelf.confirm-save")
          .keyboardShortcut(.defaultAction)
        }
      }
    }
    .sippedThemeTint()
    .sippedThemeResponsive()
    .presentationBackground(SippedThemeColor.background.opacity(0.86))
    #if os(macOS)
    // A desktop sheet needs an explicit content area; Form/List otherwise collapse their
    // flexible body between the title and toolbar, hiding fields or the library's rows.
    .frame(minWidth: 420, idealWidth: 520, minHeight: 340, idealHeight: 420)
    #else
    .frame(minWidth: 300, idealWidth: 500)
    #endif
  }
}

struct SmartShelvesLibraryView: View {
  private struct RenameDraft: Identifiable {
    let eventID: UUID
    let definition: SmartShelfDefinition
    var id: UUID { definition.id }
  }

  @Environment(\.dismiss) private var dismiss
  @Environment(\.modelContext) private var modelContext
  @Query private var mutations: [SmartShelfMutation]
  let environment: SmartShelfReferenceEnvironment
  let apply: (SmartShelfMutationValue) -> Void
  @State private var search = ""
  @State private var renaming: RenameDraft?
  @State private var deleting: SmartShelfDefinition?
  @State private var error: String?
  @State private var dates = SmartShelfDateContext()

  private var rows: [SmartShelfMutationValue] { mutations.map(SmartShelfStore.value) }
  private var shelves: [SmartShelfDefinition] { SmartShelfMerge.shelves(rows) }
  private var matching: [SmartShelfDefinition] {
    shelves.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
  }

  var body: some View {
    NavigationStack {
      List {
        if shelves.isEmpty {
          ContentUnavailableView("No Smart Shelves", systemImage: "books.vertical",
            description: Text("Set up a collection search or filter, then choose Save as Smart Shelf."))
            .listRowBackground(SippedThemeColor.card)
        } else if matching.isEmpty {
          Text("No matching Smart Shelves")
            .listRowBackground(SippedThemeColor.card)
        }
        ForEach(matching) { shelf in
          HStack(alignment: .top) {
            Button {
              if let row = SmartShelfMerge.winners(rows).first(where: { $0.shelfID == shelf.id }) {
                apply(row)
                dismiss()
              }
            } label: {
              VStack(alignment: .leading, spacing: 5) {
                Text(shelf.name).font(.headline)
                if shelves.filter({ $0.name == shelf.name }).count > 1 {
                  Text("Shelf \(shelf.id.uuidString.prefix(8))").font(.caption)
                }
                if let recipe = shelf.criteria {
                  Text(environment.scopeName(recipe.scope)).font(.subheadline)
                  Text(environment.summary(recipe, dates: dates)).font(.caption).foregroundStyle(SippedThemeColor.secondaryText)
                  if shelf.fridgePinOrder != nil { Label("Pinned to Fridge", systemImage: "pin.fill").font(.caption) }
                  if !environment.resolve(recipe).issues.isEmpty {
                    Label("Needs review / Waiting for data", systemImage: "exclamationmark.circle")
                      .font(.caption).foregroundStyle(SippedThemeColor.warningText)
                  }
                } else {
                  Label("Needs review — newer definition", systemImage: "exclamationmark.circle")
                }
              }
              .frame(maxWidth: .infinity, alignment: .leading)
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("smart-shelf.open.\(shelf.name)")
            Menu {
              Button(shelf.fridgePinOrder == nil ? "Pin to Fridge" : "Unpin", systemImage: "pin") {
                do { try SmartShelfStore.setPinned(shelf.fridgePinOrder == nil, shelfID: shelf.id, in: modelContext) }
                catch { self.error = error.localizedDescription }
              }
              Button("Rename", systemImage: "pencil") {
                if let row = SmartShelfMerge.winners(rows).first(where: { $0.shelfID == shelf.id }),
                   let definition = row.definition {
                  // Freeze the event being renamed so a sync arriving while typing cannot have
                  // its newer recipe overwritten by this sheet's older definition.
                  renaming = RenameDraft(eventID: row.id, definition: definition)
                }
              }
              Button("Move Up", systemImage: "arrow.up") { move(shelf, offset: -1) }
                .disabled(shelves.first?.id == shelf.id)
              Button("Move Down", systemImage: "arrow.down") { move(shelf, offset: 1) }
                .disabled(shelves.last?.id == shelf.id)
              Button("Delete Shelf", systemImage: "trash", role: .destructive) { deleting = shelf }
            } label: {
              Label("Shelf actions", systemImage: "ellipsis.circle")
                .labelStyle(.iconOnly)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("Actions for \(shelf.name)")
          }
          .listRowBackground(SippedThemeColor.card)
        }
        .onMove { offsets, destination in
          guard search.isEmpty else { return }
          var ordered = shelves
          ordered.move(fromOffsets: offsets, toOffset: destination)
          commitOrder(ordered)
        }
        .moveDisabled(!search.isEmpty)
      }
      // The library follows the presenting brand/global palette, including its native rows.
      .scrollContentBackground(.hidden)
      .foregroundStyle(SippedThemeColor.primaryText)
      .sippedScreenBackground()
      .searchable(text: $search, prompt: "Search Smart Shelves")
      .navigationTitle("Smart Shelves")
      .sippedInlineNavigationTitle()
      .toolbar {
        ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
        #if os(iOS)
        ToolbarItem(placement: .primaryAction) { EditButton().disabled(!search.isEmpty) }
        #endif
      }
      .sheet(item: $renaming) { draft in
        let shelf = draft.definition
        SmartShelfNameSheet(title: "Rename Smart Shelf",
          scopeName: shelf.criteria.map { environment.scopeName($0.scope) } ?? "Saved scope",
          summary: shelf.criteria.map { environment.summary($0, dates: dates) } ?? "Definition retained for a newer app.",
          save: { name in
            var updated = shelf
            updated.name = name
            try SmartShelfStore.save(updated, expectedEventID: draft.eventID, in: modelContext)
          }, name: shelf.name)
      }
      .alert("Delete this Smart Shelf?", isPresented: Binding(
        get: { deleting != nil }, set: { if !$0 { deleting = nil } }
      )) {
        Button("Delete Shelf", role: .destructive) {
          guard let shelf = deleting else { return }
          do { try SmartShelfStore.save(shelf, deleted: true, in: modelContext) }
          catch { self.error = error.localizedDescription }
          deleting = nil
        }
        Button("Cancel", role: .cancel) { deleting = nil }
      } message: { Text("Only this saved view is removed. Your drinks, brands and tags stay unchanged.") }
      .alert("Could not save Smart Shelves", isPresented: Binding(
        get: { error != nil }, set: { if !$0 { error = nil } }
      )) { Button("OK", role: .cancel) {} } message: { Text(error ?? "") }
    }
    .sippedThemeTint()
    .smartShelfDateClock($dates)
    .sippedThemeResponsive()
    .presentationBackground(SippedThemeColor.background.opacity(0.86))
    #if os(macOS)
    .frame(minWidth: 420, idealWidth: 560, minHeight: 420, idealHeight: 560)
    #else
    .frame(minWidth: 300, idealWidth: 560)
    #endif
  }

  private func move(_ shelf: SmartShelfDefinition, offset: Int) {
    guard let index = shelves.firstIndex(where: { $0.id == shelf.id }),
          shelves.indices.contains(index + offset) else { return }
    var ordered = shelves
    ordered.swapAt(index, index + offset)
    commitOrder(ordered)
  }

  private func commitOrder(_ ordered: [SmartShelfDefinition]) {
    do { try SmartShelfStore.reorder(ordered, in: modelContext) }
    catch { self.error = error.localizedDescription }
  }
}

// Repair is a separate, explicit working-copy action. The complete list of removals is visible
// before confirmation, and a missing single-brand destination requires a deliberate scope choice.
struct SmartShelfRepairView: View {
  @Environment(\.dismiss) private var dismiss
  let recipe: SmartShelfCriteria
  let environment: SmartShelfReferenceEnvironment
  let apply: (SmartShelfCriteria) -> Void
  @State private var scope: BrandScope?
  @State private var acceptsRemovals = false
  @State private var error: String?

  private var issues: [String] { environment.resolve(recipe).issues }
  private var availableScopes: [BrandScope] {
    [.allEnabled] + environment.preferences.orderedBrands.filter(\.isEnabled).map { .brand($0.id) }
  }
  var body: some View {
    NavigationStack {
      Form {
        Section("Scope") {
          // Wrapping choice rows keep the complete destination readable at accessibility sizes;
          // a menu picker's single-line selected value otherwise truncates long brand names.
          ForEach(availableScopes, id: \.self) { choice in
            Button { scope = choice } label: {
              Label(environment.scopeName(choice), systemImage: scope == choice ? "checkmark.circle.fill" : "circle")
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .buttonStyle(.plain)
            .foregroundStyle(scope == choice ? SippedThemeColor.accentText : SippedThemeColor.primaryText)
            .accessibilityAddTraits(scope == choice ? .isSelected : [])
          }
        }
        .listRowBackground(SippedThemeColor.card)
        Section("Needs review") {
          ForEach(issues, id: \.self) { Text($0) }
          Toggle("Remove the unavailable restrictions listed above", isOn: $acceptsRemovals)
            .accessibilityIdentifier("smart-shelf.accept-repair")
          Text("This opens an unsaved working variation. The saved recipe changes only if you choose Update Shelf.")
            .font(.footnote).foregroundStyle(SippedThemeColor.secondaryText)
        }
        .listRowBackground(SippedThemeColor.card)
        if let error {
          Text(error).foregroundStyle(SippedThemeColor.dangerText)
            .listRowBackground(SippedThemeColor.card)
        }
      }
      #if os(macOS)
      .formStyle(.grouped)
      #endif
      .scrollContentBackground(.hidden)
      .foregroundStyle(SippedThemeColor.primaryText)
      .sippedScreenBackground()
      .navigationTitle("Review Shelf")
      .sippedInlineNavigationTitle()
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          // Keep the visible confirmation short so the full title fits beside it on iPhone.
          Button("Apply") {
            guard let scope else { return }
            do {
              let repaired = try environment.capture(scope: scope, query: recipe.query,
                filter: environment.resolve(recipe).filter)
              apply(repaired)
              dismiss()
            } catch { self.error = error.localizedDescription }
          }
          .disabled(scope == nil || (!issues.isEmpty && !acceptsRemovals))
          .accessibilityLabel("Apply Variation")
          .accessibilityIdentifier("smart-shelf.apply-repair")
        }
      }
      .onAppear {
        if recipe.scope == .allEnabled || recipe.scope.brandID.map({ environment.preferences.preference(for: $0)?.isEnabled == true }) == true {
          scope = recipe.scope
        }
      }
    }
    // Resolve tint at this sheet boundary so repair controls match the inherited theme too.
    .sippedThemeTint()
    .sippedThemeResponsive()
    .presentationBackground(SippedThemeColor.background.opacity(0.86))
    #if os(macOS)
    .frame(minWidth: 420, idealWidth: 520, minHeight: 360, idealHeight: 480)
    #else
    .frame(minWidth: 300, idealWidth: 520)
    #endif
  }
}
