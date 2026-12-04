import Foundation
import Observation

@MainActor @Observable
final class TemplateEditorDraft {
    private(set) var root: TemplateJSON
    var error: String?
    var numberText: [TemplatePath: String] = [:]
    private var invalidNumbers: Set<TemplatePath> = []
    private var disabledEffects: [TemplatePath: TemplateJSON] = [:]

    init(data: Data) throws { root = try TemplateJSON(data: data) }
    var nodes: [TemplateJSON] { root["nodes"]?.elements ?? [] }
    var canSave: Bool { invalidNumbers.isEmpty }

    func value(_ path: TemplatePath) -> TemplateJSON? { root.at(path) }

    @discardableResult
    func set(_ value: TemplateJSON?, at path: TemplatePath) -> Bool {
        do {
            try root.set(value, at: path)
            invalidNumbers = invalidNumbers.filter { !$0.starts(with: path) }
            for key in Array(numberText.keys) where key.starts(with: path) { numberText.removeValue(forKey: key) }
            return true
        }
        catch { self.error = error.localizedDescription; return false }
    }

    func setNumber(_ text: String, at path: TemplatePath, integer: Bool = false) {
        guard TemplateJSON.validNumber(text, integer: integer) else {
            numberText[path] = text; invalidNumbers.insert(path); return
        }
        if set(.number(text), at: path) { numberText[path] = text }
    }

    func numberIsInvalid(_ path: TemplatePath) -> Bool { invalidNumbers.contains(path) }

    func setSelectedSourceIndex(_ text: String, at path: TemplatePath) {
        guard !text.isEmpty, text.allSatisfy({ $0.isASCII && $0.isNumber }), let index = Int(text), index >= 0 else {
            numberText[path] = text; invalidNumbers.insert(path); return
        }
        set(.string("selected:" + text), at: path)
    }

    func stepNumber(at path: TemplatePath, by delta: Int, integer: Bool) {
        guard !numberIsInvalid(path) else { return }
        if integer {
            guard let current = value(path)?.integer else { error = "请输入有效整数。"; return }
            let (next, overflow) = current.addingReportingOverflow(delta)
            guard !overflow else { error = "数值超出整数范围。"; return }
            setNumber(String(next), at: path, integer: true)
        } else {
            guard let current = value(path)?.double, (current + Double(delta)).isFinite else {
                error = "数值超出范围。"; return
            }
            setNumber(String(current + Double(delta)), at: path)
        }
    }

    func dataForSaving() throws -> Data {
        guard canSave else { throw SemiError.invalid("请先修正标红的数值。") }
        let data = root.data
        _ = try TemplateDocument.decode(data)
        return data
    }

    func replaceFromAdvanced(_ text: String) throws {
        let data = Data(text.utf8)
        _ = try TemplateDocument.decode(data)
        root = try TemplateJSON(data: data)
        numberText.removeAll(); invalidNumbers.removeAll(); disabledEffects.removeAll()
    }

    func copyData(name: String, blank: Bool) throws -> Data {
        guard canSave else { throw SemiError.invalid("请先修正标红的数值。") }
        var copy = root
        try copy.set(.string("custom_" + UUID().uuidString.lowercased()), at: [.key("id")])
        try copy.set(.string(name), at: [.key("name")])
        if blank { try copy.set(TemplateJSON(.array([])), at: [.key("nodes")]) }
        _ = try TemplateDocument.decode(copy.data)
        return copy.data
    }

    func appendNode(_ processor: Processor) {
        guard canSave else { error = "请先修正标红的数值。"; return }
        guard nodes.count < 100 else { error = "最多支持 100 个节点。"; return }
        set(TemplateJSON(.array(nodes + [TemplateEditorSchema.newNode(processor)])), at: [.key("nodes")])
    }

