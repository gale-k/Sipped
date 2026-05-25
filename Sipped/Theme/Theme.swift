import SwiftUI

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

extension Color {
    static let monsterGreen  = Color(red: 0.20, green: 0.82, blue: 0.38)
    static let statOrange    = Color(red: 1.00, green: 0.55, blue: 0.15)
    static let statYellow    = Color(red: 1.00, green: 0.82, blue: 0.10)
    static let statRed       = Color(red: 1.00, green: 0.27, blue: 0.35)
    static let statMint      = Color(red: 0.10, green: 0.90, blue: 0.72)
    static let flavourTag    = Color(red: 0.05, green: 0.65, blue: 0.92)
    static let flavourRating = Color(red: 0.46, green: 0.28, blue: 1.00)
    static let editionTag    = Color(red: 0.82, green: 0.24, blue: 0.90)

    static var monsterBackground: Color {
        #if canImport(UIKit)
        Color(uiColor: .systemBackground)
        #elseif canImport(AppKit)
        Color(nsColor: .windowBackgroundColor)
        #else
        Color.clear
        #endif
    }

    static var monsterCard: Color {
        #if canImport(UIKit)
        Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? .secondarySystemBackground
                : UIColor(white: 0.986, alpha: 1)
        })
        #elseif canImport(AppKit)
        Color(nsColor: .controlBackgroundColor)
        #else
        Color.gray.opacity(0.08)
        #endif
    }

    static var monsterCardElevated: Color {
        #if canImport(UIKit)
        Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? .tertiarySystemBackground
                : UIColor(white: 0.965, alpha: 1)
        })
        #elseif canImport(AppKit)
        Color(nsColor: .underPageBackgroundColor)
        #else
        Color.gray.opacity(0.12)
        #endif
    }

    static var monsterSecondaryText: Color {
        .secondary
    }

    static var monsterDivider: Color {
        #if canImport(UIKit)
        Color(uiColor: .separator)
        #elseif canImport(AppKit)
        Color(nsColor: .separatorColor)
        #else
        Color.gray.opacity(0.3)
        #endif
    }
}

extension View {
    func sippedCardStyle(
        cornerRadius: CGFloat = 18,
        fill: Color = .monsterCard,
        stroke: Color = Color.primary.opacity(0.08)
    ) -> some View {
        background(fill, in: RoundedRectangle(cornerRadius: cornerRadius))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .stroke(stroke, lineWidth: 1)
            )
    }
}
