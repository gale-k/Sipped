import SwiftUI

#if canImport(UIKit)
import UIKit
#endif

enum StoryTypography {
    static let postScriptName = "ZemkeHandITCStd"

    static func font(size: CGFloat) -> Font {
        #if canImport(UIKit)
        // Applying the width transform to the font descriptor condenses the glyph metrics themselves,
        // so selection and wrapping remain accurate in the editable TextEditor.
        let baseDescriptor = UIFontDescriptor(name: postScriptName, size: size)
        let condensedDescriptor = baseDescriptor.withMatrix(CGAffineTransform(scaleX: 0.825, y: 1))
        return Font(UIFont(descriptor: condensedDescriptor, size: size))
        #else
        return .custom(postScriptName, size: size)
        #endif
    }
}

private struct StoryTextStyle: ViewModifier {
    let size: CGFloat

    func body(content: Content) -> some View {
        content
            .font(StoryTypography.font(size: size))
            // The tracking value corresponds to approximately -17 in thousandths-of-an-em at this size.
            .tracking(-0.4)
            // A small negative leading adjustment produces the requested compact handwritten rhythm.
            .lineSpacing(-2.8)
            .multilineTextAlignment(.leading)
            // Two nearly invisible offset impressions soften the digital edge like lightly textured ink.
            .shadow(color: SippedThemeColor.primaryText.opacity(0.035), radius: 0.18, x: 0.18, y: 0.12)
            .shadow(color: SippedThemeColor.card.opacity(0.04), radius: 0.12, x: -0.14, y: -0.1)
    }
}

extension View {
    func sippedStoryTextStyle(size: CGFloat = 24) -> some View {
        modifier(StoryTextStyle(size: size))
    }
}
