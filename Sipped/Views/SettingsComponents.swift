import SwiftUI
import SwiftData
import UniformTypeIdentifiers

// Reusable settings and import views are separate so SettingsView focuses on app state and actions.
struct SettingsMetricTile: View {
    let label: String
    let value: Int
    let systemImage: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.title3.weight(.bold))
                .foregroundStyle(SippedThemeColor.accent)
                .frame(width: 34, height: 34)
                .background(SippedThemeColor.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 2) {
                Text("\(value)")
                    .font(.title2.weight(.bold))
                Text(label)
                    .font(.caption)
                    .foregroundStyle(SippedThemeColor.secondaryText)
            }

            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 10))
        .sippedThemeResponsive()
    }
}

struct SettingsActionLabel: View {
    let title: String
    let subtitle: String
    let systemImage: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.headline.weight(.semibold))
                .foregroundStyle(SippedThemeColor.onAccent)
                .frame(width: 40, height: 40)
                .background(SippedThemeColor.accent, in: RoundedRectangle(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(SippedThemeColor.primaryText)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(SippedThemeColor.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.weight(.bold))
                .foregroundStyle(SippedThemeColor.secondaryText)
        }
        .padding(14)
        .frame(minHeight: 68)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(SippedThemeColor.strongSurfaceStroke, lineWidth: 1)
        )
        .sippedThemeResponsive()
    }
}

enum MissingDataCategory: String, CaseIterable, Identifiable, Hashable {
    case image
    case flavourTags
    case rating
    case originMarket
    case contextTags
    case notes
    case story

    var id: String { rawValue }

    var title: String {
        switch self {
        case .image: "Image"
        case .flavourTags: "Flavour tags"
        case .rating: "Rating"
        // The model does not store an origin or market field; an edition tag is the available
        // collection metadata this maintenance row can actually help the user complete.
        case .originMarket: "Edition tag"
        case .contextTags: "Context tags"
        case .notes: "Notes"
        case .story: "Can Story"
        }
    }

    var systemImage: String {
        switch self {
        case .image: "photo"
        case .flavourTags: "tag"
        case .rating: "star.fill"
        case .originMarket: "globe.europe.africa.fill"
        case .contextTags: "message.fill"
        case .notes: "note.text"
        case .story: "book.closed.fill"
        }
    }

    var emptyMessage: String {
        switch self {
        case .image: "Every drink has a picture ready for the shelf."
        case .flavourTags: "Every drink has flavour tags to help browsing."
        case .rating: "Every consumed drink has a rating."
        case .originMarket: "Every drink has an edition tag."
        case .contextTags: "Every drink has context tags tucked away."
        case .notes: "Every drink has a note tucked away."
        case .story: "Every drink has its can story recorded."
        }
    }

    var listSubtitle: String {
        switch self {
        case .image: "Drinks without shelf photos."
        case .flavourTags: "Drinks that could use flavour tags."
        case .rating: "Consumed drinks waiting for a rating."
        case .originMarket: "Drinks without an edition tag."
        case .contextTags: "Drinks without context tags."
        case .notes: "Drinks without collection notes."
        case .story: "Drinks without their printed can story."
        }
    }

