import CoreGraphics
import CoreImage
import Foundation
import ImageIO

/// CGImage 不可变，可在渲染 actor 与主线程之间传递。
struct Raster: @unchecked Sendable {
    let image: CGImage
    var width: Int { image.width }
    var height: Int { image.height }

    static var colorSpace: CGColorSpace { CGColorSpace(name: CGColorSpace.sRGB)! }

    static func canvas(width: Int, height: Int, color: RGBA = .clear,
                       draw: (CGContext) throws -> Void = { _ in }) throws -> Raster {
        try validateSize(width: width, height: height)
        guard let context = CGContext(data: nil, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: colorSpace,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw SemiError.image("无法分配图像内存。")
        }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        context.setFillColor(color.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
        context.interpolationQuality = .high
        try draw(context)
        guard let image = context.makeImage() else { throw SemiError.image("无法生成图像。") }
        return Raster(image: image)
    }

    static func validateSize(width: Int, height: Int) throws {
        // 单个画布最多约 320 MB；大图失败时明确报错，不静默缩小导出图。
        guard width > 0, height > 0, width <= 32_768, height <= 32_768,
              Int64(width) * Int64(height) <= 80_000_000 else {
            throw SemiError.image("处理后的画布过大（\(width) × \(height)），请减小模板尺寸。")
        }
    }

    func draw(in context: CGContext, x: Int = 0, y: Int = 0, width: Int? = nil, height: Int? = nil) {
        let w = width ?? self.width, h = height ?? self.height
        context.saveGState()
        context.translateBy(x: CGFloat(x), y: CGFloat(y + h))
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(w), height: CGFloat(h)))
        context.restoreGState()
    }

    func resized(width: Int, height: Int) throws -> Raster {
        try Self.canvas(width: width, height: height) { draw(in: $0, width: width, height: height) }
    }

    func cropped(x: Int, y: Int, width: Int, height: Int) throws -> Raster {
        try Self.canvas(width: width, height: height) { draw(in: $0, x: -x, y: -y) }
    }

    func opaqueRGB() throws -> Raster {
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: Self.colorSpace,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            throw SemiError.image("无法创建 RGB 输出图像。")
        }
        context.setFillColor(RGBA.black.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
        context.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
        guard let output = context.makeImage() else { throw SemiError.image("无法生成 RGB 输出图像。") }
        return Raster(image: output)
    }

    /// 按 Pillow trim 的四角背景、RGBA 距离阈值 10 计算，纯空白不收缩。
    func trimmed(left: Bool = true, right: Bool = true, top: Bool = true, bottom: Bool = true) throws -> Raster {
        let pixels = rgbaBytes()
        let cornerIndices = [0, (width - 1) * 4, (height - 1) * width * 4, (height * width - 1) * 4]
        let background = (0..<4).map { channel in cornerIndices.reduce(0.0) { $0 + Double(pixels[$1 + channel]) } / 4 }
        var minX = width, maxX = -1, minY = height, maxY = -1
        for y in 0..<height {
            for x in 0..<width {
                let index = (y * width + x) * 4
                var distance = 0.0
                for c in 0..<4 { let delta = Double(pixels[index + c]) - background[c]; distance += delta * delta }
                if distance > 100 {
                    minX = min(minX, x); maxX = max(maxX, x)
                    minY = min(minY, y); maxY = max(maxY, y)
                }
            }
        }
        guard maxX >= 0 else { return self }
        let x = left ? minX : 0, y = top ? minY : 0
        return try cropped(x: x, y: y, width: (right ? maxX + 1 : width) - x,
                           height: (bottom ? maxY + 1 : height) - y)
    }

    func rgbaBytes() -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        bytes.withUnsafeMutableBytes { pointer in
            guard let context = CGContext(data: pointer.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: Self.colorSpace,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            context.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
        }
        // Bitmap context 的字节行顺序与 CGImage 裁剪坐标一致。
        for index in stride(from: 0, to: bytes.count, by: 4) {
            let alpha = Int(bytes[index + 3])
            if alpha > 0 && alpha < 255 {
                for c in 0..<3 { bytes[index + c] = UInt8(min(255, Int(bytes[index + c]) * 255 / alpha)) }
            }
        }
        return bytes
    }

    static func fromRGBA(_ bytes: [UInt8], width: Int, height: Int) throws -> Raster {
        guard bytes.count == width * height * 4,
              let provider = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: width * 4, space: colorSpace,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { throw SemiError.image("像素数据无效。") }
        return Raster(image: image)
    }
}

struct RGBA: Sendable {
    var r: Double, g: Double, b: Double, a: Double
    static let clear = RGBA(r: 0, g: 0, b: 0, a: 0)
    static let white = RGBA(r: 1, g: 1, b: 1, a: 1)
    static let black = RGBA(r: 0, g: 0, b: 0, a: 1)
    var cgColor: CGColor { CGColor(colorSpace: Raster.colorSpace, components: [r, g, b, a])! }

    private static let namedColors: [String: String] = {
        guard let url = Bundle.main.url(forResource: "named-colors", withExtension: "json", subdirectory: "Compatibility"),
              let data = try? Data(contentsOf: url), let colors = try? JSONDecoder().decode([String: String].self, from: data)
        else { return [:] }
        return colors
    }()

    static func parse(_ value: String?, fallback: RGBA = .clear) throws -> RGBA {
        guard let value else { return fallback }
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let names: [String: String] = ["black": "#000000", "white": "#ffffff", "red": "#ff0000",
            "green": "#008000", "blue": "#0000ff", "yellow": "#ffff00", "gray": "#808080",
            "grey": "#808080", "orange": "#ffa500", "transparent": "#00000000"]
        if let hex = names[text] ?? namedColors[text] { return try parse(hex) }
        if text.hasPrefix("#") {
            var hex = String(text.dropFirst())
            if hex.count == 3 || hex.count == 4 { hex = hex.map { "\($0)\($0)" }.joined() }
            guard (hex.count == 6 || hex.count == 8), let bits = UInt32(hex, radix: 16) else {
                throw SemiError.invalid("无效颜色：\(value)")
            }
            if hex.count == 6 { return RGBA(r: Double((bits >> 16) & 255)/255, g: Double((bits >> 8) & 255)/255, b: Double(bits & 255)/255, a: 1) }
            return RGBA(r: Double((bits >> 24) & 255)/255, g: Double((bits >> 16) & 255)/255,
                        b: Double((bits >> 8) & 255)/255, a: Double(bits & 255)/255)
        }
        let values = text.trimmingCharacters(in: CharacterSet(charactersIn: "()[]")).split(separator: ",").compactMap {
            Double($0.trimmingCharacters(in: .whitespaces))
        }
        guard (values.count == 3 || values.count == 4), values.allSatisfy({ $0.isFinite && $0 >= 0 && $0 <= 255 }) else {
            throw SemiError.invalid("颜色使用 #RRGGBB、#RRGGBBAA 或 (R,G,B,A)：\(value)")
        }
        return RGBA(r: values[0]/255, g: values[1]/255, b: values[2]/255, a: values.count == 4 ? values[3]/255 : 1)
    }
}
