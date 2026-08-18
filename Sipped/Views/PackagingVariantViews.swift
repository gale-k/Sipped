import SwiftData
import SwiftUI

// The creation draft is detached from SwiftData so cancelling a drink form or preview never leaves
// an orphan family/variant definition in the store.
struct PackagingVariantCreationDraft: Identifiable {
  let id: UUID
  let familyID: DrinkFamilyID
  let brandID: BrandID
  let catalogueDrinkID: String?
  let familyDisplayName: String
  let values: PackagingVariantEditableValues
  let logicalOrder: Int
}

// The form generates both stable identities before presentation. VoiceOver and sighted users can
// therefore inspect the exact IDs that Save will create, as required by the explicit-link contract.
struct PackagingVariantCreationContext: Identifiable {
  let id = UUID()
  let variantID: UUID
  let familyID: DrinkFamilyID
  let brandID: BrandID
  let catalogueDrinkID: String?
  let suggestedFamilyName: String
  let suggestedVariantLabel: String
  let requiresFamilyName: Bool
  let logicalOrder: Int

  init(
    variantID: UUID = UUID(),
    familyID: DrinkFamilyID,
    brandID: BrandID,
    catalogueDrinkID: String?,
    suggestedFamilyName: String,
    suggestedVariantLabel: String = "",
    requiresFamilyName: Bool,
    logicalOrder: Int
  ) {
    self.variantID = variantID
    self.familyID = familyID
    self.brandID = brandID
    self.catalogueDrinkID = catalogueDrinkID
    self.suggestedFamilyName = suggestedFamilyName
    self.suggestedVariantLabel = suggestedVariantLabel
    self.requiresFamilyName = requiresFamilyName
    self.logicalOrder = logicalOrder
  }
}

struct PackagingVariantCreationView: View {
  @Environment(\.dismiss) private var dismiss

  let context: PackagingVariantCreationContext
  let onCreate: (PackagingVariantCreationDraft) -> Void

  @State private var familyName: String
  @State private var label: String
  @State private var releaseYearText = ""
  @State private var periodLabel = ""
  @State private var market = ""
  @State private var note = ""

  init(
    context: PackagingVariantCreationContext,
    onCreate: @escaping (PackagingVariantCreationDraft) -> Void
  ) {
    self.context = context
    self.onCreate = onCreate
    _familyName = State(initialValue: context.suggestedFamilyName)
    _label = State(initialValue: context.suggestedVariantLabel)
  }

  private var parsedReleaseYear: Int? {
    let trimmed = releaseYearText.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : Int(trimmed)
  }

  private var validationMessage: String? {
    if context.requiresFamilyName,
      familyName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    {
      return "Enter a drink family name."
    }
    if label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      return "Enter a packaging variant label."
    }
    if !releaseYearText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      parsedReleaseYear == nil
    {
      return "Enter a whole release year or leave it blank."
    }
    return nil
  }

  var body: some View {
    NavigationStack {
      Form {
        if context.requiresFamilyName {
          Section("Drink family") {
            TextField("Underlying drink", text: $familyName)
              .accessibilityHint("Names the underlying drink shared by these packaging variants.")
          }
        }

        Section("Packaging variant") {
          TextField("Original 2024 design", text: $label)
          TextField("Release year", text: $releaseYearText)
          TextField("Period, for example Summer 2024", text: $periodLabel)
          TextField("Market or region", text: $market)
          TextField("Short distinguishing note", text: $note, axis: .vertical)
            .lineLimit(2...5)
        }

        Section("Stable identity preview") {
          LabeledContent("Drink family ID") {
            Text(verbatim: context.familyID.rawValue)
              .font(.caption.monospaced())
              .textSelection(.enabled)
          }
          LabeledContent("Packaging variant ID") {
            Text(verbatim: context.variantID.uuidString.lowercased())
              .font(.caption.monospaced())
              .textSelection(.enabled)
          }
          Text("Save creates these identities exactly. Names, barcodes and photos are never used to link records automatically.")
            .font(.footnote)
            .foregroundStyle(SippedThemeColor.secondaryText)
        }

        if let validationMessage {
          Section {
            Label(validationMessage, systemImage: "exclamationmark.circle.fill")
              .foregroundStyle(SippedThemeColor.dangerText)
          }
        }
      }
      .navigationTitle("Create Variant")
      .sippedInlineNavigationTitle()
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Add") {
            let draft = PackagingVariantCreationDraft(
              id: context.variantID,
              familyID: context.familyID,
              brandID: context.brandID,
              catalogueDrinkID: context.catalogueDrinkID,
              familyDisplayName: familyName.trimmingCharacters(in: .whitespacesAndNewlines),
              values: PackagingVariantEditableValues(
                displayLabel: label,
                releaseYear: parsedReleaseYear,
                periodLabel: periodLabel,
                market: market,
                note: note
              ),
              logicalOrder: context.logicalOrder
            )
            onCreate(draft)
            dismiss()
          }
          .disabled(validationMessage != nil)
          .keyboardShortcut(.defaultAction)
        }
      }
    }
    .sippedThemeResponsive()
  }
}

