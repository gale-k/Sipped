#!/usr/bin/env swift

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// This deterministic generator preserves Sipped's original can-and-fridge artwork while
// shifting only its cool colour family. Keeping the geometry untouched makes every alternate
// icon recognisably Sipped and avoids introducing third-party brand imagery.
private struct IconPalette {
    let assetSuffix: String
    let targetHue: Double?
    let saturationScale: Double
    let valueScale: Double
    let valueOffset: Double
}

private let palettes = [
    IconPalette(assetSuffix: "ClassicGreen", targetHue: 0.36, saturationScale: 1.18, valueScale: 0.92, valueOffset: 0.00),
    IconPalette(assetSuffix: "CobaltBlue", targetHue: 0.61, saturationScale: 1.22, valueScale: 0.92, valueOffset: 0.00),
    IconPalette(assetSuffix: "Violet", targetHue: 0.76, saturationScale: 1.18, valueScale: 0.94, valueOffset: 0.00),
    IconPalette(assetSuffix: "BerryPink", targetHue: 0.92, saturationScale: 1.14, valueScale: 0.98, valueOffset: 0.00),
    IconPalette(assetSuffix: "CitrusOrange", targetHue: 0.075, saturationScale: 1.18, valueScale: 1.02, valueOffset: 0.00),
    IconPalette(assetSuffix: "CherryRed", targetHue: 0.99, saturationScale: 1.18, valueScale: 0.96, valueOffset: 0.00),
    IconPalette(assetSuffix: "Monochrome", targetHue: nil, saturationScale: 0.00, valueScale: 0.96, valueOffset: 0.02),
    IconPalette(assetSuffix: "GlassFridge", targetHue: 0.51, saturationScale: 1.08, valueScale: 1.08, valueOffset: 0.015),
]

private func clamp(_ value: Double) -> Double {
    min(max(value, 0), 1)
}

private func rgbToHSV(red: Double, green: Double, blue: Double) -> (hue: Double, saturation: Double, value: Double) {
    let maximum = max(red, green, blue)
    let minimum = min(red, green, blue)
    let delta = maximum - minimum
    let saturation = maximum == 0 ? 0 : delta / maximum
    guard delta > 0 else { return (0, saturation, maximum) }

    let rawHue: Double
    if maximum == red {
        rawHue = ((green - blue) / delta).truncatingRemainder(dividingBy: 6)
    } else if maximum == green {
        rawHue = ((blue - red) / delta) + 2
    } else {
        rawHue = ((red - green) / delta) + 4
    }
    let hue = (rawHue / 6).truncatingRemainder(dividingBy: 1)
    return (hue < 0 ? hue + 1 : hue, saturation, maximum)
}

private func hsvToRGB(hue: Double, saturation: Double, value: Double) -> (red: Double, green: Double, blue: Double) {
    let chroma = value * saturation
    let sector = hue * 6
    let secondary = chroma * (1 - abs(sector.truncatingRemainder(dividingBy: 2) - 1))
    let offset = value - chroma

    let rgb: (Double, Double, Double)
    switch sector {
    case 0..<1: rgb = (chroma, secondary, 0)
    case 1..<2: rgb = (secondary, chroma, 0)
    case 2..<3: rgb = (0, chroma, secondary)
    case 3..<4: rgb = (0, secondary, chroma)
    case 4..<5: rgb = (secondary, 0, chroma)
    default: rgb = (chroma, 0, secondary)
    }
    return (rgb.0 + offset, rgb.1 + offset, rgb.2 + offset)
}

private func recolour(_ pixels: inout [UInt8], palette: IconPalette) {
    for index in stride(from: 0, to: pixels.count, by: 4) {
        let alpha = Double(pixels[index + 3]) / 255
        guard alpha > 0 else { continue }

        let red = Double(pixels[index]) / 255 / alpha
        let green = Double(pixels[index + 1]) / 255 / alpha
        let blue = Double(pixels[index + 2]) / 255 / alpha
        let hsv = rgbToHSV(red: clamp(red), green: clamp(green), blue: clamp(blue))

        let output: (red: Double, green: Double, blue: Double)
        if let targetHue = palette.targetHue {
            // Only the established cyan/blue family is shifted. White can highlights and the
            // small warm face details remain identical across the full icon wardrobe.
            if hsv.saturation > 0.08, hsv.hue >= 0.43, hsv.hue <= 0.72 {
                output = hsvToRGB(
                    hue: targetHue,
                    saturation: clamp(hsv.saturation * palette.saturationScale),
                    value: clamp(hsv.value * palette.valueScale + palette.valueOffset)
                )
            } else {
                output = (red, green, blue)
            }
        } else {
            // Perceptual luminance retains the original depth and glass highlights in the
            // monochrome option instead of flattening the artwork to a single grey.
            let luminance = clamp((red * 0.2126 + green * 0.7152 + blue * 0.0722) * palette.valueScale + palette.valueOffset)
            output = (luminance, luminance, luminance)
        }

        pixels[index] = UInt8(clamp(output.red * alpha) * 255)
        pixels[index + 1] = UInt8(clamp(output.green * alpha) * 255)
        pixels[index + 2] = UInt8(clamp(output.blue * alpha) * 255)
    }
}

