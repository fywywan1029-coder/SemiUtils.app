import CoreGraphics
import CoreImage
import Foundation

struct RenderContext {
    let source: Raster
    let metadata: PhotoMetadata
    let scale: Double
    let theme: String
    let filename: String
    let resources: ResourceCatalog
    let ciContext: CIContext
    var selectedURLs: [URL] = []

    func dimension(_ value: Dimension?, default fallback: Int = 0) -> Int {
        value?.resolve(width: metadata.orientedWidth, height: metadata.orientedHeight, scale: scale) ?? fallback
    }
    var textRenderer: TextRenderer { TextRenderer(resources: resources, metadata: metadata, theme: theme, filename: filename) }
}

struct PipelineRenderer {
    let context: RenderContext

    func render(_ nodes: [RenderNode], initial: [Raster]? = nil) throws -> Raster {
        if initial == nil, let optimized = try renderBlurBackgroundIfApplicable(nodes) { return optimized }
        let initial = initial ?? [context.source]
        if nodes.isEmpty { guard let image = initial.first else { throw SemiError.invalid("空图像管线。") }; return image }
        var history: [Int: [Raster]] = [0: initial]
        var output = initial
        var lastMerger = -1
        // 只保留以后会显式引用的结果，其余交给 ARC 及时释放。
        var lastUse: [Int: Int] = [:]
        for (index, node) in nodes.enumerated() { for source in node.select ?? [] { lastUse[source] = index } }
        for (index, node) in nodes.enumerated() {
            try Task.checkCancellation()
            let input: [Raster]
            if let selected = node.select {
                input = try selected.flatMap { key -> [Raster] in
                    guard let images = history[key] else { throw SemiError.invalid("节点引用无效：\(key)") }
                    return images
                }
            } else if node.processorName.isMerger {
                input = (lastMerger + 1...index).flatMap { history[$0] ?? [] }
                lastMerger = index
            } else { input = output }
            output = try autoreleasepool { try process(node, input: input) }
            guard !output.isEmpty else { throw SemiError.image("节点没有输出图片：\(node.processorName.rawValue)") }
            history[index + 1] = output
            let nextImplicitMerger = nodes.indices.dropFirst(index + 1).first { nodes[$0].processorName.isMerger && nodes[$0].select == nil }
            for key in Array(history.keys) where key != index + 1 {
                let referencedLater = (lastUse[key] ?? -1) > index
                let neededByMerger = nextImplicitMerger != nil && key >= lastMerger + 1
                if !referencedLater && !neededByMerger { history.removeValue(forKey: key) }
            }
        }
        guard let image = output.first else { throw SemiError.image("图像管线没有输出。") }
        return image
    }