// This editor captures a value base and revision. If CloudKit changes the same field before Save,
// the conflicting edit is rejected; independent fields merge onto the newest stored definition.
private struct PackagingVariantMetadataEditorView: View {
  @Environment(\.modelContext) private var modelContext
  @Environment(\.dismiss) private var dismiss

  let variant: PackagingVariant
  let baseRevision: Int64
  let baseValues: PackagingVariantEditableValues

  @State private var label: String
  @State private var releaseYearText: String
  @State private var periodLabel: String
  @State private var market: String
  @State private var note: String
  @State private var saveError: String?

  init(variant: PackagingVariant) {
    self.variant = variant
    baseRevision = variant.revision
    baseValues = variant.editableValues
    _label = State(initialValue: variant.displayLabel)
    _releaseYearText = State(initialValue: variant.releaseYear.map(String.init) ?? "")
    _periodLabel = State(initialValue: variant.periodLabel ?? "")
    _market = State(initialValue: variant.market ?? "")
    _note = State(initialValue: variant.distinguishingNote ?? "")
  }

  private var draftValues: PackagingVariantEditableValues {
    PackagingVariantEditableValues(
      displayLabel: label,
      releaseYear: Int(releaseYearText.trimmingCharacters(in: .whitespacesAndNewlines)),
      periodLabel: periodLabel,
      market: market,
      note: note
    )
  }

  private var isInvalid: Bool {
    label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      || (!releaseYearText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        && Int(releaseYearText.trimmingCharacters(in: .whitespacesAndNewlines)) == nil)
  }

  var body: some View {
    NavigationStack {
      Form {
        Section("Packaging variant") {
          TextField("Label", text: $label)
          TextField("Release year", text: $releaseYearText)
          TextField("Period", text: $periodLabel)
          TextField("Market or region", text: $market)
          TextField("Short distinguishing note", text: $note, axis: .vertical)
            .lineLimit(2...5)
        }
        Section("Stable identity") {
          Text(verbatim: variant.syncID.uuidString.lowercased())
            .font(.caption.monospaced())
            .textSelection(.enabled)
        }
      }
      .navigationTitle("Edit Variant")
      .sippedInlineNavigationTitle()
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save", action: save)
            .disabled(isInvalid)
            .keyboardShortcut(.defaultAction)
        }
      }
      .alert("Could not save variant", isPresented: Binding(
        get: { saveError != nil },
        set: { if !$0 { saveError = nil } }
      )) {
        Button("OK", role: .cancel) {}
      } message: {
        Text(saveError ?? "Please try again.")
      }
    }
    .sippedThemeResponsive()
  }

  private func save() {
    do {
      let variantID = variant.syncID
      let matches = try modelContext.fetch(FetchDescriptor<PackagingVariant>(
        predicate: #Predicate<PackagingVariant> { candidate in
          candidate.syncID == variantID
        }
      ))
      guard let current = PackagingVariantStore.canonicalVariant(
        id: variant.syncID,
        variants: matches
      ) else {
        throw PackagingVariantStore.StoreError.missingVariant
      }
      let values: PackagingVariantEditableValues
      if current.revision == baseRevision {
        values = draftValues
      } else {
        let merge = PackagingVariantEditMergePolicy.merge(
          base: baseValues,
          local: draftValues,
          remote: current.editableValues
        )
        guard merge.conflictingFields.isEmpty else {
          let fields = merge.conflictingFields.map(\.rawValue).joined(separator: ", ")
          saveError = "This variant changed on another device in: \(fields). Reopen it and review the latest values."
          return
        }
        values = merge.values
      }
      try PackagingVariantStore.updateVariant(current, values: values)
      try modelContext.saveWithRollback()
      dismiss()
    } catch {
      // Keep the editor atomic if validation or persistence rejects its staged field changes.
      modelContext.rollback()
      saveError = error.localizedDescription
    }
  }
}

