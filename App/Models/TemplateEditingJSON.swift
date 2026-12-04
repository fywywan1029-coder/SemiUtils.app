import Foundation

/// 编辑器专用的 JSON 语法树。保留数字词法、对象键顺序以及未触碰子树的原始文本。
/// 渲染器继续使用 TemplateDocument；此类型不参与节点解析或渲染。
struct TemplateJSON: Sendable {
    struct Member: Sendable {
        let key: String
        let spelling: String
        var value: TemplateJSON
    }

    indirect enum Value: Sendable {
        case object([Member]), array([TemplateJSON]), string(String), number(String), bool(Bool), null
    }

    private(set) var value: Value
    private var original: String?

    init(_ value: Value) { self.value = value }

    init(data: Data) throws {
        guard data.count <= 1_048_576, let source = String(data: data, encoding: .utf8) else {
            throw SemiError.invalid("模板必须为 UTF-8，且不能超过 1 MB。")
        }
        // 独立校验 JSON 语法，不把未知字段中的数字强制转换成 NSNumber/Double。
        var parser = Parser(bytes: Array(source.utf8))
        if parser.bytes.starts(with: [0xEF, 0xBB, 0xBF]) { parser.position = 3 }
        self = try parser.parse()
        parser.whitespace()
        guard parser.position == parser.bytes.count else { throw SemiError.invalid("JSON 末尾有多余内容。") }
        original = source
    }

    var serialized: String {
        if let original { return original }
        switch value {
        case .object(let members):
            return "{\n" + members.map { $0.spelling + ": " + $0.value.serialized }.joined(separator: ",\n") + "\n}"
        case .array(let elements): return "[" + elements.map(\.serialized).joined(separator: ",\n") + "]"
        case .string(let value): return Self.quote(value)
        case .number(let spelling): return spelling
        case .bool(let value): return value ? "true" : "false"
        case .null: return "null"
        }
    }

    var data: Data { Data(serialized.utf8) }
    var string: String? { if case .string(let value) = value { return value }; return nil }
    var number: String? { if case .number(let value) = value { return value }; return nil }
    var double: Double? { number.flatMap(Double.init) }
    var integer: Int? {
        number.flatMap { TemplateJSONNumber($0)?.integer }
    }
    var bool: Bool? { if case .bool(let value) = value { return value }; return nil }
    var elements: [TemplateJSON]? { if case .array(let value) = value { return value }; return nil }
    var members: [Member]? { if case .object(let value) = value { return value }; return nil }

    subscript(key: String) -> TemplateJSON? { members?.first { $0.key == key }?.value }

    func at(_ path: [TemplatePathComponent]) -> TemplateJSON? {
        guard let first = path.first else { return self }
        switch first {
        case .key(let key): return self[key]?.at(Array(path.dropFirst()))
        case .index(let index):
            guard let array = elements, array.indices.contains(index) else { return nil }
            return array[index].at(Array(path.dropFirst()))
        }
    }

    mutating func set(_ replacement: TemplateJSON?, at path: [TemplatePathComponent]) throws {
        guard let first = path.first else {
            guard let replacement else { throw SemiError.invalid("不能删除整个模板。") }
            // TextField 可能回写相同的已解码文字，仍保留原来的 Unicode 转义。
            if let string, string == replacement.string { return }
            if serialized != replacement.serialized { self = replacement }
            return
        }
        let rest = Array(path.dropFirst())
        switch (first, value) {
        case (.key(let key), .object(var members)):
            guard members.filter({ $0.key == key }).count <= 1 else {
                throw SemiError.invalid("属性 \(key) 重复，请在高级页面明确修改；原有内容仍完整保留。")
            }
            if let index = members.firstIndex(where: { $0.key == key }) {
                if rest.isEmpty, replacement == nil { members.remove(at: index) }
                else { try members[index].value.set(replacement, at: rest) }
            } else if rest.isEmpty, let replacement {
                members.append(Member(key: key, spelling: Self.quote(key), value: replacement))
            } else if rest.isEmpty { return }
            else { throw SemiError.invalid("编辑路径不存在：\(key)") }
            let updated = TemplateJSON(.object(members))
            if self.members?.map({ $0.key + $0.value.serialized }) != members.map({ $0.key + $0.value.serialized }) {
                self = updated
            }
        case (.index(let index), .array(var elements)):
            guard elements.indices.contains(index) else { throw SemiError.invalid("编辑的数组元素已不存在。") }
            if rest.isEmpty, replacement == nil { elements.remove(at: index) }
            else { try elements[index].set(replacement, at: rest) }
            if self.elements?.map(\.serialized) != elements.map(\.serialized) { self = TemplateJSON(.array(elements)) }
        default: throw SemiError.invalid("这个属性不能作为对象或数组编辑。")
        }
    }

