import CoreImage
import ImageIO
import UIKit
import XCTest
@testable import SemiUtils

struct FixtureManifest: Decodable {
    let cases: [FixtureCase]
    let textProbes: [TextProbe]
}
struct TextProbe: Decodable {
    let text: String, file: String
    let fontPath: String?
    let height: Int, expectedWidth: Int, expectedHeight: Int
    let trim: Bool, isBold: Bool, hasInk: Bool
}
struct FixtureCase: Decodable {
    let id: String, source: String, theme: String
    let rawWidth: Int, rawHeight: Int
    let orientation: Int32
    let metadata: [String: String]
    let outputs: [String: FixtureOutput]
}
struct FixtureOutput: Decodable {
    let file: String
    let width: Int, height: Int
}

final class RenderingTests: XCTestCase {
    private var fixtures: URL { Bundle(for: Self.self).resourceURL!.appendingPathComponent("Fixtures") }
    private var ciContext: CIContext { CIContext(options: [.workingColorSpace: Raster.colorSpace, .outputColorSpace: Raster.colorSpace]) }

    @MainActor
    func testVisualEditorNoOpKeepsEveryBuiltinPixelIdentical() throws {
        let source = try Raster.canvas(width: 360, height: 240, color: .white)
        let metadata = PhotoMetadata(rawWidth: 360, rawHeight: 240, values: [
            "Make": "SONY", "CameraModelName": "ZV-E10", "LensModel": "Viltrox 9mm F2.8 E",
            "FocalLength": "9", "FocalLengthIn35mmFormat": "13.0 mm", "FNumber": "8",
            "ShutterSpeed": "1/160", "ISO": "125", "DateTimeOriginal": "2026-12-01 12:50:45"
        ])
        let context = RenderContext(source: source, metadata: metadata, scale: 1, theme: "旅途", filename: "DSC03223",
                                    resources: .bundled, ciContext: ciContext)
        let files = try FileManager.default.contentsOfDirectory(at: Bundle.main.resourceURL!.appendingPathComponent("Templates"),
                                                               includingPropertiesForKeys: nil).filter { $0.pathExtension == "json" }
        XCTAssertEqual(files.count, 8)
        for file in files {
            try autoreleasepool {
                let bytes = try Data(contentsOf: file)
                let before = try TemplateDocument.decode(bytes)
                let draft = try TemplateEditorDraft(data: bytes)
                let after = try TemplateDocument.decode(draft.dataForSaving())
                XCTAssertEqual(try before.encoded(), try after.encoded(), file.lastPathComponent)
                let first = try PipelineRenderer(context: context).render(before.nodes)
                let second = try PipelineRenderer(context: context).render(after.nodes)
                XCTAssertEqual(first.width, second.width, file.lastPathComponent)
                XCTAssertEqual(first.height, second.height, file.lastPathComponent)
                XCTAssertEqual(first.rgbaBytes(), second.rgbaBytes(), "无编辑保存不得改变任何像素：\(file.lastPathComponent)")
            }
        }
    }