private func loadPixels(from url: URL) throws -> (pixels: [UInt8], width: Int, height: Int) {
    guard
        let source = CGImageSourceCreateWithURL(url as CFURL, nil),
        let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else {
        throw CocoaError(.fileReadCorruptFile)
    }

    let width = image.width
    let height = image.height
    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    let colourSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue

    try pixels.withUnsafeMutableBytes { bytes in
        guard let context = CGContext(
            data: bytes.baseAddress,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colourSpace,
            bitmapInfo: bitmapInfo
        ) else {
            throw CocoaError(.fileWriteUnknown)
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    }
    return (pixels, width, height)
}

private func writePNG(pixels: inout [UInt8], width: Int, height: Int, to url: URL) throws {
    let colourSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
    let image: CGImage = try pixels.withUnsafeMutableBytes { bytes in
        guard
            let context = CGContext(
                data: bytes.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: colourSpace,
                bitmapInfo: bitmapInfo
            ),
            let image = context.makeImage()
        else {
            throw CocoaError(.fileWriteUnknown)
        }
        return image
    }

    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        throw CocoaError(.fileWriteUnknown)
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
        throw CocoaError(.fileWriteUnknown)
    }
}

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let catalogue = root.appending(path: "Sipped/Assets.xcassets")

// Mono artwork is shared across the colour wardrobe: iOS supplies the Clear/Tinted colour and
// material. Keeping the can bright and the fridge frame subdued avoids baking a bright plate
// into both Clear Light and Clear Dark. Normal Settings previews and macOS images stay separate.
private func installMonoArtwork() throws {
    let source = root.appending(path: "scripts/icon-source/AppIcon-Mono.png")
    var mono = try loadPixels(from: source)
    guard mono.width == 1024, mono.height == 1024 else {
        throw CocoaError(.fileReadCorruptFile)
    }
    for index in stride(from: 0, to: mono.pixels.count, by: 4) {
        // Encode a strictly neutral, opaque grayscale image as Apple's tinted slot requires.
        // The input's premultiplied channels composite any transparency over black, not white.
        let red = Double(mono.pixels[index]) * 0.2126
        let green = Double(mono.pixels[index + 1]) * 0.7152
        let blue = Double(mono.pixels[index + 2]) * 0.0722
        let luminance = UInt8((red + green + blue).rounded())
        mono.pixels[index] = luminance
        mono.pixels[index + 1] = luminance
        mono.pixels[index + 2] = luminance
        mono.pixels[index + 3] = 255
    }
    for suffix in [""] + palettes.map(\.assetSuffix) {
        let directory = catalogue.appending(path: "AppIcon\(suffix).appiconset")
        try writePNG(pixels: &mono.pixels, width: mono.width, height: mono.height,
                     to: directory.appending(path: "AppIcon-Mono-1024.png"))
    }
}

// A mono-only pass deliberately avoids rewriting the established default/dark palette assets
// and preview copies while tuning Clear appearance. Full regeneration refreshes both pipelines.
try installMonoArtwork()
if CommandLine.arguments.contains("--mono-only") {
    print("Generated mono artwork for all nine Sipped icons.")
    exit(0)
}
let sourceURL = catalogue.appending(path: "AppIcon.appiconset/AppIcon-1024.png")
let original = try loadPixels(from: sourceURL)

// Keep the normal Default preview in step with the primary icon whenever the generator is rerun.
let defaultPreviewDirectory = catalogue.appending(path: "AppIconDefaultPreview.imageset")
try FileManager.default.createDirectory(at: defaultPreviewDirectory, withIntermediateDirectories: true)
let defaultPreviewURL = defaultPreviewDirectory.appending(path: "AppIcon-Default-1024.png")
if FileManager.default.fileExists(atPath: defaultPreviewURL.path) {
    try FileManager.default.removeItem(at: defaultPreviewURL)
}
try FileManager.default.copyItem(at: sourceURL, to: defaultPreviewURL)

for palette in palettes {
    var pixels = original.pixels
    recolour(&pixels, palette: palette)

    let appIconDirectory = catalogue.appending(path: "AppIcon\(palette.assetSuffix).appiconset")
    let previewDirectory = catalogue.appending(path: "AppIcon\(palette.assetSuffix)Preview.imageset")
    try FileManager.default.createDirectory(at: appIconDirectory, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: previewDirectory, withIntermediateDirectories: true)

    let filename = "AppIcon-\(palette.assetSuffix)-1024.png"
    let appIconURL = appIconDirectory.appending(path: filename)
    try writePNG(pixels: &pixels, width: original.width, height: original.height, to: appIconURL)

    // The preview copy is a normal image set so Settings and macOS can render it directly;
    // app-icon sets themselves are compiler metadata and are not reliable named-image sources.
    let previewURL = previewDirectory.appending(path: filename)
    if FileManager.default.fileExists(atPath: previewURL.path) {
        try FileManager.default.removeItem(at: previewURL)
    }
    try FileManager.default.copyItem(at: appIconURL, to: previewURL)
}

print("Generated \(palettes.count) Sipped alternate icon palettes.")