    static func object(_ values: [(String, TemplateJSON)]) -> TemplateJSON {
        TemplateJSON(.object(values.map { Member(key: $0.0, spelling: quote($0.0), value: $0.1) }))
    }
    static func string(_ value: String) -> TemplateJSON { TemplateJSON(.string(value)) }
    static func number(_ value: String) -> TemplateJSON { TemplateJSON(.number(value)) }
    static func bool(_ value: Bool) -> TemplateJSON { TemplateJSON(.bool(value)) }

    static func validNumber(_ text: String, integer: Bool = false) -> Bool {
        guard isNumberToken(text) else { return false }
        if integer { return TemplateJSONNumber(text)?.integer != nil }
        return Double(text)?.isFinite == true
    }

    private static func isNumberToken(_ text: String) -> Bool {
        TemplateJSONNumber.isValid(text)
    }

    private static func quote(_ string: String) -> String {
        // 字符串编码没有失败分支，亦避免把任意大整数交给 JSONEncoder。
        var result = "\""
        for scalar in string.unicodeScalars {
            switch scalar.value {
            case 34: result += "\\\""
            case 92: result += "\\\\"
            case 8: result += "\\b"
            case 9: result += "\\t"
            case 10: result += "\\n"
            case 12: result += "\\f"
            case 13: result += "\\r"
            case 0..<32: result += String(format: "\\u%04x", scalar.value)
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result + "\""
    }

    private struct Parser {
        let bytes: [UInt8]
        var position = 0

        mutating func whitespace() {
            while position < bytes.count, [9, 10, 13, 32].contains(bytes[position]) { position += 1 }
        }

        mutating func parse(depth: Int = 0) throws -> TemplateJSON {
            guard depth <= 128 else { throw SemiError.invalid("JSON 嵌套过深。") }
            whitespace()
            guard position < bytes.count else { throw SemiError.invalid("JSON 内容不完整。") }
            let start = position
            let value: Value
            switch bytes[position] {
            case 123:
                position += 1; whitespace()
                var members: [Member] = []
                if position < bytes.count, bytes[position] != 125 {
                    while true {
                        let keyStart = position
                        let key = try readString()
                        let spelling = text(keyStart, position)
                        whitespace()
                        try consume(58)
                        let child = try parse(depth: depth + 1)
                        members.append(Member(key: key, spelling: spelling, value: child))
                        whitespace()
                        if position < bytes.count, bytes[position] == 125 { break }
                        try consume(44)
                        whitespace()
                    }
                }
                try consume(125)
                value = .object(members)
            case 91:
                position += 1; whitespace()
                var elements: [TemplateJSON] = []
                if position < bytes.count, bytes[position] != 93 {
                    while true {
                        elements.append(try parse(depth: depth + 1)); whitespace()
                        if position < bytes.count, bytes[position] == 93 { break }
                        try consume(44)
                        whitespace()
                    }
                }
                try consume(93)
                value = .array(elements)
            case 34: value = .string(try readString())
            default:
                while position < bytes.count, ![9, 10, 13, 32, 44, 93, 125].contains(bytes[position]) { position += 1 }
                let token = text(start, position)
                switch token {
                case "true": value = .bool(true)
                case "false": value = .bool(false)
                case "null": value = .null
                default:
                    // 合法的大整数亦保留原始 token，不经浮点数转换。
                    guard TemplateJSON.isNumberToken(token) else { throw SemiError.invalid("JSON 数值或关键字无效。") }
                    value = .number(token)
                }
            }
            var result = TemplateJSON(value)
            result.original = text(start, position)
            return result
        }

        mutating func readString() throws -> String {
            let start = position
            try consume(34)
            while position < bytes.count {
                let character = bytes[position]; position += 1
                if character == 92 { position += 1 }
                else if character == 34 {
                    return try JSONDecoder().decode(String.self, from: Data(bytes[start..<position]))
                }
            }
            throw SemiError.invalid("JSON 字符串不完整。")
        }

        mutating func consume(_ byte: UInt8) throws {
            guard position < bytes.count, bytes[position] == byte else { throw SemiError.invalid("JSON 结构无效。") }
            position += 1
        }
        func text(_ start: Int, _ end: Int) -> String { String(decoding: bytes[start..<end], as: UTF8.self) }
    }
}

enum TemplatePathComponent: Hashable, Sendable {
    case key(String), index(Int)
}
typealias TemplatePath = [TemplatePathComponent]
