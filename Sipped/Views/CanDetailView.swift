import SwiftUI
import SwiftData

struct CanDetailView: View {
    let can: Can
    let cans: [Can]
    @Binding var navigationPath: [Can]

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query private var allCans: [Can]
    @State private var showingEdit: Bool = false

    private var currentIndex: Int? {
        cans.firstIndex { $0.persistentModelID == can.persistentModelID }
    }

    private var previousCan: Can? {
        guard let currentIndex, currentIndex > 0 else { return nil }
        return cans[currentIndex - 1]
    }

    private var nextCan: Can? {
        guard let currentIndex, currentIndex < cans.index(before: cans.endIndex) else { return nil }
        return cans[currentIndex + 1]
    }

    private var similarDrinks: [Can] {
        let tagIDs = Set((can.editionTags + can.flavourTags).map(\.persistentModelID))
        guard !tagIDs.isEmpty else { return [] }

        return allCans
            .compactMap { other -> (Can, Int)? in
                guard other.persistentModelID != can.persistentModelID else { return nil }
                let otherTagIDs = Set((other.editionTags + other.flavourTags).map(\.persistentModelID))
                let overlap = otherTagIDs.intersection(tagIDs).count
                guard overlap > 0 else { return nil }
                return (other, overlap)
            }
            .sorted {
                if $0.1 != $1.1 { return $0.1 > $1.1 }
                return $0.0.name.localizedCaseInsensitiveCompare($1.0.name) == .orderedAscending
            }
            .prefix(5)
            .map(\.0)
    }

    private var shareCardImage: Image? {
        let card = DrinkShareCardView(can: can)
            .frame(width: 420, height: 640)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3

        #if canImport(UIKit)
        if let image = renderer.uiImage {
            return Image(uiImage: image)
        }
        #elseif canImport(AppKit)
        if let image = renderer.nsImage {
            return Image(nsImage: image)
        }
        #endif

        return nil
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                photo

                canNavigationControls

                VStack(spacing: 10) {
                    Text(can.name)
                        .font(.largeTitle.weight(.bold))
                        .multilineTextAlignment(.center)

                    statusBadge
                    if can.status == .drank, can.buyAgain != nil { buyAgainBadge }

                    if can.status == .drank, can.rating > 0 || can.averageCatalogueRating != nil {
                        HStack(spacing: 10) {
                            if can.rating > 0 {
                                StarRatingDisplay(rating: can.rating, size: 20, spacing: 4)
                                Text(String(format: "Main %.1f", can.rating))
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(Color.statYellow)
                            }
                            if !can.vibeRatings.isEmpty, let average = can.averageCatalogueRating {
                                Text(String(format: "Avg %.1f", average))
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color.monsterSecondaryText)
                            }
                        }
                    }
                }

                tagsSection

                infoCard

                if can.status == .drank {
                    ratingsCard
                }

                if !can.notes.isEmpty {
                    notesCard
                }

                similarDrinksSection