struct PackagingVariantsView: View {
  @Environment(\.modelContext) private var modelContext
  @EnvironmentObject private var brandPreferencesController: BrandPreferencesController
  @Query private var families: [DrinkFamily]
  @Query private var variants: [PackagingVariant]
  @Query private var links: [PackagingVariantLink]

  let anchorCan: Can
  let allCans: [Can]
  @Binding var navigationPath: [Can]

  @State private var createContext: PackagingVariantCreationContext?
  @State private var editingVariant: PackagingVariant?
  @State private var isLinkingRecords = false
  // Holding the exact stable model object lets the confirmation describe its current live links
  // and prevents a destructive menu tap from silently doing nothing.
  @State private var variantPendingDeletion: PackagingVariant?
  @State private var saveError: String?

  private var familyID: DrinkFamilyID? {
    PackagingVariantStore.familyID(for: anchorCan, links: links)
  }

  private var family: DrinkFamily? {
    familyID.flatMap { PackagingVariantStore.canonicalFamily(id: $0, families: families) }
  }

  private var familyVariants: [PackagingVariant] {
    guard let familyID else { return [] }
    return PackagingVariantStore.variants(
      brandID: anchorCan.resolvedBrandID,
      familyID: familyID,
      variants: variants
    )
  }

  private var activeAnchorLink: PackagingVariantLink? {
    PackagingVariantStore.activeLink(for: anchorCan, links: links)
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        familyHeader

        if familyID == nil {
          ContentUnavailableView(
            "No drink family yet",
            systemImage: "square.stack.3d.up.slash",
            description: Text("Explicitly link same-brand records to create a UUID-backed drink family. Sipped will not infer one from names, barcodes or photos.")
          )
          Button {
            isLinkingRecords = true
          } label: {
            Label("Link as packaging variants", systemImage: "link.badge.plus")
          }
          .buttonStyle(.borderedProminent)
          .accessibilityIdentifier("packaging-variants.link-records")
        } else if activeAnchorLink != nil, family == nil {
          ContentUnavailableView(
            "Packaging family is still downloading",
            systemImage: "icloud.and.arrow.down",
            description: Text("The saved identity is retained. Its family definition has not arrived on this device yet.")
          )
        } else if familyVariants.isEmpty {
          ContentUnavailableView(
            "No packaging variants",
            systemImage: "shippingbox",
            description: Text("Create the first named package without changing this physical drink record.")
          )
        } else {
          ForEach(familyVariants) { variant in
            variantSection(variant)
          }
        }
      }
      .sippedPrimaryContentLayout(topPadding: 16, bottomPadding: 40)
    }
    .sippedScreenBackground()
    .navigationTitle("Packaging Variants")
    .sippedInlineNavigationTitle()
    .toolbar {
      if familyID != nil, family != nil || activeAnchorLink == nil {
        ToolbarItem(placement: .primaryAction) {
          Button {
            presentCreateVariant()
          } label: {
            Label("Create Variant", systemImage: "plus")
          }
          .accessibilityIdentifier("packaging-variants.create")
        }
        ToolbarItem(placement: .primaryAction) {
          Button {
            isLinkingRecords = true
          } label: {
            Label("Link Records", systemImage: "link.badge.plus")
          }
          .accessibilityIdentifier("packaging-variants.link-records")
        }
      }
    }
    .sheet(item: $createContext) { context in
      PackagingVariantCreationView(context: context, onCreate: saveCreatedVariant)
    }
    .sheet(item: $editingVariant) { variant in
      PackagingVariantMetadataEditorView(variant: variant)
    }
    .sheet(isPresented: $isLinkingRecords) {
      LinkPackagingVariantsView(
        anchorCan: anchorCan,
        existingFamily: family,
        existingFamilyID: familyID,
        allCans: allCans
      )
    }
    .alert(
      "Delete \(variantPendingDeletion?.displayLabel ?? "packaging variant")?",
      isPresented: Binding(
        get: { variantPendingDeletion != nil },
        set: { if !$0 { variantPendingDeletion = nil } }
      ),
      presenting: variantPendingDeletion
    ) { variant in
      if linkedRecordCount(for: variant) == 0 {
        Button("Delete Variant", role: .destructive) {
          delete(variant, unlinkingRecords: false)
        }
      } else {
        Button(unlinkAndDeleteTitle(for: variant), role: .destructive) {
          delete(variant, unlinkingRecords: true)
        }
      }
      Button("Cancel", role: .cancel) {
        variantPendingDeletion = nil
      }
    } message: { variant in
      Text(deletionMessage(for: variant))
    }
    .alert("Could not change packaging variants", isPresented: Binding(
      get: { saveError != nil },
      set: { if !$0 { saveError = nil } }
    )) {
      Button("OK", role: .cancel) {}
    } message: {
      Text(saveError ?? "Please try again.")
    }
    .task {
      // Reconciliation is safe and idempotent; it resolves duplicate IDs and multiple live links
      // before the management page offers any destructive action.
      do { try PackagingVariantStore.reconcile(in: modelContext) }
      catch { saveError = error.localizedDescription }
    }
  }

  private var familyHeader: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(family?.displayName.nilIfBlank ?? anchorCan.name)
        .font(.title2.bold())
      Text(brandPreferencesController.document.displayName(for: anchorCan.resolvedBrandID))
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(SippedThemeColor.secondaryText)
      if let familyID {
        Text(verbatim: familyID.rawValue)
          .font(.caption.monospaced())
          .foregroundStyle(SippedThemeColor.secondaryText)
          .textSelection(.enabled)
          .accessibilityLabel("Stable drink family ID")
      }
      Text("Name, aliases, overall and taste ratings, and flavour tags are shared. Package details and tracking history remain separate below.")
        .font(.footnote)
        .foregroundStyle(SippedThemeColor.secondaryText)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding()
    .sippedCardStyle(stroke: SippedThemeColor.surfaceStroke)
  }

  private func variantSection(_ variant: PackagingVariant) -> some View {
    let linkedCans = records(linkedTo: variant)
    return VStack(alignment: .leading, spacing: 12) {
      HStack(alignment: .firstTextBaseline) {
        VStack(alignment: .leading, spacing: 3) {
          HStack(spacing: 7) {
            Text(variant.displayLabel)
              .font(.headline)
            if variant.isArchived {
              Text("Archived")
                .font(.caption.bold())
                .foregroundStyle(SippedThemeColor.secondaryText)
            }
          }
          let details = [
            variant.releaseYear.map(String.init) ?? variant.periodLabel,
            variant.market,
          ].compactMap { $0?.nilIfBlank }
          if !details.isEmpty {
            Text(details.joined(separator: " · "))
              .font(.subheadline)
              .foregroundStyle(SippedThemeColor.secondaryText)
          }
          if let note = variant.distinguishingNote?.nilIfBlank {
            Text(note)
              .font(.footnote)
              .foregroundStyle(SippedThemeColor.secondaryText)
          }
        }
        Spacer()
        Menu {
          Button("Edit", systemImage: "pencil") { editingVariant = variant }
          Button(variant.isArchived ? "Restore" : "Archive", systemImage: "archivebox") {
            archive(variant, isArchived: !variant.isArchived)
          }
          Button("Move earlier", systemImage: "arrow.up") { move(variant, offset: -1) }
            .disabled(familyVariants.first === variant)
          Button("Move later", systemImage: "arrow.down") { move(variant, offset: 1) }
            .disabled(familyVariants.last === variant)
          Button("Delete…", systemImage: "trash", role: .destructive) {
            variantPendingDeletion = variant
          }
          .accessibilityIdentifier(
            "packaging-variant.delete.\(variant.syncID.uuidString.lowercased())"
          )
        } label: {
          Image(systemName: "ellipsis.circle")
        }
        .accessibilityLabel("Manage \(variant.displayLabel)")
        .accessibilityIdentifier(
          "packaging-variant.manage.\(variant.syncID.uuidString.lowercased())"
        )
      }

      if linkedCans.isEmpty {
        Text("No physical records linked")
          .font(.footnote)
          .foregroundStyle(SippedThemeColor.secondaryText)
      } else {
        ScrollView(.horizontal) {
          LazyHStack(spacing: 12) {
            ForEach(linkedCans) { can in
              Button {
                navigationPath.append(can)
              } label: {
                PackagingVariantRecordCard(can: can)
              }
              .buttonStyle(.plain)
              .accessibilityIdentifier(
                "packaging-record.\(can.syncID.uuidString.lowercased())"
              )
              .accessibilityValue(can.photoData == nil ? "No photo" : "Photo available")
              .accessibilityHint("Opens this exact physical drink record.")
            }
          }
        }
        .scrollIndicators(.hidden)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding()
    .sippedCardStyle(stroke: SippedThemeColor.surfaceStroke)
    .accessibilityIdentifier(
      "packaging-variant.\(variant.syncID.uuidString.lowercased())"
    )
  }

  private func records(linkedTo variant: PackagingVariant) -> [Can] {
    let linkedIDs = Set(links.filter {
      $0.isLinked && $0.variantID == variant.syncID
    }.map(\.canSyncID))
    return allCans.filter { linkedIDs.contains($0.syncID) }
      .sorted { $0.dateAdded < $1.dateAdded }
  }

  private func linkedRecordCount(for variant: PackagingVariant) -> Int {
    // Count live link rows rather than only hydrated Can objects so the warning remains accurate
    // while another physical record is still downloading from iCloud.
    links.count { $0.isLinked && $0.variantID == variant.syncID }
  }

  private func unlinkAndDeleteTitle(for variant: PackagingVariant) -> String {
    let count = linkedRecordCount(for: variant)
    return "Unlink \(count) \(count == 1 ? "Record" : "Records") and Delete"
  }

  private func deletionMessage(for variant: PackagingVariant) -> String {
    let count = linkedRecordCount(for: variant)
    guard count > 0 else {
      return "This removes the packaging variant. Your physical drink records are not affected."
    }
    let records = count == 1 ? "record is" : "records are"
    return "This variant cannot be deleted while \(count) physical \(records) linked. You can unlink \(count == 1 ? "it" : "them") and delete the variant together. Every drink record and its tracking history will be kept."
  }

  private func presentCreateVariant() {
    guard let familyID else { return }
    let needsFamily = family == nil
    createContext = PackagingVariantCreationContext(
      familyID: familyID,
      brandID: anchorCan.resolvedBrandID,
      catalogueDrinkID: anchorCan.catalogueDrinkIDRaw,
      suggestedFamilyName: family?.displayName.nilIfBlank ?? anchorCan.name,
      requiresFamilyName: needsFamily,
      logicalOrder: familyVariants.count
    )
  }

  private func saveCreatedVariant(_ draft: PackagingVariantCreationDraft) {
    do {
      let resolvedFamily: DrinkFamily
      if let family {
        resolvedFamily = family
      } else {
        resolvedFamily = try PackagingVariantStore.createFamily(
          id: draft.familyID,
          brandID: draft.brandID,
          catalogueDrinkID: draft.catalogueDrinkID,
          displayName: draft.familyDisplayName,
          sharedValues: DrinkFamilySharedValues(
            can: anchorCan,
            nameOverride: draft.familyDisplayName
          ),
          context: modelContext
        )
      }
      let variant = try PackagingVariantStore.createVariant(
        id: draft.id,
        family: resolvedFamily,
        values: draft.values,
        logicalOrder: draft.logicalOrder,
        context: modelContext
      )
      // Creating from an unassigned detail page is an explicit choice for that exact record.
      if activeAnchorLink == nil {
        try PackagingVariantStore.assign(
          can: anchorCan,
          to: variant,
          family: resolvedFamily,
          links: links,
          context: modelContext
        )
      }
      try modelContext.saveWithRollback()
    } catch {
      // Creation is one transaction even when it has to insert a new family before the variant.
      // Roll back a pre-save ownership failure so no orphan definition remains in the context.
      modelContext.rollback()
      saveError = error.localizedDescription
    }
  }

  private func archive(_ variant: PackagingVariant, isArchived: Bool) {
    do {
      PackagingVariantStore.setArchived(variant, isArchived: isArchived)
      try modelContext.saveWithRollback()
    } catch {
      saveError = error.localizedDescription
    }
  }

  private func move(_ variant: PackagingVariant, offset: Int) {
    guard let index = familyVariants.firstIndex(where: { $0 === variant }) else { return }
    let destination = index + offset
    guard familyVariants.indices.contains(destination) else { return }
    var reordered = familyVariants
    reordered.swapAt(index, destination)
    do {
      PackagingVariantStore.reorder(reordered)
      try modelContext.saveWithRollback()
    } catch {
      saveError = error.localizedDescription
    }
  }

  private func delete(_ variant: PackagingVariant, unlinkingRecords: Bool) {
    do {
      if unlinkingRecords {
        try PackagingVariantStore.deleteVariantUnlinkingRecords(variant, links: links)
      } else {
        try PackagingVariantStore.deleteVariant(variant, links: links)
      }
      try modelContext.saveWithRollback()
      variantPendingDeletion = nil
    } catch {
      // The unlink and variant tombstone form one user action, so a pre-save failure must restore
      // both rather than leaving an unexpected partial unlink in the live context.
      modelContext.rollback()
      variantPendingDeletion = nil
      saveError = error.localizedDescription
    }
  }
}

private struct PackagingVariantRecordCard: View {
  let can: Can

  private var cacheKey: String? {
    ThumbnailCache.key(
      for: can.persistentModelID,
      photoRevision: can.photoRevision,
      photoData: can.photoData,
      variant: "packaging-variant-240"
    )
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      CachedDrinkThumbnail(
        photoData: can.photoData,
        cacheKey: cacheKey,
        maxPixelSize: 240
      ) {
        AnyView(
          ZStack {
            SippedThemeColor.elevatedCard
            Image(systemName: "shippingbox")
              .font(.title)
              .foregroundStyle(SippedThemeColor.secondaryText)
          }
        )
      }
      .frame(width: 150, height: 110)
      .clipShape(RoundedRectangle(cornerRadius: 10))
      Text(can.name)
        .font(.subheadline.weight(.semibold))
        .lineLimit(2)
      Text(can.dateAdded, format: .dateTime.year().month(.abbreviated))
        .font(.caption)
        .foregroundStyle(SippedThemeColor.secondaryText)
    }
    .frame(width: 150, alignment: .leading)
  }
}

