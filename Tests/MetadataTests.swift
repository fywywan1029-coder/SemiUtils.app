import ImageIO
import XCTest
@testable import SemiUtils

final class MetadataTests: XCTestCase {
    func testMetadataNumericEdgeCasesDoNotCrashOrAddFractional35mmDigits() {
        let metadata = PhotoMetadata(properties: [kCGImagePropertyExifDictionary: [
            kCGImagePropertyExifFocalLenIn35mmFilm: NSNumber(value: 50.0)
        ]])
        XCTAssertEqual(metadata.values["FocalLengthIn35mmFormat"], "50 mm")
        XCTAssertEqual(PhotoMetadata.shutter(Double.leastNonzeroMagnitude), "-")
        XCTAssertEqual(PhotoMetadata.shutter(0), "-")
        XCTAssertEqual(PhotoMetadata.shutter(.infinity), "-")
        XCTAssertEqual(PhotoMetadata.shutter(0.004), "1/250")
    }

    func testImageIOMetadataFormatting() {
        let metadata = PhotoMetadata(properties: [
            kCGImagePropertyPixelWidth: 6000, kCGImagePropertyPixelHeight: 4000, kCGImagePropertyOrientation: 6,
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFMake: "NIKON CORPORATION", kCGImagePropertyTIFFModel: "NIKON Z_6_2"],
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifFocalLenIn35mmFilm: 50,
                                           kCGImagePropertyExifFocalLength: 9,
                                           kCGImagePropertyExifFNumber: 4, kCGImagePropertyExifExposureTime: 0.004,
                                           kCGImagePropertyExifISOSpeedRatings: [100],
                                           kCGImagePropertyExifDateTimeOriginal: "2026:12:02 10:24:36"]
        ])
        XCTAssertEqual(metadata.rawWidth, 6000)
        XCTAssertEqual(metadata.orientation, 6)
        XCTAssertEqual(metadata.expand("${parametersStyled}|${dateOnly}", theme: "", filename: ""),
                       "9mm f/4.0 1/250 ISO100|2026-12-02")
        XCTAssertEqual(metadata.expand("${camera} | ${parameters} | ${date}", theme: "", filename: ""),
                       "NIKON Z62 | 50mm f/4.0 1/250s ISO100 | 2026-12-02 10:24")
        XCTAssertEqual(metadata.orientedWidth, 4000)
        XCTAssertEqual(metadata.orientedHeight, 6000)
        XCTAssertEqual(metadata.values["ImageWidth"], "4000")
        XCTAssertEqual(metadata.expand("${desktopParameters}|${desktopDate}", theme: "", filename: ""),
                       "9mm f/4.0 1/250 ISO100|2026-12-02")
    }

    func testAPEXFallbackAndMissingFields() {
        let metadata = PhotoMetadata(properties: [kCGImagePropertyExifDictionary: [
            kCGImagePropertyExifApertureValue: 4, kCGImagePropertyExifShutterSpeedValue: 8
        ]])
        XCTAssertEqual(metadata.values["FNumber"], "4.0")
        XCTAssertEqual(metadata.values["ShutterSpeedValue"], "1/256")
        XCTAssertEqual(metadata.expand("${date}|${lens}|${camera}", theme: "", filename: ""), "0|-|-")
        XCTAssertEqual(metadata.expand("${parameters}", theme: "", filename: ""), " f/4.0 1/256s ISO0")
    }

    func testThemeIsNeverInterpretedTwice() {
        let metadata = PhotoMetadata(rawWidth: 100, rawHeight: 200, values: ["ISO": "100"])
        XCTAssertEqual(metadata.expand("${theme}", theme: "${exif:ISO}", filename: ""), "${exif:ISO}")
        XCTAssertEqual(metadata.expand("${exif:ISO}", theme: "", filename: ""), "100")
    }

    func testNikonPartitionMatchesFirstZ() {
        let metadata = PhotoMetadata(rawWidth: 1, rawHeight: 1, values: ["CameraModelName": "NIKON Z_6_Z"])
        XCTAssertEqual(metadata.expand("${modelBeforeZ}|${modelAfterZ}", theme: "", filename: ""), "NIKON |6Z")
    }
}
