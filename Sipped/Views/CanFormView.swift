import Foundation
import SwiftUI
import SwiftData
import PhotosUI
import Accessibility

#if canImport(UIKit)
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

// The displayed price can be rounded for readability. Keep the captured value and input locale
// alongside it so saving another field does not reinterpret or round the stored price.
nonisolated struct CanFormPriceDraft {
    var text: String
    private let initialText: String
    private let savedValue: Double?
    private let locale: Locale

    init(savedValue: Double?, locale: Locale = .current) {
        let formatted = savedValue.map { String(format: "%.2f", locale: locale, $0) } ?? ""
        text = formatted
        initialText = formatted
        self.savedValue = savedValue
        self.locale = locale
    }

    func formatted(_ value: Double) -> String {
        String(format: "%.2f", locale: locale, value)
    }

    var value: Double? {
        guard text != initialText else { return savedValue }
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("£") {
            trimmed = trimmed.dropFirst().trimmingCharacters(in: .whitespacesAndNewlines)
        } else if trimmed.hasSuffix("£") {
            trimmed = trimmed.dropLast().trimmingCharacters(in: .whitespacesAndNewlines)
        }
        // Decimal's initializer accepts a valid prefix. Check the entire amount first so another
        // locale's separator or trailing text cannot silently save a different price.
        let unsigned = trimmed.hasPrefix("+") ? String(trimmed.dropFirst()) : trimmed
        let parts = unsigned.components(separatedBy: locale.decimalSeparator ?? ".")
        guard parts.count <= 2, !parts.allSatisfy(\.isEmpty),
              parts.allSatisfy({ $0.unicodeScalars.allSatisfy(CharacterSet.decimalDigits.contains) })
        else { return nil }
        let canonical = parts.map { $0.compactMap(\.wholeNumberValue).map(String.init).joined() }
            .joined(separator: ".")
        return Decimal(string: canonical, locale: Locale(identifier: "en_US_POSIX"))
            .map { NSDecimalNumber(decimal: $0).doubleValue }
    }

    var isInvalid: Bool {
        guard text != initialText, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return false
        }
        return value.map { !$0.isFinite || $0 < 0 } ?? true
    }
}

// The review sheet owns only detached values. It never keeps a stale SwiftData model alive after a
// remote delete and therefore cannot accidentally resurrect the original stable sync identity.
private struct CanEditConflictReview: Identifiable {
    enum Kind {
        case overlappingChanges(
            remote: SippedCanEditValues,
            fields: [SippedCanEditField]
        )
        case remotelyDeleted
    }

    let id = UUID()
    let draft: SippedCanEditValues
    let kind: Kind
}