// Link drafts are keyed by immutable can sync identity. Their pre-generated variant IDs remain
// stable while selection and labels change, so the preview is exactly what Save commits.
private struct PackagingVariantLinkDraft: Identifiable {
  let id: UUID
  let canSyncID: UUID
  var displayLabel: String
}

struct LinkPackagingVariantsView: View {
  @Environment(\.modelContext) private var modelContext
  @Environment(\.dismiss) private var dismiss
  @Query private var families: [DrinkFamily]
  @Query private var variants: [PackagingVariant]
  @Query private var links: [PackagingVariantLink]

  let anchorCan: Can
  let existingFamily: DrinkFamily?
  let existingFamilyID: DrinkFamilyID?
  let allCans: [Can]

  @State private var familyID: DrinkFamilyID
  @State private var familyName: String
  @State private var selectedCanIDs: Set<UUID>
  @State private var draftsByCanID: [UUID: PackagingVariantLinkDraft]
  @State private var saveError: String?

  init(
    anchorCan: Can,
    existingFamily: DrinkFamily?,
    existingFamilyID: DrinkFamilyID?,
    allCans: [Can]
  ) {
    self.anchorCan = anchorCan
    self.existingFamily = existingFamily
    self.existingFamilyID = existingFamilyID
    self.allCans = allCans
    let generatedFamilyID = existingFamilyID ?? .user(UUID())
    _familyID = State(initialValue: generatedFamilyID)
    _familyName = State(initialValue: existingFamily?.displayName.nilIfBlank ?? anchorCan.name)
    if existingFamilyID == nil {
      let draft = PackagingVariantLinkDraft(
        id: UUID(),
        canSyncID: anchorCan.syncID,
        displayLabel: anchorCan.name
      )
      _selectedCanIDs = State(initialValue: [anchorCan.syncID])
      _draftsByCanID = State(initialValue: [anchorCan.syncID: draft])
    } else {
      _selectedCanIDs = State(initialValue: [])
      _draftsByCanID = State(initialValue: [:])
    }
  }