                Spacer(minLength: 24)
            }
            .padding()
        }
        .sippedInlineNavigationTitle()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if let shareCardImage {
                    ShareLink(
                        item: shareCardImage,
                        preview: SharePreview(can.name, image: shareCardImage)
                    ) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .foregroundStyle(Color.monsterGreen)
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Edit") {
                    showingEdit = true
                }
                .foregroundStyle(Color.monsterGreen)
                .fontWeight(.semibold)
            }
        }
        .sheet(isPresented: $showingEdit) {
            CanFormView(can: can) {
                dismiss()
            }
        }
        .sippedNavBarStyle()
    }

    private var canNavigationControls: some View {
        HStack(spacing: 12) {
            Button {
                navigate(to: previousCan)
            } label: {
                Label("Previous", systemImage: "arrow.left.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .frame(minWidth: 104)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .disabled(previousCan == nil)

            Spacer()

            if let currentIndex {
                Text("\(currentIndex + 1) of \(cans.count)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.monsterSecondaryText)
            }

            Spacer()

            Button {
                navigate(to: nextCan)
            } label: {
                Label("Next", systemImage: "arrow.right.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .frame(minWidth: 104)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .disabled(nextCan == nil)
        }
        .padding(.horizontal, 4)
    }

    private func navigate(to destination: Can?) {
        guard let destination else { return }
        if !navigationPath.isEmpty {
            navigationPath.removeLast()
        }
        navigationPath.append(destination)
    }

    private var photo: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 22)
                .fill(Color.monsterCard)

            if let data = can.photoData, let image = Image(canPhotoData: data) {
                image
                    .resizable()
                    .scaledToFit()
                    .padding(12)
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 72, weight: .bold))
                        .foregroundStyle(Color.monsterGreen)
                    Text("No photo")
                        .font(.subheadline)
                        .foregroundStyle(Color.monsterSecondaryText)
                }
            }
        }
        .frame(height: 240)
        .frame(maxWidth: .infinity)
        .overlay(
            RoundedRectangle(cornerRadius: 22)
                .stroke(Color.white.opacity(0.06), lineWidth: 1)
        )
    }

    private var buyAgainBadge: some View {
        let value = can.buyAgain ?? .unsure
        return HStack(spacing: 6) {
            Image(systemName: value.systemImage)
            Text(value.rawValue)
        }
        .font(.subheadline.weight(.semibold))
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(value.tint.opacity(0.15), in: Capsule())
        .foregroundStyle(value.tint)
        .overlay(Capsule().stroke(value.tint.opacity(0.5), lineWidth: 1))
    }

    private var statusBadge: some View {
        HStack(spacing: 6) {
            Image(systemName: can.status.systemImage)
            Text(can.status.rawValue)
        }
        .font(.subheadline.weight(.bold))
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(can.status.tint.opacity(0.18), in: Capsule())
        .foregroundStyle(can.status.tint)
        .overlay(Capsule().stroke(can.status.tint.opacity(0.6), lineWidth: 1))
    }

    private var infoCard: some View {
        VStack(spacing: 0) {
            DetailPairRow(
                leftLabel: "Added", leftValue: can.dateAdded.formatted(date: .abbreviated, time: .omitted),
                rightLabel: "Drank", rightValue: can.dateDrank?.formatted(date: .abbreviated, time: .omitted) ?? "—"
            )
            if can.status == .drank {
                divider
                DetailPairRow(
                    leftLabel: "Caffeine", leftValue: "\(can.caffeineMilligrams)mg",
                    rightLabel: "Taurine", rightValue: "\(can.taurineMilligrams)mg"
                )
                divider
                DetailRow(label: "Sugar", value: "\(can.sugarGrams)g")
            }
            divider
            DetailPairRow(
                leftLabel: "Size", leftValue: can.displaySize.rawValue,
                rightLabel: "Price", rightValue: String(format: "£%.2f", can.estimatedPrice)
            )
            if can.status == .drank, let temperature = can.temperature {
                divider
                DetailRow(label: "Temperature", value: temperature.rawValue)
            }
            if !can.displayShelfNames.isEmpty {
                divider
                DetailRow(label: "Shelves", value: can.displayShelfNames.joined(separator: ", "))
            }
            if !can.displayContextTags.isEmpty {
                divider
                DetailRow(label: "Context", value: can.displayContextTags.joined(separator: ", "))
            }
        }
        .background(Color.monsterCard)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(Color.white.opacity(0.06), lineWidth: 1)
        )
    }

    private var ratingsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Catalogue Ratings", systemImage: "star.fill")
                    .font(.headline)
                    .foregroundStyle(Color.monsterGreen)
                Spacer()
                if !can.vibeRatings.isEmpty, let average = can.averageCatalogueRating {
                    Text(String(format: "Average %.1f", average))
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Color.statYellow)
                }
            }

            VStack(spacing: 0) {
                RatingDetailRow(title: "Main Rating", systemImage: "star.fill", rating: can.rating > 0 ? can.rating : nil)
                divider
                RatingDetailRow(title: "Taste", systemImage: "mouth.fill", rating: can.tasteRating)
                divider
                RatingDetailRow(title: "Can Design", systemImage: "paintpalette.fill", rating: can.canDesignRating)
                divider
                RatingDetailRow(title: "Chaos Level", systemImage: "sparkles", rating: can.chaosRating)
                divider
                RatingDetailRow(title: "Emotional Attachment", systemImage: "heart.fill", rating: can.emotionalAttachmentRating)
            }
            .background(Color.monsterCardElevated, in: RoundedRectangle(cornerRadius: 14))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color.monsterCard)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(Color.white.opacity(0.06), lineWidth: 1)
        )
    }

    private var divider: some View {
        Rectangle()
            .fill(Color.monsterDivider)
            .frame(height: 1)
            .padding(.leading, 16)
    }

    private var notesCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Notes")
                .font(.headline)
                .foregroundStyle(Color.monsterGreen)
            Text(can.notes)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color.monsterCard)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(Color.white.opacity(0.06), lineWidth: 1)
        )
    }

    @ViewBuilder
    private var tagsSection: some View {
        if !can.flavourTags.isEmpty && !can.editionTags.isEmpty {
            HStack(alignment: .top, spacing: 12) {
                tagsCard(title: "Edition", tags: can.editionTags)
                tagsCard(title: "Flavour", tags: can.flavourTags)
            }
        } else if !can.editionTags.isEmpty {
            tagsCard(title: "Edition", tags: can.editionTags)
        } else if !can.flavourTags.isEmpty {
            tagsCard(title: "Flavour", tags: can.flavourTags)
        }
    }

    private func tagsCard(title: String, tags: [Tag]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
                .foregroundStyle(Color.monsterGreen)
            FlowLayout(spacing: 6, lineSpacing: 6) {
                ForEach(tags) { tag in
                    Text(tag.name)
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .foregroundStyle(tag.kind.tint)
                        .background(Capsule().fill(tag.kind.tint.opacity(0.16)))
                        .overlay(Capsule().stroke(tag.kind.tint.opacity(0.45), lineWidth: 1))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color.monsterCard)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(Color.white.opacity(0.06), lineWidth: 1)
        )
    }

    @ViewBuilder
    private var similarDrinksSection: some View {
        if !similarDrinks.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Similar Drinks")
                    .font(.headline)
                    .foregroundStyle(Color.monsterGreen)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(similarDrinks) { similarCan in
                            Button {
                                navigationPath.append(similarCan)
                            } label: {
                                SimilarDrinkCard(can: similarCan)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 1)
                    .padding(.bottom, 2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(Color.monsterCard)
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .overlay(
                RoundedRectangle(cornerRadius: 18)
                    .stroke(Color.white.opacity(0.06), lineWidth: 1)
            )
        }
    }
}

