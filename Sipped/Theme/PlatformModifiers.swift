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
    @AppStorage(SippedAppTheme.storageKey) private var appThemeRaw: String = SippedAppTheme.classic.rawValue
    @AppStorage(SippedImageTintPreference.enabledStorageKey) private var imageTintEnabled: Bool = false
    @AppStorage(SippedImageTintPreference.intensityStorageKey) private var imageTintIntensity: Double = 0.25

    private var theme: SippedAppTheme {
        SippedAppTheme(rawValue: appThemeRaw) ?? .classic
    }

    private var normalizedIntensity: Double {
        min(max(imageTintIntensity, 0), 1)
    }

    private var shouldTint: Bool {
        imageTintEnabled && normalizedIntensity > 0
    }

    func body(content: Content) -> some View {
        if shouldTint {
            // The overlay uses color blending so the photo keeps its shadows and texture while picking up theme color.
            content
                .compositingGroup()
                .overlay {
                    Rectangle()
                        .fill(theme.accent.opacity(normalizedIntensity * 0.85))
                        .blendMode(.color)
                        .allowsHitTesting(false)
                }
        } else {
            content
        }
    }
}