  private var candidates: [Can] {
    allCans.filter { can in
      guard can.brandIDRaw == anchorCan.brandIDRaw,
        PackagingVariantStore.activeLink(for: can, links: links) == nil
      else { return false }
      if existingFamilyID?.isCatalogueBacked == true {
        // Catalogue families may contain only records with the exact same brand-local catalogue
        // key. A similar user-created record is never offered as an inferred match.
        return can.catalogueDrinkIDRaw == anchorCan.catalogueDrinkIDRaw
      }
      return can.catalogueDrinkIDRaw?.nilIfBlank == nil
    }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
  }

  private var minimumSelectionCount: Int { existingFamilyID == nil ? 2 : 1 }

  private var validationMessage: String? {
    if familyName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      return "Enter a drink family name."
    }
    if selectedCanIDs.count < minimumSelectionCount {
      return existingFamilyID == nil
        ? "Select at least two same-brand records."
        : "Select at least one unassigned record."
    }
    if selectedCanIDs.contains(where: {
      draftsByCanID[$0]?.displayLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false
    }) {
      return "Give every selected record a packaging variant label."
    }
    return nil
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          linkSection(title: "Drink family", systemImage: "square.stack.3d.up.fill") {
            VStack(alignment: .leading, spacing: 12) {
              TextField("Underlying drink", text: $familyName)
                .sippedTextFieldStyle()
                .disabled(existingFamily != nil)
                .opacity(existingFamily == nil ? 1 : 0.72)
              VStack(alignment: .leading, spacing: 5) {
                Text("Stable family ID")
                  .font(.caption.weight(.semibold))
                  .foregroundStyle(SippedThemeColor.secondaryText)
                Text(verbatim: familyID.rawValue)
                  .font(.caption.monospaced())
                  .foregroundStyle(SippedThemeColor.secondaryText)
                  .fixedSize(horizontal: false, vertical: true)
                  .textSelection(.enabled)
              }
              Text(
                existingFamily == nil
                  ? "The underlying name, aliases, overall and taste ratings, and flavour tags will be shared from this record."
                  : "The family's underlying name, aliases, overall and taste ratings, and flavour tags will be applied to newly linked records."
              )
                .font(.footnote)
                .foregroundStyle(SippedThemeColor.secondaryText)
            }
          }

