import SwiftUI
import SwiftData

struct MassEditSheet: View {
    let selectedCans: [Can]
    var onDelete: (() -> Void)?

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var showingDeleteConfirmation = false
    @State private var changeStatus = false
    @State private var newStatus: CanStatus = .drank

    @State private var changeSize = false
    @State private var newSize: CanSize = .ml500

    @State private var changeCost = false
    @State private var newCostText: String = ""

    @State private var changeBuyAgain = false
    @State private var newBuyAgain: BuyAgain = .unsure

    @State private var changeTemperature = false
    @State private var newTemperature: DrinkTemperature = .cold

    private var parsedCost: Double? {
        let clean = newCostText.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "£", with: "")
        return Double(clean)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    Text("Applying changes to \(selectedCans.count) can\(selectedCans.count == 1 ? "" : "s"). Toggle each field you want to update.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.bottom, 4)

                    massEditRow(title: "Status", systemImage: "arrow.triangle.2.circlepath", isOn: $changeStatus) {
                        Picker("Status", selection: $newStatus) {
                            ForEach(CanStatus.allCases) { s in
                                Label(s.rawValue, systemImage: s.systemImage).tag(s)
                            }
                        }
                        .pickerStyle(.segmented)
                    }

                    massEditRow(title: "Size", systemImage: "cylinder.fill", isOn: $changeSize) {
                        Picker("Size", selection: $newSize) {
                            ForEach(CanSize.allCases) { s in
                                Text(s.rawValue).tag(s)
                            }
                        }
                        .pickerStyle(.segmented)
                    }

                    massEditRow(title: "Cost", systemImage: "sterlingsign.circle.fill", isOn: $changeCost) {
                        HStack {
                            Text("£")
                                .foregroundStyle(.secondary)
                            TextField("0.00", text: $newCostText)
                                .sippedDecimalKeyboard()
                        }
                        .padding(10)
                        .background(Color.monsterBackground, in: RoundedRectangle(cornerRadius: 8))
                    }

                    massEditRow(title: "Buy Again", systemImage: "hand.thumbsup.fill", isOn: $changeBuyAgain) {
                        Picker("Buy Again", selection: $newBuyAgain) {
                            ForEach(BuyAgain.allCases) { b in
                                Text(b.shortLabel).tag(b)
                            }
                        }
                        .pickerStyle(.segmented)
                    }

                    massEditRow(title: "Temperature", systemImage: "thermometer.medium", isOn: $changeTemperature) {
                        Picker("Temperature", selection: $newTemperature) {
                            ForEach(DrinkTemperature.allCases) { t in
                                Text(t.rawValue).tag(t)
                            }
                        }
                        .pickerStyle(.segmented)
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        Label("Danger Zone", systemImage: "trash")
                            .font(.subheadline.weight(.semibold))

                        Button(role: .destructive) {
                            showingDeleteConfirmation = true
                        } label: {
                            Label("Delete Selected Cans", systemImage: "trash")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(14)
                    .background(Color.monsterCard, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(Color.red.opacity(0.28), lineWidth: 1)
                    )
                }
                .padding()
            }
            .background(Color.monsterBackground.ignoresSafeArea())
            .navigationTitle("Mass Edit")
            .sippedInlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        applyChanges()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(!changeStatus && !changeSize && !changeCost && !changeBuyAgain && !changeTemperature)
                }
            }
        }
        .confirmationDialog(
            "Delete \(selectedCans.count) can\(selectedCans.count == 1 ? "" : "s")?",
            isPresented: $showingDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete Permanently", role: .destructive) {
                deleteSelectedCans()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This cannot be undone.")
        }
        .tint(.monsterGreen)
    }

    @ViewBuilder
    private func massEditRow<Content: View>(
        title: String,
        systemImage: String,
        isOn: Binding<Bool>,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: isOn) {
                Label(title, systemImage: systemImage)
                    .font(.subheadline.weight(.semibold))
            }
            .tint(.monsterGreen)

            if isOn.wrappedValue {
                content()
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(14)
        .background(Color.monsterCard, in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(isOn.wrappedValue ? Color.monsterGreen.opacity(0.4) : Color.primary.opacity(0.08), lineWidth: 1)
        )
        .animation(.easeInOut(duration: 0.18), value: isOn.wrappedValue)
    }

    private func applyChanges() {
        for can in selectedCans {
            if changeStatus {
                can.status = newStatus
                switch newStatus {
                case .drank:
                    if can.dateDrank == nil { can.dateDrank = .now }
                    if can.buyAgain == nil { can.buyAgain = .unsure }
                case .bought, .wishlist:
                    can.clearRatings()
                    can.buyAgain = nil
                    can.dateDrank = nil
                }
            }
            if changeSize {
                can.displaySize = newSize
            }
            if changeCost {
                can.customPrice = parsedCost
            }
            if changeBuyAgain {
                can.buyAgain = newBuyAgain
            }
            if changeTemperature {
                can.temperature = newTemperature
            }
        }
    }

    private func deleteSelectedCans() {
        for can in selectedCans {
            modelContext.delete(can)
        }
        dismiss()
        DispatchQueue.main.async {
            onDelete?()
        }
    }
}
