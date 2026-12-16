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

    public enum Failure: String, Error, Equatable, Sendable {
        /// Missing, or the sandbox does not allow reading it.
        case noAccess
        case notAFile
        case tooLarge
        case unsupportedFormat
        case unreadable
        /// The decoder process crashed, did not answer in time or sent
        /// something that is not a valid bitmap.
        case decoderFailed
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

/// The interface of the image decoder service (LesewerkImageDecoder): the
/// app sends the file's bytes, the service answers with RGBA pixels, the
/// pixel size of the bitmap and of the original, or a Failure raw value.
@objc public protocol ImageDecodingService {
    func decode(_ data: Data, reply: @escaping (Data?, Int, Int, Int, Int, String?) -> Void)
}

/// Bitmaps as they cross the process boundary: 8-bit RGBA, premultiplied,
/// sRGB, rows without padding.
public enum Bitmap {
    private static let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue

    public static func rgba(of image: CGImage) -> Data? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0, width <= ImagePolicy.maxDecodedSide, height <= ImagePolicy.maxDecodedSide,
            let space = CGColorSpace(name: CGColorSpace.sRGB)
        else { return nil }
        var data = Data(count: width * height * 4)
        let drawn = data.withUnsafeMutableBytes { buffer -> Bool in
            guard
                let ctx = CGContext(
                    data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                    space: space, bitmapInfo: bitmapInfo)
            else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? data : nil
    }

    /// The image for pixels from the decoder process, which is not trusted:
    /// the size must be within the limits and match the byte count exactly.
    public static func image(rgba data: Data, width: Int, height: Int) -> CGImage? {
        guard width > 0, height > 0, width <= ImagePolicy.maxDecodedSide, height <= ImagePolicy.maxDecodedSide,
            data.count == width * height * 4,
            let space = CGColorSpace(name: CGColorSpace.sRGB),
            let provider = CGDataProvider(data: data as CFData)
        else { return nil }
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
            bitmapInfo: CGBitmapInfo(rawValue: bitmapInfo), provider: provider, decode: nil, shouldInterpolate: true,
            intent: .defaultIntent)
    }
}
