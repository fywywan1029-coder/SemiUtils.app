import CoreGraphics
import CoreImage
import CoreTransferable
import Foundation
import ImageIO
import Photos
import PhotosUI
import UniformTypeIdentifiers

struct ImportedPhoto: Transferable, Sendable {
    let url: URL
    let name: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { received in
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("SemiUtilsImports", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let fileExtension = received.file.pathExtension.isEmpty ? "image" : received.file.pathExtension
            let destination = directory.appendingPathComponent(UUID().uuidString).appendingPathExtension(fileExtension)
            try FileManager.default.copyItem(at: received.file, to: destination)
            return ImportedPhoto(url: destination, name: received.file.deletingPathExtension().lastPathComponent)
        }
    }
}

struct LoadedPhoto: @unchecked Sendable {
    let raster: Raster
    let metadata: PhotoMetadata
    let inputType: String
    let scale: Double
}

actor PhotoWorker {
    private let context = CIContext(options: [.workingColorSpace: Raster.colorSpace,
                                               .outputColorSpace: Raster.colorSpace,
                                               .cacheIntermediates: false])

    func thumbnail(url: URL, maxPixel: Int = 180) throws -> Raster {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixel,
                kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary) else { throw SemiError.image("无法读取照片缩略图。") }
        return Raster(image: image)
    }

    func render(url: URL, template: TemplateDocument, theme: String, filename: String,
                preview: Bool, selectedURLs: [URL] = []) throws -> Raster {
        try template.validate()
        let photo = try load(url: url, maxPixel: preview ? 1600 : nil)
        let renderContext = RenderContext(source: photo.raster, metadata: photo.metadata, scale: photo.scale,
                                          theme: theme, filename: filename, resources: .bundled, ciContext: context, selectedURLs: selectedURLs)
        return try autoreleasepool { try PipelineRenderer(context: renderContext).render(template.nodes) }
    }

    func export(url: URL, template: TemplateDocument, theme: String, filename: String, quality: Int, selectedURLs: [URL] = []) throws -> URL {
        try template.validate()
        let photo = try load(url: url, maxPixel: nil)
        let renderContext = RenderContext(source: photo.raster, metadata: photo.metadata, scale: 1,
                                          theme: theme, filename: filename, resources: .bundled, ciContext: context, selectedURLs: selectedURLs)
        let output = try autoreleasepool { try PipelineRenderer(context: renderContext).render(template.nodes) }
        return try encode(output, inputType: photo.inputType, quality: quality)
    }

    private func load(url: URL, maxPixel: Int?) throws -> LoadedPhoto {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            throw SemiError.image("照片无法解码，或文件已不可用。")
        }
        let metadata = PhotoMetadata(properties: properties)
        let raster: Raster
        if let maxPixel {
            raster = try thumbnail(url: url, maxPixel: maxPixel)
        } else {
            guard metadata.rawWidth > 0, metadata.rawHeight > 0,
                  Int64(metadata.rawWidth)*Int64(metadata.rawHeight) <= 80_000_000,
                  let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else {
                throw SemiError.image("照片无法解码或超过支持的 8000 万像素。")
            }
            let ciImage = CIImage(cgImage: image).oriented(forExifOrientation: metadata.orientation)
            guard let oriented = context.createCGImage(ciImage, from: ciImage.extent, format: .RGBA8, colorSpace: Raster.colorSpace) else {
                throw SemiError.image("无法调整照片方向。")
            }
            raster = Raster(image: oriented)
        }
        let orientedWidth = (5...8).contains(metadata.orientation) ? metadata.rawHeight : metadata.rawWidth
        let scale = maxPixel == nil ? 1 : Double(raster.width)/Double(max(1, orientedWidth))
        return LoadedPhoto(raster: raster, metadata: metadata,
                           inputType: CGImageSourceGetType(source).map { $0 as String } ?? UTType.jpeg.identifier,
                           scale: scale)
    }

    private func encode(_ image: Raster, inputType: String, quality: Int) throws -> URL {
        let type: UTType
        if inputType == UTType.png.identifier { type = .png }
        else if inputType == UTType.heic.identifier || inputType == UTType.heif.identifier { type = .heic }
        else { type = .jpeg }
        let supported = CGImageDestinationCopyTypeIdentifiers() as! [String]
        guard supported.contains(type.identifier) else { throw SemiError.image("当前系统不支持 \(type.identifier) 编码。") }
        let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(type.preferredFilenameExtension ?? "jpg")
        guard let destination = CGImageDestinationCreateWithURL(output as CFURL, type.identifier as CFString, 1, nil) else {
            throw SemiError.image("无法创建导出文件。")
        }
        // Pillow 最终 convert("RGB") 丢弃 alpha；三个格式统一输出不透明 RGB。
        let flattened = try image.opaqueRGB()
        var properties: [CFString: Any] = [kCGImagePropertyOrientation: 1]
        if type != .png { properties[kCGImageDestinationLossyCompressionQuality] = Double(min(100, max(60, quality)))/100 }
        // 不把输入 EXIF/GPS 字典附加给目标图片，保持原项目的元数据策略。
        CGImageDestinationAddImage(destination, flattened.image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            try? FileManager.default.removeItem(at: output)
            throw SemiError.image("照片编码失败。")
        }
        return output
    }
}

enum PhotoLibraryWriter {
    static func authorize() async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw SemiError.permission }
    }

    static func save(_ url: URL) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            let options = PHAssetResourceCreationOptions()
            options.originalFilename = "SemiUtils-\(UUID().uuidString).\(url.pathExtension)"
            request.addResource(with: .photo, fileURL: url, options: options)
        }
    }
}
