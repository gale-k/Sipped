import SwiftUI

#if canImport(UIKit)
import UIKit
typealias PlatformImage = UIImage
#elseif canImport(AppKit)
import AppKit
typealias PlatformImage = NSImage
#endif

extension Image {
    init(platformImage: PlatformImage) {
        #if canImport(UIKit)
        self = Image(uiImage: platformImage)
        #elseif canImport(AppKit)
        self = Image(nsImage: platformImage)
        #endif
    }

    init?(canPhotoData data: Data) {
        #if canImport(UIKit)
        guard let image = UIImage(data: data) else { return nil }
        self = Image(uiImage: image)
        #elseif canImport(AppKit)
        guard let image = NSImage(data: data) else { return nil }
        self = Image(nsImage: image)
        #else
        return nil
        #endif
    }
}

enum SippedTintedImageRenderer {
    @MainActor
    static func render(_ image: PlatformImage, accentColor: Color, tintScale: Double) -> PlatformImage? {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return nil }

        // Render the cached bitmap through the same radial tint recipe the live view modifier uses
        // so the first tinted draw can be persisted and reused on later grid visits.
        let content = Image(platformImage: image)
            .resizable()
            .scaledToFill()
            .frame(width: size.width, height: size.height)
            .clipped()
            .overlay {
                RadialGradient(
                    colors: [
                        accentColor.opacity(0.0),
                        accentColor.opacity(0.34 * tintScale),
                        accentColor.opacity(0.92 * tintScale)
                    ],
                    center: .center,
                    startRadius: 28,
                    endRadius: max(size.width, size.height)
                )
                .blendMode(.color)
                .allowsHitTesting(false)
            }

        let renderer = ImageRenderer(content: content)

        #if canImport(UIKit)
        renderer.scale = image.scale
        return renderer.uiImage
        #elseif canImport(AppKit)
        return renderer.nsImage
        #else
        return nil
        #endif
    }
}
