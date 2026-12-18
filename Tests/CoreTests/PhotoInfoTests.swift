import XCTest
import ImageIO
import UniformTypeIdentifiers
@testable import Core

final class PhotoInfoTests: XCTestCase {
    func testEmbeddedPhotoMetadata() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
        defer { try? FileManager.default.removeItem(at: file) }
        let target = try XCTUnwrap(CGImageDestinationCreateWithURL(file as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        let ctx = try XCTUnwrap(CGContext(data: nil, width: 32, height: 20, bitsPerComponent: 8, bytesPerRow: 0,
                                         space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let exif: [CFString: Any] = [kCGImagePropertyExifISOSpeedRatings: [400],
            kCGImagePropertyExifFNumber: 2.8, kCGImagePropertyExifFocalLength: 50,
            kCGImagePropertyExifExposureTime: 0.004, kCGImagePropertyExifLensModel: "Prime 50",
            kCGImagePropertyExifDateTimeOriginal: "2026:03:25 11:09:10"]
        let tiff = [kCGImagePropertyTIFFMake: "AW", kCGImagePropertyTIFFModel: "AW Test"]
        let metadata: [CFString: Any] = [kCGImagePropertyExifDictionary: exif, kCGImagePropertyTIFFDictionary: tiff,
                                         kCGImagePropertyOrientation: 6]
        CGImageDestinationAddImage(target, try XCTUnwrap(ctx.makeImage()), metadata as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(target))
        let info = try XCTUnwrap(PhotoInfo.read(file))
        XCTAssertEqual(info.settings, ["50 mm", "ƒ/2,8", "1/250 s", "ISO 400"])
        XCTAssertEqual(info.camera, "AW Test")
        XCTAssertEqual(info.lens, "Prime 50")
        XCTAssertEqual(info.dimensions, "20 × 32 px")
        XCTAssertEqual(info.captured, "25.03.2026 11:09:10")
    }

    func testMissingMetadata() {
        XCTAssertNil(PhotoInfo([kCGImagePropertyPixelWidth: 100]))
        XCTAssertNil(PhotoInfo.read(URL(fileURLWithPath: "/tmp/example.txt")))
    }
}