struct CanFormView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var brandPreferencesController: BrandPreferencesController
    @Query private var packagingFamilies: [DrinkFamily]
    @Query private var packagingVariants: [PackagingVariant]
    @Query private var packagingLinks: [PackagingVariantLink]
    @Query private var allCans: [Can]

    private let suppliedCan: Can?
    var can: Can? {
        // A committed remote deletion invalidates the live model, including array getters.
        // Keep the detached edit session/draft alive without dereferencing that stale object.
        guard let suppliedCan, suppliedCan.modelContext != nil, !suppliedCan.isDeleted else { return nil }
        return suppliedCan
    }
    // Most entry points keep identity fixed. The Fridge Log action can opt into a short list of
    // user-managed brands, with this local value becoming immutable again when Save begins.
    @State private var trackingContext: TrackingRecordContext
    @State private var selectableBrandIDs: [BrandID]
    private let allowsBrandCreation: Bool
    @State private var showingBrandCreation = false
    let onSave: ((SaveToastPayload) -> Void)?
    let onSaveCompletion: ((Can) -> Void)?
    let onDelete: (() -> Void)?
    // Detail routes use this hand-off to stop rendering their live SwiftData object before the
    // destructive operation runs. Returning an error message lets the parent recover visibly if
    // persistence fails after the edit sheet has begun its terminal dismissal.
    let onDeletePreparation: ((@escaping PreparedCanDeletion) -> Void)?
    // Editing captures a detached base revision and values before SwiftData can merge a remote
    // import into the live object. New-record forms have no conflict session.
    @State private var editSession: SippedCanEditSession?

    @State private var name: String
    @State private var notes: String
    @State private var aliasesText: String
    @State private var manualBarcodesText: String
    @State private var customPrice: CanFormPriceDraft
    @State private var customCaffeineText: String
    @State private var customTaurineText: String
    @State private var customSugarText: String
    @State private var customSizeText: String
    @State private var status: CanStatus = .drank
    @State private var hasStory: Bool
    @State private var hasTexture: Bool
    @State private var hasManuallyChangedTexture = false
    @State private var buyAgain: BuyAgain = .unsure
    @State private var rating: Double = 0
    @State private var tasteRating: Double = 0
    @State private var canDesignRating: Double = 0
    @State private var chaosRating: Double = 0
    @State private var emotionalAttachmentRating: Double = 0
    // Prompt state belongs only to this form presentation and is never copied into edit values.
    @State private var ratingPromptSession = RatingPromptSession()
    @State private var photoData: Data? = nil
    // This in-memory revision changes only when the staged photo changes. It lets the preview
    // decode once instead of rebuilding a full-resolution image whenever another form field moves.
    @State private var photoPreviewRevision = UUID()
    // The form stages the complete gallery as values; SwiftData changes only after Save succeeds.
    @State private var photoGallery: [CanPhotoDraft]
    @State private var originalPhotoGallery: [CanPhotoDraft]
    @State private var selectedItems: [PhotosPickerItem] = []
    @State private var didLoadPersistedPhotoGallery = false
    @State private var voiceNote: CanVoiceNoteValue?
    @State private var originalVoiceNote: CanVoiceNoteValue?
    @State private var didLoadVoiceNote = false
    @StateObject private var voiceNoteController = VoiceNoteSessionController()
    @State private var flavourTags: [Tag] = []
    @State private var editionTags: [Tag] = []
    @State private var specialTags: [Tag] = []
    @State private var occasionTags: Set<String> = []
    @State private var moodTags: Set<String> = []
    @State private var temperatureRaw: String?
    @State private var size: CanSize = Can.defaultSize
    @State private var dateAdded: Date = .now
    @State private var dateBought: Date = .now
    @State private var hasDateDrank: Bool = false
    @State private var dateDrank: Date = .now
    @State private var showingDeleteCanConfirmation = false
    @State private var isPreparingExternalDeletion = false
    @State private var showingRemovePhotoConfirmation = false
    @State private var pendingPhotoRemovalID: UUID?
    @State private var advancedMetadataExpanded = false
    @State private var stagedTags: [Tag] = []
    @State private var stagedTagsHaveBeenInserted = false
    @State private var photoLoadTask: Task<Void, Never>?
    @State private var activePhotoLoadID: UUID?
    @State private var saveError: String?
    @State private var conflictReview: CanEditConflictReview?
    @State private var selectedPackagingVariantID: UUID? = nil
    @State private var originalPackagingVariantID: UUID? = nil
    @State private var didLoadPackagingSelection = false
    @State private var stagedPackagingVariant: PackagingVariantCreationDraft? = nil
    @State private var packagingVariantCreationContext: PackagingVariantCreationContext? = nil
    @FocusState private var focusedField: Field?
    @State private var originalAliasesText: String
    @State private var originalManualBarcodesText: String
    // This session baseline also preserves unusual individual rows when another code is added.
    @State private var originalManualBarcodes: [String]?
    // A barcode association adds draft values only. This guard is checked on every Save/conflict
    // retry so a disabled, deleted or ambiguous target cannot be replaced by another record.
    @State private var barcodeAttachment: RetailBarcode?
    private let barcodeAssociationTarget: BarcodeAssociationTarget?
    @StateObject private var barcodeDerivedRecords = BrandCollectionDerivedRecords()
    @State private var showingDraftLookup = false
    @State private var reviewedBarcodeValues: DrinkDraftInitialValues?
    @State private var barcodeSources: [BarcodeDraftSource]
    // Provenance is presentation-only. These checked
    // values are ordinary editable overrides, and future provider replies cannot assign them.
    @State private var barcodeNutrition: [NutritionMetric: BarcodeNutritionSuggestion]
    // Save dismisses asynchronously to let text input settle. Lock after success so a second tap
    // during that interval cannot insert another physical can.
    @State private var didCompleteSave = false
    @ObservedObject private var healthController = CaffeineHealthController.shared
    @State private var includeAutomaticHealth = true
    @State private var healthCatalogueRequestLoaded: CaffeineHealthCatalogueRequest?
    @State private var healthCatalogueCaffeine: Int?
    @State private var healthSaveMessage: String?
    @State private var healthSavedCan: Can?
    @State private var injectedSaveFailure = false
    #if DEBUG
    @State private var injectedRemoteChange = false
    #endif

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(\.wishlistFeaturesEnabled) private var wishlistFeaturesEnabled
    private var isCompact: Bool { horizontalSizeClass == .compact }

    private var isEditing: Bool { editSession != nil }
    private var brandDisplaySettings: BrandDisplaySettings {
        brandPreferencesController.document.displaySettings(for: trackingContext.brandID)
    }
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
        // Wait for recorder finalization so Save cannot commit while a replacement is unchecked.
        didCompleteSave || requiredFieldsRemaining > 0 || formValidationMessage != nil || voiceNoteController.isBusy
    }

    private var healthCatalogueRequest: CaffeineHealthCatalogueRequest {
        .init(brandID: trackingContext.brandID, drinkID: trackingContext.catalogueDrinkID,
              size: parsedSizeMilliliters ?? size.volumeMilliliters)
    }

    private var showsAutomaticHealth: Bool {
        editSession == nil && status == .drank && healthController.isEnabled
            && healthController.automaticallyLogsNewCans && healthController.client.isAvailable
    }

    private var healthSuggestion: CaffeineHealthSuggestion {
        CaffeineHealthSuggestion.resolve(personal: NutritionMetric.caffeine.parsedInput(customCaffeineText),
            edition: Can.nutritionEdition(from: editionTags)?.caffeineMilligrams,
            catalogue: healthCatalogueRequestLoaded == healthCatalogueRequest ? healthCatalogueCaffeine : nil,
            legacy: trackingContext.brandID == .monsterEnergy ? Tag.defaultCaffeineMilligrams : nil)
    }

    private var selectedStoredPackagingVariant: PackagingVariant? {
        guard let selectedPackagingVariantID else { return nil }
        return PackagingVariantStore.canonicalVariant(
            id: selectedPackagingVariantID,
            variants: packagingVariants
        )
    }

    private var selectedResolvedPackagingVariant: PackagingVariant? {
        guard let variant = selectedStoredPackagingVariant,
              let family = PackagingVariantStore.canonicalFamily(
                id: variant.familyID,
                families: packagingFamilies
              ),
              family.brandIDRaw == trackingContext.brandID.rawValue,
              variant.brandIDRaw == family.brandIDRaw
        else { return nil }
        return variant
    }

    private var packagingFamilyID: DrinkFamilyID? {
        if let stagedPackagingVariant { return stagedPackagingVariant.familyID }
        if let selectedStoredPackagingVariant { return selectedStoredPackagingVariant.familyID }
        if let can,
           let activeLink = PackagingVariantStore.activeLink(for: can, links: packagingLinks) {
            return activeLink.familyID
        }
        guard let catalogueDrinkID = trackingContext.catalogueDrinkID else { return nil }
        return .catalogue(
            brandID: trackingContext.brandID,
            catalogueDrinkID: catalogueDrinkID
        )
    }

    private var packagingFamily: DrinkFamily? {
        packagingFamilyID.flatMap {
            PackagingVariantStore.canonicalFamily(id: $0, families: packagingFamilies)
        }
    }

    private var packagingSillyScoreReferences: [PackagingVariantSillyScoreReference] {
        guard let packagingFamilyID,
              let selectedPackagingVariantID
        else { return [] }
        return PackagingVariantStore.sillyScoreReferences(
            familyID: packagingFamilyID,
            excludingCanSyncID: can?.syncID,
            excludingVariantID: selectedPackagingVariantID,
            brandID: trackingContext.brandID,
            cans: allCans,
            variants: packagingVariants,
            links: packagingLinks
        )
    }

    private var selectablePackagingVariants: [PackagingVariant] {
        guard let packagingFamilyID, packagingFamily != nil else { return [] }
        var result = PackagingVariantStore.activeVariants(
            brandID: trackingContext.brandID,
            familyID: packagingFamilyID,
            variants: packagingVariants
        )
        // An archived historical choice stays visible while editing, but archived variants never
        // appear as new choices for another record.
        if let selectedResolvedPackagingVariant,
           !result.contains(where: { $0.syncID == selectedResolvedPackagingVariant.syncID }) {
            result.append(selectedResolvedPackagingVariant)
        }
        return result.sorted(by: PackagingVariantStore.variantOrderPrecedes)
    }

    private var formValidationMessage: String? {
        numericValidationMessage ?? barcodeValidationMessage
            ?? (nutritionNeedingSizeReview.isEmpty ? nil : "Review nutrition for the changed can size, or confirm your per-can values in Barcode suggestions.")
    }

    // Blank advanced values intentionally mean "use the default". Non-empty invalid values must
    // never be converted into nil and overwrite a previously saved custom value.
    private var numericValidationMessage: String? {
        if customPrice.isInvalid { return "Enter a valid non-negative price." }
        if hasInvalidCaffeine { return NutritionMetric.caffeine.inputMessage }
        if hasInvalidTaurine { return NutritionMetric.taurine.inputMessage }
        if hasInvalidSugar { return NutritionMetric.sugar.inputMessage }
        if hasInvalidSize { return "Enter a whole custom size greater than 0ml." }
        return nil
    }

    private var hasInvalidCaffeine: Bool {
        // Forms and backup restore share the same bounds, including explicit zero and blank input.
        !NutritionMetric.caffeine.isValidInput(customCaffeineText)
    }
    private var hasInvalidTaurine: Bool {
        !NutritionMetric.taurine.isValidInput(customTaurineText)
    }
    private var hasInvalidSugar: Bool {
        !NutritionMetric.sugar.isValidInput(customSugarText)
    }
    private var hasInvalidSize: Bool {
        hasNonEmptyInput(customSizeText) && (parsedSizeMilliliters == nil || (parsedSizeMilliliters ?? 0) <= 0)
    }

    private var barcodeValidationMessage: String? {
        // Validate only new/changed rows. Adding a valid code must not force an unrelated legacy
        // value to be corrected, reinterpreted or removed before the existing draft can save.
        ManualBarcodeEntryPolicy.validationMessage(
            text: manualBarcodesText,
            original: originalManualBarcodes
        )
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
        can suppliedCan: Can? = nil,
        draft: CanFormDraft? = nil,
        trackingContext: TrackingRecordContext? = nil,
        selectableBrandIDs: [BrandID] = [],
        barcodeAttachment: RetailBarcode? = nil,
        barcodeAssociationTarget: BarcodeAssociationTarget? = nil,
        initialValues: DrinkDraftInitialValues? = nil,
        allowsBrandCreation: Bool = false,
        onSave: ((SaveToastPayload) -> Void)? = nil,
        onSaveCompletion: ((Can) -> Void)? = nil,
        onDelete: (() -> Void)? = nil,
        onDeletePreparation: ((@escaping PreparedCanDeletion) -> Void)? = nil
    ) {
        self.suppliedCan = suppliedCan
        // SwiftUI can reconstruct this value view after an import deletes its selected model.
        // Initial values are read only from a live model; State retains the original session,
        // validation baselines and unsaved values across that reconstruction.
        let can = suppliedCan.flatMap { $0.modelContext != nil && !$0.isDeleted ? $0 : nil }
        let isNewRecord = suppliedCan == nil
        let resolvedTrackingContext = trackingContext
            ?? can.map(TrackingRecordContext.init(can:))
            ?? draft?.trackingContext
            ?? .monsterUserManaged
        let accepted = isNewRecord ? initialValues : nil
        let barcodeAttachment = barcodeAttachment ?? accepted?.barcode
        _barcodeAttachment = State(initialValue: barcodeAttachment)
        _barcodeSources = State(initialValue: accepted.map { [$0.source] } ?? [])
        _barcodeNutrition = State(initialValue: accepted?.nutrition.reduce(into: [:]) { values, suggestion in
            if accepted?.nutritionValue(suggestion.metric) == suggestion.value {
                values[suggestion.metric] = suggestion
            }
        } ?? [:])
        self.barcodeAssociationTarget = barcodeAssociationTarget
        _trackingContext = State(initialValue: resolvedTrackingContext)
        // Editing and catalogue forms never permit identity changes. Callers must opt in with a
        // concrete list, and the current context remains available even if a malformed list omits it.
        _selectableBrandIDs = State(initialValue: isNewRecord
            ? Self.uniqueBrandIDs([resolvedTrackingContext.brandID] + selectableBrandIDs)
            : [])
        self.allowsBrandCreation = isNewRecord && allowsBrandCreation
        self.onSave = onSave
        self.onSaveCompletion = onSaveCompletion
        self.onDelete = onDelete
        self.onDeletePreparation = onDeletePreparation
        _editSession = State(initialValue: can.map(SippedCanEditSession.init(can:)))
        _voiceNote = State(initialValue: nil)
        _originalVoiceNote = State(initialValue: nil)

        // Keep form text in simple value-state bindings so SwiftUI can maintain
        // a stable text-input session while the sheet updates around the field.
        _name = State(initialValue: can?.name ?? draft?.name ?? accepted?.name ?? resolvedTrackingContext.factualName ?? "")
        _notes = State(initialValue: can?.notes ?? "")
        let aliasesValue = can?.aliases ?? resolvedTrackingContext.aliases
        let aliasesText = aliasesValue.joined(separator: "\n")
        let manualBarcodesText = (can?.manuallyStoredBarcodes ?? []).joined(separator: "\n")
        _originalAliasesText = State(initialValue: aliasesText)
        _originalManualBarcodesText = State(initialValue: manualBarcodesText)
        _originalManualBarcodes = State(initialValue: can?.manuallyStoredBarcodes)
        _aliasesText = State(initialValue: aliasesText)
        let stagedCodes = barcodeAttachment.map {
            BarcodeAssociationPolicy.appending($0, to: can?.manuallyStoredBarcodes)
        }
        _manualBarcodesText = State(initialValue: stagedCodes?.joined(separator: "\n") ?? manualBarcodesText)
        _customPrice = State(initialValue: CanFormPriceDraft(savedValue: can?.customPrice))
        _customCaffeineText = State(initialValue: can?.customCaffeineMilligrams.map(String.init)
            ?? accepted?.nutritionValue(.caffeine).map(String.init) ?? "")
        _customTaurineText = State(initialValue: can?.customTaurineMilligrams.map(String.init)
            ?? accepted?.nutritionValue(.taurine).map(String.init) ?? "")
        _customSugarText = State(initialValue: can?.customSugarGrams.map(String.init)
            ?? accepted?.nutritionValue(.sugar).map(String.init) ?? "")
        let preferredSize = accepted?.sizeMillilitres ?? resolvedTrackingContext.preferredSizeMillilitres
        let preferredPreset = CanSize.allCases.first { $0.volumeMilliliters == preferredSize }
        // A reviewed size is an explicit physical-can choice, even when it equals a brand's
        // default preset. Keep an override so a subsequent brand change cannot replace it.
        _customSizeText = State(initialValue: can?.customSizeMilliliters.map(String.init)
            ?? accepted?.sizeMillilitres.map(String.init)
            ?? (preferredSize != nil && preferredPreset == nil ? preferredSize.map(String.init) ?? "" : ""))
        _status = State(initialValue: can?.status ?? draft?.status ?? .drank)
        // Story-enabled brands default new records to Yes. Existing records always restore their
        // own persisted choice, including legacy or imported records that explicitly opted out.
        _hasStory = State(initialValue: can?.hasStory ?? true)
        // The enabled-brand default is Yes. Disabled brands hide the control and are normalised to
        // No when a new record saves, while an existing record always retains its stored choice.
        _hasTexture = State(initialValue: can?.hasTexture ?? true)
        _buyAgain = State(initialValue: can?.buyAgain ?? .unsure)
        _rating = State(initialValue: can?.rating ?? 0)
        _tasteRating = State(initialValue: can?.tasteRating ?? 0)
        _canDesignRating = State(initialValue: can?.canDesignRating ?? 0)
        _chaosRating = State(initialValue: can?.chaosRating ?? 0)
        _emotionalAttachmentRating = State(initialValue: can?.emotionalAttachmentRating ?? 0)
        _photoData = State(initialValue: can?.photoData)
        _photoPreviewRevision = State(initialValue: can?.photoRevision ?? UUID())
        let initialGallery = can?.photoData.map {
            [CanPhotoDraft(
                id: CanPhotoGalleryStore.legacyIdentity(canSyncID: can?.syncID ?? UUID()),
                revision: can?.photoRevision ?? UUID(),
                data: Data($0),
                isPrimary: true
            )]
        } ?? []
        _photoGallery = State(initialValue: initialGallery)
        _originalPhotoGallery = State(initialValue: initialGallery)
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
        // Existing records can have an absent or unfamiliar temperature. Only new forms get Cold.
        _temperatureRaw = State(initialValue: can == nil ? DrinkTemperature.cold.rawValue : can?.temperatureRaw)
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

    @ViewBuilder
    var body: some View {
        if isPreparingExternalDeletion {
            // Once a detail route accepts the prepared delete, this sheet must not evaluate any
            // properties on the soon-to-be-invalid model during its dismissal transition.
            SippedThemeBackground()
                .ignoresSafeArea()
                .accessibilityHidden(true)
        } else {
            formBody
        }
    }

    private var formBody: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if !barcodeSources.isEmpty || !nutritionNeedingSizeReview.isEmpty {
                        // Accepted facts and size warnings stay prominent; the scanning action
                        // lives after the editor fields so ordinary logging starts with the can.
                        AnyView(barcodeDraftCard)
                    }
                    if let barcodeAttachment {
                        // Association changes only the detached manual-code draft. This visible
                        // confirmation makes the pending addition reviewable before ordinary Save.
                        formCard(title: "Barcode draft", systemImage: "barcode") {
                            Text(barcodeAttachment.digits).monospaced()
                                .accessibilityIdentifier("can-form.pending-barcode")
                            Text("Review or edit Manual barcodes in Advanced Metadata. Save applies your changes; Cancel leaves your collection unchanged.")
                                .font(.subheadline)
                                .foregroundStyle(SippedThemeColor.secondaryText)
                        }
                    }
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
                            if allowsBrandCreation {
                                Button("Add Brand") { endTextInputSession(); showingBrandCreation = true }
                                    .disabled(brandPreferencesController.loadErrorMessage != nil)
                                    .accessibilityIdentifier("can-form.add-brand")
                                Text("A saved new brand remains in Settings if you cancel this drink.")
                                    .font(.caption).foregroundStyle(SippedThemeColor.secondaryText)
                            }
                        }
                        .accessibilityElement(
                            children: selectableBrandIDs.count > 1 || allowsBrandCreation ? .contain : .combine
                        )
                    }

                    formCard(title: "Photo", systemImage: "photo.on.rectangle.angled") {
                        // Type erasure keeps the large form body's generic graph bounded as the
                        // gallery supplies its own dynamic ForEach and picker branches.
                        AnyView(photoSection)
                    }

                    // The Details card contains the largest cluster of conditional controls. Keep
                    // its concrete SwiftUI type out of the parent form metadata graph; on a real
                    // iPhone, resolving that graph while presenting either Add Drink or Edit Can
                    // can overflow Swift's runtime metadata decoder before the first frame.
                    AnyView(formCard(title: "Details", systemImage: "square.and.pencil") {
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
                                    .accessibilityIdentifier("can-form.name")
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

                            if brandDisplaySettings.showsCanTexture {
                                VStack(alignment: .leading, spacing: 6) {
                                    Toggle("Can texture", isOn: textureBinding)
                                        .font(.subheadline.weight(.semibold))
                                        .accessibilityHint(
                                            "Choose whether this can has a textured finish. The brand setting controls whether this option is available."
                                        )
                                        .accessibilityIdentifier("can-form.texture")

                                    Text("Saved for this can only.")
                                        .font(.caption)
                                        .foregroundStyle(SippedThemeColor.secondaryText)
                                }
                            }

                            if brandDisplaySettings.showsStories {
                                VStack(alignment: .leading, spacing: 6) {
                                    Toggle("Can has a story", isOn: $hasStory)
                                        .font(.subheadline.weight(.semibold))
                                        .accessibilityHint(
                                            "Choose whether this individual can has a printed story. Turning it off preserves any saved story text."
                                        )
                                        .accessibilityIdentifier("can-form.story")

                                    Text("Saved for this can only. Existing story text is preserved when off.")
                                        .font(.caption)
                                        .foregroundStyle(SippedThemeColor.secondaryText)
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

                                temperaturePicker
                            }
                        }
                    })

                    if isEditing {
                        // Packaging is secondary record metadata. Keeping it out of new-can forms
                        // reduces initial logging clutter, while editing still exposes the complete
                        // explicit assignment workflow requested for an existing physical record.
                        packagingVariantCard
                    }

                    if showsAutomaticHealth {
                        formCard(title: "Apple Health", systemImage: "heart.text.clipboard") {
                            CaffeineHealthNewCanFields(included: $includeAutomaticHealth,
                                amountText: $customCaffeineText, hasDate: $hasDateDrank,
                                consumedAt: $dateDrank, suggestion: healthSuggestion)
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

                    // Notes stay visible above the advanced metadata disclosure so they are
                    // easy to reach during ordinary logging.
                    notesCard

                    if showsConsumedFields {
                        formCard(title: "Voice Note", systemImage: "waveform") {
                            VoiceNoteEditorSection(
                                value: $voiceNote,
                                controller: voiceNoteController
                            )
                        }
                    }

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

                    // Scanning is an optional action after the editable metadata. Keep deletion
                    // in the final danger section and reuse the same lookup/draft state below.
                    AnyView(barcodeScanCard)

                    if isEditing {
                        CaffeineHealthRetentionNotice()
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
                .disabled(didCompleteSave)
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
                        .disabled(didCompleteSave)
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
            .onChange(of: editionTags.map(\.syncID)) { _, _ in
                applyEditionTextureDefaultIfNeeded()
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
            .onChange(of: selectedPackagingVariantID) { _, newValue in
                // A staged definition is form-owned. Selecting another existing variant or Not
                // specified discards it before it ever reaches SwiftData.
                if stagedPackagingVariant?.id != newValue {
                    stagedPackagingVariant = nil
                }
            }
            .onAppear {
                loadPackagingSelectionIfNeeded()
                loadVoiceNoteIfNeeded()
            }
            .task(id: healthCatalogueRequest) {
                let request = healthCatalogueRequest
                let value = await request.caffeine(preferences: brandPreferencesController.document)
                guard !Task.isCancelled, request == healthCatalogueRequest else { return }
                healthCatalogueCaffeine = value
                healthCatalogueRequestLoaded = request
            }
            .interactiveDismissDisabled(didCompleteSave)
            .overlay {
                if healthSavedCan != nil && healthSaveMessage == nil {
                    ProgressView("Saving caffeine to Apple Health…")
                        .padding()
                        .foregroundStyle(SippedThemeColor.primaryText)
                        .background(SippedThemeColor.card, in: RoundedRectangle(cornerRadius: 14))
                }
            }
            .onDisappear {
                // A picker task must not assign an old image after this sheet has gone away.
                photoLoadTask?.cancel()
                photoLoadTask = nil
                activePhotoLoadID = nil
                voiceNoteController.cancelAll()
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
                Text("This permanently removes the can from your collection. Any Apple Health entry is kept. To remove it, manage Health entries on your iPhone.")
            }
            .alert("Could not save can", isPresented: Binding(
                get: { saveError != nil },
                set: { if !$0 { saveError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(saveError ?? "Please try again.")
            }
            .alert("Can saved; Apple Health needs attention", isPresented: Binding(
                get: { healthSaveMessage != nil }, set: { if !$0 { finishHealthSave() } }
            )) {
                Button("Done") { finishHealthSave() }
            } message: {
                Text(healthSaveMessage ?? "Review the Health entry from this can or Settings → Apple Health.")
            }
            .sheet(isPresented: $showingDraftLookup, onDismiss: applyReviewedBarcodeValues) {
                SavedBarcodeLookupView(derivedRecords: barcodeDerivedRecords,
                    initialScope: .brand(trackingContext.brandID),
                    draftTarget: BarcodeDraftTarget(brandID: trackingContext.brandID,
                        name: name, sizeMillilitres: parsedSizeMilliliters ?? size.volumeMilliliters,
                        nutritionText: [.caffeine: customCaffeineText, .taurine: customTaurineText, .sugar: customSugarText],
                        nutritionDefaults: usesBrandDefaults ? [.caffeine: defaultCaffeineMilligramsForCurrentSelection,
                            .taurine: defaultTaurineMilligramsForCurrentSelection, .sugar: defaultSugarGramsForCurrentSelection] : [:])) { handoff in
                    reviewedBarcodeValues = handoff.reviewedRequest?.initialValues
                }
            }
            .sheet(isPresented: $showingBrandCreation) {
                BrandEditorView(title: "Add Brand", initialDraft: UserBrandDraft()) { draft in
                    // The brand is a separately confirmed transaction. Retain this form's value
                    // state, then use its normal brand-switch policy to clear only scoped tags.
                    let source = brandPreferencesController.document
                    var updated = source
                    let brandID = try updated.addBrand(draft)
                    try brandPreferencesController.commit(updated, expectedSource: source)
                    if draft.isEnabled {
                        selectableBrandIDs.append(brandID)
                        switchTrackingBrand(to: brandID)
                    }
                }
            }
            .sheet(item: $conflictReview) { review in
                CanEditConflictReviewView(
                    review: review,
                    onKeepMine: {
                        conflictReview = nil
                        saveExistingDraft(review.draft, keepsConflictingLocalFields: true)
                    },
                    onUseRemote: {
                        conflictReview = nil
                        discardRemoteConflictDraft()
                    },
                    onRecreate: {
                        conflictReview = nil
                        recreateDeletedDraft(review.draft)
                    },
                    onCancel: {
                        conflictReview = nil
                    }
                )
            }
            .sheet(item: $packagingVariantCreationContext) { context in
                PackagingVariantCreationView(context: context) { draft in
                    stagedPackagingVariant = draft
                    selectedPackagingVariantID = draft.id
                }
            }
        }
        .sippedThemeTint()
        .sippedThemeResponsive()
        .sippedFormSheetSize()
    }

    private var barcodeDraftCard: some View {
        formCard(title: "Barcode suggestions", systemImage: "barcode.viewfinder") {
            ForEach(Array(barcodeSources.enumerated()), id: \.offset) { _, source in
                BarcodeDraftSourceView(source: source)
            }
            if !barcodeSources.isEmpty {
                Text("Current can size: \(parsedSizeMilliliters ?? size.volumeMilliliters) ml")
                Text("Edit the name in Details and the can size in Advanced Metadata below.")
                    .font(.caption).foregroundStyle(SippedThemeColor.secondaryText)
                // Show effective defaults beside accepted provider amounts before the person
                // reaches Save, even while the detailed nutrition fields remain collapsed.
                ForEach(NutritionMetric.allCases, id: \.self) { metric in
                    Text("\(metric.barcodeName): \(nutritionSourceText(metric))").font(.caption).foregroundStyle(SippedThemeColor.secondaryText)
                        .accessibilityIdentifier("can-form.nutrition.\(metric.providerKey).summary")
                }
            }
            if !nutritionNeedingSizeReview.isEmpty {
                Text("Can size changed. Provider totals were accepted for a different size: \(nutritionNeedingSizeReview.map { "\($0.metric.barcodeName) \($0.value) \($0.metric.barcodeUnit) for \($0.sizeMillilitres) ml" }.joined(separator: "; ")). Scan again to recalculate, or confirm these per-can values against your label.")
                    .font(.caption).foregroundStyle(SippedThemeColor.danger)
                    .accessibilityIdentifier("can-form.nutrition-size-review")
                Button("Keep these checked per-can values") {
                    // Explicit confirmation turns only the affected suggestions into manual
                    // overrides. It never recalculates or removes the user's entered amounts.
                    for value in nutritionNeedingSizeReview { barcodeNutrition.removeValue(forKey: value.metric) }
                }
                .accessibilityIdentifier("can-form.confirm-nutrition-size")
            }
        }
    }

    private var barcodeScanCard: some View {
        formCard(title: "Barcode", systemImage: "barcode.viewfinder") {
            Button("Scan or enter a barcode") {
                endTextInputSession()
                showingDraftLookup = true
            }
            .accessibilityIdentifier("can-form.scan-barcode")
            Text("Review suggestions before applying them. Your other edits stay in this form; only Save updates your collection.")
                .font(.caption).foregroundStyle(SippedThemeColor.secondaryText)
        }
    }

    private func applyReviewedBarcodeValues() {
        guard let accepted = reviewedBarcodeValues else { return }
        reviewedBarcodeValues = nil
        // Only explicitly accepted facts are assigned. The mounted form owns private values,
        // taxonomy and packaging, so no provider result or saved drink can replace those fields.
        if let proposedName = accepted.name { name = proposedName }
        if let confirmedSize = accepted.sizeMillilitres { customSizeText = String(confirmedSize) }
        for suggestion in accepted.nutrition {
            guard let value = accepted.nutritionValue(suggestion.metric) else { continue }
            switch suggestion.metric {
            case .caffeine: customCaffeineText = String(value)
            case .taurine: customTaurineText = String(value)
            case .sugar: customSugarText = String(value)
            }
            barcodeNutrition[suggestion.metric] = suggestion
        }
        if let barcode = accepted.barcode {
            manualBarcodesText = BarcodeDrinkDraftPolicy.appending(barcode, to: manualBarcodesText)
            barcodeAttachment = barcode
        }
        if !barcodeSources.contains(accepted.source) { barcodeSources.append(accepted.source) }
    }

    private func nutritionText(_ metric: NutritionMetric) -> String {
        switch metric { case .caffeine: customCaffeineText; case .taurine: customTaurineText; case .sugar: customSugarText }
    }

    private var nutritionNeedingSizeReview: [BarcodeNutritionSuggestion] {
        // Editing a nutrient explicitly already makes it a personal override. Untouched accepted
        // totals require acknowledgement when size changes, preventing stale per-can Stats.
        NutritionMetric.allCases.compactMap { metric in
            guard let suggestion = barcodeNutrition[metric],
                suggestion.requiresSizeReview(overrideText: nutritionText(metric),
                    size: hasInvalidSize ? nil : parsedSizeMilliliters ?? size.volumeMilliliters)
            else { return nil }
            return suggestion
        }
    }

    private func nutritionSourceText(_ metric: NutritionMetric) -> String {
        let text = nutritionText(metric)
        if hasNonEmptyInput(text) {
            if let suggestion = barcodeNutrition[metric], metric.parsedInput(text) == suggestion.value {
                return "Provider information accepted: \(suggestion.value) \(metric.barcodeUnit) · \(suggestion.source) · \(suggestion.sizeMillilitres) ml.\(nutritionNeedingSizeReview.contains(suggestion) ? " Size changed; review before saving." : "")"
            }
            return "Your per-can entry: \(text). This overrides any Edition default."
        }
        if usesBrandDefaults {
            let value: Int = switch metric {
            case .caffeine: defaultCaffeineMilligramsForCurrentSelection
            case .taurine: defaultTaurineMilligramsForCurrentSelection
            case .sugar: defaultSugarGramsForCurrentSelection
            }
            return metric.isValid(value)
                ? "Your Edition default: \(value) \(metric.barcodeUnit). Blank inherits this; it is not provider verified."
                : "Your Edition default is unavailable. Check it in Settings or enter a valid per-can value."
        }
        return "Unknown personal value. No provider nutrition accepted; exact catalogue facts may apply when available."
    }

    private func nutritionSourceCaption(_ metric: NutritionMetric) -> some View {
        Text(nutritionSourceText(metric)).font(.caption).foregroundStyle(SippedThemeColor.secondaryText)
            .accessibilityIdentifier("can-form.nutrition.\(metric.providerKey).source")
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
            .accessibilityIdentifier("can-form.advanced-metadata")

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

    private var packagingVariantCard: AnyView {
        // Erase this picker subtree before it joins the already-large editor view type. Without
        // this boundary, Swift's runtime metadata resolver can overflow its stack on a real iPhone
        // while presenting Edit Can, before any persisted packaging value is read or changed.
        AnyView(formCard(title: "Packaging Variant", systemImage: "shippingbox") {
            VStack(alignment: .leading, spacing: 12) {
                Picker("Packaging Variant", selection: $selectedPackagingVariantID) {
                    Text("Not specified").tag(Optional<UUID>.none)
                    ForEach(selectablePackagingVariants) { variant in
                        Text(variant.isArchived ? "\(variant.displayLabel) (Archived)" : variant.displayLabel)
                            .tag(Optional(variant.syncID))
                    }
                    if let stagedPackagingVariant {
                        Text(stagedPackagingVariant.values.displayLabel)
                            .tag(Optional(stagedPackagingVariant.id))
                    } else if let selectedPackagingVariantID,
                              selectedResolvedPackagingVariant == nil {
                        // Keep an unresolved CloudKit identity selected instead of coercing it to
                        // Not specified while its definition is still downloading.
                        Text("Packaging variant is still downloading")
                            .tag(Optional(selectedPackagingVariantID))
                    }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("can-form.packaging-variant")

                Button {
                    presentPackagingVariantCreation()
                } label: {
                    Label("Create Variant", systemImage: "plus")
                }
                .buttonStyle(.bordered)

                if selectedPackagingVariantID != nil,
                   selectedResolvedPackagingVariant == nil,
                   stagedPackagingVariant == nil {
                    Label(
                        "Packaging variant is still downloading. Saving other fields keeps its stored identity.",
                        systemImage: "icloud.and.arrow.down"
                    )
                    .font(.footnote)
                    .foregroundStyle(SippedThemeColor.secondaryText)
                } else {
                    Text("Optional. Variants are linked only by an explicit choice and never by a similar name, barcode or photo.")
                        .font(.footnote)
                        .foregroundStyle(SippedThemeColor.secondaryText)
                }

                if let stagedPackagingVariant {
                    Text(verbatim: stagedPackagingVariant.id.uuidString.lowercased())
                        .font(.caption.monospaced())
                        .foregroundStyle(SippedThemeColor.secondaryText)
                        .textSelection(.enabled)
                        .accessibilityLabel("New packaging variant stable ID")
                }
            }
        })
    }

    private func numericValidationLabel(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.circle.fill")
            .font(.caption.weight(.semibold))
            .foregroundStyle(SippedThemeColor.dangerText)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var temperaturePicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Temp")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(SippedThemeColor.secondaryText)
            Picker("Temp", selection: $temperatureRaw) {
                Text("Not specified").tag(nil as String?)
                // An unfamiliar saved value is distinct from deliberately clearing the choice.
                if let saved = editSession?.baseValues.temperatureRaw,
                   DrinkTemperature(rawValue: saved) == nil {
                    Text("Unknown (saved value)").tag(Optional(saved))
                }
                ForEach(DrinkTemperature.allCases) { temperature in
                    Text(temperature.rawValue).tag(Optional(temperature.rawValue))
                }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("can-form.temperature")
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
    private func ratingRow(
        category: RatingPromptCategory,
        systemImage: String,
        rating: Binding<Double>,
        packagingMetric: PackagingVariantSillyScoreMetric? = nil
    ) -> some View {
        let previewItems = packagingMetric.map(packagingSillyScoreItems(for:)) ?? []
        VStack(alignment: .leading, spacing: 8) {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 10) {
                    ratingLabel(
                        title: category.displayName,
                        systemImage: systemImage,
                        usesFixedWidth: false
                    )
                    StarRatingView(
                        rating: rating,
                        size: 23,
                        spacing: 4,
                        previewRatings: previewItems.map(\.score),
                        previewDescription: packagingSillyScoreDescription(previewItems),
                        accessibilityLabel: category.displayName,
                        onInteraction: { focusRatingPrompt(on: category) }
                    )
                    .accessibilityIdentifier(
                        // Preserve the pre-existing automation contract: main and taste shared the
                        // standard suffix, while package-aware fields used their metric raw value.
                        "can-form.rating.\(packagingMetric?.rawValue ?? "standard")"
                    )
                    if rating.wrappedValue > 0 {
                        Button("Clear") {
                            focusRatingPrompt(on: category)
                            rating.wrappedValue = 0
                        }
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(SippedThemeColor.accentText)
                    }
                }
            } else {
                HStack(spacing: 10) {
                    ratingLabel(
                        title: category.displayName,
                        systemImage: systemImage,
                        usesFixedWidth: true
                    )
                    StarRatingView(
                        rating: rating,
                        size: isCompact ? 21 : 23,
                        spacing: isCompact ? 3 : 4,
                        previewRatings: previewItems.map(\.score),
                        previewDescription: packagingSillyScoreDescription(previewItems),
                        accessibilityLabel: category.displayName,
                        onInteraction: { focusRatingPrompt(on: category) }
                    )
                    .accessibilityIdentifier(
                        // Prompt focus is carried separately, so existing rating identifiers do not
                        // need to change to distinguish the category-aware help context.
                        "can-form.rating.\(packagingMetric?.rawValue ?? "standard")"
                    )
                    Spacer(minLength: 0)
                    if rating.wrappedValue > 0 {
                        Button("Clear") {
                            focusRatingPrompt(on: category)
                            rating.wrappedValue = 0
                        }
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(SippedThemeColor.accentText)
                    }
                }
                .frame(minHeight: 34)
            }
        }
        // A tap anywhere in the row can select its help context without requiring a rating change.
        .simultaneousGesture(
            TapGesture().onEnded { focusRatingPrompt(on: category) }
        )
    }

    private func packagingSillyScoreItems(
        for metric: PackagingVariantSillyScoreMetric
    ) -> [(reference: PackagingVariantSillyScoreReference, score: Double)] {
        packagingSillyScoreReferences.compactMap { reference in
            metric.score(in: reference).map { (reference, $0) }
        }
    }

    private func packagingSillyScoreDescription(
        _ items: [(reference: PackagingVariantSillyScoreReference, score: Double)]
    ) -> String? {
        guard !items.isEmpty else { return nil }
        // VoiceOver receives the labels which the visual overlap deliberately omits to remain
        // inside the existing stars without adding a second package-score component.
        return items.map {
            "\($0.reference.displayLabel), \($0.score.formatted()) out of 5"
        }.joined(separator: "; ")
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
                ratingPromptHelp

                Divider()

                ratingRow(
                    category: .main,
                    systemImage: "star.fill",
                    rating: $rating
                )

                Divider()

                Text("Optional vibe ratings")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(SippedThemeColor.secondaryText)

                ratingRow(
                    category: .taste,
                    systemImage: "mouth.fill",
                    rating: $tasteRating
                )
                ratingRow(
                    category: .canDesign,
                    systemImage: "paintpalette.fill",
                    rating: $canDesignRating,
                    packagingMetric: .canDesign
                )
                ratingRow(
                    category: .chaosLevel,
                    systemImage: "sparkles",
                    rating: $chaosRating,
                    packagingMetric: .chaos
                )
                ratingRow(
                    category: .emotionalAttachment,
                    systemImage: "heart.fill",
                    rating: $emotionalAttachmentRating,
                    packagingMetric: .emotionalAttachment
                )
            }
        }
    }

    private var ratingPromptHelp: AnyView {
        let toggleTitle = ratingPromptSession.isExpanded
            ? String(localized: "Hide rating help")
            : String(localized: "Help me rate this")
        let toggleHint = ratingPromptSession.isExpanded
            ? String(localized: "Hides the optional rating question.")
            : String(localized: "Shows one optional question without changing your ratings.")
        // Type erasure keeps this optional subtree from deepening CanFormView's already-large
        // metadata graph, which previously overflowed on a physical iPhone for another form card.
        return AnyView(VStack(alignment: .leading, spacing: ratingPromptSession.isExpanded ? 12 : 0) {
            Button {
                toggleRatingPromptHelp()
            } label: {
                Label(
                    toggleTitle,
                    systemImage: "questionmark.circle"
                )
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(SippedThemeColor.accentText)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("can-form.rating-help.toggle")
            .accessibilityHint(Text(toggleHint))

            if ratingPromptSession.isExpanded {
                ratingPromptCard
                    // Reduce Motion receives an immediate content change instead of decorative
                    // movement, while the default fade keeps the disclosure easy to follow.
                    .transition(accessibilityReduceMotion ? .identity : .opacity)
            }
        })
    }

    private var ratingPromptCard: some View {
        let prompt = ratingPromptSession.selectedPrompt()
        return VStack(alignment: .leading, spacing: 10) {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Prompt for")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.secondaryText)
                    ratingPromptCategoryMenu
                }
            } else {
                HStack(spacing: 8) {
                    Text("Prompt for")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.secondaryText)
                    ratingPromptCategoryMenu
                    Spacer(minLength: 0)
                }
            }

            Text(prompt.question)
                .font(.body.weight(.medium))
                .foregroundStyle(SippedThemeColor.primaryText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(Text(ratingPromptAnnouncement(for: prompt)))
                .accessibilityIdentifier("can-form.rating-help.prompt.\(prompt.id)")

            if let anchor = RatingPromptCatalogue.anchor(
                for: ratingPromptSession.focusedCategory,
                rating: focusedRatingPromptValue
            ) {
                // Anchors appear only when help is requested, preserving the compact existing form.
                // The unchanged star control remains the authoritative exact value.
                Text(anchor.text)
                    .font(.caption)
                    .foregroundStyle(SippedThemeColor.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier(
                        "can-form.rating-anchor.\(ratingPromptSession.focusedCategory.accessibilityIdentifierSuffix)"
                    )
            }

            Button {
                let next = ratingPromptSession.advance()
                announceRatingPrompt(next)
            } label: {
                Label("Another prompt", systemImage: "arrow.triangle.2.circlepath")
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("Another rating prompt")
            .accessibilityHint("Shows the next question without changing your rating.")
            .accessibilityIdentifier("can-form.rating-help.another")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(
            SippedThemeColor.accent.opacity(0.10),
            in: RoundedRectangle(cornerRadius: 10)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("can-form.rating-help.card")
    }

    private var ratingPromptCategoryMenu: some View {
        Menu {
            ForEach(RatingPromptCategory.fixedCategories) { category in
                Button(category.displayName) {
                    focusRatingPrompt(on: category)
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(ratingPromptSession.focusedCategory.displayName)
                    .font(.caption.weight(.bold))
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold))
            }
            .foregroundStyle(SippedThemeColor.accentText)
        }
        .accessibilityLabel("Rating prompt category")
        .accessibilityValue(ratingPromptSession.focusedCategory.displayName)
        .accessibilityHint("Choose which rating the optional question should consider.")
        .accessibilityIdentifier("can-form.rating-help.category")
    }

    private func toggleRatingPromptHelp() {
        let isOpening = !ratingPromptSession.isExpanded
        // The prompt session is independent from the saved edit draft; disclosure changes therefore
        // cannot mark a field dirty or enter the persistence and activity paths below.
        withAnimation(accessibilityReduceMotion ? nil : .easeInOut(duration: 0.18)) {
            ratingPromptSession.toggleExpanded()
        }
        if isOpening {
            announceRatingPrompt(ratingPromptSession.selectedPrompt())
        }
    }

    private var focusedRatingPromptValue: Double {
        switch ratingPromptSession.focusedCategory {
        case .main: rating
        case .taste: tasteRating
        case .canDesign: canDesignRating
        case .chaosLevel: chaosRating
        case .emotionalAttachment: emotionalAttachmentRating
        // Future custom rating storage must opt into this presentation API explicitly; prompt help
        // does not infer or persist a value for a category Sipped does not yet store.
        case .custom: 0
        }
    }

    private func focusRatingPrompt(on category: RatingPromptCategory) {
        let didChangeCategory = ratingPromptSession.focusedCategory != category
        ratingPromptSession.focus(category)
        // Star touch, keyboard Clear and row taps share this helper. The comparison prevents their
        // overlapping gestures from announcing the same category prompt twice.
        if didChangeCategory, ratingPromptSession.isExpanded {
            announceRatingPrompt(ratingPromptSession.selectedPrompt())
        }
    }

    private func announceRatingPrompt(_ prompt: RatingPrompt) {
        // Posting an announcement updates VoiceOver without programmatically moving its focus away
        // from the category or Another Prompt control that initiated the change.
        AccessibilityNotification.Announcement(
            ratingPromptAnnouncement(for: prompt)
        ).post()
    }

    private func ratingPromptAnnouncement(for prompt: RatingPrompt) -> String {
        String(
            localized: "Rating prompt for \(ratingPromptSession.focusedCategory.displayName): \(prompt.question)"
        )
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
                        ? "Default £\(customPrice.formatted(Can.defaultEstimatedPrice(for: trackingContext.brandID)))"
                        : "Optional personal price",
                    text: $customPrice.text
                )
                .sippedTextFieldStyle()
                .sippedDecimalKeyboard()
                .sippedNumericInputTraits()
                .focused($focusedField, equals: .customPrice)

                if customPrice.isInvalid {
                    numericValidationLabel("Use a non-negative number, for example \(customPrice.formatted(2.5)).")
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
                    .accessibilityIdentifier("can-form.size")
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
                .accessibilityIdentifier("can.form.caffeine")
                if !barcodeSources.isEmpty { nutritionSourceCaption(.caffeine) }

                if hasInvalidCaffeine {
                    numericValidationLabel(NutritionMetric.caffeine.inputMessage)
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
                .accessibilityIdentifier("can.form.taurine")
                if !barcodeSources.isEmpty { nutritionSourceCaption(.taurine) }

                if hasInvalidTaurine {
                    numericValidationLabel(NutritionMetric.taurine.inputMessage)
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
            .accessibilityIdentifier("can.form.sugar")
            if !barcodeSources.isEmpty { nutritionSourceCaption(.sugar) }

            if hasInvalidSugar {
                numericValidationLabel(NutritionMetric.sugar.inputMessage)
            }
        }
    }

    private var notesCard: some View {
        formCard(title: "Notes", systemImage: "note.text") {
            TextField("Add notes…", text: $notes, axis: .vertical)
                .accessibilityIdentifier("can-form.notes")
                .sippedTextFieldStyle(cornerRadius: 12)
                .sippedPlainInputTraits()
                .lineLimit(4...9)
                .focused($focusedField, equals: .notes)
        }
    }

    private var searchMetadataCard: AnyView {
        // Keep this styled-text-field subtree behind its own concrete erasure boundary. On a real
        // iPhone, resolving it as part of the already-large editor type can exhaust Swift's type
        // metadata stack precisely when Advanced Metadata expands.
        AnyView(formCard(title: "Search Metadata", systemImage: "magnifyingglass") {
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
                    TextField("One complete barcode per line", text: $manualBarcodesText, axis: .vertical)
                        .sippedTextFieldStyle(cornerRadius: 12)
                        // A normal keyboard keeps Return available for the one-value-per-line form.
                        // New rows share the retail format/checksum policy before persistence.
                        .sippedPlainInputTraits()
                        .lineLimit(2...6)
                        .focused($focusedField, equals: .manualBarcodes)
                        .accessibilityLabel("Manual barcodes")
                        .accessibilityIdentifier("can-form.manual-barcodes")
                    Text("Conflicting barcodes stay separate in search; Sipped never guesses a drink or brand.")
                        .font(.caption)
                        .foregroundStyle(SippedThemeColor.secondaryText)
                    Text("Use 8, 12, 13 or 14 digits with a valid check digit. Eight-digit manual codes match exactly until their format is known.")
                        .font(.caption)
                        .foregroundStyle(SippedThemeColor.secondaryText)
                    if let barcodeValidationMessage {
                        numericValidationLabel(barcodeValidationMessage)
                    }
                }
            }
        }
        // A container prevents this card's identifier from replacing its editable children's
        // identities; VoiceOver and UI verification can address the manual-code field directly.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("can-form.advanced-metadata.search"))
    }

    private var photoSection: some View {
        VStack(alignment: .leading, spacing: 12) {
          ForEach(Array(photoGallery.enumerated()), id: \.element.id) { index, photo in
            VStack(alignment: .leading, spacing: 10) {
                CanFormPhotoPreview(photoData: photo.data, revision: photo.revision)
                    .frame(maxWidth: .infinity)
                    .frame(height: 150)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .accessibilityLabel("Photo \(index + 1) of \(photoGallery.count)")

                HStack {
                    if photo.isPrimary {
                        Label("Primary", systemImage: "star.fill")
                            .font(.caption.weight(.semibold))
                            .accessibilityIdentifier("can-form.photo-primary-\(index)")
                    } else {
                        Button("Make Primary") { makePrimaryPhoto(id: photo.id) }
                            .font(.caption.weight(.semibold))
                    }
                    Spacer()
                    PhotosPicker(
                        selection: replacementSelection(for: photo.id),
                        matching: .images,
                        photoLibrary: .shared()
                    ) {
                        Label("Replace Photo", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .labelStyle(.iconOnly)
                    Button { movePhoto(id: photo.id, offset: -1) } label: {
                        Label("Move Earlier", systemImage: "arrow.up")
                    }
                    .labelStyle(.iconOnly)
                    .disabled(index == 0)
                    Button { movePhoto(id: photo.id, offset: 1) } label: {
                        Label("Move Later", systemImage: "arrow.down")
                    }
                    .labelStyle(.iconOnly)
                    .disabled(index == photoGallery.count - 1)
                    Button(role: .destructive) {
                        pendingPhotoRemovalID = photo.id
                        showingRemovePhotoConfirmation = true
                    } label: {
                        Label("Remove Photo", systemImage: "trash")
                    }
                    .labelStyle(.iconOnly)
                }
                .buttonStyle(.borderless)
            }
            .accessibilityElement(children: .contain)
          }

          PhotosPicker(
            selection: $selectedItems,
            maxSelectionCount: max(1, CanPhotoGalleryPolicy.maximumPhotoCount - photoGallery.count),
            matching: .images,
            photoLibrary: .shared()
        ) {
            Label(photoGallery.isEmpty ? "Choose Photos" : "Add Photos", systemImage: "photo.on.rectangle.angled")
        }
        .sippedSecondaryAction()
        .disabled(photoGallery.count >= CanPhotoGalleryPolicy.maximumPhotoCount)

          Text("\(photoGallery.count) of \(CanPhotoGalleryPolicy.maximumPhotoCount) photos")
            .font(.caption)
            .foregroundStyle(SippedThemeColor.secondaryText)
              .accessibilityIdentifier("can-form.photo-count")
        }
        .onAppear(perform: loadPersistedPhotoGalleryIfNeeded)
        .onChange(of: selectedItems) { _, newValue in
            startPhotoLoad(for: newValue)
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
                if let pendingPhotoRemovalID {
                    photoGallery.removeAll { $0.id == pendingPhotoRemovalID }
                    normaliseStagedPhotoGallery()
                }
                self.pendingPhotoRemovalID = nil
                selectedItems = []
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes the selected photo from this can.")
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
        guard !isEditing,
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
        // A family and every one of its variants are brand-owned, so an unsaved Fridge brand
        // switch cannot carry even a staged packaging identity into the new brand.
        selectedPackagingVariantID = nil
        originalPackagingVariantID = nil
        stagedPackagingVariant = nil
        packagingVariantCreationContext = nil
        trackingContext = TrackingRecordContext(brandID: brandID)
        // A new record starts from the newly selected brand's default; a choice made for one brand
        // must not leak into another brand when the Fridge form changes identity.
        hasTexture = brandPreferencesController.document.displaySettings(
            for: brandID
        ).defaultCanHasTexture
        // A new record follows the newly selected brand's capability until the person changes it.
        hasStory = brandPreferencesController.document.displaySettings(for: brandID).showsStories
        hasManuallyChangedTexture = false
        if customSizeText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           size == previousDefaultSize {
            // A still-untouched preset follows the newly chosen brand; an explicit size choice
            // remains staged exactly as entered.
            size = Can.defaultSize(for: brandID)
        }
    }

    private var hasPackagingSelectionChange: Bool {
        stagedPackagingVariant != nil
            || selectedPackagingVariantID != originalPackagingVariantID
    }

    private func loadPackagingSelectionIfNeeded() {
        guard !didLoadPackagingSelection else { return }
        didLoadPackagingSelection = true
        guard let can,
              let link = PackagingVariantStore.activeLink(for: can, links: packagingLinks)
        else {
            selectedPackagingVariantID = nil
            originalPackagingVariantID = nil
            return
        }
        selectedPackagingVariantID = link.variantID
        originalPackagingVariantID = link.variantID
        guard let family = PackagingVariantStore.canonicalFamily(
            id: link.familyID,
            families: packagingFamilies
        ), let sharedValues = family.sharedValues else { return }

        // The family is authoritative for drink-level values. Loading them into ordinary form
        // state keeps the editor familiar while packaging/context fields stay specific to this Can.
        name = sharedValues.name
        aliasesText = (sharedValues.aliases ?? []).joined(separator: "\n")
        rating = sharedValues.rating
        tasteRating = sharedValues.tasteRating ?? 0
        let tagsByID = availableTagsBySyncID()
        if sharedValues.flavourTagSyncIDs.allSatisfy({ tagsByID[$0] != nil }) {
            flavourTags = sharedValues.flavourTagSyncIDs.compactMap { tagsByID[$0] }
        }
    }

    private func presentPackagingVariantCreation() {
        let familyID: DrinkFamilyID
        if let packagingFamilyID {
            // A saved link whose family has not hydrated must remain unresolved. Creating a new
            // local definition with the same ID could conceal a partial CloudKit graph.
            if can.map({ PackagingVariantStore.activeLink(for: $0, links: packagingLinks) }) != nil,
               packagingFamily == nil {
                saveError = "The packaging family is still downloading. Try again after iCloud finishes."
                return
            }
            familyID = packagingFamilyID
        } else {
            familyID = .user(UUID())
        }

        let existingCount = PackagingVariantStore.variants(
            brandID: trackingContext.brandID,
            familyID: familyID,
            variants: packagingVariants
        ).count
        packagingVariantCreationContext = PackagingVariantCreationContext(
            familyID: familyID,
            brandID: trackingContext.brandID,
            catalogueDrinkID: trackingContext.catalogueDrinkID,
            suggestedFamilyName: name.trimmingCharacters(in: .whitespacesAndNewlines),
            suggestedVariantLabel: existingCount == 0 ? "Original design" : "",
            requiresFamilyName: packagingFamily == nil,
            logicalOrder: existingCount
        )
    }

    private func applyPackagingSelection(to savedCan: Can) throws {
        guard hasPackagingSelectionChange else { return }
        guard let selectedPackagingVariantID else {
            PackagingVariantStore.unassign(can: savedCan, links: packagingLinks)
            return
        }

        let family: DrinkFamily
        let variant: PackagingVariant
        if let draft = stagedPackagingVariant,
           draft.id == selectedPackagingVariantID {
            guard draft.brandID == savedCan.resolvedBrandID else {
                throw PackagingVariantStore.StoreError.crossBrandOwnership
            }
            let matchingFamilies = packagingFamilies.filter {
                !$0.isTombstoned && $0.familyIDRaw == draft.familyID.rawValue
            }
            guard matchingFamilies.count <= 1 else {
                throw PackagingVariantStore.StoreError.duplicateStableIdentity
            }
            if let existingFamily = matchingFamilies.first {
                family = existingFamily
            } else {
                family = try PackagingVariantStore.createFamily(
                    id: draft.familyID,
                    brandID: draft.brandID,
                    catalogueDrinkID: draft.catalogueDrinkID,
                    displayName: draft.familyDisplayName,
                    sharedValues: DrinkFamilySharedValues(
                        can: savedCan,
                        nameOverride: draft.familyDisplayName
                    ),
                    context: modelContext
                )
            }
            variant = try PackagingVariantStore.createVariant(
                id: draft.id,
                family: family,
                values: draft.values,
                logicalOrder: draft.logicalOrder,
                context: modelContext
            )
        } else {
            let matchingVariants = packagingVariants.filter {
                !$0.isTombstoned && $0.syncID == selectedPackagingVariantID
            }
            guard matchingVariants.count == 1, let selectedVariant = matchingVariants.first else {
                throw matchingVariants.isEmpty
                    ? PackagingVariantStore.StoreError.missingVariant
                    : PackagingVariantStore.StoreError.duplicateStableIdentity
            }
            let matchingFamilies = packagingFamilies.filter {
                !$0.isTombstoned && $0.familyIDRaw == selectedVariant.familyIDRaw
            }
            guard matchingFamilies.count == 1, let selectedFamily = matchingFamilies.first else {
                throw matchingFamilies.isEmpty
                    ? PackagingVariantStore.StoreError.missingFamily
                    : PackagingVariantStore.StoreError.duplicateStableIdentity
            }
            family = selectedFamily
            variant = selectedVariant
        }

        try PackagingVariantStore.assign(
            can: savedCan,
            to: variant,
            family: family,
            links: packagingLinks,
            context: modelContext
        )
    }

    private var textureBinding: Binding<Bool> {
        Binding(
            get: { hasTexture },
            set: { value in
                hasTexture = value
                hasManuallyChangedTexture = true
            }
        )
    }

    private func applyEditionTextureDefaultIfNeeded() {
        guard !isEditing, !hasManuallyChangedTexture else { return }
        let fallback = brandDisplaySettings.defaultCanHasTexture
        guard let edition = Can.nutritionEdition(from: editionTags) else {
            hasTexture = fallback
            return
        }
        hasTexture = Can.defaultValues(for: trackingContext.brandID).canTextureDefault(
            forEditionSyncID: edition.syncID,
            fallback: fallback
        )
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
        voiceNoteController.cancelAll()
        discardStagedTags()
        dismissAfterTextInputSettles()
    }

    private func startPhotoLoad(for items: [PhotosPickerItem]) {
        photoLoadTask?.cancel()
        guard !items.isEmpty else {
            photoLoadTask = nil
            activePhotoLoadID = nil
            return
        }

        let loadID = UUID()
        activePhotoLoadID = loadID
        photoLoadTask = Task {
            await loadSelectedImages(items, loadID: loadID)
        }
    }

    private func replacementSelection(for photoID: UUID) -> Binding<PhotosPickerItem?> {
        Binding(
            get: { nil },
            set: { item in
                guard let item else { return }
                startPhotoReplacement(item, photoID: photoID)
            }
        )
    }

    private func startPhotoReplacement(_ item: PhotosPickerItem, photoID: UUID) {
        photoLoadTask?.cancel()
        let loadID = UUID()
        activePhotoLoadID = loadID
        photoLoadTask = Task {
            do {
                guard let data = try await item.loadTransferable(type: Data.self) else {
                    throw SippedPhotoAssetError.unreadableImage
                }
                let preparedData = try await SippedPhotoAssetPolicy.prepareForStorage(data)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard activePhotoLoadID == loadID,
                          let index = photoGallery.firstIndex(where: { $0.id == photoID }) else {
                        return
                    }
                    // Replacement retains attachment identity and primary/order state while a new
                    // content revision lets CloudKit and caches attribute the byte mutation.
                    photoGallery[index].data = preparedData
                    photoGallery[index].revision = UUID()
                    normaliseStagedPhotoGallery()
                    photoLoadTask = nil
                    activePhotoLoadID = nil
                }
            } catch is CancellationError {
                // A newer picker operation owns the form and will publish its own result.
            } catch {
                await MainActor.run {
                    guard activePhotoLoadID == loadID else { return }
                    saveError = error.localizedDescription
                    photoLoadTask = nil
                    activePhotoLoadID = nil
                }
            }
        }
    }

    private func loadSelectedImages(_ items: [PhotosPickerItem], loadID: UUID) async {
        do {
            var preparedPhotos: [CanPhotoDraft] = []
            for item in items {
                guard let data = try await item.loadTransferable(type: Data.self) else {
                    throw SippedPhotoAssetError.unreadableImage
                }
                let preparedData = try await SippedPhotoAssetPolicy.prepareForStorage(data)
                preparedPhotos.append(CanPhotoDraft(data: preparedData))
            }
            guard !Task.isCancelled else { return }
            await MainActor.run {
                // Only the newest picker request may update the form; an older, slower photo
                // must not reappear after the user replaces or removes it.
                guard activePhotoLoadID == loadID else { return }
                photoGallery.append(contentsOf: preparedPhotos)
                normaliseStagedPhotoGallery()
                selectedItems = []
                photoLoadTask = nil
                activePhotoLoadID = nil
            }
        } catch is CancellationError {
            // Replacing, removing or dismissing the picker cancels obsolete work silently.
        } catch {
            await MainActor.run {
                guard activePhotoLoadID == loadID else { return }
                // A failed decode, normalisation or size check never clears the photo already
                // staged in the editor. The user can dismiss this explanation and choose again.
                saveError = error.localizedDescription
                selectedItems = []
                photoLoadTask = nil
                activePhotoLoadID = nil
            }
        }
    }

    private func loadPersistedPhotoGalleryIfNeeded() {
        guard !didLoadPersistedPhotoGallery else { return }
        didLoadPersistedPhotoGallery = true
        guard let can else { return }
        do {
            let persisted = try CanPhotoGalleryStore.photos(for: can.syncID, in: modelContext)
            guard !persisted.isEmpty else { return }
            photoGallery = persisted
            originalPhotoGallery = persisted
            normaliseStagedPhotoGallery()
        } catch {
            saveError = error.localizedDescription
        }
    }

    private func normaliseStagedPhotoGallery() {
        photoGallery = CanPhotoGalleryPolicy.normalised(photoGallery)
        let primary = CanPhotoGalleryPolicy.primary(in: photoGallery)
        photoData = primary?.data
        photoPreviewRevision = primary?.revision ?? UUID()
    }

    private func makePrimaryPhoto(id: UUID) {
        for index in photoGallery.indices {
            photoGallery[index].isPrimary = photoGallery[index].id == id
        }
        normaliseStagedPhotoGallery()
    }

    private func movePhoto(id: UUID, offset: Int) {
        guard let source = photoGallery.firstIndex(where: { $0.id == id }) else { return }
        let destination = source + offset
        guard photoGallery.indices.contains(destination) else { return }
        photoGallery.swapAt(source, destination)
        normaliseStagedPhotoGallery()
    }

    private func save() {
        guard !didCompleteSave, !voiceNoteController.isBusy else { return }
        endTextInputSession()
        loadPackagingSelectionIfNeeded()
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
        if editSession == nil, (barcodeAttachment != nil || !barcodeSources.isEmpty),
           NewDrinkBrandPolicy.request(for: .brand(trackingContext.brandID),
               preferences: brandPreferencesController.document) == nil {
            saveError = "This destination brand is no longer enabled. Choose an enabled brand before saving."
            return
        }
        let draftValues = makeEditValues(trimmedName: trimmedName)
        if editSession != nil {
            saveExistingDraft(draftValues, keepsConflictingLocalFields: false)
        } else {
            createCan(from: draftValues, recordsEdit: false)
        }
    }

    private func saveExistingDraft(
        _ draftValues: SippedCanEditValues,
        keepsConflictingLocalFields: Bool
    ) {
        guard let editSession else { return }

        do {
            #if DEBUG
            try injectRemoteChangeIfRequested(syncID: editSession.syncID)
            #endif
            if let barcodeAssociationTarget {
                try barcodeAssociationTarget.validateForSave(
                    current: SavedBarcodeLiveRecords.fetch(in: modelContext),
                    preferences: brandPreferencesController.document
                )
            }
            guard let current = try persistedCan(syncID: editSession.syncID) else {
                // Delete wins. The detached draft remains available only through the explicit
                // recreate action, which creates a new syncID and backupID.
                conflictReview = CanEditConflictReview(
                    draft: draftValues,
                    kind: .remotelyDeleted
                )
                return
            }
            let currentVoiceNote = try CanVoiceNoteStore.value(
                for: current.syncID,
                in: modelContext
            )
            let evaluation = editSession.evaluate(
                currentRevision: current.revision,
                currentValues: SippedCanEditValues(can: current, voiceNote: currentVoiceNote),
                draftValues: draftValues
            )
            guard case .ready(let merge) = evaluation else {
                conflictReview = CanEditConflictReview(
                    draft: draftValues,
                    kind: .remotelyDeleted
                )
                return
            }
            if !merge.conflictingFields.isEmpty, !keepsConflictingLocalFields {
                conflictReview = CanEditConflictReview(
                    draft: draftValues,
                    kind: .overlappingChanges(
                        remote: merge.remoteValues,
                        fields: merge.conflictingFields
                    )
                )
                return
            }

            let patch = SippedCanEditPatch(
                baseValues: editSession.baseValues,
                draftValues: draftValues,
                resolvedValues: merge.valuesKeepingMine,
                currentValues: merge.remoteValues
            )
            let packagingSelectionChanged = hasPackagingSelectionChange
            let photoGalleryChanged = CanPhotoGalleryPolicy.normalised(photoGallery)
                != CanPhotoGalleryPolicy.normalised(originalPhotoGallery)
            let currentPhotoGallery = try CanPhotoGalleryStore.photos(
                for: current.syncID,
                in: modelContext
            )
            let galleryMerge = CanPhotoGalleryMerge.evaluate(
                base: originalPhotoGallery,
                draft: photoGallery,
                current: currentPhotoGallery
            )
            if photoGalleryChanged, !galleryMerge.conflictingChanges.isEmpty {
                saveError = "This photo gallery changed on another device. "
                    + galleryMerge.conflictingChanges.joined(separator: ". ")
                    + ". Reopen the editor to review the latest gallery."
                return
            }
            guard !patch.isEmpty || packagingSelectionChanged || photoGalleryChanged else {
                // An equal concurrent value or a form saved without edits needs no new revision.
                // Avoiding even equal assignments keeps SwiftData's persistent history precise.
                completeSuccessfulSave(for: current, recordsEdit: true)
                return
            }

            insertStagedTagsIfNeeded()
            let previousPhotoRevision = current.photoRevision
            if !patch.isEmpty {
                patch.apply(to: current, tagsBySyncID: availableTagsBySyncID())
            }
            if patch.requiresStatusNormalisation {
                // Only status-related edits may produce the model's derived date/buy-again
                // defaults. A notes-only patch must never rewrite unrelated fields.
                current.normalizeForStatus()
            }
            // One mutation revision covers the complete atomic patch, including a photo
            // replacement. Unchanged form fields never enter the SwiftData transaction.
            if !patch.isEmpty {
                current.recordMutation()
            }
            if patch.fields.contains(where: \.isDrinkFamilyShared),
               selectedPackagingVariantID != nil {
                // Update the family before applying a staged variant change so an edit does not
                // get overwritten by the family's previous canonical values during assignment.
                try PackagingVariantStore.updateSharedProfile(
                    from: current,
                    context: modelContext
                )
            }
            try applyPackagingSelection(to: current)
            if photoGalleryChanged {
                // Attachment inserts, deletes, order and primary changes commit with the Can edit.
                try CanPhotoGalleryStore.replaceGallery(
                    for: current,
                    with: galleryMerge.photos,
                    in: modelContext
                )
            }
            if patch.fields.contains(.voiceNote), let resolvedVoiceNote = patch.values.voiceNote {
                try CanVoiceNoteStore.replace(
                    for: current.syncID,
                    with: resolvedVoiceNote,
                    in: modelContext
                )
            }
            try injectSaveFailureIfRequested()
            try modelContext.saveWithRollback()
            if previousPhotoRevision != current.photoRevision {
                ThumbnailCache.invalidate(for: current.persistentModelID)
            }
            completeSuccessfulSave(for: current, recordsEdit: true)
        } catch {
            modelContext.rollback()
            stagedTagsHaveBeenInserted = false
            saveError = error.localizedDescription
        }
    }

    private func recreateDeletedDraft(_ draftValues: SippedCanEditValues) {
        guard let editSession else { return }
        do {
            // A record can reappear if another import finishes while the review sheet is open. In
            // that case, re-run the normal stale-edit decision instead of creating a duplicate.
            if try persistedCan(syncID: editSession.syncID) != nil {
                saveExistingDraft(draftValues, keepsConflictingLocalFields: false)
                return
            }
            createCan(from: draftValues, recordsEdit: false)
        } catch {
            saveError = error.localizedDescription
        }
    }

    private func createCan(from values: SippedCanEditValues, recordsEdit: Bool) {
        insertStagedTagsIfNeeded()
        let tagsBySyncID = availableTagsBySyncID()
        let newCan = Can(
            name: values.name,
            brandIDRaw: trackingContext.brandID.rawValue,
            catalogueDrinkIDRaw: trackingContext.catalogueDrinkID,
            aliases: values.aliases,
            manuallyStoredBarcodes: values.manuallyStoredBarcodes,
            status: CanStatus(rawValue: values.statusRaw) ?? .drank,
            notes: values.notes,
            // Recreated records keep both per-can optional-feature choices while receiving fresh
            // stable and backup identities.
            hasStory: values.hasStory,
            hasTexture: values.hasTexture,
            rating: values.rating,
            tasteRating: values.tasteRating,
            canDesignRating: values.canDesignRating,
            chaosRating: values.chaosRating,
            emotionalAttachmentRating: values.emotionalAttachmentRating,
            photoData: values.photo.data,
            photoRevision: values.photo.revision,
            dateAdded: values.dateAdded,
            dateBought: values.dateBought,
            dateDrank: values.dateDrank,
            customPrice: values.customPrice,
            customCaffeineMilligrams: values.customCaffeineMilligrams,
            customTaurineMilligrams: values.customTaurineMilligrams,
            customSugarGrams: values.customSugarGrams,
            customSizeMilliliters: values.customSizeMilliliters,
            occasionTags: values.occasionTags,
            moodTags: values.moodTags,
            size: values.sizeRaw.flatMap(CanSize.init(rawValue:)) ?? .ml500,
            buyAgain: values.buyAgainRaw.flatMap(BuyAgain.init(rawValue:)),
            flavourTags: resolvedTags(values.flavourTagSyncIDs, from: tagsBySyncID),
            editionTags: resolvedTags(values.editionTagSyncIDs, from: tagsBySyncID),
            specialTags: resolvedTags(values.specialTagSyncIDs, from: tagsBySyncID)
        )
        // Save as New after a remote deletion also preserves an untouched historical raw value.
        newCan.temperatureRaw = values.temperatureRaw
        newCan.normalizeForStatus()
        newCan.recordMutation()
        modelContext.insert(newCan)
        do {
            try applyPackagingSelection(to: newCan)
            try CanPhotoGalleryStore.replaceGallery(
                for: newCan,
                with: photoGallery,
                in: modelContext
            )
            if let voiceNote = values.voiceNote {
                try CanVoiceNoteStore.replace(
                    for: newCan.syncID,
                    with: voiceNote,
                    in: modelContext
                )
            }
            try injectSaveFailureIfRequested()
            try modelContext.saveWithRollback()
        } catch {
            modelContext.rollback()
            stagedTagsHaveBeenInserted = false
            saveError = error.localizedDescription
            return
        }
        // Only a genuinely new, successfully committed Drank form can trigger automatic logging.
        // Edits, recreated deleted drafts, imports and status changes never enter this path.
        guard editSession == nil, showsAutomaticHealth, includeAutomaticHealth,
              let milligrams = healthSuggestion.milligrams, let consumedAt = newCan.dateDrank,
              consumedAt <= .now else {
            completeSuccessfulSave(for: newCan, recordsEdit: recordsEdit)
            return
        }
        let request = CaffeineHealthExportRequest(id: newCan.syncID, drinkName: newCan.name,
            status: newCan.status, milligrams: milligrams, consumedAt: consumedAt,
            timeZoneIdentifier: TimeZone.current.identifier, source: healthSuggestion.source)
        didCompleteSave = true
        healthSavedCan = newCan
        Task {
            let result = await healthController.logNewCanIfEnabled(request)
            if let result, result.needsAttention {
                healthSaveMessage = "\(result.message) Review this can’s Health entry or Settings → Apple Health. The can is already saved."
            } else {
                finishHealthSave()
            }
        }
    }

    private func finishHealthSave() {
        // Clear the saved hand-off before dismissing so alert callbacks cannot finish it twice.
        guard let savedCan = healthSavedCan else { return }
        healthSavedCan = nil
        healthSaveMessage = nil
        completeSuccessfulSave(for: savedCan, recordsEdit: false)
    }

    private func injectSaveFailureIfRequested() throws {
        // New and existing saves use the same deterministic failure inside their rollback
        // boundary. It is unavailable outside an explicitly isolated Debug UI-test session.
        #if DEBUG
        let environment = ProcessInfo.processInfo.environment
        if !injectedSaveFailure, environment["SIPPED_UI_TESTING"] == "1",
           environment["SIPPED_TEST_SESSION_ID"] != nil,
           environment["SIPPED_TEST_CAN_SAVE_FAILURE"] == "once" {
            injectedSaveFailure = true
            throw CocoaError(.fileWriteOutOfSpace)
        }
        #endif
    }

    #if DEBUG
    private func injectRemoteChangeIfRequested(syncID: UUID) throws {
        let environment = ProcessInfo.processInfo.environment
        guard !injectedRemoteChange, environment["SIPPED_UI_TESTING"] == "1",
              environment["SIPPED_TEST_SESSION_ID"] != nil,
              environment["SIPPED_TEST_BRAND_FIXTURE"] == "barcode-lookup",
              let change = environment["SIPPED_TEST_CAN_REMOTE_CHANGE"],
              ["deleted", "overlap"].contains(change),
              let target = try persistedCan(syncID: syncID) else { return }
        // Commit a synthetic imported change after capturing the detached draft and before
        // revalidation. This exercises real conflict sheets without touching a personal store
        // or claiming actual CloudKit transport. The one-shot flag also covers review retries.
        injectedRemoteChange = true
        if change == "deleted" {
            modelContext.delete(target)
        } else {
            target.manuallyStoredBarcodes = ["remote-code"]
            target.notes = "Remote note survives Keep Mine"
            target.recordMutation()
        }
        try modelContext.saveWithRollback()
    }
    #endif

    private func completeSuccessfulSave(for savedCan: Can, recordsEdit: Bool) {
        didCompleteSave = true
        SippedHaptics.notification(.success)
        let toast = SaveToastPayload.make(
            for: savedCan.status,
            isEditing: recordsEdit,
            wishlistFeaturesEnabled: wishlistFeaturesEnabled
        )
        let activity = TrackingActivityEvent(
            brandID: savedCan.resolvedBrandID,
            backupID: savedCan.backupID,
            kind: recordsEdit ? .edited : .created,
            drinkNameSnapshot: savedCan.name,
            statusRaw: savedCan.status.rawValue
        )
        // Activity is appended only after SwiftData has committed successfully. A failed save
        // rolls back the model and produces no misleading audit event.
        Task { try? await TrackingActivityStore.shared.record(activity) }
        onSaveCompletion?(savedCan)
        stagedTags.removeAll()
        stagedTagsHaveBeenInserted = false
        stagedPackagingVariant = nil
        originalPackagingVariantID = selectedPackagingVariantID
        originalPhotoGallery = CanPhotoGalleryPolicy.normalised(photoGallery)
        originalVoiceNote = voiceNote
        dismissAfterTextInputSettles {
            onSave?(toast)
        }
    }

    private func loadVoiceNoteIfNeeded() {
        guard !didLoadVoiceNote else { return }
        didLoadVoiceNote = true
        guard let can else { return }
        do {
            let persisted = try CanVoiceNoteStore.value(for: can.syncID, in: modelContext)
            voiceNote = persisted
            originalVoiceNote = persisted
            // Preserve the original Can field snapshot captured by init while adding the V9
            // attachment value before any person-driven form edit can occur.
            if let session = editSession {
                var base = session.baseValues
                base.voiceNote = persisted
                editSession = SippedCanEditSession(
                    syncID: session.syncID,
                    baseRevision: session.baseRevision,
                    baseValues: base
                )
            }
        } catch {
            saveError = error.localizedDescription
        }
    }

    private func makeEditValues(trimmedName: String) -> SippedCanEditValues {
        let base = editSession?.baseValues
        return SippedCanEditValues(
            name: trimmedName,
            // Untouched nil arrays remain nil. An explicit clear remains an intentional empty list.
            aliases:
                editSession == nil
                ? (parsedAliases.isEmpty ? nil : parsedAliases)
                : (aliasesText == originalAliasesText ? base?.aliases : parsedAliases),
            manuallyStoredBarcodes:
                editSession == nil
                ? (parsedManualBarcodes.isEmpty ? nil : parsedManualBarcodes)
                : (
                    manualBarcodesText == originalManualBarcodesText
                    ? base?.manuallyStoredBarcodes
                    : parsedManualBarcodes
                ),
            statusRaw: status.rawValue,
            notes: notes,
            // A hidden brand-level feature preserves an existing per-can choice. New records in a
            // story-disabled brand remain opted out without erasing any separately stored text.
            hasStory:
                isEditing
                ? (
                    brandDisplaySettings.showsStories
                    ? hasStory
                    : (base?.hasStory ?? hasStory)
                )
                : (brandDisplaySettings.showsStories && hasStory),
            // Hidden brand-level UI never erases an existing choice. New records in a disabled
            // brand normalise to No, while enabled brands persist the visible per-can toggle.
            hasTexture:
                isEditing
                ? (
                    brandDisplaySettings.showsCanTexture
                    ? hasTexture
                    : (base?.hasTexture ?? hasTexture)
                )
                : (brandDisplaySettings.showsCanTexture && hasTexture),
            rating: showsConsumedFields ? rating : base?.rating ?? 0,
            tasteRating:
                showsConsumedFields ? storedRating(tasteRating) : base?.tasteRating,
            canDesignRating:
                showsConsumedFields ? storedRating(canDesignRating) : base?.canDesignRating,
            chaosRating:
                showsConsumedFields ? storedRating(chaosRating) : base?.chaosRating,
            emotionalAttachmentRating:
                showsConsumedFields
                ? storedRating(emotionalAttachmentRating)
                : base?.emotionalAttachmentRating,
            photo: SippedCanEditPhoto(revision: photoPreviewRevision, data: photoData),
            voiceNote: showsConsumedFields ? voiceNote : base?.voiceNote,
            dateAdded: dateAdded,
            dateBought: showsBoughtFields ? dateBought : base?.dateBought,
            dateDrank:
                showsConsumedFields ? (hasDateDrank ? dateDrank : nil) : base?.dateDrank,
            customPrice: customPrice.value,
            customCaffeineMilligrams: parsedCaffeineMilligrams,
            customTaurineMilligrams: parsedTaurineMilligrams,
            customSugarGrams: parsedSugarGrams,
            customSizeMilliliters: parsedSizeMilliliters,
            occasionTags:
                showsConsumedFields ? Array(occasionTags).sorted() : base?.occasionTags,
            moodTags: showsConsumedFields ? Array(moodTags).sorted() : base?.moodTags,
            temperatureRaw: showsConsumedFields ? temperatureRaw : base?.temperatureRaw,
            sizeRaw: size.rawValue,
            buyAgainRaw: showsConsumedFields ? buyAgain.rawValue : base?.buyAgainRaw,
            flavourTagSyncIDs: flavourTags.map(\.syncID),
            editionTagSyncIDs: editionTags.map(\.syncID),
            specialTagSyncIDs: specialTags.map(\.syncID)
        )
    }

    private func persistedCan(syncID: UUID) throws -> Can? {
        let descriptor = FetchDescriptor<Can>(
            predicate: #Predicate<Can> { candidate in
                candidate.syncID == syncID
            }
        )
        let matches = try modelContext.fetch(descriptor)
        guard matches.count <= 1 else {
            throw SippedCanEditPersistenceError.ambiguousStableIdentity
        }
        return matches.first
    }

    private func availableTagsBySyncID() -> [UUID: Tag] {
        let persisted = (try? modelContext.fetch(FetchDescriptor<Tag>())) ?? []
        var tagsBySyncID = Dictionary(
            persisted.map { ($0.syncID, $0) },
            uniquingKeysWith: { current, _ in current }
        )
        // Reconciliation may replace a selected duplicate tag while the form is open. Alias its
        // retired identity to the canonical persisted winner so Keep Mine preserves the semantic
        // selection without reattaching and resurrecting the deleted physical tag row.
        for selected in flavourTags + editionTags + specialTags
        where tagsBySyncID[selected.syncID] == nil {
            if let canonical = persisted.first(where: {
                $0.reconciliationKey == selected.reconciliationKey
            }) {
                tagsBySyncID[selected.syncID] = canonical
            }
        }
        return tagsBySyncID
    }

    private func resolvedTags(_ ids: [UUID], from tagsBySyncID: [UUID: Tag]) -> [Tag] {
        ids.compactMap { tagsBySyncID[$0] }
    }

    private func discardRemoteConflictDraft() {
        discardStagedTags()
        dismissAfterTextInputSettles()
    }

    private var parsedCaffeineMilligrams: Int? {
        NutritionMetric.caffeine.parsedInput(customCaffeineText)
    }

    private var parsedTaurineMilligrams: Int? {
        NutritionMetric.taurine.parsedInput(customTaurineText)
    }

    private var parsedSugarGrams: Int? {
        NutritionMetric.sugar.parsedInput(customSugarText)
    }

    private var parsedSizeMilliliters: Int? {
        parsedInteger(from: customSizeText)
    }

    private var parsedAliases: [String] {
        uniqueListValues(listLines(aliasesText), key: BrandSearchNormaliser.text)
    }

    private var parsedManualBarcodes: [String] {
        // Save is already gated by the same policy's validation message. Preserve original strings
        // and only remove presentation whitespace from newly accepted values.
        (try? ManualBarcodeEntryPolicy.values(
            text: manualBarcodesText,
            original: originalManualBarcodes
        )) ?? []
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

        if let onDeletePreparation {
            // The parent mounts a model-free replacement before invoking this operation. Keeping
            // the actual delete synchronous makes its success or failure unambiguous to that parent.
            isPreparingExternalDeletion = true
            onDeletePreparation {
                performCanDeletion()
            }
            return
        }

        if let errorMessage = performCanDeletion() {
            saveError = errorMessage
        }
    }

    private func performCanDeletion() -> String? {
        let deletionEvents: [TrackingActivityEvent]
        do {
            // The opening session retains identity even after remote deletion. The shared store
            // fetches current values and returns activity only for records it actually deletes.
            deletionEvents = try CanDeletionStore.delete(
                .records(editSession.map { [$0.syncID] } ?? []), in: modelContext
            )
        } catch {
            return error.localizedDescription
        }
        for event in deletionEvents {
            Task { try? await TrackingActivityStore.shared.record(event) }
        }
        dismissAfterTextInputSettles {
            onDelete?()
        }
        return nil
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

// Each score row selects its own field from the same detached package reference, which keeps the
// presentation compact without coupling the reusable star control to packaging data.
private enum PackagingVariantSillyScoreMetric: String {
    case canDesign = "can-design"
    case chaos
    case emotionalAttachment = "emotional-attachment"

    func score(in reference: PackagingVariantSillyScoreReference) -> Double? {
        switch self {
        case .canDesign: reference.canDesignRating
        case .chaos: reference.chaosRating
        case .emotionalAttachment: reference.emotionalAttachmentRating
        }
    }
}

private struct CanEditConflictReviewView: View {
    let review: CanEditConflictReview
    let onKeepMine: () -> Void
    let onUseRemote: () -> Void
    let onRecreate: () -> Void
    let onCancel: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch review.kind {
                    case .overlappingChanges(let remote, let fields):
                        Text("This can changed on another device while you were editing it. Sipped will keep non-overlapping changes automatically. Choose which version should win for the fields below.")
                            .foregroundStyle(.secondary)

                        ForEach(fields, id: \.self) { field in
                            VStack(alignment: .leading, spacing: 10) {
                                Text(field.displayName)
                                    .font(.headline)

                                conflictValue(
                                    title: "Mine",
                                    value: review.draft.displayValue(for: field)
                                )
                                conflictValue(
                                    title: "Remote",
                                    value: remote.displayValue(for: field)
                                )
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                            .background(
                                SippedThemeColor.card,
                                in: RoundedRectangle(cornerRadius: 14)
                            )
                        }

                        Button("Keep Mine", action: onKeepMine)
                            .buttonStyle(.borderedProminent)
                            // Filled conflict actions use the theme's readable accent foreground.
                            .foregroundStyle(SippedThemeColor.onAccent)
                            .frame(maxWidth: .infinity)

                        Button("Use Remote", action: onUseRemote)
                            .buttonStyle(.bordered)
                            .frame(maxWidth: .infinity)

                    case .remotelyDeleted:
                        Text("This can was deleted on another device while the editor was open. Deletion wins, so Sipped will not restore the deleted sync record automatically.")
                            .foregroundStyle(.secondary)

                        Text("You can recreate the draft as a completely new can with a new sync identity, or discard it.")
                            .font(.callout)

                        Button("Recreate as New Can", action: onRecreate)
                            .buttonStyle(.borderedProminent)
                            .foregroundStyle(SippedThemeColor.onAccent)
                            .frame(maxWidth: .infinity)

                        Button("Discard Draft", role: .destructive, action: onUseRemote)
                            .buttonStyle(.bordered)
                            .frame(maxWidth: .infinity)
                    }
                }
                .sippedPrimaryContentLayout(topPadding: 20, bottomPadding: 20)
            }
            .sippedScreenBackground()
            .navigationTitle("Review Changes")
            .sippedInlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Back", action: onCancel)
                }
            }
        }
        .sippedThemeTint()
        .sippedThemeResponsive()
        .sippedFormSheetSize()
    }

    private func conflictValue(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(value)
                .textSelection(.enabled)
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
                // Existing and newly hydrated assets decode off-main. A lightweight placeholder
                // keeps the editor responsive and makes delayed photo availability explicit.
                ProgressView("Loading photo…")
                    .controlSize(.small)
                    .foregroundStyle(SippedThemeColor.secondaryText)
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
