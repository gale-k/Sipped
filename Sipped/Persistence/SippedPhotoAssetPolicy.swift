import Foundation
import ImageIO
import UniformTypeIdentifiers

// The canonical photo contract is intentionally platform-neutral. ImageIO performs the same
// orientation transform, downsampling and JPEG encoding on iPhone, Mac and local-only visionOS.
nonisolated struct SippedPhotoAssetContract: Equatable, Sendable {
  static let cloudKit = SippedPhotoAssetContract(
    maximumPixelDimension: 1_800,
    preferredJPEGQuality: 0.86,
    minimumJPEGQuality: 0.54,
    qualityStep: 0.08,
    maximumEncodedByteCount: 8 * 1_024 * 1_024,
    minimumFallbackPixelDimension: 480
  )

  let maximumPixelDimension: Int
  let preferredJPEGQuality: Double
  let minimumJPEGQuality: Double
  let qualityStep: Double
  let maximumEncodedByteCount: Int
  let minimumFallbackPixelDimension: Int
}

nonisolated struct SippedPhotoAssetInspection: Equatable, Sendable {
  let pixelWidth: Int
  let pixelHeight: Int
  let encodedByteCount: Int
  let isJPEG: Bool
  let orientation: Int

  var longestPixelDimension: Int {
    max(pixelWidth, pixelHeight)
  }
}

nonisolated enum SippedPhotoAssetError: LocalizedError, Equatable {
  case unreadableImage
  case couldNotCreateDownsample
  case couldNotEncodeJPEG
  case encodedSizeExceeded(maximumBytes: Int)

  var errorDescription: String? {
    return switch self {
    case .unreadableImage:
      "Sipped could not read that image. Choose a different photo and try again."
    case .couldNotCreateDownsample:
      "Sipped could not resize that image safely. The existing photo was not changed."
    case .couldNotEncodeJPEG:
      "Sipped could not prepare that image for iCloud. The existing photo was not changed."
    case .encodedSizeExceeded(let maximumBytes):
      "Sipped could not reduce that image below \((Double(maximumBytes) / Double(1_024 * 1_024)).formatted(.number.precision(.fractionLength(0)))) MB. The existing photo was not changed."
    }
  }
}

