import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest

@testable import Sipped

final class SippedPhotoAssetPolicyTests: XCTestCase {
  func testLargePNGBecomesBoundedUprightJPEG() throws {
    let source = try makePatternImageData(
      width: 2_600,
      height: 1_400,
      type: .png
    )

    let prepared = try SippedPhotoAssetPolicy.normalizedData(source)
    let inspection = try SippedPhotoAssetPolicy.inspect(prepared)

    XCTAssertTrue(inspection.isJPEG)
    XCTAssertEqual(inspection.orientation, 1)
    XCTAssertLessThanOrEqual(
      inspection.longestPixelDimension,
      SippedPhotoAssetContract.cloudKit.maximumPixelDimension
    )
    XCTAssertLessThanOrEqual(
      prepared.count,
      SippedPhotoAssetContract.cloudKit.maximumEncodedByteCount
    )
  }

  func testEncodedByteCeilingReducesExceptionalImageDeterministically() throws {
    let source = try makePatternImageData(
      width: 1_200,
      height: 900,
      type: .png
    )
    let constrained = SippedPhotoAssetContract(
      maximumPixelDimension: 1_200,
      preferredJPEGQuality: 0.86,
      minimumJPEGQuality: 0.46,
      qualityStep: 0.10,
      maximumEncodedByteCount: 24_000,
      minimumFallbackPixelDimension: 96
    )

    let prepared = try SippedPhotoAssetPolicy.normalizedData(
      source,
      contract: constrained
    )

    XCTAssertLessThanOrEqual(prepared.count, constrained.maximumEncodedByteCount)
    XCTAssertTrue(try SippedPhotoAssetPolicy.inspect(prepared).isJPEG)
  }

  func testOrientationMetadataIsAppliedToPixelsBeforeEncoding() throws {
    let source = try makePatternImageData(
      width: 400,
      height: 200,
      type: .jpeg,
      orientation: 6
    )

    let prepared = try SippedPhotoAssetPolicy.normalizedData(source)
    let inspection = try SippedPhotoAssetPolicy.inspect(prepared)

    XCTAssertEqual(inspection.orientation, 1)
    XCTAssertEqual(inspection.pixelWidth, 200)
    XCTAssertEqual(inspection.pixelHeight, 400)
  }

  func testCanonicalJPEGIsReturnedWithoutGenerationalRecompression() throws {
    let source = try makePatternImageData(
      width: 900,
      height: 600,
      type: .png
    )
    let first = try SippedPhotoAssetPolicy.normalizedData(source)
    let second = try SippedPhotoAssetPolicy.normalizedData(first)

    XCTAssertEqual(second, first)
  }

  func testUnreadableInputFailsWithoutReturningOriginalBytes() {
    let invalid = Data([0x53, 0x49, 0x50, 0x50, 0x45, 0x44])

    XCTAssertThrowsError(try SippedPhotoAssetPolicy.normalizedData(invalid)) { error in
      XCTAssertEqual(error as? SippedPhotoAssetError, .unreadableImage)
    }
  }

  private func makePatternImageData(
    width: Int,
    height: Int,
    type: UTType,
    orientation: Int = 1
  ) throws -> Data {
    let colourSpace = CGColorSpaceCreateDeviceRGB()
    let bitmapInfo =
      CGImageAlphaInfo.premultipliedLast.rawValue
      | CGBitmapInfo.byteOrder32Big.rawValue
    let context = try XCTUnwrap(
      CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: width * 4,
        space: colourSpace,
        bitmapInfo: bitmapInfo
      )
    )

    // A deterministic tile pattern avoids a trivially tiny solid-colour encoding and exercises
    // the byte-ceiling loop without allocating a random generator or external fixture.
    let tile = max(min(width, height) / 24, 1)
    for y in stride(from: 0, to: height, by: tile) {
      for x in stride(from: 0, to: width, by: tile) {
        let red = CGFloat((x / tile * 37 + y / tile * 17) % 255) / 255
        let green = CGFloat((x / tile * 11 + y / tile * 43) % 255) / 255
        let blue = CGFloat((x / tile * 29 + y / tile * 7) % 255) / 255
        context.setFillColor(
          CGColor(
            colorSpace: colourSpace,
            components: [red, green, blue, 1]
          )!
        )
        context.fill(
          CGRect(
            x: x,
            y: y,
            width: min(tile, width - x),
            height: min(tile, height - y)
          )
        )
      }
    }
    let image = try XCTUnwrap(context.makeImage())
    let output = NSMutableData()
    let destination = try XCTUnwrap(
      CGImageDestinationCreateWithData(
        output,
        type.identifier as CFString,
        1,
        nil
      )
    )
    let properties: [CFString: Any] = [
      kCGImagePropertyOrientation: orientation,
      kCGImageDestinationLossyCompressionQuality: 0.96,
    ]
    CGImageDestinationAddImage(destination, image, properties as CFDictionary)
    XCTAssertTrue(CGImageDestinationFinalize(destination))
    return output as Data
  }
}
