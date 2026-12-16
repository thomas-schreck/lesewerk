import CoreGraphics
import Foundation
import ImageIO

/// Reads and decodes a local image with the checks of ImagePolicy before
/// ImageIO sees the data: regular file, file size, format by signature,
/// the type ImageIO detects, and the pixel count before decoding. Decodes
/// scaled down to ImagePolicy.maxDecodedSide, so memory stays bounded.
public enum ImageDecoder {
    public struct Decoded: @unchecked Sendable {
        public let image: CGImage
        /// The original size in pixels; the image may be smaller.
        public let size: CGSize
    }

    public enum Failure: Error, Equatable, Sendable {
        /// Missing, or the sandbox does not allow reading it.
        case noAccess
        case notAFile
        case tooLarge
        case unsupportedFormat
        case unreadable
    }

    public static func decode(_ url: URL) -> Result<Decoded, Failure> {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else { return .failure(.noAccess) }
        guard attributes[.type] as? FileAttributeType == .typeRegular else { return .failure(.notAFile) }
        guard ((attributes[.size] as? NSNumber)?.intValue ?? 0) <= ImagePolicy.maxFileBytes else { return .failure(.tooLarge) }
        guard let data = try? Data(contentsOf: url) else { return .failure(.noAccess) }
        return decode(data)
    }

    public static func decode(_ data: Data) -> Result<Decoded, Failure> {
        guard data.count <= ImagePolicy.maxFileBytes else { return .failure(.tooLarge) }
        guard let format = ImagePolicy.format(of: data) else { return .failure(.unsupportedFormat) }
        let options = [kCGImageSourceShouldCache: false, kCGImageSourceTypeIdentifierHint: format.typeIdentifier] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options),
            CGImageSourceGetType(source) as String? == format.typeIdentifier
        else { return .failure(.unsupportedFormat) }
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, options) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int,
            let height = properties[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0
        else { return .failure(.unreadable) }
        let (pixels, overflow) = width.multipliedReportingOverflow(by: height)
        guard !overflow, pixels <= ImagePolicy.maxPixels else { return .failure(.tooLarge) }
        let thumbnail =
            [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: min(max(width, height), ImagePolicy.maxDecodedSide),
            ] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnail) else { return .failure(.unreadable) }
        return .success(Decoded(image: image, size: CGSize(width: width, height: height)))
    }
}