nonisolated enum SippedPhotoAssetPolicy {
  // New picker imports cross one detached boundary before any decode or encode work. The caller
  // receives bytes only after the complete bounded asset has been produced.
  static func prepareForStorage(
    _ sourceData: Data,
    contract: SippedPhotoAssetContract = .cloudKit
  ) async throws -> Data {
    let worker = Task.detached(priority: .userInitiated) {
      try normalizedData(sourceData, contract: contract)
    }
    return try await withTaskCancellationHandler {
      try await worker.value
    } onCancel: {
      worker.cancel()
    }
  }

  // Inspection is shared by migration maintenance and tests. It never eagerly decodes the full
  // bitmap, so checking a large existing asset does not allocate its uncompressed pixel buffer.
  static func inspect(_ data: Data) throws -> SippedPhotoAssetInspection {
    let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
    guard
      let source = CGImageSourceCreateWithData(data as CFData, sourceOptions),
      let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil)
        as? [CFString: Any],
      let width = Self.integerProperty(properties[kCGImagePropertyPixelWidth]),
      let height = Self.integerProperty(properties[kCGImagePropertyPixelHeight])
    else {
      throw SippedPhotoAssetError.unreadableImage
    }

    let sourceType = CGImageSourceGetType(source) as String?
    let isJPEG =
      sourceType
      .flatMap(UTType.init)
      .map { $0.conforms(to: .jpeg) }
      ?? false
    return SippedPhotoAssetInspection(
      pixelWidth: width,
      pixelHeight: height,
      encodedByteCount: data.count,
      isJPEG: isJPEG,
      orientation:
        Self.integerProperty(properties[kCGImagePropertyOrientation]) ?? 1
    )
  }

  // This synchronous core is safe only away from MainActor. Keeping it separate makes the exact
  // cross-platform byte contract testable without platform-specific UIImage or NSImage encoders.
  static func normalizedData(
    _ sourceData: Data,
    contract: SippedPhotoAssetContract = .cloudKit
  ) throws -> Data {
    let sourceInspection = try inspect(sourceData)
    if isCanonical(sourceInspection, contract: contract) {
      // Returning already canonical bytes verbatim prevents repeated launches from recompressing
      // an image and advancing its sync revision without a user-visible change.
      return sourceData
    }

    let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
    guard let source = CGImageSourceCreateWithData(sourceData as CFData, sourceOptions) else {
      throw SippedPhotoAssetError.unreadableImage
    }

    var targetDimension = min(
      sourceInspection.longestPixelDimension,
      contract.maximumPixelDimension
    )
    let lowerBound = min(targetDimension, contract.minimumFallbackPixelDimension)

    while targetDimension >= lowerBound {
      try Task.checkCancellation()
      let thumbnailOptions = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceShouldCacheImmediately: true,
        kCGImageSourceThumbnailMaxPixelSize: max(targetDimension, 1),
      ] as CFDictionary
      guard
        let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions)
      else {
        throw SippedPhotoAssetError.couldNotCreateDownsample
      }

      for quality in compressionQualities(for: contract) {
        try Task.checkCancellation()
        let encoded = try encodeJPEG(image, quality: quality)
        if encoded.count <= contract.maximumEncodedByteCount {
          return encoded
        }
      }

      // Exceptionally noisy images may still exceed the byte ceiling at minimum quality. Reduce
      // dimensions deterministically and try again instead of silently retaining an oversized blob.
      let reduced = Int((Double(targetDimension) * 0.8).rounded(.down))
      guard reduced < targetDimension else { break }
      targetDimension = reduced
    }

    throw SippedPhotoAssetError.encodedSizeExceeded(
      maximumBytes: contract.maximumEncodedByteCount
    )
  }

  private static func isCanonical(
    _ inspection: SippedPhotoAssetInspection,
    contract: SippedPhotoAssetContract
  ) -> Bool {
    inspection.isJPEG
      && inspection.orientation == 1
      && inspection.longestPixelDimension <= contract.maximumPixelDimension
      && inspection.encodedByteCount <= contract.maximumEncodedByteCount
  }

  private static func compressionQualities(
    for contract: SippedPhotoAssetContract
  ) -> [Double] {
    var qualities: [Double] = []
    var quality = contract.preferredJPEGQuality
    while quality >= contract.minimumJPEGQuality {
      qualities.append(quality)
      quality -= contract.qualityStep
    }
    if qualities.last.map({ $0 > contract.minimumJPEGQuality }) ?? true {
      qualities.append(contract.minimumJPEGQuality)
    }
    return qualities
  }

  private static func encodeJPEG(_ image: CGImage, quality: Double) throws -> Data {
    let output = NSMutableData()
    guard
      let destination = CGImageDestinationCreateWithData(
        output,
        UTType.jpeg.identifier as CFString,
        1,
        nil
      )
    else {
      throw SippedPhotoAssetError.couldNotEncodeJPEG
    }
    let properties = [
      kCGImageDestinationLossyCompressionQuality: quality,
      // ImageIO already applied the source transform while creating the thumbnail. Writing an
      // upright orientation prevents a second device from rotating the pixels again.
      kCGImagePropertyOrientation: 1,
    ] as CFDictionary
    CGImageDestinationAddImage(destination, image, properties)
    guard CGImageDestinationFinalize(destination) else {
      throw SippedPhotoAssetError.couldNotEncodeJPEG
    }
    return output as Data
  }

  private static func integerProperty(_ value: Any?) -> Int? {
    if let number = value as? NSNumber {
      return number.intValue
    }
    return value as? Int
  }
}
