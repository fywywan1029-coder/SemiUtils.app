import Foundation

enum SemiError: LocalizedError, Sendable {
    case invalid(String)
    case image(String)
    case permission

    var errorDescription: String? {
        switch self {
        case .invalid(let reason), .image(let reason): reason
        case .permission: "没有相册添加权限，请在系统设置中允许保存照片。"
        }
    }
}

/// 数字表示原始像素；vw/vh 以桌面 app.py 方向校正后的输入尺寸为基准。
indirect enum Dimension: Codable, Sendable, Equatable {
    case pixels(Double)
    case vw(Double)
    case vh(Double)
    case minimum([Dimension])

    init(from decoder: Decoder) throws {
        let single = try decoder.singleValueContainer()
        if let value = try? single.decode(Double.self) {
            guard value.isFinite, abs(value) <= 1_000_000 else { throw SemiError.invalid("尺寸必须是有限数值且不超过一百万。") }
            self = .pixels(value)
            return
        }
        let values = try single.decode([String: DimensionValue].self)
        guard values.count == 1 else { throw SemiError.invalid("尺寸只能指定一个单位。") }
        if case .number(let value)? = values["vw"] { self = .vw(value) }
        else if case .number(let value)? = values["vh"] { self = .vh(value) }
        else if case .array(let dimensions)? = values["min"], !dimensions.isEmpty {
            self = .minimum(dimensions)
        } else { throw SemiError.invalid("尺寸使用数字、{\"vw\": 数字}、{\"vh\": 数字}或 min。") }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .pixels(let value): try container.encode(value)
        case .vw(let value): try container.encode(["vw": DimensionValue.number(value)])
        case .vh(let value): try container.encode(["vh": DimensionValue.number(value)])
        case .minimum(let values): try container.encode(["min": DimensionValue.array(values)])
        }
    }

    func resolve(width: Int, height: Int, scale: Double = 1) -> Int {
        let original: Double
        switch self {
        case .pixels(let value): original = value
        case .vw(let value): original = Double(Int(Double(width) * value / 100))
        case .vh(let value): original = Double(Int(Double(height) * value / 100))
        case .minimum(let values):
            return values.map { $0.resolve(width: width, height: height, scale: scale) }.min() ?? 0
        }
        return Int(original * scale)
    }

    private enum DimensionValue: Codable {
        case number(Double)
        case array([Dimension])
        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let value = try? container.decode(Double.self) {
                guard value.isFinite, abs(value) <= 1_000_000 else { throw SemiError.invalid("尺寸数值过大。") }
                self = .number(value)
            }
            else { self = .array(try container.decode([Dimension].self)) }
        }
        func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            switch self {
            case .number(let value): try container.encode(value)
            case .array(let values): try container.encode(values)
            }
        }
    }
}

enum Processor: String, Codable, Sendable, CaseIterable {
    case richText = "rich_text", multiRichText = "multi_rich_text"
    case solidColor = "solid_color", gradientColor = "gradient_color", image
    case blur, resize, trim, margin, marginWithRatio = "margin_with_ratio"
    case watermark, watermarkWithTimestamp = "watermark_with_timestamp"
    case roundedCorner = "rounded_corner", shadow, crop, alignment, concat

    var isMerger: Bool { self == .alignment || self == .concat }
}

struct TextSegment: Codable, Sendable {
    var text: String?
    var fontPath: String?
    var color: String?
    var isBold: Bool?
    var trim: Bool?
}

/// 节点参数对应原项目；blocks 用字典间接存储子节点，避免递归值类型。
struct RenderNode: Codable, Sendable {
    var processorName: Processor
    var select: [Int]?
    var sources: [String]?
    var width: Dimension?
    var height: Dimension?
    var scale: Double?
    var text: String?
    var fontPath: String?
    var color: String?
    var isBold: Bool?
    var trim: Bool?
    var textSegments: [TextSegment]?
    var textAlignment: String?
    var textSpacing: Dimension?
    var blurRadius: Dimension?
    var borderRadius: Dimension?
    var shadowRadius: Dimension?
    var shadowColor: String?
    var leftMargin: Dimension?
    var rightMargin: Dimension?
    var topMargin: Dimension?
    var bottomMargin: Dimension?
    var marginColor: String?
    var middleSpacing: Dimension?
    var delimiterWidth: Dimension?
    var delimiterColor: String?
    var commonSpacing: Dimension?
    var leftLogo: String?
    var rightLogo: String?
    var centerLogo: String?
    var centerLogoHeight: Dimension?
    var logoScale: Double?
    var rightAlignment: String?
    var blocks: [String: RenderNode]?
    var direction: String?
    var alignment: String?
    var horizontalAlignment: String?
    var verticalAlignment: String?
    var spacing: Dimension?
    var background: String?
    var offsets: [[Dimension]]?
    var offset: [Dimension]?
    var weights: [Int]?
    var trimLeft: Bool?
    var trimRight: Bool?
    var trimTop: Bool?
    var trimBottom: Bool?
    var ratio: String?
    var startColor: String?
    var endColor: String?
    var interpolateMethod: String?
}

struct TemplateDocument: Codable, Identifiable, Sendable {
    let schemaVersion: Int
    let id: String
    var name: String
    var nodes: [RenderNode]

    static func decode(_ data: Data) throws -> Self {
        guard data.count <= 1_048_576 else { throw SemiError.invalid("模板不能超过 1 MB。") }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let template = try decoder.decode(Self.self, from: data)
        try template.validate()
        return template
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    func validate() throws {
        guard schemaVersion == 1 else { throw SemiError.invalid("不支持这个模板版本。") }
        guard !id.isEmpty, id.count <= 100,
              id.unicodeScalars.allSatisfy({ CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-").contains($0) })
        else { throw SemiError.invalid("模板 id 只能包含英文字母、数字、下划线和连字符。") }
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw SemiError.invalid("模板名称不能为空。")
        }
        try Self.validateNodes(nodes, depth: 0)
    }

    private static func validateNodes(_ nodes: [RenderNode], depth: Int) throws {
        guard nodes.count <= 100, depth <= 8 else { throw SemiError.invalid("模板节点过多或嵌套过深。") }
        for (index, node) in nodes.enumerated() {
            if let select = node.select {
                guard !select.isEmpty, select.allSatisfy({ $0 >= 0 && $0 <= index }) else {
                    throw SemiError.invalid("第 \(index + 1) 个节点只能引用原图 0 和此前节点的结果。")
                }
            }
            if let scale = node.scale, !scale.isFinite || scale <= 0 || scale > 16 {
                throw SemiError.invalid("缩放倍数必须大于 0 且不超过 16。")
            }
            if let scale = node.logoScale, !scale.isFinite || abs(scale) > 16 {
                throw SemiError.invalid("Logo 缩放倍数必须是 -16 到 16 的有限数值。")
            }
            if let segments = node.textSegments, segments.count > 50 {
                throw SemiError.invalid("文字分段过多。")
            }
            if let blocks = node.blocks {
                for block in blocks.values { try validateNodes([block], depth: depth + 1) }
            }
        }
    }

    var needsTheme: Bool {
        func containsTheme(_ node: RenderNode) -> Bool {
            (node.text?.contains("${theme}") ?? false)
            || (node.textSegments?.contains { $0.text?.contains("${theme}") ?? false } ?? false)
            || (node.blocks?.values.contains(where: containsTheme) ?? false)
        }
        return nodes.contains(where: containsTheme)
    }
}
