import PhotosUI
import SwiftUI

struct ContentView: View {
    @State private var store = TemplateStore()
    @State private var model = EditorModel()
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var showingEditor = false
    @State private var showingPreview = false
    @State private var showingAbout = false
    @AppStorage("selectedTemplate") private var selectedTemplate = "reference_frame"
    @AppStorage("referenceFrameMigration") private var referenceFrameMigration = false
    @AppStorage("outputQuality") private var quality = 60.0
    @AppStorage("theme") private var theme = ""

    private var template: TemplateDocument? { store.template(id: selectedTemplate) ?? store.templates.first }
    private var busy: Bool { model.importing || model.exporting }
    private var previewKey: String { "\(model.currentID?.uuidString ?? "")|\(selectedTemplate)|\(theme)|\(store.templates.count)" }

    var body: some View {
        NavigationStack {
            watermarkForm
                .navigationTitle("照片水印")
                .navigationBarTitleDisplayMode(.inline)
                .navigationDestination(isPresented: $showingAbout) {
                    AboutView()
                        .navigationTitle("关于")
                        .navigationBarTitleDisplayMode(.inline)
            }
        }
        .onAppear {
            if !referenceFrameMigration {
                if selectedTemplate == "folder_timestamp" { selectedTemplate = "reference_frame" }
                referenceFrameMigration = true
            }
        }
        .sheet(isPresented: $showingEditor) {
            if let template {
                TemplateEditorView(template: template, store: store) { id in
                    selectedTemplate = id
                    refreshPreview()
                }
            }
        }
        .fullScreenCover(isPresented: $showingPreview) {
            if let image = model.preview { PreviewImageView(image: image) }
        }
        .alert("无法完成操作", isPresented: Binding(get: { model.error != nil || store.error != nil }, set: { if !$0 { model.error = nil; store.error = nil } })) {
            Button("好", role: .cancel) { model.error = nil; store.error = nil }
        } message: { Text(model.error ?? store.error ?? "未知错误") }
        .onChange(of: pickerItems) { _, items in
            Task { await model.importPhotos(items); refreshPreview() }
        }
        .onChange(of: previewKey) { refreshPreview() }
        .task {
            if !store.templates.contains(where: { $0.id == selectedTemplate }), let first = store.templates.first { selectedTemplate = first.id }
        }
    }