          linkSection(title: "Same-brand records", systemImage: "link.badge.plus") {
            if candidates.isEmpty {
              Text("No unassigned same-brand records are available to link.")
                .font(.subheadline)
                .foregroundStyle(SippedThemeColor.secondaryText)
            } else {
              VStack(spacing: 0) {
                ForEach(Array(candidates.enumerated()), id: \.element.syncID) { index, can in
                  Toggle(isOn: selectionBinding(for: can)) {
                    VStack(alignment: .leading, spacing: 3) {
                      Text(can.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.primaryText)
                      Text(verbatim: can.syncID.uuidString.lowercased())
                        .font(.caption2.monospaced())
                        .foregroundStyle(SippedThemeColor.secondaryText)
                    }
                  }
                  .tint(SippedThemeColor.accent)
                  .padding(.vertical, 9)

                  if index < candidates.count - 1 {
                    Divider()
                      .overlay(SippedThemeColor.surfaceStroke)
                  }
                }
              }
            }
          }

          if !selectedCanIDs.isEmpty {
            linkSection(title: "Variant identity preview", systemImage: "number.square.fill") {
              VStack(alignment: .leading, spacing: 14) {
                ForEach(selectedDrafts) { draft in
                  VStack(alignment: .leading, spacing: 7) {
                    TextField(
                      "Packaging variant label",
                      text: draftBinding(draft.canSyncID)
                    )
                    .sippedTextFieldStyle()
                    Text(verbatim: draft.id.uuidString.lowercased())
                      .font(.caption.monospaced())
                      .foregroundStyle(SippedThemeColor.secondaryText)
                      .textSelection(.enabled)
                  }
                  .accessibilityElement(children: .contain)
                }
                Text("Save creates only the shown IDs. Similar names, barcodes and photos do not select or merge records.")
                  .font(.footnote)
                  .foregroundStyle(SippedThemeColor.secondaryText)
              }
            }
          }