    func testAllSevenTemplatesAgainstOriginalOnFourInputs() throws {
        let decoder = JSONDecoder(); decoder.keyDecodingStrategy = .convertFromSnakeCase
        let manifest = try decoder.decode(FixtureManifest.self, from: Data(contentsOf: fixtures.appendingPathComponent("manifest.json")))
        for fixture in manifest.cases {
            let source = try ResourceCatalog.bundled.load(fixtures.appendingPathComponent(fixture.source))
            let oriented = CIImage(cgImage: source.image).oriented(forExifOrientation: fixture.orientation)
            let image = Raster(image: try XCTUnwrap(ciContext.createCGImage(oriented, from: oriented.extent)))
            let metadata = PhotoMetadata(rawWidth: fixture.rawWidth, rawHeight: fixture.rawHeight,
                                         orientation: fixture.orientation, values: fixture.metadata)
            let context = RenderContext(source: image, metadata: metadata, scale: 1, theme: fixture.theme,
                                        filename: fixture.id, resources: .bundled, ciContext: ciContext)
            for (identifier, expected) in fixture.outputs.sorted(by: { $0.key < $1.key }) {
                try autoreleasepool {
                    let templateURL = Bundle.main.resourceURL!.appendingPathComponent("Templates/\(identifier).json")
                    let template = try TemplateDocument.decode(Data(contentsOf: templateURL))
                    let result = try PipelineRenderer(context: context).render(template.nodes)
                    XCTAssertEqual(result.width, expected.width, "\(fixture.id)/\(identifier) width")
                    XCTAssertEqual(result.height, expected.height, "\(fixture.id)/\(identifier) height")
                    guard result.width == expected.width, result.height == expected.height else { return }
                    let golden = try ResourceCatalog.bundled.load(fixtures.appendingPathComponent(expected.file))
                    // 缩成相同尺寸后比较 RGB；阈值涵盖原生栅格化差异，但拒绝空白、翻转和显著错位。
                    let w = 450, h = max(1, Int(Double(result.height)*450/Double(result.width)))
                    let actual = try result.resized(width: w, height: h).rgbaBytes()
                    let reference = try golden.resized(width: w, height: h).rgbaBytes()
                    var difference = 0.0
                    for index in stride(from: 0, to: actual.count, by: 4) {
                        for c in 0..<3 { difference += abs(Double(actual[index+c])-Double(reference[index+c])) }
                    }
                    let mean = difference / Double(w*h*3*255)
                    let attachment = XCTAttachment(image: UIImage(cgImage: result.image))
                    attachment.name = "\(fixture.id)-\(identifier)-native-mae-\(String(format: "%.4f", mean))"
                    attachment.lifetime = .keepAlways; add(attachment)
                    let goldenAttachment = XCTAttachment(contentsOfFile: fixtures.appendingPathComponent(expected.file))
                    goldenAttachment.name = "\(fixture.id)-\(identifier)-original"; goldenAttachment.lifetime = .keepAlways
                    add(goldenAttachment)
                    XCTAssertLessThan(mean, 0.045, "\(fixture.id)/\(identifier) 与原版差异过大，检查附件。")
                    // 单独比较底栏，防止大面积原照片掩盖文字和 Logo 的错位。
                    if template.nodes.contains(where: { $0.processorName == .watermark }) {
                        let top = max(0, min(result.height - 1, context.source.height))
                        let footerHeight = result.height - top
                        let actualFooter = try result.cropped(x: 0, y: top, width: result.width, height: footerHeight).rgbaBytes()
                        let expectedFooter = try golden.cropped(x: 0, y: top, width: result.width, height: footerHeight).rgbaBytes()
                        var footerDifference = 0.0
                        for index in stride(from: 0, to: actualFooter.count, by: 4) {
                            for channel in 0..<3 { footerDifference += abs(Double(actualFooter[index + channel]) - Double(expectedFooter[index + channel])) }
                        }
                        let footerMean = footerDifference / Double(result.width * footerHeight * 3 * 255)
                        XCTAssertLessThan(footerMean, 0.08, "\(fixture.id)/\(identifier) 底栏差异过大，不能仅凭整图均值通过。")
                    }
                }
            }
        }
    }

    func testCanvasCoordinatesAndCrop() throws {
        let pixels: [UInt8] = [255,0,0,255, 0,255,0,255, 0,0,255,255, 255,255,255,255]
        let image = try Raster.fromRGBA(pixels, width: 2, height: 2)
        let rendered = try Raster.canvas(width: 2, height: 2) { image.draw(in: $0) }
        XCTAssertEqual(rendered.rgbaBytes(), pixels, "绘制不得翻转像素行。")
        XCTAssertEqual(try rendered.cropped(x: 0, y: 1, width: 1, height: 1).rgbaBytes(), [0,0,255,255])
    }