    /// 显式 select 随节点身份重映射；删除被引用节点或产生向前引用时整次操作失败。
    func reorderNodes(_ order: [Int]) throws {
        guard canSave else { throw SemiError.invalid("请先修正标红的数值。") }
        let old = nodes
        guard Set(order).count == order.count, order.allSatisfy({ old.indices.contains($0) }) else {
            throw SemiError.invalid("节点顺序无效。")
        }
        if order == Array(old.indices) { return }
        var result: [TemplateJSON] = []
        var outputMap = [0: 0]
        for (index, previous) in order.enumerated() { outputMap[previous + 1] = index + 1 }
        for (index, previous) in order.enumerated() {
            var node = old[previous]
            if let selection = node["select"]?.elements {
                let remapped = try selection.map { reference -> TemplateJSON in
                    guard let key = reference.integer, let mapped = outputMap[key] else {
                        throw SemiError.invalid("这个节点仍被其他节点引用，请先调整“输入节点”。")
                    }
                    guard mapped <= index else { throw SemiError.invalid("这个顺序会让节点引用尚未生成的图片，请先调整“输入节点”。") }
                    return mapped == key ? reference : .number(String(mapped))
                }
                if remapped.map(\.serialized) != selection.map(\.serialized) {
                    try node.set(TemplateJSON(.array(remapped)), at: [.key("select")])
                }
            }
            result.append(node)
        }
        var candidate = root
        try candidate.set(TemplateJSON(.array(result)), at: [.key("nodes")])
        _ = try TemplateDocument.decode(candidate.data)
        root = candidate
        var remappedEffects: [TemplatePath: TemplateJSON] = [:]
        for (path, saved) in disabledEffects {
            if path.count >= 2, path[0] == .key("nodes"), case .index(let previous) = path[1],
               let next = order.firstIndex(of: previous) {
                var newPath = path
                newPath[1] = .index(next)
                remappedEffects[newPath] = saved
            }
        }
        disabledEffects = remappedEffects
        numberText.removeAll()
    }

    func append(_ item: TemplateJSON, at path: TemplatePath) {
        guard canSave else { error = "请先修正标红的数值。"; return }
        var array = value(path)?.elements ?? []
        array.append(item)
        set(TemplateJSON(.array(array)), at: path)
    }

    func editArray(at path: TemplatePath, deleting offsets: IndexSet, minimumCount: Int = 0) {
        guard canSave else { error = "请先修正标红的数值。"; return }
        var array = value(path)?.elements ?? []
        let validOffsets = offsets.filter { array.indices.contains($0) }
        guard array.count - validOffsets.count >= minimumCount else {
            error = "至少保留 \(minimumCount) 项。"; return
        }
        for index in offsets.sorted(by: >) where array.indices.contains(index) { array.remove(at: index) }
        set(TemplateJSON(.array(array)), at: path)
        numberText.removeAll()
    }

    func moveArray(at path: TemplatePath, from source: IndexSet, to destination: Int) {
        guard canSave else { error = "请先修正标红的数值。"; return }
        let old = value(path)?.elements ?? []
        let moving = source.sorted().compactMap { old.indices.contains($0) ? old[$0] : nil }
        var remaining = old.enumerated().filter { !source.contains($0.offset) }.map(\.element)
        let insertion = max(0, min(remaining.count, destination - source.filter { $0 < destination }.count))
        remaining.insert(contentsOf: moving, at: insertion)
        set(TemplateJSON(.array(remaining)), at: path)
        numberText.removeAll()
    }

    func effectIsEnabled(at path: TemplatePath, keys: [String]) -> Bool {
        keys.contains { key in
            guard let value = value(path + [.key(key)]), !Self.isNull(value) else { return key.hasSuffix("radius") }
            guard let sign = Self.dimensionSign(value) else { return true }
            // 半径 <= 0 没有效果；负边距仍会裁切图片，不能当作已关闭。
            return key.hasSuffix("radius") ? sign > 0 : sign != 0
        }
    }

    @discardableResult
    func setEffectEnabled(_ enabled: Bool, at path: TemplatePath, keys: [String]) -> Bool {
        guard canSave else { error = "请先修正标红的数值。"; return false }
        if enabled == effectIsEnabled(at: path, keys: keys) { return true }
        guard let original = value(path) else { error = "这个节点已不存在。"; return false }
        var candidate = original
        do {
            for key in keys {
                let replacement: TemplateJSON?
                if !enabled { replacement = .number("0") }
                else if let saved = disabledEffects[path] { replacement = saved[key] }
                else if key.hasSuffix("margin") { replacement = .number("20") }
                else if let field = TemplateEditorSchema.field(key) { replacement = field.initial }
                else { throw SemiError.invalid("这个效果参数没有可视化配置。") }
                try candidate.set(replacement, at: [.key(key)])
            }
            guard set(candidate, at: path) else { return false }
            if !enabled { disabledEffects[path] = original }
            else { disabledEffects.removeValue(forKey: path) }
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    private static func isNull(_ value: TemplateJSON) -> Bool {
        if case .null = value.value { return true }; return false
    }

    private static func dimensionSign(_ value: TemplateJSON) -> Int? {
        if let number = value.double { return number < 0 ? -1 : number > 0 ? 1 : 0 }
        if let members = value.members, members.count == 1 {
            if let minimum = value["min"]?.elements {
                let signs = minimum.compactMap(dimensionSign)
                return signs.count == minimum.count ? signs.min() : nil
            }
            if ["vw", "vh"].contains(members[0].key) { return dimensionSign(members[0].value) }
        }
        return nil
    }
}
