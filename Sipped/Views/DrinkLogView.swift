import SwiftUI
import SwiftData

struct DrinkLogView: View {
    @Query private var cans: [Can]
    @Binding var navigationPath: [Can]

    private var loggedDrinks: [Can] {
        cans
            .filter { $0.status == .drank && $0.dateDrank != nil }
            .sorted { ($0.dateDrank ?? .distantPast) > ($1.dateDrank ?? .distantPast) }
    }

    var body: some View {
        NavigationStack(path: $navigationPath) {
            ZStack {
                Color.monsterBackground.ignoresSafeArea()

                if loggedDrinks.isEmpty {
                    emptyState
                } else {
                    let drinks = loggedDrinks
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(drinks.enumerated()), id: \.element.persistentModelID) { index, can in
                                Button {
                                    navigationPath.append(can)
                                } label: {
                                    DrinkTimelineEntry(
                                        can: can,
                                        isFirst: index == drinks.startIndex,
                                        isLast: index == drinks.index(before: drinks.endIndex)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding()
                    }
                }
            }
            .navigationTitle("Drink Log")
            .sippedInlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .principal) {
                    SippedNavigationTitle(title: "Drink Log")
                }
            }
            .navigationDestination(for: Can.self) { can in
                CanDetailView(
                    can: can,
                    cans: loggedDrinks,
                    navigationPath: $navigationPath
                )
            }
            .sippedNavBarStyle()
        }
        .tint(.monsterGreen)
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "calendar.badge.clock")
                .font(.system(size: 64))
                .foregroundStyle(Color.monsterGreen)
            Text("No drink log yet")
                .font(.title2.weight(.bold))
            Text("Mark drinks as Drank with a date to build your timeline.")
                .font(.subheadline)
                .foregroundStyle(Color.monsterSecondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
    }
}

private struct DrinkTimelineEntry: View {
    let can: Can
    let isFirst: Bool
    let isLast: Bool
    private let verticalCardSpacing: CGFloat = 6

    private var allTags: [Tag] {
        can.editionTags + can.specialTags + can.flavourTags
    }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            timelineMarker
            entryCard
        }
        // The row owns its vertical padding so wrapped tags do not change the perceived gap
        // between neighboring cards while still letting each card stop at its natural height.
            .padding(.vertical, verticalCardSpacing)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var timelineMarker: some View {
        ZStack {
            VStack(spacing: 0) {
                Rectangle()
                    .fill(isFirst ? Color.clear : Color.monsterGreen.opacity(0.28))
                    .frame(width: 2, height: 18)
                Rectangle()
                    .fill(isLast ? Color.clear : Color.monsterGreen.opacity(0.28))
                    .frame(width: 2)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
            .frame(maxHeight: .infinity)

            dateNode
        }
        .frame(width: 58)
    }

    private var dateNode: some View {
        VStack(spacing: 1) {
            if let dateDrank = can.dateDrank {
                Text(dateDrank.formatted(.dateTime.month(.abbreviated)))
                    .font(.caption2.weight(.bold))
                    .textCase(.uppercase)
                Text(dateDrank.formatted(.dateTime.day()))
                    .font(.title3.weight(.heavy))
            } else {
                Image(systemName: "calendar")
                    .font(.headline.weight(.bold))
            }
        }
        .foregroundStyle(.black)
        .frame(width: 48, height: 48)
        .background(Color.monsterGreen, in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.monsterBackground, lineWidth: 4)
        )
        .shadow(color: Color.monsterGreen.opacity(0.2), radius: 6, y: 2)
    }

    private var entryCard: some View {
        HStack(alignment: .center, spacing: 12) {
            photo

            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(can.name)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    Spacer(minLength: 8)
                }

                if can.rating > 0 {
                    StarRatingDisplay(rating: can.rating, size: 12, spacing: 2)
                }

                tagSummary
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.monsterCard, in: RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private var photo: some View {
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
        .frame(width: 76, height: 76)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.white.opacity(0.06), lineWidth: 1)
        )
    }

    @ViewBuilder
    private var tagSummary: some View {
        if allTags.isEmpty {
            Text("No tags")
                .font(.caption)
                .foregroundStyle(Color.monsterSecondaryText)
        } else {
            FlowLayout(spacing: 6, lineSpacing: 6) {
                // Showing every tag keeps the card height tied directly to its real content.
                ForEach(allTags) { tag in
                    Text(tag.name)
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .foregroundStyle(tag.kind.tint)
                        .background(tag.kind.tint.opacity(0.14), in: Capsule())
                        .overlay(Capsule().stroke(tag.kind.tint.opacity(0.35), lineWidth: 1))
                }
            }
        }
    }
}

#Preview {
    @Previewable @State var path: [Can] = []
    DrinkLogView(navigationPath: $path)
        .modelContainer(for: [Can.self, Tag.self], inMemory: true)
}
