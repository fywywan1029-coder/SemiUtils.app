import Foundation

enum BuiltinTemplateMigration {
    /// 仅替换完整等于旧出厂配置的覆盖文件。未知字段、改名、改节点均保留。
    static func shouldUpgrade(_ data: Data, id: String, previousFactories: [String: String]) -> Bool {
        guard let previous = previousFactories[id],
              let old = try? TemplateJSON(data: Data(previous.utf8)),
              let saved = try? TemplateJSON(data: data) else { return false }
        return equal(old, saved)
    }

    private static func equal(_ lhs: TemplateJSON, _ rhs: TemplateJSON) -> Bool {
        switch (lhs.value, rhs.value) {
        case (.object(let a), .object(let b)):
            guard a.count == b.count, Set(a.map(\.key)).count == a.count, Set(b.map(\.key)).count == b.count else { return false }
            return a.allSatisfy { member in b.first { $0.key == member.key }.map { equal(member.value, $0.value) } ?? false }
        case (.array(let a), .array(let b)): return a.count == b.count && zip(a, b).allSatisfy { equal($0.0, $0.1) }
        case (.string(let a), .string(let b)): return a == b
        case (.number(let a), .number(let b)):
            if a == b { return true }
            guard let x = TemplateJSONNumber(a), let y = TemplateJSONNumber(b) else { return false }
            return x == y
        case (.bool(let a), .bool(let b)): return a == b
        case (.null, .null): return true
        default: return false
        }
    }
}
