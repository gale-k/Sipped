import SwiftUI

struct SippedNavigationTitle: View {
    let title: String

    var body: some View {
        // Shared by the top-level tabs so their compact navigation titles stay visually consistent.
        Text(title)
            .font(.system(size: 20, weight: .bold))
            .lineLimit(1)
            .minimumScaleFactor(0.85)
    }
}

extension View {
    @ViewBuilder
    func sippedNavBarStyle() -> some View {
        #if os(iOS)
        self.toolbarBackground(.visible, for: .navigationBar)
        #else
        self
        #endif
    }

    @ViewBuilder
    func sippedInlineNavigationTitle() -> some View {
        #if os(iOS)
        self.navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }

    @ViewBuilder
    func sippedDecimalKeyboard() -> some View {
        #if os(iOS)
        self.keyboardType(.decimalPad)
        #else
        self
        #endif
    }

    @ViewBuilder
    func sippedNameInputTraits() -> some View {
        #if os(iOS)
        self
            .textInputAutocapitalization(.words)
            .autocorrectionDisabled(true)
            .textContentType(.none)
        #else
        self
            .autocorrectionDisabled(true)
        #endif
    }

    @ViewBuilder
    func sippedPlainInputTraits() -> some View {
        #if os(iOS)
        self
            .textInputAutocapitalization(.sentences)
            .autocorrectionDisabled(true)
            .textContentType(.none)
        #else
        self
            .autocorrectionDisabled(true)
        #endif
    }

    @ViewBuilder
    func sippedNumericInputTraits() -> some View {
        #if os(iOS)
        self
            .autocorrectionDisabled(true)
            .textContentType(.none)
        #else
        self
            .autocorrectionDisabled(true)
        #endif
    }

    @ViewBuilder
    func themedImageTint() -> some View {
        modifier(SippedImageTintModifier())
    }
}

private struct SippedImageTintModifier: ViewModifier {
    @Environment(\.sippedThemePresentationPalette) private var presentationPalette
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(SippedImageTintPreference.enabledStorageKey) private var imageTintEnabled: Bool = false
    @AppStorage(SippedImageTintPreference.intensityStorageKey) private var imageTintIntensity: Double = 0.25

    private var accent: Color {
        presentationPalette.palette(for: colorScheme).accent
    }

    private var normalizedIntensity: Double {
        min(max(imageTintIntensity, 0), 1)
    }

    private var tintScale: Double {
        // The slider is an offset control: 0 keeps a gentle baseline tint and 1 pushes it up to the strongest version.
        0.5 + normalizedIntensity
    }

    private var shouldTint: Bool {
        imageTintEnabled
    }

    func body(content: Content) -> some View {
        if shouldTint {
            // The vignette keeps the centre of the image clearer while the edges pick up the theme colour.
            content
                .compositingGroup()
                .overlay {
                    RadialGradient(
                        colors: [
                            accent.opacity(0.0),
                            accent.opacity(0.34 * tintScale),
                            accent.opacity(0.92 * tintScale)
                        ],
                        center: .center,
                        startRadius: 28,
                        endRadius: 380
                    )
                        .blendMode(.color)
                        .allowsHitTesting(false)
                }
        } else {
            content
        }
    }
}
