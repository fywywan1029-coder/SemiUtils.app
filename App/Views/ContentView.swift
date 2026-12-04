import PhotosUI
import SwiftUI

private enum AppPage: Hashable {
    case watermark
    case about
}

struct ContentView: View {
    @State private var store = TemplateStore()
    @State private var model = EditorModel()
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var showingEditor = false
    @State private var showingPreview = false
    @State private var selectedPage: AppPage = .watermark
    @AppStorage("selectedTemplate") private var selectedTemplate = "reference_frame"
    @AppStorage("referenceFrameMigration") private var referenceFrameMigration = false
    @AppStorage("outputQuality") private var quality = 60.0
    @AppStorage("theme") private var theme = ""

    private var template: TemplateDocument? { store.template(id: selectedTemplate) ?? store.templates.first }
    private var busy: Bool { model.importing || model.exporting }
    private var previewKey: String { "\(model.currentID?.uuidString ?? "")|\(selectedTemplate)|\(theme)|\(store.templates.count)" }

    var body: some View {
        NavigationStack {
            Group {
                switch selectedPage {
                case .watermark: watermarkForm
                case .about: AboutView()
                }
            }
            .navigationTitle(selectedPage == .watermark ? "照片水印" : "关于")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                PageDock(selection: $selectedPage)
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
                if model.importing { ProgressView(model.status) }
                else if model.exporting {
                    ProgressView(value: Double(model.completed), total: Double(max(1, model.photos.count)))
                    Text(model.status).font(.footnote)
                } else if !model.status.isEmpty { Text(model.status).font(.footnote).foregroundStyle(.secondary) }
                if !model.failures.isEmpty {
                    DisclosureGroup("失败详情（\(model.failures.count)）") {
                        ForEach(Array(model.failures.enumerated()), id: \.offset) { _, failure in Text(failure).font(.footnote) }
                    }
                }
            } footer: {
                Text("保存为相册中的新照片。PNG 无损保存；输出不主动复制原始 EXIF 和定位信息。")
            }
        }
    }

    private func refreshPreview() {
        guard !busy else { return }
        model.requestPreview(template: template, theme: theme)
    }
}

private struct PageDock: View {
    @Binding var selection: AppPage

    var body: some View {
        HStack(spacing: 0) {
            dockButton(.watermark, label: "水印") {
                Image("WatermarkTab")
                    .resizable().scaledToFit()
            }
            dockButton(.about, label: "关于") {
                Image("AboutTab")
                    .resizable().scaledToFit()
            }
        }
        .padding(.horizontal, 52)
        .padding(.top, 8)
        .padding(.bottom, 4)
        .frame(maxWidth: .infinity)
        .background(.bar)
        .overlay(alignment: .top) { Rectangle().fill(.quaternary).frame(height: 0.5) }
    }

    private func dockButton<Icon: View>(_ page: AppPage, label: String, @ViewBuilder icon: () -> Icon) -> some View {
        Button { selection = page } label: {
            icon()
                .frame(width: 30, height: 30)
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .background {
                    if selection == page {
                        RoundedRectangle(cornerRadius: 10).fill(Color.accentColor.opacity(0.12))
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selection == page ? .isSelected : [])
    }
}

private struct PreviewImageView: View {
    let image: Raster
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            Image(decorative: image.image, scale: 1)
                .resizable().scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 12)
                .accessibilityLabel("水印成片大图")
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
        .statusBarHidden()
    }
}