    func testReferenceFrameAddsBalancedWhiteMarginsAndStyledMetadata() throws {
        let source = try Raster.canvas(width: 900, height: 600, color: .black)
        let metadata = PhotoMetadata(rawWidth: 900, rawHeight: 600, values: [
            "CameraModelName": "SONY ZV-E10", "LensModel": "Viltrox 9mm F2.8 E", "FocalLength": "9",
            "FNumber": "8", "ShutterSpeed": "1/160", "ISO": "125", "DateTimeOriginal": "2026-12-01 12:50:45"
        ])
        let context = RenderContext(source: source, metadata: metadata, scale: 1, theme: "", filename: "DSC03223",
                                    resources: .bundled, ciContext: ciContext)
        let url = Bundle.main.resourceURL!.appendingPathComponent("Templates/reference_frame.json")
        let template = try TemplateDocument.decode(Data(contentsOf: url))
        let output = try PipelineRenderer(context: context).render(template.nodes)
        XCTAssertEqual(output.width, 938) // 2.2% left/right margins, rounded from the original dimensions.
        XCTAssertEqual(output.height, 707)
        XCTAssertEqual(metadata.expand("${parametersStyled}|${dateOnly}", theme: "", filename: ""),
                       "9mm f/8.0 1/160 ISO125|2026-12-01")
    }

    func testOriginalFontSizesAndWhitespace() throws {
        let decoder = JSONDecoder(); decoder.keyDecodingStrategy = .convertFromSnakeCase
        let manifest = try decoder.decode(FixtureManifest.self, from: Data(contentsOf: fixtures.appendingPathComponent("manifest.json")))
        let renderer = TextRenderer(resources: .bundled, metadata: PhotoMetadata(rawWidth: 900, rawHeight: 600, values: [:]), theme: "", filename: "")
        for probe in manifest.textProbes {
            let raster = try renderer.render(TextSegment(text: probe.text, fontPath: probe.fontPath, color: "white", isBold: probe.isBold, trim: probe.trim), height: probe.height)
            XCTAssertEqual(raster.height, probe.expectedHeight, probe.file)
            XCTAssertLessThanOrEqual(abs(raster.width - probe.expectedWidth), max(3, Int(Double(probe.expectedWidth) * 0.03)), probe.file)
            let pixels = raster.rgbaBytes()
            let hasInk = stride(from: 3, to: pixels.count, by: 4).contains { pixels[$0] > 0 }
            XCTAssertEqual(hasInk, probe.hasInk, probe.file)
        }
    }

    func testImplicitMergeRetainsInputAndOffsets() throws {
        let image = try Raster.canvas(width: 12, height: 8, color: .white)
        let context = RenderContext(source: image, metadata: PhotoMetadata(rawWidth: 12, rawHeight: 8, values: [:]),
                                    scale: 1, theme: "", filename: "", resources: .bundled, ciContext: ciContext)
        let json = """
        {"schema_version":1,"id":"test","name":"test","nodes":[
          {"processor_name":"solid_color","width":2,"height":2,"color":"red"},
          {"processor_name":"alignment","horizontal_alignment":"right","vertical_alignment":"bottom","offsets":[[0,0],[1,1]]}
        ]}
        """
        let result = try PipelineRenderer(context: context).render(TemplateDocument.decode(Data(json.utf8)).nodes)
        XCTAssertEqual(result.width, 12); XCTAssertEqual(result.height, 8)
        let bytes = result.rgbaBytes()
        XCTAssertEqual(Array(bytes[(5*12+9)*4..<(5*12+9)*4+3]), [255,0,0])
        XCTAssertEqual(Array(bytes[(7*12+11)*4..<(7*12+11)*4+3]), [255,255,255])
    }

    func testLargeCanvasFailsBeforeAllocation() {
        XCTAssertThrowsError(try Raster.canvas(width: 100_000, height: 100_000))
    }
}
