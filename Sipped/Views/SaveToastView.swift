import SwiftUI

struct SaveToastPayload: Equatable, Identifiable {
    let id = UUID()
    let message: String
    let systemImage: String

    // One shared factory keeps every favourite entry point on the same localisable copy and icon.
    static func favouriteConfirmation(isFavourite: Bool) -> SaveToastPayload {
        SaveToastPayload(
            message: isFavourite
                ? String(localized: "Added to favourites", comment: "Confirmation after favouriting a can")
                : String(localized: "Removed from favourites", comment: "Confirmation after unfavouriting a can"),
            systemImage: isFavourite ? "heart.fill" : "heart.slash"
        )
    }

    // Rotating through a short message pool keeps repeated saves feeling playful
    // without requiring each caller to hand-pick copy for every status.
    static func make(
        for status: CanStatus,
        isEditing: Bool,
        wishlistFeaturesEnabled: Bool = WishlistFeaturePreference.defaultValue
    ) -> SaveToastPayload {
        let variants: [(message: String, systemImage: String)]

        switch status {
        case .drank:
            variants = [
                ("Sip logged", "takeoutbag.and.cup.and.straw.fill"),
                ("The ledger remembers", "book.closed.fill"),
                ("Taste recorded", "checkmark.seal.fill")
            ]
        case .bought:
            variants = [
                ("Saved to the fridge", "takeoutbag.and.cup.and.straw.fill"),
                ("Collection updated", "shippingbox.fill"),
                ("Can archived", "archivebox.fill")
            ]
        case .wishlist:
            // Editing a preserved hidden record still confirms the save, but it cannot reveal the
            // hidden feature through playful copy or a wishlist-specific symbol.
            variants = wishlistFeaturesEnabled
                ? [
                    ("Wish added", "star.fill"),
                    ("Collection updated", "shippingbox.fill"),
                    ("Future sip noted", "sparkles")
                ]
                : [("Collection updated", "shippingbox.fill")]
        }

        let offset = isEditing ? 1 : 0
        let selection = variants[(Int.random(in: 0..<variants.count) + offset) % variants.count]
        return SaveToastPayload(message: selection.message, systemImage: selection.systemImage)
    }
}

struct SaveToastView: View {
    let payload: SaveToastPayload

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: payload.systemImage)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(SippedThemeColor.onAccent)
                .frame(width: 32, height: 32)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(SippedThemeColor.accent)
                )

            Text(payload.message)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(SippedThemeColor.primaryText)
                .lineLimit(2)
                .multilineTextAlignment(.leading)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(SippedThemeColor.card.opacity(0.96))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(SippedThemeColor.strongSurfaceStroke, lineWidth: 1)
        )
        .shadow(color: SippedThemeColor.shadow.opacity(0.18), radius: 18, y: 8)
        .accessibilityElement(children: .combine)
    }
}

private struct SaveToastModifier: ViewModifier {
    @Binding var toast: SaveToastPayload?
    @State private var isVisible = false
    @State private var hideTask: Task<Void, Never>?

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if let toast, isVisible {
                    SaveToastView(payload: toast)
                        .padding(.top, 12)
                        .padding(.horizontal, 16)
                        .transition(
                            .asymmetric(
                                insertion: .move(edge: .top).combined(with: .opacity),
                                removal: .move(edge: .top).combined(with: .opacity)
                            )
                        )
                }
            }
            .onChange(of: toast?.id) { _, newValue in
                guard newValue != nil else { return }
                showToast()
            }
            .onDisappear {
                hideTask?.cancel()
            }
    }

    private func showToast() {
        hideTask?.cancel()

        // The first animation handles the slide-in, then a delayed second phase
        // slides the toast back out after a short pause.
        withAnimation(.spring(response: 0.38, dampingFraction: 0.84)) {
            isVisible = true
        }

        hideTask = Task {
            try? await Task.sleep(for: .seconds(1.65))
            guard !Task.isCancelled else { return }

            await MainActor.run {
                withAnimation(.easeInOut(duration: 0.24)) {
                    isVisible = false
                }
            }

            try? await Task.sleep(for: .seconds(0.28))
            guard !Task.isCancelled else { return }

            await MainActor.run {
                self.toast = nil
            }
        }
    }
}

extension View {
    func saveToast(_ toast: Binding<SaveToastPayload?>) -> some View {
        modifier(SaveToastModifier(toast: toast))
    }
}
