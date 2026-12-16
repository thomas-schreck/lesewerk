import CoreGraphics
import Foundation
import ImageIO
import LesewerkCore
import Testing

/// Image decoding (#6) on hostile files: the checks must stop them before
/// or while ImageIO looks at them, without decoding huge bitmaps.
@Suite struct ImageDecoderTests {
    private static func encoded(_ type: String, width: Int, height: Int) -> Data {
        let ctx = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(red: 0.2, green: 0.5, blue: 0.8, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let out = NSMutableData()
        let dest = CGImageDestinationCreateWithData(out, type as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        #expect(CGImageDestinationFinalize(dest))
        return out as Data
    }

    private static func be(_ v: UInt32) -> [UInt8] { [24, 16, 8, 0].map { UInt8((v >> $0) & 0xFF) } }

    private static func chunk(_ type: String, _ body: [UInt8]) -> [UInt8] {
        var c: UInt32 = 0xFFFF_FFFF
        for b in Array(type.utf8) + body {
            c ^= UInt32(b)
            for _ in 0 ..< 8 { c = c & 1 != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        }
        return be(UInt32(body.count)) + Array(type.utf8) + body + be(~c)
    }

    private static let signature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]

    /// A PNG that only claims the given size: IHDR, no image data.
    private static func pngHeader(width: UInt32, height: UInt32) -> Data {
        Data(signature + chunk("IHDR", be(width) + be(height) + [8, 6, 0, 0, 0]))
    }

    /// A complete grayscale PNG of zeros: a few KB that decode to width x height bytes.
    private static func bomb(side: Int) throws -> Data {
        let raw = Data(count: side * (side + 1))  // each row: filter byte + pixels
        let deflated = try (raw as NSData).compressed(using: .zlib) as Data
        // Adler-32 of n zero bytes: a stays 1, b adds a once per byte.
        let adler = (UInt32(raw.count % 65521) << 16) | 1
        let zlib = [0x78, 0x9C] + [UInt8](deflated) + be(adler)
        let ihdr = be(UInt32(side)) + be(UInt32(side)) + [8, 0, 0, 0, 0]
        return Data(signature + chunk("IHDR", ihdr) + chunk("IDAT", zlib) + chunk("IEND", []))
    }

    @Test(arguments: ["public.png", "public.jpeg", "com.compuserve.gif"])
    func decodesSupportedFormats(type: String) throws {
        let decoded = try ImageDecoder.decode(Self.encoded(type, width: 30, height: 20)).get()
        #expect(decoded.size == CGSize(width: 30, height: 20))
        #expect(decoded.image.width == 30)
    }

    @Test func largeImagesAreDecodedScaledDown() throws {
        let decoded = try ImageDecoder.decode(Self.encoded("public.png", width: 5000, height: 100)).get()
        #expect(decoded.size.width == 5000)
        #expect(decoded.image.width == ImagePolicy.maxDecodedSide)
    }

    @Test func decompressionBombIsRefusedBeforeDecoding() throws {
        // Just under the limit (7000 x 7000 = 49 MP) decodes, scaled down; 8000 x 8000 does not.
        #expect(try ImageDecoder.decode(Self.bomb(side: 7000)).get().image.width == ImagePolicy.maxDecodedSide)
        let bomb = try Self.bomb(side: 8000)
        #expect(bomb.count < 200_000)
        let start = Date()
        #expect(ImageDecoder.decode(bomb).failure == .tooLarge)
        // Headers alone, also with sizes that overflow width * height.
        #expect(ImageDecoder.decode(Self.pngHeader(width: 100_000, height: 100_000)).failure != nil)
        #expect(ImageDecoder.decode(Self.pngHeader(width: 0x7FFF_FFFF, height: 0x7FFF_FFFF)).failure != nil)
        #expect(Date().timeIntervalSince(start) < 0.5)
    }

    @Test func otherFormatsAreRefused() {
        // TIFF, BMP, HEIC-like, SVG and PDF; also when the bytes start like a PNG but are not one.
        let tiff = Self.encoded("public.tiff", width: 4, height: 4)
        let bmp = Self.encoded("com.microsoft.bmp", width: 4, height: 4)
        for data in [tiff, bmp, Data("<svg xmlns='http://www.w3.org/2000/svg'/>".utf8), Data("%PDF-1.7\n".utf8)] {
            #expect(ImageDecoder.decode(data).failure == .unsupportedFormat)
        }
        let fakePNG = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) + tiff
        #expect(ImageDecoder.decode(fakePNG).failure != nil)
    }

    @Test func truncatedAndGarbageData() {
        let png = Self.encoded("public.png", width: 50, height: 50)
        for cut in [8, 20, 33, png.count / 2] {
            // Must not crash; a partial image may still decode.
            _ = ImageDecoder.decode(png.prefix(cut))
        }
        var rng = SystemRandomNumberGenerator()
        for _ in 0 ..< 200 {
            var bytes = [UInt8](png)
            for _ in 0 ..< 8 { bytes[Int.random(in: 8 ..< bytes.count, using: &rng)] = UInt8.random(in: 0 ... 255, using: &rng) }
            _ = ImageDecoder.decode(Data(bytes))
        }
    }

    @Test func files() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("lesewerk-img-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let ok = dir.appendingPathComponent("ok.png")
        try Self.encoded("public.png", width: 3, height: 3).write(to: ok)
        let big = dir.appendingPathComponent("big.png")
        try (Self.pngHeader(width: 10, height: 10) + Data(count: ImagePolicy.maxFileBytes)).write(to: big)
        #expect(ImageDecoder.decode(ok).success)
        #expect(ImageDecoder.decode(big).failure == .tooLarge)
        #expect(ImageDecoder.decode(dir).failure == .notAFile)
        #expect(ImageDecoder.decode(dir.appendingPathComponent("missing.png")).failure == .noAccess)
    }
}

/// Pixels cross from the decoder process to the app as plain bytes; the app
/// must not trust them.
@Suite struct BitmapTests {
    @Test func roundTrip() throws {
        let decoded = try ImageDecoder.decode(
            Data(
                base64Encoded:
                    "iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAYAAABytg0kAAAAFklEQVR4nGNgYPj/n4GBgYGJgYGBgQEAH/QD/b5dh2YAAAAASUVORK5CYII=")!
        ).get()
        let pixels = try #require(Bitmap.rgba(of: decoded.image))
        #expect(pixels.count == 2 * 2 * 4)
        #expect(Bitmap.image(rgba: pixels, width: 2, height: 2)?.width == 2)
    }

    @Test func hostileAnswersAreRefused() {
        let four = Data(count: 16)
        #expect(Bitmap.image(rgba: four, width: 2, height: 3) == nil)  // too few bytes
        #expect(Bitmap.image(rgba: four + Data(count: 1), width: 2, height: 2) == nil)  // too many
        #expect(Bitmap.image(rgba: four, width: 0, height: 4) == nil)
        #expect(Bitmap.image(rgba: four, width: -2, height: -2) == nil)
        #expect(Bitmap.image(rgba: Data(count: 4), width: ImagePolicy.maxDecodedSide + 1, height: 1) == nil)
        #expect(Bitmap.image(rgba: Data(), width: Int.max, height: 2) == nil)
    }
}

extension Result where Failure == ImageDecoder.Failure {
    fileprivate var failure: ImageDecoder.Failure? {
        if case .failure(let f) = self { return f }
        return nil
    }

    fileprivate var success: Bool { failure == nil }
}