    /// 内置模糊模板只渲染最终裁剪区域，避免分配“两倍宽 × 两倍高”的中间背景。
    /// 仅在节点连接和叠加规则完全匹配时优化，编辑过的其他结构仍走通用管线。
    private func renderBlurBackgroundIfApplicable(_ nodes: [RenderNode]) throws -> Raster? {
        guard nodes.count == 9, nodes[4].processorName == .concat,
              nodes[4].select == [2, 3, 4], nodes[5].processorName == .blur,
              nodes[5].sources == ["source"], nodes[5].select == nil,
              nodes[6].processorName == .resize, nodes[6].scale == 2,
              nodes[6].width == nil, nodes[6].height == nil, nodes[6].sources == nil, nodes[6].select == nil,
              nodes[7].processorName == .alignment, nodes[7].select == [5, 7], nodes[7].weights == [100, -100],
              nodes[7].sources == nil, nodes[7].offsets == nil, nodes[7].background == nil,
              nodes[7].horizontalAlignment == nil, nodes[7].verticalAlignment == nil,
              nodes[8].processorName == .crop, nodes[8].select == nil, nodes[8].sources == nil
        else { return nil }
        let foreground = try render(Array(nodes.prefix(5)))
        try Task.checkCancellation()
        let backgroundWidth = context.source.width * 2, backgroundHeight = context.source.height * 2
        let canvasWidth = max(backgroundWidth, foreground.width), canvasHeight = max(backgroundHeight, foreground.height)
        let crop = nodes[8]
        let requestedWidth = context.dimension(crop.width), requestedHeight = context.dimension(crop.height)
        let width = requestedWidth > 0 ? requestedWidth : canvasWidth
        let height = requestedHeight > 0 ? requestedHeight : canvasHeight
        try Raster.validateSize(width: width, height: height)
        let offsets = crop.offset ?? []
        let dx = offsets.indices.contains(0) ? context.dimension(offsets[0]) : 0
        let dy = offsets.indices.contains(1) ? context.dimension(offsets[1]) : 0
        let cropX = max(0, min((canvasWidth-width)/2 + dx, canvasWidth-width))
        let cropY = max(0, min((canvasHeight-height)/2 + dy, canvasHeight-height))
        let source = CIImage(cgImage: context.source.image)
        let opaque = source.composited(over: CIImage(color: .black).cropped(to: source.extent))
        let radius = context.dimension(nodes[5].blurRadius, default: max(1, Int(5 * context.scale)))
        let blurred = radius > 0 ? opaque.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: radius]).cropped(to: source.extent) : opaque
        let scaled = blurred.applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: 2, kCIInputAspectRatioKey: 1])
        func place(_ image: CIImage, imageWidth: Int, imageHeight: Int) -> CIImage {
            let x = (canvasWidth-imageWidth)/2 - cropX
            let top = (canvasHeight-imageHeight)/2 - cropY
            return image.transformed(by: CGAffineTransform(translationX: CGFloat(x), y: CGFloat(height-top-imageHeight)))
        }
        let outputRect = CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height))
        let background = place(scaled, imageWidth: backgroundWidth, imageHeight: backgroundHeight)
            .composited(over: CIImage(color: .clear).cropped(to: outputRect))
        let composed = place(CIImage(cgImage: foreground.image), imageWidth: foreground.width, imageHeight: foreground.height)
            .composited(over: background).cropped(to: outputRect)
        guard let output = context.ciContext.createCGImage(composed, from: outputRect, format: .RGBA8, colorSpace: Raster.colorSpace) else {
            throw SemiError.image("无法生成模糊背景成片。")
        }
        return Raster(image: output)
    }

    private func process(_ node: RenderNode, input: [Raster]) throws -> [Raster] {
        var input = input
        if let sources = node.sources { input = try sources.map(loadSource) }
        let first = input.first
        switch node.processorName {
        case .richText:
            return [try context.textRenderer.render(TextSegment(text: node.text, fontPath: node.fontPath, color: node.color,
                                                               isBold: node.isBold, trim: node.trim),
                                                    height: context.dimension(node.height, default: max(1, Int(100 * context.scale))))]
        case .multiRichText:
            guard let segments = node.textSegments, !segments.isEmpty else { throw SemiError.invalid("多段文字不能为空。") }
            let images = try segments.map { try context.textRenderer.render($0, height: context.dimension(node.height, default: max(1, Int(100 * context.scale)))) }
            return [try concat(images, direction: "horizontal", alignment: node.textAlignment ?? "bottom", spacing: context.dimension(node.textSpacing), color: .clear)]
        case .solidColor:
            return [try Raster.canvas(width: context.dimension(node.width), height: context.dimension(node.height), color: RGBA.parse(node.color, fallback: .white))]
        case .gradientColor: return [try gradient(node)]
        case .image:
            guard let sources = node.sources, !sources.isEmpty else { throw SemiError.invalid("图片节点需要 sources。") }
            return try sources.map(loadSource)
        case .resize:
            return try input.map { image in
                let w = context.dimension(node.width), h = context.dimension(node.height)
                let scale = w > 0 ? Double(w)/Double(image.width) : h > 0 ? Double(h)/Double(image.height) : node.scale ?? 1
                return try image.resized(width: w > 0 && h > 0 ? w : max(1, Int(Double(image.width) * scale)),
                                         height: w > 0 && h > 0 ? h : max(1, Int(Double(image.height) * scale)))
            }
        case .trim:
            return try input.map { try $0.trimmed(left: node.trimLeft ?? true, right: node.trimRight ?? true,
                                                 top: node.trimTop ?? true, bottom: node.trimBottom ?? true) }
        case .blur: return try input.map { try blur($0, radius: context.dimension(node.blurRadius, default: max(1, Int(5 * context.scale))), opaque: true) }
        case .roundedCorner:
            let radius = context.dimension(node.borderRadius, default: max(1, Int(10 * context.scale)))
            if radius <= 0 { return input }
            return try input.map { image in
                try Raster.canvas(width: image.width, height: image.height) { ctx in
                    ctx.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: CGFloat(image.width), height: CGFloat(image.height)),
                                       cornerWidth: CGFloat(max(0, radius)), cornerHeight: CGFloat(max(0, radius)), transform: nil))
                    ctx.clip(); image.draw(in: ctx)
                }
            }
        case .shadow: return try input.map { try shadow($0, node: node) }
        case .margin: return try input.map { try margin($0, node: node) }
        case .marginWithRatio:
            guard let first else { throw SemiError.image("比例补边缺少图片。") }
            let parts = node.ratio?.split(separator: ":").compactMap { Double($0) } ?? []
            // 此处理器的桌面 ctx 重新读取原始 EXIF；仅模板 vw/vh 使用 app.py 校正后的尺寸。
            let ratio = parts.count == 2 && parts[0] > 0 && parts[1] > 0 ? parts[0]/parts[1] : Double(context.metadata.rawWidth)/Double(context.metadata.rawHeight)
            var adjusted = node
            if Double(first.width)/Double(first.height) > ratio {
                let pad = max(0, Int(Double(first.width)/ratio) - first.height)
                adjusted.topMargin = .pixels(Double(pad/2)/context.scale)
                adjusted.bottomMargin = .pixels(Double(pad - pad/2)/context.scale)
            } else {
                let pad = max(0, Int(Double(first.height)*ratio) - first.width)
                adjusted.leftMargin = .pixels(Double(pad/2)/context.scale)
                adjusted.rightMargin = .pixels(Double(pad - pad/2)/context.scale)
            }
            return [try margin(first, node: adjusted)]
        case .crop:
            return try input.map { image in
                let requestedWidth = context.dimension(node.width), requestedHeight = context.dimension(node.height)
                let w = requestedWidth > 0 ? requestedWidth : image.width
                let h = requestedHeight > 0 ? requestedHeight : image.height
                let offset = node.offset ?? []
                let dx = offset.indices.contains(0) ? context.dimension(offset[0]) : 0
                let dy = offset.indices.contains(1) ? context.dimension(offset[1]) : 0
                let x = max(0, min((image.width - w)/2 + dx, image.width - w))
                let y = max(0, min((image.height - h)/2 + dy, image.height - h))
                return try image.cropped(x: x, y: y, width: w, height: h)
            }
        case .concat:
            return [try concat(input, direction: node.direction ?? "horizontal", alignment: node.alignment ?? "bottom",
                               spacing: context.dimension(node.spacing, default: Int(10 * context.scale)), color: RGBA.parse(node.background))]
        case .alignment: return [try align(input, node: node)]
        case .watermark:
            guard let first else { throw SemiError.image("水印缺少原图。") }
            return [try watermark(first, node: node)]
        case .watermarkWithTimestamp:
            guard let first else { throw SemiError.image("时间水印缺少原图。") }
            var textNode = node
            textNode.processorName = .multiRichText
            if textNode.height == nil { textNode.height = .pixels(Double(Int(Double(first.height) * 0.02))/context.scale) }
            guard let text = try process(textNode, input: [first]).first else { throw SemiError.image("无法生成时间文字。") }
            return [try Raster.canvas(width: first.width, height: first.height) { ctx in
                first.draw(in: ctx)
                text.draw(in: ctx, x: Int(Double(first.width) * 0.93) - text.width, y: Int(Double(first.height) * 0.95))
            }]
        }
    }

    private func loadSource(_ value: String) throws -> Raster {
        if value == "source" { return context.source }
        if value.hasPrefix("selected:"), let index = Int(value.dropFirst(9)), context.selectedURLs.indices.contains(index) {
            let url = context.selectedURLs[index]
            guard let image = CIImage(contentsOf: url, options: [.applyOrientationProperty: true]) else {
                throw SemiError.image("无法读取本批第 \(index + 1) 张照片。")
            }
            let scaled = image.transformed(by: CGAffineTransform(scaleX: context.scale, y: context.scale))
            try Raster.validateSize(width: Int(scaled.extent.width), height: Int(scaled.extent.height))
            guard let output = context.ciContext.createCGImage(scaled, from: scaled.extent, format: .RGBA8, colorSpace: Raster.colorSpace) else {
                throw SemiError.image("无法解码本批第 \(index + 1) 张照片。")
            }
            return Raster(image: output)
        }
        if value.hasPrefix("logo:") {
            guard let image = try context.resources.logo(String(value.dropFirst(5)), metadata: context.metadata) else {
                throw SemiError.invalid("无效 Logo 引用。")
            }
            return image
        }
        throw SemiError.invalid("图片来源支持 source、selected:序号 和 logo:文件名；请检查序号是否在本批范围内。")
    }

    private func alignmentOffset(_ size: Int, _ maximum: Int, _ alignment: String) -> Int {
        switch alignment.lowercased() {
        case "start", "top", "left": 0
        case "end", "bottom", "right": maximum - size
        default: (maximum - size)/2
        }
    }

    private func concat(_ images: [Raster], direction: String, alignment: String, spacing: Int, color: RGBA) throws -> Raster {
        guard !images.isEmpty else { throw SemiError.invalid("拼接至少需要一张图片。") }
        let horizontal = direction == "horizontal"
        let width = horizontal ? images.reduce(0) { $0 + $1.width } + spacing * (images.count - 1) : images.map(\.width).max()!
        let height = horizontal ? images.map(\.height).max()! : images.reduce(0) { $0 + $1.height } + spacing * (images.count - 1)
        return try Raster.canvas(width: width, height: height, color: color) { ctx in
            var position = 0
            for image in images {
                image.draw(in: ctx, x: horizontal ? position : alignmentOffset(image.width, width, alignment),
                           y: horizontal ? alignmentOffset(image.height, height, alignment) : position)
                position += (horizontal ? image.width : image.height) + spacing
            }
        }
    }

    private func align(_ images: [Raster], node: RenderNode) throws -> Raster {
        guard let width = images.map(\.width).max(), let height = images.map(\.height).max() else {
            throw SemiError.invalid("叠加至少需要一张图片。")
        }
        let sorted = images.enumerated().sorted { lhs, rhs in
            let l = node.weights?.indices.contains(lhs.offset) == true ? node.weights![lhs.offset] : 0
            let r = node.weights?.indices.contains(rhs.offset) == true ? node.weights![rhs.offset] : 0
            return l == r ? lhs.offset < rhs.offset : l < r
        }.map(\.element)
        return try Raster.canvas(width: width, height: height, color: RGBA.parse(node.background)) { ctx in
            for (index, image) in sorted.enumerated() {
                let offsets = node.offsets?.indices.contains(index) == true ? node.offsets![index] : []
                let dx = offsets.indices.contains(0) ? context.dimension(offsets[0]) : 0
                let dy = offsets.indices.contains(1) ? context.dimension(offsets[1]) : 0
                image.draw(in: ctx, x: alignmentOffset(image.width, width, node.horizontalAlignment ?? "center") - dx,
                           y: alignmentOffset(image.height, height, node.verticalAlignment ?? "center") - dy)
            }
        }
    }

    private func margin(_ image: Raster, node: RenderNode) throws -> Raster {
        let left = context.dimension(node.leftMargin), right = context.dimension(node.rightMargin)
        let top = context.dimension(node.topMargin), bottom = context.dimension(node.bottomMargin)
        return try Raster.canvas(width: image.width + left + right, height: image.height + top + bottom,
                                 color: RGBA.parse(node.marginColor, fallback: .white)) { image.draw(in: $0, x: left, y: top) }
    }

    private func blur(_ image: Raster, radius: Int, opaque: Bool) throws -> Raster {
        let source = opaque ? try Raster.canvas(width: image.width, height: image.height, color: .black) { image.draw(in: $0) } : image
        guard radius > 0 else { return source }
        let ciImage = CIImage(cgImage: source.image)
        let result = ciImage.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: radius]).cropped(to: ciImage.extent)
        guard let output = context.ciContext.createCGImage(result, from: ciImage.extent) else { throw SemiError.image("高斯模糊失败。") }
        return Raster(image: output)
    }

    private func shadow(_ image: Raster, node: RenderNode) throws -> Raster {
        let radius = context.dimension(node.shadowRadius, default: max(1, Int(30 * context.scale)))
        guard radius > 0 else { return image }
        let padding = radius * 2
        let color = try RGBA.parse(node.shadowColor, fallback: .black)
        var bytes = image.rgbaBytes()
        for index in stride(from: 0, to: bytes.count, by: 4) {
            bytes[index] = UInt8(color.r * 255); bytes[index + 1] = UInt8(color.g * 255); bytes[index + 2] = UInt8(color.b * 255)
            // 原版 putalpha 覆盖 shadow_color 的 alpha，这里保持一致。
        }
        let silhouette = try Raster.fromRGBA(bytes, width: image.width, height: image.height)
        let padded = try Raster.canvas(width: image.width + padding * 2, height: image.height + padding * 2) {
            silhouette.draw(in: $0, x: padding, y: padding)
        }
        var blurred = try blur(padded, radius: radius, opaque: false).rgbaBytes()
        for index in stride(from: 3, to: blurred.count, by: 4) {
            let alpha = pow(Double(blurred[index])/255, 1.5)
            blurred[index] = alpha < 0.01 ? 0 : UInt8(alpha * 255)
        }
        let shadow = try Raster.fromRGBA(blurred, width: padded.width, height: padded.height)
        return try Raster.canvas(width: padded.width, height: padded.height) { ctx in
            shadow.draw(in: ctx); image.draw(in: ctx, x: padding, y: padding)
        }
    }

    private func gradient(_ node: RenderNode) throws -> Raster {
        let width = context.dimension(node.width), height = context.dimension(node.height)
        guard width > 0, height > 0, Int64(width) * Int64(height) <= 80_000_000 else { throw SemiError.image("渐变尺寸无效。") }
        let start = try RGBA.parse(node.startColor, fallback: .black), end = try RGBA.parse(node.endColor, fallback: .white)
        let startValues = [start.r, start.g, start.b, start.a], endValues = [end.r, end.g, end.b, end.a]
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                var t: Double
                switch node.direction ?? "horizontal" {
                case "vertical": t = Double(y)/Double(max(1, height - 1))
                case "diagonal": t = Double(x + y)/Double(max(1, width + height - 2))
                case "radial":
                    let cx = Double(width)/2, cy = Double(height)/2
                    t = min(1, hypot(Double(x) - cx, Double(y) - cy)/hypot(cx, cy))
                default: t = Double(x)/Double(max(1, width - 1))
                }
                switch node.interpolateMethod ?? "linear" {
                case "ease_in": t = t*t
                case "ease_out": t = 1 - (1-t)*(1-t)
                case "ease_in_out": t = t < 0.5 ? 2*t*t : 1 - pow(-2*t+2, 2)/2
                default: break
                }
                for c in 0..<4 { bytes[(y*width+x)*4+c] = UInt8(max(0, min(255, (startValues[c] + (endValues[c]-startValues[c])*t)*255))) }
            }
        }
        return try Raster.fromRGBA(bytes, width: width, height: height)
    }

    private func watermark(_ image: Raster, node: RenderNode) throws -> Raster {
        let left = context.dimension(node.leftMargin), right = context.dimension(node.rightMargin), top = context.dimension(node.topMargin)
        let bottom = context.dimension(node.bottomMargin, default: Int(Double(image.height) * 0.12))
        let middle = context.dimension(node.middleSpacing, default: Int(Double(bottom) * 0.05))
        func block(_ name: String) throws -> Raster {
            var block = node.blocks?[name] ?? RenderNode(processorName: .richText)
            if block.height == nil { block.height = .pixels(Double(Int(Double(bottom) * 0.3))/context.scale) }
            return try render([block], initial: [])
        }
        let blocks = try ["left_top", "left_bottom", "right_top", "right_bottom"].map(block)
        let leftLogo = try context.resources.logo(node.leftLogo, metadata: context.metadata)
        let rightLogo = try context.resources.logo(node.rightLogo, metadata: context.metadata)
        let centerLogo = try context.resources.logo(node.centerLogo, metadata: context.metadata)
        func size(_ image: Raster) -> WatermarkGeometry.Size { .init(width: image.width, height: image.height) }
        let input = WatermarkGeometry.Input(image: size(image), left: left, right: right, top: top, bottom: bottom,
            middle: middle, delimiterWidth: context.dimension(node.delimiterWidth, default: Int(Double(image.width) * 0.003)),
            logoScale: node.logoScale ?? 1, centerHeight: context.dimension(node.centerLogoHeight),
            alignLeft: node.rightAlignment?.lowercased() == "left", blocks: blocks.map(size),
            leftLogo: leftLogo.map(size), rightLogo: rightLogo.map(size), centerLogo: centerLogo.map(size))
        let layout = WatermarkGeometry.resolve(input)
        func resized(_ image: Raster, to rect: WatermarkGeometry.Rect) throws -> Raster {
            try image.resized(width: rect.width, height: rect.height)
        }
        // 桌面对右 Logo 先按元素高度缩放，再随防重叠缩放；保留相同的两次采样顺序。
        let initialLogoHeight = max(1, Int(Double(max(blocks[0].height + blocks[1].height,
            blocks[2].height + blocks[3].height) + middle) * (node.logoScale ?? 1)))
        let initialLogoSize = rightLogo.map { size($0).resized(height: initialLogoHeight) }
        let preparedRightLogo: Raster?
        if let rightLogo, let initialLogoSize {
            preparedRightLogo = try rightLogo.resized(width: initialLogoSize.width, height: initialLogoSize.height)
        } else { preparedRightLogo = nil }
        return try Raster.canvas(width: layout.canvas.width, height: layout.canvas.height, color: RGBA.parse(node.color, fallback: .white)) { ctx in
            image.draw(in: ctx, x: left, y: top)
            for (logo, rect) in [(leftLogo, layout.leftLogo), (centerLogo, layout.centerLogo)] {
                if let logo, let rect { try resized(logo, to: rect).draw(in: ctx, x: rect.x, y: rect.y) }
            }
            for (block, rect) in zip(blocks, layout.blocks) {
                let result: Raster
                if block.width == rect.width && block.height == rect.height { result = block }
                else { result = try resized(block, to: rect) }
                result.draw(in: ctx, x: rect.x, y: rect.y)
            }
            if let delimiter = layout.delimiter {
                let raster = try Raster.canvas(width: delimiter.width, height: delimiter.height,
                                               color: RGBA.parse(node.delimiterColor, fallback: .black))
                raster.draw(in: ctx, x: delimiter.x, y: delimiter.y)
            }
            if let logo = preparedRightLogo, let rect = layout.rightLogo {
                let result: Raster
                if logo.width == rect.width && logo.height == rect.height { result = logo }
                else { result = try resized(logo, to: rect) }
                result.draw(in: ctx, x: rect.x, y: rect.y)
            }
        }
    }
}
