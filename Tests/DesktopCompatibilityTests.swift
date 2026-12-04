import CoreImage
import ImageIO
import XCTest
@testable import SemiUtils

final class DesktopCompatibilityTests: XCTestCase {
    struct Manifest: Decodable {
        struct Case: Decodable { let id: String; let input: WatermarkGeometry.Input; let expected: WatermarkGeometry.Output }
        struct Brand: Decodable { let fields: [String: String]; let expected: String? }
        let cases: [Case]
        let brands: [Brand]
    }

    private func manifest() throws -> Manifest {
        let url = Bundle(for: Self.self).resourceURL!.appendingPathComponent("Fixtures/desktop-layout.json")
        let decoder = JSONDecoder(); decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Manifest.self, from: Data(contentsOf: url))
    }

    func testAllWatermarkPositionsMatchModifiedDesktopPasteCalls() throws {
        for fixture in try manifest().cases {
            XCTAssertEqual(WatermarkGeometry.resolve(fixture.input), fixture.expected, fixture.id)
        }
    }

    func testAutomaticBrandAliasesAndModelFallbackMatchDesktop() throws {
        for fixture in try manifest().brands {
            let metadata = PhotoMetadata(rawWidth: 900, rawHeight: 600, values: fixture.fields)
            XCTAssertEqual(try ResourceCatalog.bundled.logoFilename("auto", metadata: metadata), fixture.expected, "\(fixture.fields)")
        }
        let metadata = PhotoMetadata(rawWidth: 1, rawHeight: 1, values: [:])
        XCTAssertNil(try ResourceCatalog.bundled.logo("None", metadata: metadata))
        XCTAssertNil(try ResourceCatalog.bundled.logo("missing.png", metadata: metadata))
        XCTAssertThrowsError(try ResourceCatalog.bundled.logo("../sony.png", metadata: metadata))
    }

    func testDesktopFormattingAndMissingEXIFFallbacks() {
        XCTAssertEqual(DesktopMetadataFormat.focal("9.0 mm (35 mm equivalent: 13 mm)"), "9mm")
        XCTAssertEqual(DesktopMetadataFormat.focal("24.50 mm"), "24.5mm")
        XCTAssertEqual(DesktopMetadataFormat.aperture(" F/ 2.8 "), "f/2.8")
        XCTAssertEqual(DesktopMetadataFormat.aperture("4"), "f/4")
        XCTAssertEqual(DesktopMetadataFormat.shutter(" 1/4 sS "), "1/4")
        XCTAssertEqual(PhotoMetadata.shutter(0.25), "1/4")
        XCTAssertEqual(DesktopMetadataFormat.date(" 2026:12:01 10:00:00 "), "2026-12-01")
        let empty = PhotoMetadata(rawWidth: 900, rawHeight: 600, values: [:])
        XCTAssertEqual(empty.expand("${desktopLens}|${desktopCamera}|${desktopParameters}|${desktopDate}", theme: "", filename: ""),
                       "-|-|- f/- - ISO0|-")
        let fallback = PhotoMetadata(rawWidth: 900, rawHeight: 600, values: [
            "Model": "SONY_A7", "Lens": "24mm", "FocalLength": "9.0 mm", "FocalLengthIn35mmFormat": "13.0 mm",
            "FNumber": "8.0", "ExposureTime": "1/160", "ISO": "125", "CreateDate": "2026:12:01"
        ])
        XCTAssertEqual(fallback.expand("${desktopLens}|${desktopCamera}|${desktopParameters}|${desktopDate}", theme: "", filename: ""),
                       "24mm|SONYA7|9mm f/8.0 1/160 ISO125|2026-12-01")
    }

    func testAllRotatedOrientationsUseCorrectedTemplateDimensions() throws {
        let image = try Raster.canvas(width: 90, height: 60)
        for orientation in Int32(1)...Int32(8) {
            let metadata = PhotoMetadata(rawWidth: 900, rawHeight: 600, orientation: orientation, values: [:])
            let context = RenderContext(source: image, metadata: metadata, scale: 0.1, theme: "", filename: "",
                                        resources: .bundled, ciContext: CIContext())
            XCTAssertEqual(context.dimension(.vw(10)), orientation >= 5 ? 6 : 9)
            XCTAssertEqual(context.dimension(.vh(10)), orientation >= 5 ? 9 : 6)
        }
    }

    func testZeroRadiusKeepsOriginalPixelsAndAlpha() throws {
        let image = try Raster.fromRGBA([255, 0, 0, 255, 0, 255, 0, 127], width: 2, height: 1)
        let context = RenderContext(source: image, metadata: PhotoMetadata(rawWidth: 2, rawHeight: 1, values: [:]),
                                    scale: 1, theme: "", filename: "", resources: .bundled, ciContext: CIContext())
        var node = RenderNode(processorName: .roundedCorner); node.borderRadius = .pixels(0)
        let result = try PipelineRenderer(context: context).render([node])
        XCTAssertEqual(result.rgbaBytes(), image.rgbaBytes())
    }

    func testMigrationPreservesEveryUserChangeAndUnknownField() throws {
        let url = Bundle.main.resourceURL!.appendingPathComponent("Compatibility/previous-factory-templates.json")
        let previous = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: url))
        for (id, text) in previous {
            let bytes = Data(text.utf8)
            XCTAssertTrue(BuiltinTemplateMigration.shouldUpgrade(bytes, id: id, previousFactories: previous))
            let reencoded = try TemplateDocument.decode(bytes).encoded()
            XCTAssertTrue(BuiltinTemplateMigration.shouldUpgrade(reencoded, id: id, previousFactories: previous))
            var changed = try TemplateJSON(data: bytes)
            try changed.set(.string("用户名称"), at: [.key("name")])
            XCTAssertFalse(BuiltinTemplateMigration.shouldUpgrade(changed.data, id: id, previousFactories: previous))
            var extended = try TemplateJSON(data: bytes)
            try extended.set(.number("123456789012345678901234567890"), at: [.key("unknown")])
            XCTAssertFalse(BuiltinTemplateMigration.shouldUpgrade(extended.data, id: id, previousFactories: previous))
        }
        let tinyChange = Data(#"{"nodes":[{"logo_scale":0.9000000000000000000000000000000000000000000000000001}]}"#.utf8)
        let factory = ["tiny": #"{"nodes":[{"logo_scale":0.9}]}"#]
        XCTAssertFalse(BuiltinTemplateMigration.shouldUpgrade(tinyChange, id: "tiny", previousFactories: factory))
    }

    @MainActor func testStoredOldFactoryUpgradesWithBackupAndPreservesCustomOverrides() throws {
        let builtin = Bundle.main.resourceURL!.appendingPathComponent("Templates")
        let previousURL = Bundle.main.resourceURL!.appendingPathComponent("Compatibility/previous-factory-templates.json")
        let previous = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: previousURL))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let old = Data(try XCTUnwrap(previous["standard"]).utf8)
        try old.write(to: directory.appendingPathComponent("standard.json"))
        var custom = try TemplateJSON(data: Data(try XCTUnwrap(previous["standard_shadow"]).utf8))
        try custom.set(.string("保留用户修改"), at: [.key("name")])
        try custom.data.write(to: directory.appendingPathComponent("standard_shadow.json"))
        let store = TemplateStore(directory: directory, builtinDirectory: builtin)
        XCTAssertNil(store.error)
        XCTAssertEqual(try store.editingData(for: XCTUnwrap(store.template(id: "standard"))),
                       try Data(contentsOf: builtin.appendingPathComponent("standard.json")))
        XCTAssertEqual(try Data(contentsOf: directory.appendingPathComponent("BeforeDesktopMigration/standard.json")), old)
        XCTAssertEqual(try store.editingData(for: XCTUnwrap(store.template(id: "standard_shadow"))), custom.data)
    }

    @MainActor func testFailedUpgradeKeepsSavedTemplateAndExistingBackups() throws {
        let builtin = Bundle.main.resourceURL!.appendingPathComponent("Templates")
        let previousURL = Bundle.main.resourceURL!.appendingPathComponent("Compatibility/previous-factory-templates.json")
        let previous = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: previousURL))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let old = Data(try XCTUnwrap(previous["standard"]).utf8)
        let override = directory.appendingPathComponent("standard.json")
        try old.write(to: override)
        let backupDirectory = directory.appendingPathComponent("BeforeDesktopMigration")
        // 普通文件占据目录路径，稳定模拟备份失败，不依赖文件权限或磁盘状态。
        try Data("obstruction".utf8).write(to: backupDirectory)
        let failed = TemplateStore(directory: directory, builtinDirectory: builtin)
        XCTAssertNotNil(failed.error)
        XCTAssertEqual(try failed.editingData(for: XCTUnwrap(failed.template(id: "standard"))), old)
        XCTAssertEqual(try Data(contentsOf: override), old)
        try FileManager.default.removeItem(at: backupDirectory)
        try FileManager.default.createDirectory(at: backupDirectory, withIntermediateDirectories: true)
        let previousBackup = Data("earlier backup".utf8)
        try previousBackup.write(to: backupDirectory.appendingPathComponent("standard.json"))
        let upgraded = TemplateStore(directory: directory, builtinDirectory: builtin)
        XCTAssertNil(upgraded.error)
        XCTAssertEqual(try Data(contentsOf: backupDirectory.appendingPathComponent("standard.json")), previousBackup)
        let backups = try FileManager.default.contentsOfDirectory(at: backupDirectory, includingPropertiesForKeys: nil)
        XCTAssertEqual(backups.count, 2)
        XCTAssertTrue(try backups.contains { try Data(contentsOf: $0) == old })
        XCTAssertEqual(try upgraded.editingData(for: XCTUnwrap(upgraded.template(id: "standard"))),
                       try Data(contentsOf: builtin.appendingPathComponent("standard.json")))
    }
}
