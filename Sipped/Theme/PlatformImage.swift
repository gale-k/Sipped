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

        #if canImport(UIKit)
        // Render into an opaque bitmap so cached tinted thumbnails do not carry unused alpha data.
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = image.scale
        format.opaque = true

        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let baseColor = UIColor(accentColor)
        return renderer.image { context in
            image.draw(in: CGRect(origin: .zero, size: size))

            let cgContext = context.cgContext
            let colors = [
                baseColor.withAlphaComponent(0.0).cgColor,
                baseColor.withAlphaComponent(0.34 * tintScale).cgColor,
                baseColor.withAlphaComponent(0.92 * tintScale).cgColor
            ] as CFArray

            guard let gradient = CGGradient(
                colorsSpace: baseColor.cgColor.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
                colors: colors,
                locations: [0.0, 0.55, 1.0]
            ) else {
                return
            }

            cgContext.saveGState()
            cgContext.setBlendMode(.color)
            cgContext.drawRadialGradient(
                gradient,
                startCenter: CGPoint(x: size.width / 2, y: size.height / 2),
                startRadius: 28,
                endCenter: CGPoint(x: size.width / 2, y: size.height / 2),
                endRadius: max(size.width, size.height),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
            cgContext.restoreGState()
        }
        #elseif canImport(AppKit)
        // AppKit keeps the previous renderer path as a fallback for non-iOS builds.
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
        return renderer.nsImage
        #else
        return nil
        #endif
    }
}
