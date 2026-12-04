import Foundation
import Observation

@MainActor @Observable
final class TemplateStore {
    private(set) var templates: [TemplateDocument] = []
    var error: String?
    private let directory: URL
    private var originalJSON: [String: Data] = [:]

    init(directory customDirectory: URL? = nil, builtinDirectory: URL? = nil) {
        let support = URL.applicationSupportDirectory.appendingPathComponent("SemiUtils", isDirectory: true)
        directory = customDirectory ?? support.appendingPathComponent("Templates", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let builtin = builtinDirectory ?? Bundle.main.resourceURL!.appendingPathComponent("Templates", isDirectory: true)
            let files = try FileManager.default.contentsOfDirectory(at: builtin, includingPropertiesForKeys: nil)
                .filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
            var loaded: [TemplateDocument] = []
            let factoryURL = Bundle.main.resourceURL!.appendingPathComponent("Compatibility/previous-factory-templates.json")
            let previousFactories = (try? JSONDecoder().decode([String: String].self, from: Data(contentsOf: factoryURL))) ?? [:]
            for file in files {
                let originalData = try Data(contentsOf: file)
                let original = try TemplateDocument.decode(originalData)
                originalJSON[original.id] = originalData
                let override = directory.appendingPathComponent(original.id).appendingPathExtension("json")
                if FileManager.default.fileExists(atPath: override.path) {
                    do {
                        let data = try Data(contentsOf: override)
                        let document = try TemplateDocument.decode(data)
                        guard document.id == original.id else { throw SemiError.invalid("模板 id 与保存文件名不一致。") }
                        if BuiltinTemplateMigration.shouldUpgrade(data, id: original.id, previousFactories: previousFactories), data != originalData {
                            // 先完成备份，再原子替换；备份失败时仍使用原文件并报告错误。
                            do {
                                let backupDirectory = directory.appendingPathComponent("BeforeDesktopMigration", isDirectory: true)
                                try FileManager.default.createDirectory(at: backupDirectory, withIntermediateDirectories: true)
                                var backup = backupDirectory.appendingPathComponent(original.id).appendingPathExtension("json")
                                if FileManager.default.fileExists(atPath: backup.path), try Data(contentsOf: backup) != data {
                                    backup = backupDirectory.appendingPathComponent(original.id + "-" + UUID().uuidString).appendingPathExtension("json")
                                }
                                if !FileManager.default.fileExists(atPath: backup.path) { try data.write(to: backup, options: .atomic) }
                                try originalData.write(to: override, options: .atomic)
                            } catch {
                                self.error = "模板 \(original.name) 升级未完成，仍使用已保存版本：\(error.localizedDescription)"
                                loaded.append(document)
                                originalJSON[document.id] = data
                                continue
                            }
                            loaded.append(original)
                            continue
                        }
                        loaded.append(document)
                        originalJSON[document.id] = data
                    }
                    catch { self.error = "模板 \(original.name) 的修改无法读取，已加载内置版本：\(error.localizedDescription)"; loaded.append(original) }
                } else { loaded.append(original) }
            }
            var ids = Set(loaded.map(\.id))
            for file in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
                .filter({ $0.pathExtension == "json" && !ids.contains($0.deletingPathExtension().lastPathComponent) })
                .sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                do {
                    let data = try Data(contentsOf: file)
                    let document = try TemplateDocument.decode(data)
                    guard document.id == file.deletingPathExtension().lastPathComponent, ids.insert(document.id).inserted else {
                        throw SemiError.invalid("模板 id 与保存文件名不一致或已重复。")
                    }
                    loaded.append(document)
                    originalJSON[document.id] = data
                }
                catch { self.error = "自定义模板无法读取：\(file.lastPathComponent)：\(error.localizedDescription)" }
            }
            templates = loaded
        } catch { self.error = "模板加载失败：\(error.localizedDescription)" }
    }

    func template(id: String) -> TemplateDocument? { templates.first { $0.id == id } }

    func editingData(for template: TemplateDocument) throws -> Data {
        if let data = originalJSON[template.id] { return data }
        return try template.encoded()
    }

    func save(json: String, existingID: String?) throws -> String {
        let data = Data(json.utf8)
        let document = try TemplateDocument.decode(data)
        if let existingID, document.id != existingID { throw SemiError.invalid("编辑时请保留 id；新模板使用“另存为”。") }
        if existingID == nil, templates.contains(where: { $0.id == document.id || $0.name == document.name }) {
            throw SemiError.invalid("模板名称或 id 已存在。")
        }
        let url = directory.appendingPathComponent(document.id).appendingPathExtension("json")
        // 校验仍走原解析器，落盘保存用户的原始 JSON，不做 Codable 重编码。
        try data.write(to: url, options: .atomic)
        originalJSON[document.id] = data
        if let index = templates.firstIndex(where: { $0.id == document.id }) { templates[index] = document }
        else { templates.append(document) }
        return document.id
    }
}