private struct DetailRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack {
            Text(label)
                .foregroundStyle(Color.monsterSecondaryText)
            Spacer()
            Text(value.isEmpty ? "—" : value)
                .fontWeight(.medium)
        }
        .padding()
    }
}

private struct DetailPairRow: View {
    let leftLabel: String
    let leftValue: String
    let rightLabel: String
    let rightValue: String

    var body: some View {
        HStack(spacing: 0) {
            detailColumn(label: leftLabel, value: leftValue)
            Rectangle()
                .fill(Color.monsterDivider)
                .frame(width: 1)
            detailColumn(label: rightLabel, value: rightValue)
        }
    }

    private func detailColumn(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.caption)
                .foregroundStyle(Color.monsterSecondaryText)
            Text(value.isEmpty ? "—" : value)
                .font(.subheadline.weight(.semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
    }
}

private struct RatingDetailRow: View {
    let title: String
    let systemImage: String
    let rating: Double?

    var body: some View {
        HStack(spacing: 12) {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.monsterSecondaryText)

            Spacer()

            if let rating, rating > 0 {
                StarRatingDisplay(rating: rating, size: 13, spacing: 1)
                Text(String(format: "%.1f", rating))
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.primary)
            } else {
                Text("Not rated")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color.monsterSecondaryText)
            }
        }
        .padding()
    }
}

