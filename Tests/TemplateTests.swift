import XCTest
@testable import SemiUtils

final class TemplateTests: XCTestCase {
    func testDimensionUsesRawPixelsAndPreviewScale() throws {
        let value = try JSONDecoder().decode(Dimension.self, from: Data("{\"min\":[{\"vw\":2},{\"vh\":2}]}".utf8))
        XCTAssertEqual(value.resolve(width: 900, height: 600), 12)
        XCTAssertEqual(value.resolve(width: 900, height: 600, scale: 0.5), 6)
        XCTAssertEqual(Dimension.pixels(100).resolve(width: 900, height: 600, scale: 0.5), 50)
        XCTAssertEqual(Dimension.vh(-3).resolve(width: 900, height: 600), -18)
    }

    func testInvalidGraphIsRejected() {
        let source = """
        {"schema_version":1,"id":"test","name":"test","nodes":[{"processor_name":"alignment","select":[1]}]}
        """
        XCTAssertThrowsError(try TemplateDocument.decode(Data(source.utf8)))
        let unsafe = source.replacingOccurrences(of: "\"test\"", with: "\"../outside\"")
        XCTAssertThrowsError(try TemplateDocument.decode(Data(unsafe.utf8)))
    }

    func testAllBundledTemplatesDecodeAndRoundTrip() throws {
        let folder = Bundle.main.resourceURL!.appendingPathComponent("Templates")
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "json" }
        XCTAssertEqual(files.count, 7)
        for file in files {
            let original = try TemplateDocument.decode(Data(contentsOf: file))
            let decoded = try TemplateDocument.decode(original.encoded())
            XCTAssertEqual(decoded.id, original.id)
            XCTAssertEqual(decoded.nodes.count, original.nodes.count)
            XCTAssertEqual(decoded.needsTheme, original.id == "folder_timestamp")
        }
    }

    func testEmptyTemplateIsAnIdentity() throws {
        let source = """
        {"schema_version":1,"id":"blank","name":"空白","nodes":[]}
        """
        let document = try TemplateDocument.decode(Data(source.utf8))
        XCTAssertTrue(document.nodes.isEmpty)
    }
}
