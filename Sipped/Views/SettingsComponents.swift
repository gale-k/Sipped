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
                .foregroundStyle(Color.monsterGreen)
                .frame(width: 34, height: 34)
                .background(Color.monsterGreen.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 2) {
                Text("\(value)")
                    .font(.title2.weight(.bold))
                Text(label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .background(Color.monsterCardElevated, in: RoundedRectangle(cornerRadius: 10))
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
                .foregroundStyle(Color.monsterGreen)
                .frame(width: 36, height: 36)
                .background(Color.monsterGreen.opacity(0.14), in: RoundedRectangle(cornerRadius: 9))

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.monsterCardElevated, in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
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
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(Color.monsterCard, in: RoundedRectangle(cornerRadius: 14))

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
                            .foregroundStyle(Color.monsterSecondaryText)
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
            .background(Color.monsterBackground.ignoresSafeArea())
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
        .tint(.monsterGreen)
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
                    .foregroundStyle(Color.monsterSecondaryText)
            }

            HStack(alignment: .top, spacing: 10) {
                ImportCanSummary(
                    title: "Existing",
                    status: duplicate.existing.status.rawValue,
                    rating: duplicate.existing.rating,
                    size: duplicate.existing.displaySize.rawValue,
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
        .background(Color.monsterCard, in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(decision == .replace ? Color.monsterGreen.opacity(0.5) : Color.primary.opacity(0.08), lineWidth: 1)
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
                .foregroundStyle(Color.monsterGreen)
            Text(status)
                .font(.subheadline.weight(.semibold))
            Text(size)
                .font(.caption)
                .foregroundStyle(.secondary)
            if rating > 0 {
                StarRatingDisplay(rating: rating, size: 10, spacing: 1)
            }
            if !tags.isEmpty {
                Text(tags.joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(Color.monsterSecondaryText)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 76, alignment: .topLeading)
        .padding(10)
        .background(Color.monsterCardElevated, in: RoundedRectangle(cornerRadius: 10))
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