          if let validationMessage {
            Label(validationMessage, systemImage: "exclamationmark.circle.fill")
              .font(.subheadline.weight(.semibold))
              .foregroundStyle(SippedThemeColor.dangerText)
              .frame(maxWidth: .infinity, alignment: .leading)
              .padding(16)
              .background(
                SippedThemeColor.danger.opacity(0.12),
                in: RoundedRectangle(cornerRadius: 14)
              )
              .overlay(
                RoundedRectangle(cornerRadius: 14)
                  .stroke(SippedThemeColor.danger.opacity(0.38), lineWidth: 1)
              )
          }
        }
        .sippedPrimaryContentLayout(topPadding: 18, bottomPadding: 24)
        .accessibilityIdentifier("link-packaging-variants.content")
      }
      .scrollDismissesKeyboard(.interactively)
      .sippedScreenBackground()
      .navigationTitle("Link Packaging Variants")
      .sippedInlineNavigationTitle()
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
            .foregroundStyle(SippedThemeColor.accentText)
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save", action: save)
            .fontWeight(.bold)
            .foregroundStyle(SippedThemeColor.accentText)
            .disabled(validationMessage != nil)
            .opacity(validationMessage == nil ? 1 : 0.45)
            .keyboardShortcut(.defaultAction)
        }
      }
      .alert("Could not link packaging variants", isPresented: Binding(
        get: { saveError != nil },
        set: { if !$0 { saveError = nil } }
      )) {
        Button("OK", role: .cancel) {}
      } message: {
        Text(saveError ?? "Please try again.")
      }
      .sippedNavBarStyle()
    }
    .sippedThemeTint()
    .sippedThemeResponsive()
    .presentationBackground(SippedThemeColor.background.opacity(0.86))
  }

  private func linkSection<Content: View>(
    title: String,
    systemImage: String,
    @ViewBuilder content: () -> Content
  ) -> some View {
    // One shared card treatment keeps every linking step inside the selected theme while retaining
    // the existing draft, validation and explicit-ID behaviour unchanged.
    VStack(alignment: .leading, spacing: 14) {
      Label(title, systemImage: systemImage)
        .font(.headline)
        .foregroundStyle(SippedThemeColor.accentText)
      content()
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(18)
    .sippedCardStyle(cornerRadius: 14, stroke: SippedThemeColor.surfaceStroke)
  }

  private var selectedDrafts: [PackagingVariantLinkDraft] {
    selectedCanIDs.compactMap { draftsByCanID[$0] }
      .sorted { $0.canSyncID.uuidString < $1.canSyncID.uuidString }
  }

  private func selectionBinding(for can: Can) -> Binding<Bool> {
    Binding(
      get: { selectedCanIDs.contains(can.syncID) },
      set: { isSelected in
        if isSelected {
          selectedCanIDs.insert(can.syncID)
          draftsByCanID[can.syncID] = draftsByCanID[can.syncID]
            ?? PackagingVariantLinkDraft(
              id: UUID(),
              canSyncID: can.syncID,
              displayLabel: can.name
            )
        } else {
          selectedCanIDs.remove(can.syncID)
          // Keep the pre-generated ID while the sheet is open so toggling does not silently change
          // the identity a person may already have inspected in the preview.
        }
      }
    )
  }

  private func draftBinding(_ canSyncID: UUID) -> Binding<String> {
    Binding(
      get: { draftsByCanID[canSyncID]?.displayLabel ?? "" },
      set: { value in
        guard var draft = draftsByCanID[canSyncID] else { return }
        draft.displayLabel = value
        draftsByCanID[canSyncID] = draft
      }
    )
  }

  private func save() {
    guard validationMessage == nil else { return }
    do {
      let resolvedFamily: DrinkFamily
      if let existingFamily {
        resolvedFamily = existingFamily
      } else if let existing = PackagingVariantStore.canonicalFamily(
        id: familyID,
        families: families
      ) {
        resolvedFamily = existing
      } else {
        resolvedFamily = try PackagingVariantStore.createFamily(
          id: familyID,
          brandID: anchorCan.resolvedBrandID,
          catalogueDrinkID: familyID.isCatalogueBacked
            ? anchorCan.catalogueDrinkIDRaw
            : nil,
          displayName: familyName,
          sharedValues: DrinkFamilySharedValues(
            can: anchorCan,
            nameOverride: familyName
          ),
          context: modelContext
        )
      }

      let cansByID = Dictionary(uniqueKeysWithValues: candidates.map { ($0.syncID, $0) })
      let startingOrder = PackagingVariantStore.variants(
        brandID: anchorCan.resolvedBrandID,
        familyID: familyID,
        variants: variants
      ).count
      for (offset, draft) in selectedDrafts.enumerated() {
        guard let can = cansByID[draft.canSyncID] else {
          throw PackagingVariantStore.StoreError.crossBrandOwnership
        }
        let variant = try PackagingVariantStore.createVariant(
          id: draft.id,
          family: resolvedFamily,
          values: PackagingVariantEditableValues(
            displayLabel: draft.displayLabel,
            releaseYear: nil,
            periodLabel: nil,
            market: nil,
            note: nil
          ),
          logicalOrder: startingOrder + offset,
          context: modelContext
        )
        try PackagingVariantStore.assign(
          can: can,
          to: variant,
          family: resolvedFamily,
          links: links,
          context: modelContext
        )
      }
      try modelContext.saveWithRollback()
      dismiss()
    } catch {
      // A pre-save identity failure can happen after an earlier draft was inserted. Roll the
      // complete sheet transaction back so it never leaves an orphan family or variant.
      modelContext.rollback()
      saveError = error.localizedDescription
    }
  }
}

private extension String {
  var nilIfBlank: String? {
    let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }
}
