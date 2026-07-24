import Foundation
import SwiftUI
import SwiftData
import PhotosUI

#if canImport(UIKit)
import ImageIO
import UIKit
#endif

// Expedition actions use a draft so the existing form remains the single authority for valid collection records.
struct CanFormDraft {
    let name: String
    let status: CanStatus
    let trackingContext: TrackingRecordContext

    init(
        name: String,
        status: CanStatus,
        trackingContext: TrackingRecordContext = .monsterUserManaged
    ) {
        self.name = name
        self.status = status
        self.trackingContext = trackingContext
    }
}

struct CanFormView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var brandPreferencesController: BrandPreferencesController

    let can: Can?
    // Most entry points keep identity fixed. The Fridge Log action can opt into a short list of
    // user-managed brands, with this local value becoming immutable again when Save begins.
    @State private var trackingContext: TrackingRecordContext
    let selectableBrandIDs: [BrandID]
    let onSave: ((SaveToastPayload) -> Void)?
    let onSaveCompletion: ((Can) -> Void)?
    let onDelete: (() -> Void)?

    @State private var name: String
    @State private var notes: String
    @State private var aliasesText: String
    @State private var manualBarcodesText: String
    @State private var customPriceText: String
    @State private var customCaffeineText: String
    @State private var customTaurineText: String
    @State private var customSugarText: String
    @State private var customSizeText: String
    @State private var status: CanStatus = .drank
    @State private var buyAgain: BuyAgain = .unsure
    @State private var rating: Double = 0
    @State private var tasteRating: Double = 0
    @State private var canDesignRating: Double = 0
    @State private var chaosRating: Double = 0
    @State private var emotionalAttachmentRating: Double = 0
    @State private var photoData: Data? = nil
    // This in-memory revision changes only when the staged photo changes. It lets the preview
    // decode once instead of rebuilding a full-resolution image whenever another form field moves.
    @State private var photoPreviewRevision = UUID()
    @State private var selectedItem: PhotosPickerItem? = nil
    @State private var flavourTags: [Tag] = []
    @State private var editionTags: [Tag] = []
    @State private var specialTags: [Tag] = []
    @State private var occasionTags: Set<String> = []
    @State private var moodTags: Set<String> = []
    @State private var temperature: DrinkTemperature = .cold
    @State private var size: CanSize = Can.defaultSize
    @State private var dateAdded: Date = .now
    @State private var dateBought: Date = .now
    @State private var hasDateDrank: Bool = false
    @State private var dateDrank: Date = .now
    @State private var showingDeleteCanConfirmation = false
    @State private var showingRemovePhotoConfirmation = false
    @State private var advancedMetadataExpanded = false
    @State private var stagedTags: [Tag] = []
    @State private var stagedTagsHaveBeenInserted = false
    @State private var photoLoadTask: Task<Void, Never>?
    @State private var activePhotoLoadID: UUID?
    @State private var saveError: String?
    @FocusState private var focusedField: Field?
    private let originalAliasesText: String
    private let originalManualBarcodesText: String

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.wishlistFeaturesEnabled) private var wishlistFeaturesEnabled
    private var isCompact: Bool { horizontalSizeClass == .compact }

    private var isEditing: Bool { can != nil }
    private var showsBoughtFields: Bool { status != .wishlist }
    private var showsConsumedFields: Bool { status == .drank }
    private var isNameMissing: Bool {
        name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    private var isEditionMissing: Bool {
        BrandTrackingPolicy.requiresEditionTag(context: trackingContext) && editionTags.isEmpty
    }
    // The completion hint mirrors the actual save gate, so it stays honest as the user
    // fills in the required name and edition tag.
    private var requiredFieldsRemaining: Int {
        var remaining = 0
        if isNameMissing {
            remaining += 1
        }
        if isEditionMissing {
            remaining += 1
        }
        return remaining
    }
    private var saveReadinessCopy: String {
        if let formValidationMessage {
            return formValidationMessage
        }
        if requiredFieldsRemaining == 0 {
            return "Ready to save"
        }
        return "\(requiredFieldsRemaining) thing\(requiredFieldsRemaining == 1 ? "" : "s") needed before saving"
    }
    // Blank nutrition fields inherit the selected edition's exact Settings values.
    private var defaultCaffeineMilligramsForCurrentSelection: Int {
        Can.nutritionEdition(from: editionTags)?.caffeineMilligrams ?? Tag.defaultCaffeineMilligrams
    }
    private var defaultTaurineMilligramsForCurrentSelection: Int {
        Can.nutritionEdition(from: editionTags)?.taurineMilligrams ?? Tag.defaultTaurineMilligrams
    }
    private var defaultSugarGramsForCurrentSelection: Int {
        Can.nutritionEdition(from: editionTags)?.sugarGrams ?? Tag.defaultSugarGrams
    }
    private var usesBrandDefaults: Bool {
        trackingContext.catalogueDrinkID == nil
    }
    private var nutritionHelpText: String {
        if usesBrandDefaults {
            return "Leave these blank to use the edition default for this can."
        }
        if trackingContext.catalogueDrinkID != nil {
            return "Personal values are optional. Saved catalogue facts are shown only when this build can resolve the exact drink and size."
        }
        return "Personal nutrition values are optional. Leave any value blank when it is unknown."
    }
    private var isSaveDisabled: Bool {
        requiredFieldsRemaining > 0 || formValidationMessage != nil
    }

    private var formValidationMessage: String? {
        numericValidationMessage ?? barcodeValidationMessage
    }

    // Blank advanced values intentionally mean "use the default". Non-empty invalid values must
    // never be converted into nil and overwrite a previously saved custom value.
    private var numericValidationMessage: String? {
        if hasInvalidPrice { return "Enter a valid non-negative price." }
        if hasInvalidCaffeine { return "Enter a valid non-negative caffeine value." }
        if hasInvalidTaurine { return "Enter a valid non-negative taurine value." }
        if hasInvalidSugar { return "Enter a valid non-negative sugar value." }
        if hasInvalidSize { return "Enter a whole custom size greater than 0ml." }
        return nil
    }

    private var hasInvalidPrice: Bool {
        hasNonEmptyInput(customPriceText) && (parsedPrice == nil || (parsedPrice ?? 0) < 0)
    }
    private var hasInvalidCaffeine: Bool {
        hasNonEmptyInput(customCaffeineText) && (parsedCaffeineMilligrams == nil || (parsedCaffeineMilligrams ?? 0) < 0)
    }
    private var hasInvalidTaurine: Bool {
        hasNonEmptyInput(customTaurineText) && (parsedTaurineMilligrams == nil || (parsedTaurineMilligrams ?? 0) < 0)
    }
    private var hasInvalidSugar: Bool {
        hasNonEmptyInput(customSugarText) && (parsedSugarGrams == nil || (parsedSugarGrams ?? 0) < 0)
    }
    private var hasInvalidSize: Bool {
        hasNonEmptyInput(customSizeText) && (parsedSizeMilliliters == nil || (parsedSizeMilliliters ?? 0) <= 0)
    }

    private var barcodeValidationMessage: String? {
        // Legacy/imported strings remain lossless when untouched. Validation applies only after the
        // person edits this staged field, so unrelated form changes never rewrite old evidence.
        guard manualBarcodesText != originalManualBarcodesText else { return nil }
        let invalid = listLines(manualBarcodesText).first { line in
            let compact = BrandSearchNormaliser.compact(line)
            return compact.isEmpty
                || !compact.unicodeScalars.allSatisfy(CharacterSet.decimalDigits.contains)
        }
        return invalid == nil ? nil : "Enter barcodes using digits only, one per line."
    }

    private enum Field: Hashable {
        case name
        case customPrice
        case customCaffeine
        case customTaurine
        case customSugar
        case customSize
        case notes
        case aliases
        case manualBarcodes
    }

    init(
        can: Can? = nil,
        draft: CanFormDraft? = nil,
        trackingContext: TrackingRecordContext? = nil,
        selectableBrandIDs: [BrandID] = [],
        onSave: ((SaveToastPayload) -> Void)? = nil,
        onSaveCompletion: ((Can) -> Void)? = nil,
        onDelete: (() -> Void)? = nil
    ) {
        let resolvedTrackingContext = trackingContext
            ?? can.map(TrackingRecordContext.init(can:))
            ?? draft?.trackingContext
            ?? .monsterUserManaged
        self.can = can
        _trackingContext = State(initialValue: resolvedTrackingContext)
        // Editing and catalogue forms never permit identity changes. Callers must opt in with a
        // concrete list, and the current context remains available even if a malformed list omits it.
        self.selectableBrandIDs = can == nil
            ? Self.uniqueBrandIDs([resolvedTrackingContext.brandID] + selectableBrandIDs)
            : []
        self.onSave = onSave
        self.onSaveCompletion = onSaveCompletion
        self.onDelete = onDelete

        // Keep form text in simple value-state bindings so SwiftUI can maintain
        // a stable text-input session while the sheet updates around the field.
        _name = State(initialValue: can?.name ?? draft?.name ?? resolvedTrackingContext.factualName ?? "")
        _notes = State(initialValue: can?.notes ?? "")
        let aliasesValue = can?.aliases ?? resolvedTrackingContext.aliases
        let aliasesText = aliasesValue.joined(separator: "\n")
        let manualBarcodesText = (can?.manuallyStoredBarcodes ?? []).joined(separator: "\n")
        self.originalAliasesText = aliasesText
        self.originalManualBarcodesText = manualBarcodesText
        _aliasesText = State(initialValue: aliasesText)
        _manualBarcodesText = State(initialValue: manualBarcodesText)
        _customPriceText = State(initialValue: can?.customPrice.map { String(format: "%.2f", $0) } ?? "")
        _customCaffeineText = State(initialValue: can?.customCaffeineMilligrams.map(String.init) ?? "")
        _customTaurineText = State(initialValue: can?.customTaurineMilligrams.map(String.init) ?? "")
        _customSugarText = State(initialValue: can?.customSugarGrams.map(String.init) ?? "")
        let preferredSize = resolvedTrackingContext.preferredSizeMillilitres
        let preferredPreset = CanSize.allCases.first { $0.volumeMilliliters == preferredSize }
        _customSizeText = State(initialValue: can?.customSizeMilliliters.map(String.init)
            ?? (preferredSize != nil && preferredPreset == nil ? preferredSize.map(String.init) ?? "" : ""))
        _status = State(initialValue: can?.status ?? draft?.status ?? .drank)
        _buyAgain = State(initialValue: can?.buyAgain ?? .unsure)
        _rating = State(initialValue: can?.rating ?? 0)
        _tasteRating = State(initialValue: can?.tasteRating ?? 0)
        _canDesignRating = State(initialValue: can?.canDesignRating ?? 0)
        _chaosRating = State(initialValue: can?.chaosRating ?? 0)
        _emotionalAttachmentRating = State(initialValue: can?.emotionalAttachmentRating ?? 0)
        _photoData = State(initialValue: can?.photoData)
        _photoPreviewRevision = State(initialValue: can?.photoRevision ?? UUID())
        let expectedFlavourBrand = BrandTrackingPolicy.tagBrandIDRaw(
            kind: .flavour,
            context: resolvedTrackingContext
        )
        let expectedEditionBrand = BrandTrackingPolicy.tagBrandIDRaw(
            kind: .edition,
            context: resolvedTrackingContext
        )
        // Malformed imports may contain cross-brand relationships. Do not carry those hidden
        // links through an edit; only the current brand's taxonomy and global special tags remain.
        _flavourTags = State(initialValue: (can?.flavourTags ?? []).filter {
            $0.brandIDRaw == expectedFlavourBrand
        })
        _editionTags = State(initialValue: (can?.editionTags ?? []).filter {
            $0.brandIDRaw == expectedEditionBrand
        })
        _specialTags = State(initialValue: (can?.specialTags ?? []).filter { $0.brandIDRaw == nil })
        _occasionTags = State(initialValue: Set(can?.displayOccasionTags ?? []))
        _moodTags = State(initialValue: Set(can?.displayMoodTags ?? []))
        _temperature = State(initialValue: can?.temperature ?? .cold)
        _size = State(
            initialValue: can?.displaySize
                ?? preferredPreset
                ?? Can.defaultSize(for: resolvedTrackingContext.brandID)
        )
        _dateAdded = State(initialValue: can?.dateAdded ?? .now)
        _dateBought = State(initialValue: can?.displayDateBought ?? can?.dateAdded ?? .now)
        // New drank cans should appear in the Drink Log by default, while existing
        // cans preserve whether their drank date was intentionally left unknown.
        _hasDateDrank = State(initialValue: can.map { $0.dateDrank != nil } ?? true)
        _dateDrank = State(initialValue: can?.dateDrank ?? .now)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    formCard(title: "Brand", systemImage: "building.2.fill") {
                        VStack(alignment: .leading, spacing: 5) {
                            if selectableBrandIDs.count > 1 {
                                Picker("Brand", selection: selectedBrandID) {
                                    ForEach(selectableBrandIDs, id: \.self) { brandID in
                                        Text(brandPreferencesController.document.displayName(for: brandID))
                                            .tag(brandID)
                                    }
                                }
                                .pickerStyle(.menu)
                                .accessibilityIdentifier("can-form.brand")
                                .accessibilityValue(brandDisplayName)
                            } else {
                                Text(brandDisplayName)
                                    .font(.headline)
                            }
                            if trackingContext.catalogueDrinkID != nil {
                                // Imported and older records retain catalogue identity even when
                                // this build does not ship the original definition.
                                Label("Keeps its saved catalogue identity", systemImage: "externaldrive.fill")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(SippedThemeColor.secondaryText)
                            } else {
                                Text("This record stays inside this brand's tracking history.")
                                    .font(.caption)
                                    .foregroundStyle(SippedThemeColor.secondaryText)
                            }
                        }
                        .accessibilityElement(
                            children: selectableBrandIDs.count > 1 ? .contain : .combine
                        )
                    }

                    formCard(title: "Photo", systemImage: "photo.on.rectangle.angled") {
                        photoSection
                    }

                    formCard(title: "Details", systemImage: "square.and.pencil") {
                        VStack(spacing: 14) {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 8) {
                                    Text("Name")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(SippedThemeColor.secondaryText)

                                    Text("Required")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(isNameMissing ? SippedThemeColor.danger : SippedThemeColor.success)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(
                                            Capsule().fill((isNameMissing ? SippedThemeColor.danger : SippedThemeColor.success).opacity(0.14))
                                        )

                                    Spacer()

                                    Text(saveReadinessCopy)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(isSaveDisabled ? SippedThemeColor.danger : SippedThemeColor.success)
                                }

                                TextField("Can name", text: $name)
                                    .sippedTextFieldStyle(cornerRadius: 12)
                                    .sippedNameInputTraits()
                                    .submitLabel(.next)
                                    .focused($focusedField, equals: .name)
                                    .frame(maxWidth: .infinity)

                                if isNameMissing {
                                    Label("Add a name before saving.", systemImage: "exclamationmark.circle.fill")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(SippedThemeColor.dangerText)
                                }
                            }

                            if WishlistFeatureVisibility.presents(
                                status: status,
                                isEnabled: wishlistFeaturesEnabled
                            ) {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("Status")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(SippedThemeColor.secondaryText)
                                    Picker("Status", selection: $status) {
                                        ForEach(WishlistFeatureVisibility.statuses(
                                            isEnabled: wishlistFeaturesEnabled
                                        )) { status in
                                            Text(status.rawValue).tag(status)
                                        }
                                    }
                                    .pickerStyle(.segmented)
                                }
                            }

                            if showsConsumedFields {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("Buy Again?")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(SippedThemeColor.secondaryText)
                                    Picker("Buy Again", selection: $buyAgain) {
                                        ForEach(BuyAgain.allCases) { option in
                                            Label(option.shortLabel, systemImage: option.systemImage)
                                                .tag(option)
                                        }
                                    }
                                    .pickerStyle(.segmented)
                                }

                                HStack(spacing: 14) {
                                    labeledMenu("Temp", selection: $temperature) {
                                        ForEach(DrinkTemperature.allCases) { temperature in
                                            Text(temperature.rawValue).tag(temperature)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    if isCompact {
                        formCard(title: "Edition Tags", systemImage: "sparkles") {
                            VStack(alignment: .leading, spacing: 8) {
                                if BrandTrackingPolicy.requiresEditionTag(context: trackingContext) {
                                    requiredBadge(text: "Required", isSatisfied: !editionTags.isEmpty)
                                }

                                TagPickerView(kind: .edition, selectedTags: $editionTags, trackingContext: trackingContext, onCreateTag: stageTag)
                            }
                        }
                        formCard(title: "Special Tags", systemImage: "seal.fill") {
                            TagPickerView(kind: .special, selectedTags: $specialTags, trackingContext: trackingContext, onCreateTag: stageTag)
                        }
                        formCard(title: "Flavour Tags", systemImage: "tag") {
                            TagPickerView(kind: .flavour, selectedTags: $flavourTags, trackingContext: trackingContext, onCreateTag: stageTag)
                        }
                    } else {
                        HStack(alignment: .top, spacing: 18) {
                            formCard(title: "Edition Tags", systemImage: "sparkles") {
                                VStack(alignment: .leading, spacing: 8) {
                                    if BrandTrackingPolicy.requiresEditionTag(context: trackingContext) {
                                        requiredBadge(text: "Required", isSatisfied: !editionTags.isEmpty)
                                    }

                                    TagPickerView(kind: .edition, selectedTags: $editionTags, trackingContext: trackingContext, onCreateTag: stageTag)
                                }
                            }
                            formCard(title: "Special Tags", systemImage: "seal.fill") {
                                TagPickerView(kind: .special, selectedTags: $specialTags, trackingContext: trackingContext, onCreateTag: stageTag)
                            }
                            formCard(title: "Flavour Tags", systemImage: "tag") {
                                TagPickerView(kind: .flavour, selectedTags: $flavourTags, trackingContext: trackingContext, onCreateTag: stageTag)
                            }
                        }
                    }

                    if showsConsumedFields {
                        ratingsCard
                    }

                    if showsConsumedFields {
                        // These quick-pick menus stay tucked away until needed, which keeps the default
                        // logging flow fast while still making the extra context easy to capture later.
                        formCard(title: "Quick Context", systemImage: "sparkles") {
                            VStack(alignment: .leading, spacing: 14) {
                                ContextTagSelectionView(kind: .occasion, selection: $occasionTags)
                                ContextTagSelectionView(kind: .mood, selection: $moodTags)
                            }
                        }
                    }

                    // Notes stay visible on their own so they are not buried inside the advanced
                    // metadata disclosure, which remains the last section in the form.
                    notesCard

                    formDisclosureCard(
                        title: "Advanced Metadata",
                        systemImage: "slider.horizontal.3",
                        isExpanded: $advancedMetadataExpanded
                    ) {
                        // Erasing this unusually large view subtree keeps the collapsed form's stack
                        // frame small when it is presented from another sheet, while still creating
                        // the complete metadata UI only after the user expands the card.
                        AnyView(
                            VStack(alignment: .leading, spacing: 14) {
                                datesCard
                                sizeCard
                                priceCard
                                nutritionCard
                                sugarCard
                                searchMetadataCard
                            }
                        )
                    }

                    if isEditing {
                        formCard(title: "Danger Zone", systemImage: "trash") {
                            Button(role: .destructive) {
                                SippedHaptics.notification(.warning)
                                showingDeleteCanConfirmation = true
                            } label: {
                                Label("Delete Can", systemImage: "trash")
                                    .frame(maxWidth: .infinity)
                            }
                            .sippedDestructiveAction()
                        }
                    }
                }
                .padding(18)
                // sipped-primary-layout-exception: dense drink editor workspace
                // The editor is a dense input workspace rather than a primary reading page, so
                // it keeps enough desktop width for paired controls while remaining fluid below it.
                .frame(maxWidth: 820)
                .frame(maxWidth: .infinity)
            }
            .sippedScrollableBottomInset(72)
            // Paint the entire form surface so the selected theme shows behind every section.
            .sippedScreenBackground()
            // Interactive keyboard dismissal can invalidate the current text
            // session while iOS is still processing candidate/emoji updates.
            .scrollDismissesKeyboard(.immediately)
            .scrollIndicators(.visible)
            .onTapGesture {
                focusedField = nil
            }
            .navigationTitle(isEditing ? "Edit Can" : "New Can")
            .sippedInlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        cancelForm()
                    }
                        .foregroundStyle(SippedThemeColor.accentText)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .foregroundStyle(SippedThemeColor.accentText)
                        .fontWeight(.bold)
                        .disabled(isSaveDisabled)
                        .opacity(isSaveDisabled ? 0.45 : 1)
                }
            }
            .onChange(of: wishlistFeaturesEnabled, initial: true) { _, isEnabled in
                // A newly staged wishlist choice cannot survive feature disablement. Existing
                // wishlist records keep their exact status so editing another field is data-safe.
                if !isEnabled, status == .wishlist, can?.status != .wishlist {
                    status = .drank
                }
            }
            .onChange(of: status) { _, newStatus in
                focusedField = nil
                applyDateDefaults(for: newStatus)
            }
            .onChange(of: dateAdded) { oldDate, newDate in
                if Calendar.current.isDate(dateBought, inSameDayAs: oldDate) {
                    dateBought = newDate
                }
            }
            .onChange(of: size) { _, _ in
                // Choosing a preset is an explicit switch away from a free-form millilitre override.
                customSizeText = ""
            }
            .onChange(of: selectedItem) { _, newValue in
                startPhotoLoad(for: newValue)
            }
            .onDisappear {
                // A picker task must not assign an old image after this sheet has gone away.
                photoLoadTask?.cancel()
                photoLoadTask = nil
                activePhotoLoadID = nil
                discardStagedTags()
            }
            // iOS 26 can omit a cancel-role button from a confirmation popover. An alert keeps
            // both destructive and explicit Cancel actions visible on every supported iPhone.
            .alert(
                "Delete this can?",
                isPresented: $showingDeleteCanConfirmation
            ) {
                Button("Delete Can", role: .destructive) {
                    deleteCan()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This permanently removes the can from your collection.")
            }
            .confirmationDialog(
                "Remove this photo?",
                isPresented: $showingRemovePhotoConfirmation,
                titleVisibility: .visible
            ) {
                Button("Remove Photo", role: .destructive) {
                    focusedField = nil
                    photoLoadTask?.cancel()
                    photoLoadTask = nil
                    activePhotoLoadID = nil
                    photoData = nil
                    photoPreviewRevision = UUID()
                    selectedItem = nil
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes the photo from this can.")
            }
            .alert("Could not save can", isPresented: Binding(
                get: { saveError != nil },
                set: { if !$0 { saveError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(saveError ?? "Please try again.")
            }
        }
        .sippedThemeTint()
        .sippedThemeResponsive()
        .sippedFormSheetSize()
    }

    private func formCard<Content: View>(
        title: String,
        systemImage: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(title, systemImage: systemImage)
                .font(.headline)
                .foregroundStyle(SippedThemeColor.accentText)

            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(SippedThemeColor.card, in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(SippedThemeColor.primaryText.opacity(0.08), lineWidth: 1)
        )
    }

    private func formDisclosureCard(
        title: String,
        systemImage: String,
        isExpanded: Binding<Bool>,
        content: () -> AnyView
    ) -> some View {
        VStack(alignment: .leading, spacing: isExpanded.wrappedValue ? 14 : 0) {
            Button {
                SippedHaptics.selection()
                withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
                    isExpanded.wrappedValue.toggle()
                }
            } label: {
                HStack(spacing: 10) {
                    Label(title, systemImage: systemImage)
                        .font(.headline)
                        .foregroundStyle(SippedThemeColor.accentText)
                    Spacer()
                    Text(isExpanded.wrappedValue ? "Hide" : "Show")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(SippedThemeColor.secondaryText)
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.secondaryText)
                        .rotationEffect(.degrees(isExpanded.wrappedValue ? 0 : -90))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded.wrappedValue {
                content()
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(SippedThemeColor.card, in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(SippedThemeColor.primaryText.opacity(0.08), lineWidth: 1)
        )
    }

    private func requiredBadge(text: String, isSatisfied: Bool) -> some View {
        Text(text)
            .font(.caption.weight(.bold))
            .foregroundStyle(isSatisfied ? SippedThemeColor.success : SippedThemeColor.danger)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                Capsule().fill((isSatisfied ? SippedThemeColor.success : SippedThemeColor.danger).opacity(0.14))
            )
    }

    private func numericValidationLabel(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.circle.fill")
            .font(.caption.weight(.semibold))
            .foregroundStyle(SippedThemeColor.dangerText)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func labeledMenu<Selection: Hashable, Content: View>(
        _ title: String,
        selection: Binding<Selection>,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(SippedThemeColor.secondaryText)
            Picker(title, selection: selection) {
                content()
            }
            .pickerStyle(.menu)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func optionalMenu<Selection: CanMetadataPreset, Content: View>(
        _ title: String,
        selection: Binding<Selection?>,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(SippedThemeColor.secondaryText)
            // "Skip" keeps the field optional so the form still feels like a quick log screen.
            Picker(title, selection: selection) {
                Text("Skip").tag(nil as Selection?)
                content()
            }
            .pickerStyle(.menu)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func dateToggleRow(title: String, isOn: Binding<Bool>, date: Binding<Date>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(title, isOn: isOn)
                .font(.subheadline.weight(.semibold))

            if isOn.wrappedValue {
                DatePicker(title, selection: date, displayedComponents: .date)
                    .labelsHidden()
            } else {
                Text("Date unknown")
                    .font(.caption)
                    .foregroundStyle(SippedThemeColor.secondaryText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func ratingRow(title: String, systemImage: String, rating: Binding<Double>) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 10) {
                ratingLabel(title: title, systemImage: systemImage, usesFixedWidth: false)
                StarRatingView(rating: rating, size: 23, spacing: 4)
                if rating.wrappedValue > 0 {
                    Button("Clear") { rating.wrappedValue = 0 }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.accentText)
                }
            }
        } else {
            HStack(spacing: 10) {
                ratingLabel(title: title, systemImage: systemImage, usesFixedWidth: true)
                StarRatingView(rating: rating, size: isCompact ? 21 : 23, spacing: isCompact ? 3 : 4)
                Spacer(minLength: 0)
                if rating.wrappedValue > 0 {
                    Button("Clear") { rating.wrappedValue = 0 }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.accentText)
                }
            }
            .frame(minHeight: 34)
        }
    }

    private func ratingLabel(
        title: String,
        systemImage: String,
        usesFixedWidth: Bool
    ) -> some View {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(SippedThemeColor.secondaryText)
                .frame(
                    width: usesFixedWidth ? (isCompact ? 140 : 160) : nil,
                    alignment: .leading
                )
                // Rating titles reflow instead of shrinking when Dynamic Type needs more room.
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
    }

    private var ratingsCard: some View {
        formCard(title: "Ratings", systemImage: "star.fill") {
            VStack(alignment: .leading, spacing: 12) {
                ratingRow(title: "Main Rating", systemImage: "star.fill", rating: $rating)

                Divider()

                Text("Optional vibe ratings")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(SippedThemeColor.secondaryText)

                ratingRow(title: "Taste", systemImage: "mouth.fill", rating: $tasteRating)
                ratingRow(title: "Can Design", systemImage: "paintpalette.fill", rating: $canDesignRating)
                ratingRow(title: "Chaos Level", systemImage: "sparkles", rating: $chaosRating)
                ratingRow(title: "Emotional Attachment", systemImage: "heart.fill", rating: $emotionalAttachmentRating)
            }
        }
    }

    private var datesCard: some View {
        formCard(title: "Dates", systemImage: "calendar") {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Date Added")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.secondaryText)
                    DatePicker("Date Added", selection: $dateAdded, displayedComponents: .date)
                        .labelsHidden()
                }

                if showsBoughtFields {
                    Divider()
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Date Bought")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(SippedThemeColor.secondaryText)
                        DatePicker("Date Bought", selection: $dateBought, displayedComponents: .date)
                            .labelsHidden()
                    }
                }

                if showsConsumedFields {
                    Divider()
                    dateToggleRow(
                        title: "I know when I drank it",
                        isOn: $hasDateDrank,
                        date: $dateDrank
                    )
                }
            }
        }
    }

    private var priceCard: some View {
        formCard(title: "Price", systemImage: "sterlingsign.circle") {
            VStack(alignment: .leading, spacing: 8) {
                TextField(
                    usesBrandDefaults
                        ? "Default £\(String(format: "%.2f", Can.defaultEstimatedPrice(for: trackingContext.brandID)))"
                        : "Optional personal price",
                    text: $customPriceText
                )
                .sippedTextFieldStyle()
                .sippedDecimalKeyboard()
                .sippedNumericInputTraits()
                .focused($focusedField, equals: .customPrice)

                if hasInvalidPrice {
                    numericValidationLabel("Use a non-negative number, for example 2.50.")
                }
            }
        }
    }

    private var sizeCard: some View {
        formCard(title: "Size", systemImage: "ruler") {
            VStack(alignment: .leading, spacing: 12) {
                Picker("Size", selection: $size) {
                    ForEach(CanSize.allCases) { size in
                        Text(size.rawValue).tag(size)
                    }
                }
                .pickerStyle(.segmented)

                TextField("Custom ml", text: $customSizeText)
                    .sippedTextFieldStyle()
                    .sippedNumberKeyboard()
                    .sippedNumericInputTraits()
                    .focused($focusedField, equals: .customSize)

                if hasInvalidSize {
                    numericValidationLabel("Use a whole number greater than 0, for example 500ml.")
                }

                Text("Use one of the defaults above, or type a custom millilitre amount.")
                    .font(.footnote)
                    .foregroundStyle(SippedThemeColor.secondaryText)
            }
        }
    }

    private var nutritionCard: some View {
        formCard(title: "Nutrition", systemImage: "bolt.fill") {
            VStack(alignment: .leading, spacing: 12) {
                Text(nutritionHelpText)
                    .font(.footnote)
                    .foregroundStyle(SippedThemeColor.secondaryText)

                TextField(
                    usesBrandDefaults
                        ? "Edition default \(defaultCaffeineMilligramsForCurrentSelection)mg"
                        : "Optional personal caffeine mg",
                    text: $customCaffeineText
                )
                .sippedTextFieldStyle()
                .sippedNumberKeyboard()
                .sippedNumericInputTraits()
                .focused($focusedField, equals: .customCaffeine)

                if hasInvalidCaffeine {
                    numericValidationLabel("Use a non-negative whole number of milligrams.")
                }

                TextField(
                    usesBrandDefaults
                        ? "Edition default \(defaultTaurineMilligramsForCurrentSelection)mg"
                        : "Optional personal taurine mg",
                    text: $customTaurineText
                )
                .sippedTextFieldStyle()
                .sippedNumberKeyboard()
                .sippedNumericInputTraits()
                .focused($focusedField, equals: .customTaurine)

                if hasInvalidTaurine {
                    numericValidationLabel("Use a non-negative whole number of milligrams.")
                }
            }
        }
    }

    private var sugarCard: some View {
        formCard(title: "Sugar", systemImage: "cube.fill") {
            TextField(
                usesBrandDefaults
                    ? "Edition default \(defaultSugarGramsForCurrentSelection)g"
                    : "Optional personal sugar g",
                text: $customSugarText
            )
            .sippedTextFieldStyle()
            .sippedNumberKeyboard()
            .sippedNumericInputTraits()
            .focused($focusedField, equals: .customSugar)

            if hasInvalidSugar {
                numericValidationLabel("Use a non-negative whole number of grams.")
            }
        }
    }

    private var notesCard: some View {
        formCard(title: "Notes", systemImage: "note.text") {
            TextField("Add notes…", text: $notes, axis: .vertical)
                .sippedTextFieldStyle(cornerRadius: 12)
                .sippedPlainInputTraits()
                .lineLimit(4...9)
                .focused($focusedField, equals: .notes)
        }
    }

    private var searchMetadataCard: some View {
        formCard(title: "Search Metadata", systemImage: "magnifyingglass") {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Aliases")
                        .font(.subheadline.weight(.semibold))
                    TextField("One recognised alias per line", text: $aliasesText, axis: .vertical)
                        .sippedTextFieldStyle(cornerRadius: 12)
                        .sippedPlainInputTraits()
                        .lineLimit(2...6)
                        .focused($focusedField, equals: .aliases)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Manual barcodes")
                        .font(.subheadline.weight(.semibold))
                    TextField("One verified barcode per line", text: $manualBarcodesText, axis: .vertical)
                        .sippedTextFieldStyle(cornerRadius: 12)
                        // A normal keyboard keeps Return available for the one-value-per-line form.
                        // Validation below still accepts digits only before persistence.
                        .sippedPlainInputTraits()
                        .lineLimit(2...6)
                        .focused($focusedField, equals: .manualBarcodes)
                    Text("Conflicting barcodes stay separate in search; Sipped never guesses a drink or brand.")
                        .font(.caption)
                        .foregroundStyle(SippedThemeColor.secondaryText)
                    if let barcodeValidationMessage {
                        numericValidationLabel(barcodeValidationMessage)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var photoSection: some View {
        if let photoData {
            CanFormPhotoPreview(
                photoData: photoData,
                revision: photoPreviewRevision
            )
            .frame(maxWidth: .infinity)
            // Reserve the established preview height while decoding so the form does not collapse
            // and jump open when the off-main image becomes available.
            .frame(height: 150)
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }

        PhotosPicker(selection: $selectedItem, matching: .images, photoLibrary: .shared()) {
            Label(photoData == nil ? "Choose Photo" : "Change Photo", systemImage: "photo.on.rectangle.angled")
        }
        .sippedSecondaryAction()

        if photoData != nil {
            Button(role: .destructive) {
                SippedHaptics.notification(.warning)
                showingRemovePhotoConfirmation = true
            } label: {
                Label("Remove Photo", systemImage: "trash")
            }
            .sippedDestructiveAction()
        }
    }

    private func applyDateDefaults(for status: CanStatus) {
        switch status {
        case .drank:
            // Preserve an existing drink date when the user briefly experiments with another
            // status. New records still default to the current date when first marked Drank.
            hasDateDrank = true
            dateDrank = can?.dateDrank ?? dateDrank
        case .bought:
            buyAgain = .unsure
            hasDateDrank = false
        case .wishlist:
            buyAgain = .unsure
            hasDateDrank = false
        }
    }

    private var selectedBrandID: Binding<BrandID> {
        Binding(
            get: { trackingContext.brandID },
            set: switchTrackingBrand
        )
    }

    private func switchTrackingBrand(to brandID: BrandID) {
        guard can == nil,
              selectableBrandIDs.contains(brandID),
              brandID != trackingContext.brandID
        else { return }

        // Flavour and edition tags belong to one brand taxonomy. A Fridge-only brand change keeps
        // global special tags and the person's other staged form values while preventing cross-brand
        // relationships or unsaved brand-local tags from following the record.
        let previousDefaultSize = Can.defaultSize(for: trackingContext.brandID)
        discardStagedTags()
        flavourTags.removeAll()
        editionTags.removeAll()
        stagedTags.removeAll { $0.kind != .special }
        trackingContext = TrackingRecordContext(brandID: brandID)
        if customSizeText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           size == previousDefaultSize {
            // A still-untouched preset follows the newly chosen brand; an explicit size choice
            // remains staged exactly as entered.
            size = Can.defaultSize(for: brandID)
        }
    }

    private func stageTag(_ tag: Tag) {
        // New tags remain local to this form until the parent can has passed validation and saved.
        guard !stagedTags.contains(where: { $0 === tag }) else { return }
        stagedTags.append(tag)
    }

    private func insertStagedTagsIfNeeded() {
        guard !stagedTagsHaveBeenInserted else { return }
        for tag in stagedTags {
            modelContext.insert(tag)
        }
        stagedTagsHaveBeenInserted = true
    }

    private func discardStagedTags() {
        guard stagedTagsHaveBeenInserted else { return }
        // A failed save may have inserted the temporary tags into the context. Remove only those
        // form-owned objects if the user abandons the form rather than leaving orphan tag records.
        for tag in stagedTags {
            modelContext.delete(tag)
        }
        stagedTagsHaveBeenInserted = false
    }

    private func cancelForm() {
        discardStagedTags()
        dismissAfterTextInputSettles()
    }

    private func startPhotoLoad(for item: PhotosPickerItem?) {
        photoLoadTask?.cancel()
        guard let item else {
            photoLoadTask = nil
            activePhotoLoadID = nil
            return
        }

        let loadID = UUID()
        activePhotoLoadID = loadID
        photoLoadTask = Task {
            await loadSelectedImage(item, loadID: loadID)
        }
    }

    private func loadSelectedImage(_ item: PhotosPickerItem, loadID: UUID) async {
        if let data = try? await item.loadTransferable(type: Data.self) {
            let preparedData = await Self.preparePhotoDataForStorage(data)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                // Only the newest picker request may update the form; an older, slower photo
                // must not reappear after the user replaces or removes it.
                guard activePhotoLoadID == loadID else { return }
                photoData = preparedData
                photoPreviewRevision = UUID()
                selectedItem = nil
                photoLoadTask = nil
                activePhotoLoadID = nil
            }
        }
    }

    private static func preparePhotoDataForStorage(_ data: Data) async -> Data {
        #if canImport(UIKit)
        await Task.detached(priority: .userInitiated) {
            downsampledJPEGData(from: data, maxPixelSize: 1800) ?? data
        }.value
        #else
        data
        #endif
    }

    #if canImport(UIKit)
    nonisolated private static func downsampledJPEGData(from data: Data, maxPixelSize: Int) -> Data? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else { return nil }

        let thumbnailOptions = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ] as CFDictionary

        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions) else { return nil }
        // Photos are displayed as app artwork rather than exported originals, so a bounded JPEG keeps
        // form previews, detail headers, backups, and thumbnail generation from repeatedly touching huge files.
        return UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.86)
    }
    #endif

    private func save() {
        endTextInputSession()
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }
        guard formValidationMessage == nil else {
            saveError = formValidationMessage
            return
        }
        if let can, !BrandTrackingPolicy.validatesMutation(
            recordBrandID: can.resolvedBrandID,
            context: trackingContext
        ) {
            saveError = "This tracking form no longer matches the record's brand. Close it and try again."
            return
        }
        SippedHaptics.notification(.success)
        let toast = SaveToastPayload.make(
            for: status,
            isEditing: isEditing,
            wishlistFeaturesEnabled: wishlistFeaturesEnabled
        )
        var savedCan: Can?

        insertStagedTagsIfNeeded()

        if let can {
            can.name = trimmedName
            // Untouched nil arrays remain nil for lossless backup round trips. An explicit edit or
            // clear stores the person's staged list, including an intentionally empty array.
            if aliasesText != originalAliasesText { can.aliases = parsedAliases }
            if manualBarcodesText != originalManualBarcodesText {
                can.manuallyStoredBarcodes = parsedManualBarcodes
            }
            can.status = status
            // Hidden historical fields remain untouched when an existing record changes shelf.
            // This makes a status edit reversible instead of silently deleting prior log data.
            if showsConsumedFields {
                can.buyAgain = buyAgain
                can.rating = rating
                can.tasteRating = storedRating(tasteRating)
                can.canDesignRating = storedRating(canDesignRating)
                can.chaosRating = storedRating(chaosRating)
                can.emotionalAttachmentRating = storedRating(emotionalAttachmentRating)
                can.dateDrank = hasDateDrank ? dateDrank : nil
                can.displayOccasionTags = Array(occasionTags).sorted()
                can.displayMoodTags = Array(moodTags).sorted()
                can.temperature = temperature
            }
            can.notes = notes
            // Historical per-can display flags remain untouched for backup and downgrade
            // compatibility. Current UI reads the brand-level settings instead.
            let didReplacePhoto = can.replacePhotoData(with: photoData)
            can.dateAdded = dateAdded
            if showsBoughtFields {
                can.dateBought = dateBought
            }
            can.customPrice = parsedPrice
            can.customCaffeineMilligrams = parsedCaffeineMilligrams
            can.customTaurineMilligrams = parsedTaurineMilligrams
            can.customSugarGrams = parsedSugarGrams
            can.customSizeMilliliters = parsedSizeMilliliters
            can.displaySize = size
            can.flavourTags = flavourTags
            can.editionTags = editionTags
            can.specialTags = specialTags
            can.transition(to: status)
            savedCan = can
            if didReplacePhoto {
                // Photo edits change the thumbnail key; clearing older files prevents stale disk thumbnails piling up.
                ThumbnailCache.invalidate(for: can.persistentModelID)
            }
        } else {
            let displaySettings = brandPreferencesController.document.displaySettings(
                for: trackingContext.brandID
            )
            let newCan = Can(
                name: trimmedName,
                brandIDRaw: trackingContext.brandID.rawValue,
                catalogueDrinkIDRaw: trackingContext.catalogueDrinkID,
                aliases: parsedAliases.isEmpty ? nil : parsedAliases,
                manuallyStoredBarcodes: parsedManualBarcodes.isEmpty ? nil : parsedManualBarcodes,
                status: status,
                buyAgain: showsConsumedFields ? buyAgain : nil,
                notes: notes,
                // New records mirror the current brand settings only for older app versions and
                // legacy ZIP readers; these fields no longer control current presentation.
                hasStory: displaySettings.showsStories,
                hasTexture: displaySettings.showsCanTexture,
                rating: showsConsumedFields ? rating : 0,
                tasteRating: showsConsumedFields ? storedRating(tasteRating) : nil,
                canDesignRating: showsConsumedFields ? storedRating(canDesignRating) : nil,
                chaosRating: showsConsumedFields ? storedRating(chaosRating) : nil,
                emotionalAttachmentRating: showsConsumedFields ? storedRating(emotionalAttachmentRating) : nil,
                photoData: photoData,
                dateAdded: dateAdded,
                dateBought: showsBoughtFields ? dateBought : nil,
                dateDrank: showsConsumedFields && hasDateDrank ? dateDrank : nil,
                customPrice: parsedPrice,
                customCaffeineMilligrams: parsedCaffeineMilligrams,
                customTaurineMilligrams: parsedTaurineMilligrams,
                customSugarGrams: parsedSugarGrams,
                customSizeMilliliters: parsedSizeMilliliters,
                occasionTags: showsConsumedFields ? Array(occasionTags).sorted() : [],
                moodTags: showsConsumedFields ? Array(moodTags).sorted() : [],
                temperature: showsConsumedFields ? temperature : nil,
                size: size,
                flavourTags: flavourTags,
                editionTags: editionTags,
                specialTags: specialTags
            )
            newCan.transition(to: status)
            modelContext.insert(newCan)
            savedCan = newCan
        }
        // Form saves should be visible to the collection and log tabs immediately,
        // matching the quick-action paths that already persist their changes here.
        do {
            try modelContext.saveWithRollback()
        } catch {
            // saveWithRollback detached any newly inserted form-owned tags. Mark them unstaged in
            // the context so a corrected retry inserts them again instead of saving dangling links.
            stagedTagsHaveBeenInserted = false
            saveError = error.localizedDescription
            return
        }
        if let savedCan {
            let activity = TrackingActivityEvent(
                brandID: savedCan.resolvedBrandID,
                backupID: savedCan.backupID,
                kind: isEditing ? .edited : .created,
                drinkNameSnapshot: savedCan.name,
                statusRaw: savedCan.status.rawValue
            )
            // Activity is appended only after SwiftData has committed successfully. A failed save
            // rolls back the model and produces no misleading audit event.
            Task { try? await TrackingActivityStore.shared.record(activity) }
            // The collection uses this callback to give newly added cans a short-lived "fresh"
            // highlight after the sheet closes, without writing any extra state into the model.
            onSaveCompletion?(savedCan)
        }
        stagedTags.removeAll()
        stagedTagsHaveBeenInserted = false
        dismissAfterTextInputSettles {
            onSave?(toast)
        }
    }

    private var parsedPrice: Double? {
        let trimmed = customPriceText
            .replacingOccurrences(of: "£", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return Decimal(string: trimmed, locale: .current).map { NSDecimalNumber(decimal: $0).doubleValue }
    }

    private var parsedCaffeineMilligrams: Int? {
        parsedInteger(from: customCaffeineText)
    }

    private var parsedTaurineMilligrams: Int? {
        parsedInteger(from: customTaurineText)
    }

    private var parsedSugarGrams: Int? {
        parsedInteger(from: customSugarText)
    }

    private var parsedSizeMilliliters: Int? {
        parsedInteger(from: customSizeText)
    }

    private var parsedAliases: [String] {
        uniqueListValues(listLines(aliasesText), key: BrandSearchNormaliser.text)
    }

    private var parsedManualBarcodes: [String] {
        uniqueListValues(
            listLines(manualBarcodesText).map(BrandSearchNormaliser.compact),
            key: { $0 }
        )
    }

    private func listLines(_ text: String) -> [String] {
        text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private func uniqueListValues(
        _ values: [String],
        key: (String) -> String
    ) -> [String] {
        var seen: Set<String> = []
        return values.filter { value in
            let normalised = key(value)
            return !normalised.isEmpty && seen.insert(normalised).inserted
        }
    }

    private func parsedInteger(from text: String) -> Int? {
        let trimmed = text
            .replacingOccurrences(of: "mg", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "g", with: "")
            .replacingOccurrences(of: "ml", with: "", options: .caseInsensitive)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return Int(trimmed)
    }

    private func hasNonEmptyInput(_ text: String) -> Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var brandDisplayName: String {
        // Custom brand identity lives in the saved preferences document rather than the legacy
        // compiled registry, so add/edit forms show exactly the name chosen in Settings.
        brandPreferencesController.document.displayName(for: trackingContext.brandID)
    }

    nonisolated private static func uniqueBrandIDs(_ brandIDs: [BrandID]) -> [BrandID] {
        var seen: Set<BrandID> = []
        return brandIDs.filter { seen.insert($0).inserted }
    }

    private func storedRating(_ rating: Double) -> Double? {
        rating > 0 ? rating : nil
    }

    private func deleteCan() {
        endTextInputSession()
        let deletedActivity = can.map {
            TrackingActivityEvent(
                brandID: $0.resolvedBrandID,
                backupID: $0.backupID,
                kind: .deleted,
                drinkNameSnapshot: $0.name,
                statusRaw: $0.status.rawValue
            )
        }
        do {
            if let can {
                ThumbnailCache.invalidate(for: can.persistentModelID)
                try ExpeditionStore.invalidateAssociations(targeting: [can.backupID], context: modelContext)
                modelContext.delete(can)
            }
            try modelContext.saveWithRollback()
        } catch {
            saveError = error.localizedDescription
            return
        }
        if let deletedActivity {
            Task { try? await TrackingActivityStore.shared.record(deletedActivity) }
        }
        dismissAfterTextInputSettles {
            onDelete?()
        }
    }

    private func endTextInputSession() {
        focusedField = nil
        #if canImport(UIKit)
        // The responder-chain call also catches nested fields, such as the tag picker's add field,
        // so UIKit can close the keyboard session before SwiftUI removes the sheet.
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        #endif
    }

    private func dismissAfterTextInputSettles(afterDismiss: (() -> Void)? = nil) {
        endTextInputSession()
        // Deferring by one main-loop pass gives remote text input time to detach before the sheet disappears.
        DispatchQueue.main.async {
            dismiss()
            afterDismiss?()
        }
    }

}

// The form keeps this preview in memory only. Persisted collection thumbnails use their own cache,
// while an unsaved photo must disappear cleanly when the user cancels the sheet.
private struct CanFormPhotoPreview: View {
    let photoData: Data
    let revision: UUID

    @State private var image: PlatformImage?

    var body: some View {
        Group {
            if let image {
                Image(platformImage: image)
                    .resizable()
                    .scaledToFit()
                    .themedImageTint()
            } else {
                // Preserve the existing layout while decoding without introducing new visible UI.
                Color.clear
            }
        }
        .task(id: revision) {
            image = nil
            let generated = await ThumbnailCache.generatedThumbnail(
                for: photoData,
                maxPixelSize: 900
            )
            // A replacement cancels this task. Never let its older pixels overwrite the latest
            // photo even if platform image decoding finishes after cancellation.
            guard !Task.isCancelled else { return }
            image = generated?.image
        }
    }
}

private extension View {
    @ViewBuilder
    func sippedFormSheetSize() -> some View {
        #if os(macOS)
        self.frame(width: 820, height: 620)
        #else
        self
        #endif
    }

    @ViewBuilder
    func sippedNumberKeyboard() -> some View {
        #if os(iOS)
        self.keyboardType(.numberPad)
        #else
        self
        #endif
    }
}