    func matchingCans(in cans: [Can]) -> [Can] {
        // The maintenance list is intentionally sorted by name so cleanup feels predictable.
        cans
            .filter(matches)
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func matches(_ can: Can) -> Bool {
        // Missing-data cleanup only applies to drinks that have actually been tried.
        guard can.status == .drank else { return false }

        switch self {
        case .image:
            return can.photoData == nil
        case .flavourTags:
            return can.flavourTags.isEmpty
        case .rating:
            return can.status == .drank && can.rating <= 0
        case .originMarket:
            return can.editionTags.isEmpty
        case .contextTags:
            // Quick Context persists its current selections as occasion and mood arrays.
            // A drink has context as soon as either group contains a value, matching Stats.
            return can.displayOccasionTags.isEmpty && can.displayMoodTags.isEmpty
        case .notes:
            return can.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .story:
            // Empty and whitespace-only values are both incomplete, including the model's default story value.
            return can.story.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }
}

struct MissingDataSettingsSection: View {
    // Keep the query beside the count UI so SwiftData invalidates this section whenever
    // any persisted drink detail changes, rather than relying on a parent array snapshot.
    @Query private var cans: [Can]
    let brandID: BrandID
    let onSelect: (MissingDataCategory) -> Void

    private var brandCans: [Can] {
        cans.filter { $0.resolvedBrandID == brandID }
    }

    private var rows: [(category: MissingDataCategory, count: Int)] {
        // Counts are derived live from the collection so the card updates after edits without extra state.
        MissingDataCategory.allCases.map { category in
            (category, category.matchingCans(in: brandCans).count)
        }
    }

    private var totalMissing: Int {
        rows.reduce(0) { $0 + $1.count }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                Text("Find drinks that could use a little more collection detail.")
                    .font(.subheadline)
                    .foregroundStyle(SippedThemeColor.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 0)

                Text(totalMissing == 0 ? "All tidy" : "\(totalMissing) to review")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(totalMissing == 0 ? SippedThemeColor.success : SippedThemeColor.secondaryText)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(SippedThemeColor.elevatedCard, in: Capsule())
                    .overlay(Capsule().stroke(SippedThemeColor.strongSurfaceStroke, lineWidth: 1))
            }

            VStack(spacing: 8) {
                ForEach(rows, id: \.category) { row in
                    Button {
                        onSelect(row.category)
                    } label: {
                        MissingDataCategoryRow(category: row.category, count: row.count)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sippedThemeResponsive()
    }
}

private struct MissingDataCategoryRow: View {
    let category: MissingDataCategory
    let count: Int

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: category.systemImage)
                .font(.headline.weight(.semibold))
                .foregroundStyle(count == 0 ? SippedThemeColor.success : SippedThemeColor.accent)
                .frame(width: 36, height: 36)
                .background((count == 0 ? SippedThemeColor.success : SippedThemeColor.accent).opacity(0.14), in: RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 2) {
                Text(category.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(SippedThemeColor.primaryText)
                Text(count == 0 ? category.emptyMessage : "\(count) drink\(count == 1 ? "" : "s") to fill in")
                    .font(.caption)
                    .foregroundStyle(SippedThemeColor.secondaryText)
                    .lineLimit(2)
            }

            Spacer(minLength: 0)

            Text("\(count)")
                .font(.callout.weight(.bold))
                .foregroundStyle(count == 0 ? SippedThemeColor.success : SippedThemeColor.primaryText)
                .monospacedDigit()
                .frame(minWidth: 28, alignment: .trailing)

            Image(systemName: "chevron.right")
                .font(.caption.weight(.bold))
                .foregroundStyle(SippedThemeColor.secondaryText)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(SippedThemeColor.strongSurfaceStroke, lineWidth: 1)
        )
    }
}

struct MissingDataDrinkListView: View {
    let category: MissingDataCategory
    let drinks: [Can]
    let openDrink: (Can) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Label(category.title, systemImage: category.systemImage)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(SippedThemeColor.primaryText)

                    Text(drinks.isEmpty ? category.emptyMessage : category.listSubtitle)
                        .font(.subheadline)
                        .foregroundStyle(SippedThemeColor.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(SippedThemeColor.card, in: RoundedRectangle(cornerRadius: 14))

                if drinks.isEmpty {
                    MissingDataEmptyState(category: category)
                } else {
                    VStack(spacing: 10) {
                        ForEach(drinks) { can in
                            Button {
                                openDrink(can)
                            } label: {
                                MissingDataDrinkRow(can: can, category: category)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding()
            .frame(maxWidth: 680)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(category.title)
        .sippedInlineNavigationTitle()
        .sippedScrollableBottomInset()
        .sippedScreenBackground()
        .sippedThemeResponsive()
    }
}

private struct MissingDataDrinkRow: View {
    let can: Can
    let category: MissingDataCategory

    private var tagSummary: String {
        let names = (can.editionTags + can.specialTags + can.flavourTags).map(\.name)
        return names.isEmpty ? can.status.rawValue : names.joined(separator: ", ")
    }

    var body: some View {
        HStack(spacing: 12) {
            CachedDrinkThumbnail(
                photoData: can.photoData,
                cacheKey: ThumbnailCache.key(
                    for: can.persistentModelID,
                    photoRevision: can.photoRevision,
                    photoData: can.photoData,
                    variant: "missing-data"
                )
            ) {
                AnyView(
                    Image(systemName: category.systemImage)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(SippedThemeColor.accent)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(SippedThemeColor.accent.opacity(0.12))
                )
            }
            .frame(width: 52, height: 68)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(SippedThemeColor.surfaceStroke, lineWidth: 1)
            )

            VStack(alignment: .leading, spacing: 4) {
                Text(can.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(SippedThemeColor.primaryText)
                    .lineLimit(1)

                Text(tagSummary)
                    .font(.caption)
                    .foregroundStyle(SippedThemeColor.secondaryText)
                    .lineLimit(1)

                if can.status == .drank, can.rating > 0 {
                    StarRatingDisplay(rating: can.rating, size: 10, spacing: 1)
                }
            }

            Spacer(minLength: 0)

            Image(systemName: "chevron.right")
                .font(.caption.weight(.bold))
                .foregroundStyle(SippedThemeColor.secondaryText)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SippedThemeColor.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(SippedThemeColor.primaryText.opacity(0.08), lineWidth: 1)
        )
    }
}

private struct MissingDataEmptyState: View {
    let category: MissingDataCategory

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "checkmark.seal.fill")
                .font(.largeTitle.weight(.bold))
                .foregroundStyle(SippedThemeColor.success)

            Text(category.emptyMessage)
                .font(.headline)
                .foregroundStyle(SippedThemeColor.primaryText)
                .multilineTextAlignment(.center)

            Text("Nothing needs attention here right now.")
                .font(.subheadline)
                .foregroundStyle(SippedThemeColor.secondaryText)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .background(SippedThemeColor.card, in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(SippedThemeColor.success.opacity(0.28), lineWidth: 1)
        )
    }
}

enum ImportDuplicateDecision: String, CaseIterable, Identifiable {
    case skip = "Skip"
    case replace = "Replace"

    var id: String { rawValue }
}

struct ImportDuplicateResolutionView: View {
    let analysis: ImportAnalysis
    let onCancel: () -> Void
    let onImport: (Set<UUID>) -> Void

    @State private var replacingIDs: Set<UUID> = []

    private var replacementCount: Int { replacingIDs.count }
    private var skippedCount: Int { analysis.duplicates.count - replacementCount }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Choose what to do with each matching can.")
                            .font(.headline)
                        Text("\(analysis.newCans.count) new can\(analysis.newCans.count == 1 ? "" : "s") will be added automatically. Duplicates match an existing can by name and date added.")
                            .font(.subheadline)
                            .foregroundStyle(SippedThemeColor.secondaryText)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(SippedThemeColor.card, in: RoundedRectangle(cornerRadius: 14))

                    HStack {
                        Button("Skip All") {
                            replacingIDs.removeAll()
                        }
                        .buttonStyle(.bordered)

                        Button("Replace All") {
                            replacingIDs = Set(analysis.duplicates.map(\.id))
                        }
                        .buttonStyle(.bordered)

                        Spacer()

                        Text("\(replacementCount) replace, \(skippedCount) skip")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(SippedThemeColor.secondaryText)
                    }

                    ForEach(analysis.duplicates) { duplicate in
                        ImportDuplicateRow(
                            duplicate: duplicate,
                            decision: duplicateDecision(for: duplicate)
                        )
                    }
                }
                .padding()
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
            .sippedScreenBackground()
            .navigationTitle("Resolve Duplicates")
            .sippedInlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Import") {
                        onImport(replacingIDs)
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .sippedThemeTint()
        .sippedThemeResponsive()
    }

    private func duplicateDecision(for duplicate: ImportDuplicateItem) -> Binding<ImportDuplicateDecision> {
        Binding(
            get: {
                replacingIDs.contains(duplicate.id) ? .replace : .skip
            },
            set: { decision in
                switch decision {
                case .skip:
                    replacingIDs.remove(duplicate.id)
                case .replace:
                    replacingIDs.insert(duplicate.id)
                }
            }
        )
    }
}

struct ImportDuplicateRow: View {
    let duplicate: ImportDuplicateItem
    @Binding var decision: ImportDuplicateDecision

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(duplicate.incoming.name)
                    .font(.headline)
                Text("Added \(duplicate.incoming.dateAdded.formatted(date: .abbreviated, time: .omitted))")
                    .font(.caption)
                    .foregroundStyle(SippedThemeColor.secondaryText)
            }

            HStack(alignment: .top, spacing: 10) {
                ImportCanSummary(
                    title: "Existing",
                    status: duplicate.existing.status.rawValue,
                    rating: duplicate.existing.rating,
                    size: duplicate.existing.displaySizeDescription,
                    tags: (duplicate.existing.editionTags + duplicate.existing.specialTags + duplicate.existing.flavourTags).map(\.name)
                )
                ImportCanSummary(
                    title: "Imported",
                    status: duplicate.incoming.status,
                    rating: duplicate.incoming.rating,
                    size: duplicate.incoming.size ?? CanSize.ml500.rawValue,
                    tags: duplicate.incoming.editionTags + duplicate.incoming.specialTags + duplicate.incoming.flavourTags
                )
            }

            Picker("Duplicate Action", selection: $decision) {
                ForEach(ImportDuplicateDecision.allCases) { option in
                    Text(option.rawValue).tag(option)
                }
            }
            .pickerStyle(.segmented)
        }
        .padding(14)
        .background(SippedThemeColor.card, in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(decision == .replace ? SippedThemeColor.accent.opacity(0.5) : SippedThemeColor.primaryText.opacity(0.08), lineWidth: 1)
        )
    }
}

struct ImportCanSummary: View {
    let title: String
    let status: String
    let rating: Double
    let size: String
    let tags: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.caption.weight(.bold))
                .foregroundStyle(SippedThemeColor.accent)
            Text(status)
                .font(.subheadline.weight(.semibold))
            Text(size)
                .font(.caption)
                .foregroundStyle(SippedThemeColor.secondaryText)
            if rating > 0 {
                StarRatingDisplay(rating: rating, size: 10, spacing: 1)
            }
            if !tags.isEmpty {
                Text(tags.joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(SippedThemeColor.secondaryText)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 76, alignment: .topLeading)
        .padding(10)
        .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 10))
    }
}

struct ZipExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.sippedZip] }

    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

extension UTType {
    static var sippedZip: UTType {
        UTType(filenameExtension: "zip") ?? .data
    }
}
