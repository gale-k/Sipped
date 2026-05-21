import SwiftUI
import SwiftData

struct CanDetailView: View {
    let can: Can

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var showingEdit: Bool = false

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                photo

                VStack(spacing: 10) {
                    Text(can.name)
                        .font(.largeTitle.weight(.bold))
                        .multilineTextAlignment(.center)

                    statusBadge

                    if can.rating > 0 {
                        StarRatingDisplay(rating: can.rating, size: 20, spacing: 4)
                    }
                }

                if !can.flavourTags.isEmpty {
                    tagsCard(title: "Flavour", tags: can.flavourTags)
                }

                if !can.editionTags.isEmpty {
                    tagsCard(title: "Edition", tags: can.editionTags)
                }

                infoCard

                if !can.notes.isEmpty {
                    notesCard
                }

                Spacer(minLength: 24)
            }
            .padding()
        }
        .sippedInlineNavigationTitle()
        .toolbar {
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
            DetailRow(label: "Added", value: can.dateAdded.formatted(date: .abbreviated, time: .omitted))
            if let dateBought = can.dateBought {
                divider
                DetailRow(label: "Bought", value: dateBought.formatted(date: .abbreviated, time: .omitted))
            }
            if let dateDrank = can.dateDrank {
                divider
                DetailRow(label: "Drank", value: dateDrank.formatted(date: .abbreviated, time: .omitted))
            }
        }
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
                        .background(Capsule().fill(Color.monsterCardElevated))
                        .overlay(Capsule().stroke(Color.monsterGreen.opacity(0.4), lineWidth: 1))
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
