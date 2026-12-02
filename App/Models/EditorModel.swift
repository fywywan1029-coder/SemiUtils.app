import Foundation
import Observation
import PhotosUI
import SwiftUI

struct SelectedPhoto: Identifiable {
    let id = UUID()
    let url: URL
    let name: String
    let thumbnail: Raster
}

@MainActor @Observable
final class EditorModel {
    var photos: [SelectedPhoto] = []
    var currentID: UUID?
    var preview: Raster?
    var importing = false
    var previewing = false
    var exporting = false
    var completed = 0
    var succeeded = 0
    var failures: [String] = []
    var status = ""
    var error: String?
    private let worker = PhotoWorker()
    private var previewTask: Task<Void, Never>?
    private var revision = UUID()

    init() {
        // 无多窗口：冷启动时清理上次退出遗留的导入文件，不累积照片副本。
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("SemiUtilsImports", isDirectory: true)
        if let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
            for file in files { try? FileManager.default.removeItem(at: file) }
        }
    }

    var current: SelectedPhoto? { photos.first { $0.id == currentID } ?? photos.first }

    func importPhotos(_ items: [PhotosPickerItem]) async {
        guard !items.isEmpty, !importing, !exporting else { return }
        importing = true
        failures = []; completed = 0; succeeded = 0
        defer { importing = false }
        var imported: [SelectedPhoto] = []
        var errors: [String] = []
        for (index, item) in items.enumerated() {
            status = "正在导入 \(index + 1) / \(items.count)"
            var copiedURL: URL?
            do {
                try Task.checkCancellation()
                guard let importedFile = try await item.loadTransferable(type: ImportedPhoto.self) else {
                    throw SemiError.image("没有可读取的图片数据。")
                }
                copiedURL = importedFile.url
                let thumbnail = try await worker.thumbnail(url: importedFile.url)
                imported.append(SelectedPhoto(url: importedFile.url, name: importedFile.name, thumbnail: thumbnail))
            } catch {
                if let copiedURL { try? FileManager.default.removeItem(at: copiedURL) }
                errors.append("照片 \(index + 1)：\(error.localizedDescription)")
            }
        }
        previewTask?.cancel()
        // 旧任务已失效，随后主线程异步请求也会检查 revision。
        revision = UUID(); preview = nil
        for photo in photos { try? FileManager.default.removeItem(at: photo.url) }
        photos = imported; currentID = imported.first?.id
        status = "已导入 \(imported.count) 张"
        if !errors.isEmpty { error = errors.joined(separator: "\n") }
    }

    func requestPreview(template: TemplateDocument?, theme: String) {
        previewTask?.cancel()
        revision = UUID()
        let token = revision
        guard let photo = current, let template else { preview = nil; previewing = false; return }
        preview = nil; previewing = true
        previewTask = Task { [weak self] in
            guard let self else { return }
            do {
                try await Task.sleep(for: .milliseconds(200))
                let output = try await worker.render(url: photo.url, template: template, theme: theme, filename: photo.name,
                                                     preview: true, selectedURLs: photos.map(\.url))
                try Task.checkCancellation()
                guard revision == token else { return }
                preview = output; previewing = false
            } catch is CancellationError {
                if revision == token { previewing = false }
            } catch {
                guard revision == token else { return }
                previewing = false; self.error = error.localizedDescription
            }
        }
    }

    func export(template: TemplateDocument, theme: String, quality: Int) async {
        guard !exporting, !importing, !photos.isEmpty else { return }
        if template.needsTheme && theme.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            error = "请填写主题名称，用于替代原项目的文件夹名称。"; return
        }
        exporting = true; completed = 0; succeeded = 0; failures = []
        previewTask?.cancel(); previewing = false
        defer { exporting = false }
        do { try await PhotoLibraryWriter.authorize() }
        catch { self.error = error.localizedDescription; return }
        let batch = photos
        for photo in batch {
            status = "正在处理 \(completed + 1) / \(batch.count)"
            var outputURL: URL?
            do {
                let url = try await worker.export(url: photo.url, template: template, theme: theme, filename: photo.name,
                                                  quality: quality, selectedURLs: batch.map(\.url))
                outputURL = url
                try await PhotoLibraryWriter.save(url)
                succeeded += 1
            } catch { failures.append("\(photo.name)：\(error.localizedDescription)") }
            if let outputURL { try? FileManager.default.removeItem(at: outputURL) }
            completed += 1
        }
        status = "已保存 \(succeeded) 张，失败 \(failures.count) 张"
    }
}
