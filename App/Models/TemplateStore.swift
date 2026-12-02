import Foundation
import Observation

@MainActor @Observable
final class TemplateStore {
    private(set) var templates: [TemplateDocument] = []
    var error: String?
    private let directory: URL

    init() {
        let support = URL.applicationSupportDirectory.appendingPathComponent("SemiUtils", isDirectory: true)
        directory = support.appendingPathComponent("Templates", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let builtin = Bundle.main.resourceURL!.appendingPathComponent("Templates", isDirectory: true)
            let files = try FileManager.default.contentsOfDirectory(at: builtin, includingPropertiesForKeys: nil)
                .filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
            var loaded: [TemplateDocument] = []
            for file in files {
                let original = try TemplateDocument.decode(Data(contentsOf: file))
                let override = directory.appendingPathComponent(original.id).appendingPathExtension("json")
                if FileManager.default.fileExists(atPath: override.path) {
                    do { loaded.append(try TemplateDocument.decode(Data(contentsOf: override))) }
                    catch { self.error = "模板 \(original.name) 的修改无法读取，已加载内置版本：\(error.localizedDescription)"; loaded.append(original) }
                } else { loaded.append(original) }
            }
            let ids = Set(loaded.map(\.id))
            for file in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
                .filter({ $0.pathExtension == "json" && !ids.contains($0.deletingPathExtension().lastPathComponent) }) {
                do { loaded.append(try TemplateDocument.decode(Data(contentsOf: file))) }
                catch { self.error = "自定义模板无法读取：\(file.lastPathComponent)：\(error.localizedDescription)" }
            }
            templates = loaded
        } catch { self.error = "模板加载失败：\(error.localizedDescription)" }
    }

    func template(id: String) -> TemplateDocument? { templates.first { $0.id == id } }

    func save(json: String, existingID: String?) throws -> String {
        let document = try TemplateDocument.decode(Data(json.utf8))
        if let existingID, document.id != existingID { throw SemiError.invalid("编辑时请保留 id；新模板使用“另存为”。") }
        if existingID == nil, templates.contains(where: { $0.id == document.id || $0.name == document.name }) {
            throw SemiError.invalid("模板名称或 id 已存在。")
        }
        let url = directory.appendingPathComponent(document.id).appendingPathExtension("json")
        try document.encoded().write(to: url, options: .atomic)
        if let index = templates.firstIndex(where: { $0.id == document.id }) { templates[index] = document }
        else { templates.append(document) }
        return document.id
    }
}
