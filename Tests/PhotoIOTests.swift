import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import SemiUtils

@MainActor final class PhotoIOTests: XCTestCase {
    func testOrientationIsAppliedOnce() async throws {
        let input = Bundle(for: Self.self).resourceURL!.appendingPathComponent("Fixtures/rotated.jpg")
        let blank = TemplateDocument(schemaVersion: 1, id: "test", name: "test", nodes: [])
        let image = try await PhotoWorker().render(url: input, template: blank, theme: "", filename: "", preview: false)
        XCTAssertEqual(image.width, 600)
        XCTAssertEqual(image.height, 900)
    }

    func testOutputDoesNotCopyOriginalEXIFOrGPS() async throws {
        let input = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("jpg")
        let raster = try Raster.canvas(width: 32, height: 20, color: .white)
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(input as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, raster.image, [
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2026:12:02 10:00:00", kCGImagePropertyExifFNumber: 4],
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 22.3, kCGImagePropertyGPSLatitudeRef: "N"]
        ] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        defer { try? FileManager.default.removeItem(at: input) }
        let blank = TemplateDocument(schemaVersion: 1, id: "test", name: "test", nodes: [])
        let output = try await PhotoWorker().export(url: input, template: blank, theme: "", filename: "", quality: 60)
        defer { try? FileManager.default.removeItem(at: output) }
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(output as CFURL, nil))
        let properties = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        XCTAssertNil(properties[kCGImagePropertyGPSDictionary])
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
        XCTAssertNil(exif?[kCGImagePropertyExifDateTimeOriginal])
        XCTAssertNil(exif?[kCGImagePropertyExifFNumber])
    }
}