private struct SimilarDrinkCard: View {
    let can: Can

    private let cardWidth: CGFloat = 112
    private let photoSize: CGFloat = 112

    private var firstTag: Tag? {
        (can.editionTags + can.flavourTags).first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.monsterCardElevated)

                if let data = can.photoData, let image = Image(canPhotoData: data) {
                    image
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(Color.monsterGreen)
                }
            }
            .frame(width: photoSize, height: photoSize)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.white.opacity(0.06), lineWidth: 1)
            )

            Text(can.name)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .frame(width: cardWidth, height: 34, alignment: .topLeading)

            if let firstTag {
                Text(firstTag.name)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(firstTag.kind.tint)
                    .lineLimit(1)
                    .frame(width: cardWidth, height: 14, alignment: .leading)
            } else {
                Text("No tags")
                    .font(.caption2.weight(.semibold))
                    .hidden()
                    .frame(width: cardWidth, height: 14, alignment: .leading)
            }
        }
        .frame(width: cardWidth, height: 176, alignment: .topLeading)
    }
}

private struct DrinkShareCardView: View {
    let can: Can

    private var visibleTags: [Tag] {
        Array((can.editionTags + can.flavourTags).prefix(6))
    }

    private var notesSnippet: String? {
        let trimmed = can.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.count <= 120 { return trimmed }
        return String(trimmed.prefix(120)) + "..."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            photo

            VStack(alignment: .leading, spacing: 10) {
                Text(can.name)
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(2)

                HStack(spacing: 8) {
                    statusBadge
                    if can.status == .drank, can.rating > 0 {
                        StarRatingDisplay(rating: can.rating, size: 18, spacing: 3)
                    }
                }
            }

            tagSummary

            if let notesSnippet {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Notes")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.monsterGreen)
                    Text(notesSnippet)
                        .font(.callout)
                        .foregroundStyle(.white.opacity(0.88))
                        .lineLimit(4)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
            }

            Spacer(minLength: 0)

            HStack {
                Label("Sipped", systemImage: "bolt.fill")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(Color.monsterGreen)
                Spacer()
                if let dateDrank = can.dateDrank {
                    Text(dateDrank.formatted(date: .abbreviated, time: .omitted))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
        }
        .padding(24)
        .background(
            LinearGradient(
                colors: [
                    Color(red: 0.08, green: 0.10, blue: 0.09),
                    Color(red: 0.13, green: 0.18, blue: 0.14)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
    }

    private var photo: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 22)
                .fill(Color.white.opacity(0.08))

            if let data = can.photoData, let image = Image(canPhotoData: data) {
                image
                    .resizable()
                    .scaledToFit()
                    .padding(14)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 72, weight: .bold))
                        .foregroundStyle(Color.monsterGreen)
                    Text("No photo")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
        }
        .frame(height: 260)
        .frame(maxWidth: .infinity)
        .overlay(
            RoundedRectangle(cornerRadius: 22)
                .stroke(Color.white.opacity(0.12), lineWidth: 1)
        )
    }

    private var statusBadge: some View {
        HStack(spacing: 6) {
            Image(systemName: can.status.systemImage)
            Text(can.status.rawValue)
        }
        .font(.subheadline.weight(.bold))
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(can.status.tint.opacity(0.2), in: Capsule())
        .foregroundStyle(can.status.tint)
        .overlay(Capsule().stroke(can.status.tint.opacity(0.45), lineWidth: 1))
    }

    @ViewBuilder
    private var tagSummary: some View {
        if !visibleTags.isEmpty {
            FlowLayout(spacing: 7, lineSpacing: 7) {
                ForEach(visibleTags) { tag in
                    Text(tag.name)
                        .font(.caption.weight(.bold))
                        .lineLimit(1)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .foregroundStyle(tag.kind.tint)
                        .background(tag.kind.tint.opacity(0.18), in: Capsule())
                        .overlay(Capsule().stroke(tag.kind.tint.opacity(0.42), lineWidth: 1))
                }
            }
        }
    }
}