    private var watermarkForm: some View {
        Form {
            Section {
                PhotosPicker(selection: $pickerItems, selectionBehavior: .ordered, matching: .images,
                             preferredItemEncoding: .current) {
                    Label(model.photos.isEmpty ? "从相册选择照片" : "重新选择照片", systemImage: "photo.on.rectangle")
                }
                .disabled(busy)
                if !model.photos.isEmpty {
                    Text("已选 \(model.photos.count) 张").foregroundStyle(.secondary)
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            ForEach(model.photos) { photo in
                                Button {
                                    model.currentID = photo.id
                                } label: {
                                    Image(decorative: photo.thumbnail.image, scale: 1)
                                        .resizable().scaledToFill().frame(width: 64, height: 64).clipped()
                                        .overlay { RoundedRectangle(cornerRadius: 6).stroke(model.currentID == photo.id ? Color.accentColor : .clear, lineWidth: 3) }
                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                }.buttonStyle(.plain).disabled(busy).accessibilityLabel(photo.name)
                            }
                        }.padding(.vertical, 3)
                    }
                }
            }
            Section("成片预览") {
                if let image = model.preview {
                    Button { showingPreview = true } label: {
                        Image(decorative: image.image, scale: 1)
                            .resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: 440)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("点按查看大图")
                    .accessibilityHint("全屏查看当前照片的水印预览")
                } else if model.previewing {
                    ProgressView("正在生成预览…").frame(maxWidth: .infinity, minHeight: 160)
                } else {
                    ContentUnavailableView("选择照片后预览", systemImage: "photo")
                }
            }
            Section("水印配置") {
                Picker("模板", selection: $selectedTemplate) {
                    ForEach(store.templates) { template in Text(template.name).tag(template.id) }
                }
                if template?.needsTheme == true { TextField("主题名称", text: $theme) }
                HStack {
                    Text("输出质量")
                    Slider(value: $quality, in: 60...100, step: 1)
                    Text("\(Int(quality))").monospacedDigit().frame(width: 32)
                }
                Button("编辑模板") { showingEditor = true }
            }
            .disabled(busy)
            Section {
                VStack(spacing: 0) {
                    Button {
                        guard let template else { return }
                        Task {
                            await model.export(template: template, theme: theme, quality: Int(quality))
                            refreshPreview()
                        }
                    } label: {
                        Label("处理并保存 \(model.photos.count) 张", systemImage: "square.and.arrow.down")
                            .frame(maxWidth: .infinity)
                    }
                    .disabled(busy || model.photos.isEmpty || template == nil)

                    if model.importing || model.exporting || !model.status.isEmpty || !model.failures.isEmpty {
                        Divider().padding(.vertical, 12)
                    }

                    if model.importing { ProgressView(model.status) }
                    else if model.exporting {
                        ProgressView(value: Double(model.completed), total: Double(max(1, model.photos.count)))
                        Text(model.status).font(.footnote)
                    } else if !model.status.isEmpty {
                        Text(model.status).font(.footnote).foregroundStyle(.secondary)
                    }
                    if !model.failures.isEmpty {
                        DisclosureGroup("失败详情（\(model.failures.count)）") {
                            ForEach(Array(model.failures.enumerated()), id: \.offset) { _, failure in Text(failure).font(.footnote) }
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .listRowSeparator(.hidden)
            } footer: {
                Text("保存为相册中的新照片。PNG 无损保存；输出不主动复制原始 EXIF 和定位信息。")
            }
            Section {
                Button("关于") { showingAbout = true }
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
        }
    }

    private func refreshPreview() {
        guard !busy else { return }
        model.requestPreview(template: template, theme: theme)
    }
}

private struct PreviewImageView: View {
    let image: Raster
    @Environment(\.dismiss) private var dismiss
    @State private var scale: CGFloat = 1
    @State private var baseScale: CGFloat = 1
    @State private var offset = CGSize.zero
    @State private var baseOffset = CGSize.zero

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topTrailing) {
                Color.black.ignoresSafeArea()
                Image(decorative: image.image, scale: 1)
                    .resizable().scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.horizontal, 12)
                    .scaleEffect(scale)
                    .offset(offset)
                    .contentShape(Rectangle())
                    .gesture(
                        MagnifyGesture()
                            .onChanged { value in
                                scale = min(max(baseScale * value.magnification, 1), 6)
                                offset = clamped(offset, scale: scale, in: geometry.size)
                            }
                            .onEnded { _ in
                                baseScale = scale
                                if scale == 1 {
                                    offset = .zero
                                    baseOffset = .zero
                                } else {
                                    baseOffset = offset
                                }
                            }
                    )
                    .simultaneousGesture(
                        DragGesture()
                            .onChanged { value in
                                guard scale > 1 else { return }
                                offset = clamped(
                                    CGSize(width: baseOffset.width + value.translation.width,
                                           height: baseOffset.height + value.translation.height),
                                    scale: scale,
                                    in: geometry.size
                                )
                            }
                            .onEnded { _ in baseOffset = offset }
                    )
                    .onTapGesture(count: 2) { toggleZoom(in: geometry.size) }
                    .accessibilityLabel("水印成片大图")
                    .accessibilityHint("双指捏合或双击缩放；放大后可拖动查看")
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .buttonStyle(.plain)
                .padding(.top, 12)
                .padding(.trailing, 16)
                .accessibilityLabel("关闭大图")
            }
        }
        .statusBarHidden()
    }

    private func toggleZoom(in container: CGSize) {
        if scale > 1 {
            scale = 1
            baseScale = 1
            offset = .zero
            baseOffset = .zero
        } else {
            scale = 2.5
            baseScale = 2.5
            offset = clamped(offset, scale: scale, in: container)
        }
    }

    private func clamped(_ proposed: CGSize, scale: CGFloat, in container: CGSize) -> CGSize {
        let contentWidth = max(1, container.width - 24)
        let fit = min(contentWidth / CGFloat(image.width), container.height / CGFloat(image.height))
        let rendered = CGSize(width: CGFloat(image.width) * fit, height: CGFloat(image.height) * fit)
        let maxX = max(0, rendered.width * (scale - 1) / 2)
        let maxY = max(0, rendered.height * (scale - 1) / 2)
        return CGSize(width: min(max(proposed.width, -maxX), maxX),
                      height: min(max(proposed.height, -maxY), maxY))
    }
}
