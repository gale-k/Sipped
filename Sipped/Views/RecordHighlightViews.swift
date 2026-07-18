import SwiftUI

enum RecordNumberStyle {
    case integer
    case oneDecimal
    case currency(code: String)
}

struct RecordBadgePill: View {
    let text: String
    let semanticAccent: SippedThemeColor.Role
    let fixedAccent: Color?
    let playsHaptic: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isVisible = false
    @State private var didFireHaptic = false

    init(
        text: String,
        accent: SippedThemeColor.Role = .accent,
        playsHaptic: Bool = true
    ) {
        self.text = text
        semanticAccent = accent
        fixedAccent = nil
        self.playsHaptic = playsHaptic
    }

    init(text: String, fixedAccent: Color, playsHaptic: Bool = true) {
        // Explicit export/chart colours remain available without silently resolving global theme
        // state; ordinary live badges use the semantic overload above.
        self.text = text
        semanticAccent = .accent
        self.fixedAccent = fixedAccent
        self.playsHaptic = playsHaptic
    }

    var body: some View {
        // The badge stays visually compact as an icon-only pill, while the text remains available to accessibility services.
        Image(systemName: "sparkles")
            .font(.caption2.weight(.bold))
            .foregroundStyle(
                fixedAccent.map(AnyShapeStyle.init)
                    ?? AnyShapeStyle(SippedThemeColor(semanticAccent))
            )
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .background(
                fixedAccent.map { AnyShapeStyle($0.opacity(0.14)) }
                    ?? AnyShapeStyle(SippedThemeColor(semanticAccent).opacity(0.14)),
                in: Capsule()
            )
            .overlay(
                Capsule()
                    .stroke(
                        fixedAccent.map { AnyShapeStyle($0.opacity(0.34)) }
                            ?? AnyShapeStyle(SippedThemeColor(semanticAccent).opacity(0.34)),
                        lineWidth: 1
                    )
            )
            .accessibilityLabel(Text(text))
            .accessibilityAddTraits(.isImage)
            .scaleEffect(isVisible ? 1 : 0.94)
            .opacity(isVisible ? 1 : 0)
            .onAppear {
                // The badge eases in once per visible render, and the light tap keeps the moment feeling tactile without shouting.
                if reduceMotion {
                    isVisible = true
                } else {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                        isVisible = true
                    }
                    if playsHaptic && !didFireHaptic {
                        didFireHaptic = true
                        SippedHaptics.impact(.light)
                    }
                }
            }
        }
}

struct RecordEmojiBadge: View {
    var systemImage: String = "sparkles"
    // Chart categories pass their semantic role rather than a pre-resolved colour, so the tiny
    // record marker remains consistent with the nearest brand-aware theme.
    var accent: SippedThemeColor.Role = .accent

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isVisible = false

    var body: some View {
        Image(systemName: systemImage)
            // Keep the marker compact here so it reads as a tiny highlight instead of a full pill.
            .font(.system(size: 10, weight: .bold))
            .symbolRenderingMode(.monochrome)
            .padding(.horizontal, 5)
            .padding(.vertical, 3)
            .background(SippedThemeColor(accent).opacity(0.12), in: Capsule())
            .overlay(
                Capsule()
                    .stroke(SippedThemeColor(accent).opacity(0.26), lineWidth: 1)
            )
            .scaleEffect(isVisible ? 1 : 0.96)
            .opacity(isVisible ? 1 : 0)
            .onAppear {
                // The emoji fades in with the same lightweight motion as the full badge so the UI still feels intentional.
                if reduceMotion {
                    isVisible = true
                } else {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        isVisible = true
                    }
                }
            }
    }
}

struct RollingRecordNumber: View {
    let value: Double
    let style: RecordNumberStyle
    var isActive: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var animatedValue: Double = 0

    var body: some View {
        Group {
            switch style {
            case .integer:
                Text(animatedValue, format: .number.precision(.fractionLength(0)))
            case .oneDecimal:
                Text(animatedValue, format: .number.precision(.fractionLength(1)))
            case .currency(let code):
                Text(animatedValue, format: .currency(code: code))
            }
        }
        .monospacedDigit()
        .contentTransition(.numericText())
        .onAppear {
            // Records count up from zero so the number itself feels like it is landing on the achievement.
            guard isActive, !reduceMotion else {
                animatedValue = value
                return
            }
            animatedValue = 0
            withAnimation(.spring(response: 0.46, dampingFraction: 0.84)) {
                animatedValue = value
            }
        }
        .onChange(of: value) { _, newValue in
            guard isActive, !reduceMotion else {
                animatedValue = newValue
                return
            }
            animatedValue = 0
            withAnimation(.spring(response: 0.46, dampingFraction: 0.84)) {
                animatedValue = newValue
            }
        }
    }
}
