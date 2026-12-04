import CoreGraphics
import CoreText
import Foundation
import ImageIO

struct ResourceCatalog: Sendable {
    let root: URL
    static var bundled: ResourceCatalog { ResourceCatalog(root: Bundle.main.resourceURL!) }

    func resource(_ name: String, folder: String) throws -> URL {
        let filename = URL(fileURLWithPath: name).lastPathComponent
        guard filename == name, !name.isEmpty else { throw SemiError.invalid("资源只能使用文件名：\(name)") }
        let url = root.appendingPathComponent(folder, isDirectory: true).appendingPathComponent(filename)
        guard FileManager.default.fileExists(atPath: url.path) else { throw SemiError.invalid("缺少资源：\(folder)/\(name)") }
        return url
    }

    func logo(_ specification: String?, metadata: PhotoMetadata) throws -> Raster? {
        guard let filename = try logoFilename(specification, metadata: metadata) else { return nil }
        return try load(resource(filename, folder: "logos"))
    }

    func logoFilename(_ specification: String?, metadata: PhotoMetadata) throws -> String? {
        guard let specification, !specification.isEmpty, specification != "None" else { return nil }
        let folder = root.appendingPathComponent("logos", isDirectory: true)
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { ["png", "jpg", "jpeg"].contains($0.pathExtension.lowercased()) }.map(\.lastPathComponent).sorted()
        if specification == "auto" || specification.hasPrefix("auto:") {
            let explicit = specification.hasPrefix("auto:") ? String(specification.dropFirst(5)) : ""
            let brand = [explicit, metadata.values["Make"] ?? "", metadata.values["CameraModelName"] ?? "", "default"]
                .first { !$0.isEmpty }!.lowercased()
            // 顺序与修改版 _BRAND_LOGO_MAP 一致，只有资源确实存在时才使用。
            let aliases = [("apple", "apple.png"), ("canon", "canon.png"), ("dji", "DJI.jpg"),
                ("fuji", "fujifilm.png"), ("fujifilm", "fujifilm.png"), ("hasselblad", "hasselblad.png"),
                ("huawei", "xmage.png"), ("leica", "leica_logo.png"), ("nikon", "nikon.png"),
                ("olympus", "olympus_blue_gold.png"), ("om digital", "olympus_blue_gold.png"),
                ("panasonic", "panasonic.png"), ("pentax", "pentax.png"), ("ricoh", "ricoh.png"), ("sony", "sony.png")]
            if let match = aliases.first(where: { brand.contains($0.0) && files.contains($0.1) }) { return match.1 }
            return files.first { brand.contains(URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent.lowercased()) }
                ?? (files.contains("default.png") ? "default.png" : nil)
        }
        guard !specification.contains("/"), !specification.contains("\\"), specification != ".", specification != ".." else {
            throw SemiError.invalid("Logo 只能使用内置资源文件名。")
        }
        return files.contains(specification) ? specification : nil
    }

    func load(_ url: URL) throws -> Raster {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw SemiError.image("无法读取资源：\(url.lastPathComponent)")
        }
        return Raster(image: image)
    }
}

struct TextRenderer {
    let resources: ResourceCatalog
    let metadata: PhotoMetadata
    let theme: String
    let filename: String

    private static let pillowMetrics: [String: [String: Int]] = {
        guard let url = Bundle.main.url(forResource: "font-metrics", withExtension: "json", subdirectory: "Compatibility"),
              let data = try? Data(contentsOf: url),
              let values = try? JSONDecoder().decode([String: [String: Int]].self, from: data) else { return [:] }
        return values
    }()

    func render(_ segment: TextSegment, height: Int) throws -> Raster {
        let text = metadata.expand(segment.text ?? "", theme: theme, filename: filename)
        guard text.count <= 4096 else { throw SemiError.invalid("单段文字不能超过 4096 字。") }
        let color = try RGBA.parse(segment.color, fallback: .black)
        let fontName = segment.fontPath ?? "AlibabaPuHuiTi-2-45-Light.otf"
        let raw: Raster
        if fontName == "SpecialAlphabets P04 Regular.otf", text == "Z" {
            // 原版没有附带此字体，固定复用 Pillow 默认字体的实际字形。
            let glyph = try resources.load(resources.resource("pillow-default-Z.png", folder: "Compatibility"))
            raw = try Raster.canvas(width: glyph.width, height: glyph.height) { ctx in
                ctx.saveGState()
                ctx.translateBy(x: 0, y: CGFloat(glyph.height)); ctx.scaleBy(x: 1, y: -1)
                ctx.clip(to: CGRect(x: 0, y: 0, width: CGFloat(glyph.width), height: CGFloat(glyph.height)), mask: glyph.image)
                ctx.setFillColor(color.cgColor)
                ctx.fill(CGRect(x: 0, y: 0, width: CGFloat(glyph.width), height: CGFloat(glyph.height)))
                ctx.restoreGState()
            }
        } else {
            let url = try resources.resource(fontName, folder: "fonts")
            guard let provider = CGDataProvider(url: url as CFURL), let cgFont = CGFont(provider) else {
                throw SemiError.image("字体无法加载：\(fontName)")
            }
            let font = CTFontCreateWithGraphicsFont(cgFont, 512, nil, nil)
            let attributes: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): color.cgColor,
                NSAttributedString.Key(kCTLigatureAttributeName as String): 0
            ]
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text.isEmpty ? " " : text, attributes: attributes))
            let bounds = CTLineGetBoundsWithOptions(line, [.useGlyphPathBounds])
            let advance = CTLineGetTypographicBounds(line, nil, nil, nil)
            let ascent = Self.pillowMetrics[fontName]?["ascent"] ?? Int(ceil(CTFontGetAscent(font)))
            let descent = Self.pillowMetrics[fontName]?["descent"] ?? Int(ceil(CTFontGetDescent(font)))
            let width = max(1, Int(ceil(max(advance, Double(bounds.maxX)) - min(0, Double(bounds.minX)))))
            raw = try Raster.canvas(width: width, height: max(1, ascent + descent)) { ctx in
                ctx.saveGState()
                ctx.translateBy(x: 0, y: CGFloat(ascent)); ctx.scaleBy(x: 1, y: -1)
                ctx.textMatrix = .identity
                ctx.textPosition = .zero
                CTLineDraw(line, ctx)
                ctx.restoreGState()
            }
        }
        let trimmed = try raw.trimmed(top: segment.trim ?? false, bottom: segment.trim ?? false)
        let targetHeight = max(1, Int(Double(height) * ((segment.isBold ?? false) ? 1.13 : 1)))
        let targetWidth = max(1, Int(Double(trimmed.width) * Double(targetHeight) / Double(trimmed.height)))
        return try trimmed.resized(width: targetWidth, height: targetHeight)
    }
}
