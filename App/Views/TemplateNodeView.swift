import SwiftUI

struct TemplateNodeView: View {
    @Bindable var draft: TemplateEditorDraft
    let path: TemplatePath
    let title: String
    @State private var effectExpanded: Bool?
    private var node: TemplateJSON? { draft.value(path) }
    private var processor: String { node?["processor_name"]?.string ?? "" }
    private var fields: [String] { TemplateEditorSchema.nodeFields[processor] ?? [] }
    private var extraFields: [TemplateField] {
        TemplateEditorSchema.fields.filter { !fields.contains($0.id) && !["select", "sources"].contains($0.id) && node?[$0.id] != nil }
    }
    private var unknownCount: Int {
        let known = Set(TemplateEditorSchema.fields.map(\.id) + ["processor_name", "blocks", "text_segments"])
        return node?.members?.filter { !known.contains($0.key) }.count ?? 0
    }

    var body: some View {
        Form {
            Section("处理方式") {
                LabeledContent("处理器", value: TemplateEditorSchema.processorTitles[processor] ?? processor)
                if let effect = TemplateEditorSchema.effectFields[processor] {
                    Toggle("启用效果", isOn: Binding(get: {
                        effectExpanded ?? draft.effectIsEnabled(at: path, keys: effect)
                    }, set: { enabled in
                        guard draft.canSave else { draft.error = "请先修正标红的数值。"; return }
                        if draft.setEffectEnabled(enabled, at: path, keys: effect) { effectExpanded = enabled }
                    }))
                }
            }
            if processor == "watermark" || node?["blocks"] != nil { blockSection }
            if ["multi_rich_text", "watermark_with_timestamp"].contains(processor) || node?["text_segments"] != nil {
                Section("文字内容") {
                    NavigationLink {
                        TemplateSegmentsView(draft: draft, path: path + [.key("text_segments")])
                    } label: { LabeledContent("文字分段", value: "\(node?["text_segments"]?.elements?.count ?? 0) 段") }
                }
            }
            Section("参数") {
                if effectIsEnabled {
                    ForEach(fields, id: \.self) { key in
                        if let field = TemplateEditorSchema.field(key, processor: processor) { TemplateParameterRow(draft: draft, parent: path, field: field) }
                    }
                } else { Text("效果已关闭，开启后可调节参数。").foregroundStyle(.secondary) }
            }
            Section("节点输入") {
                ForEach(["select", "sources"], id: \.self) { key in
                    if let field = TemplateEditorSchema.field(key) { TemplateParameterRow(draft: draft, parent: path, field: field) }
                }
            }
            if !extraFields.isEmpty {
                Section("其他已存参数") {
                    ForEach(extraFields) { field in TemplateParameterRow(draft: draft, parent: path, field: field) }
                }
            }
            if unknownCount > 0 {
                Section { Text("另有 \(unknownCount) 个扩展属性原样保留，可在“高级”页面查看或编辑。").font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .onAppear {
            // 展开状态与数值分离，输入 0 或负数时不要立即移走正在编辑的输入框。
            if effectExpanded == nil { effectExpanded = effectIsEnabled }
        }
    }

    private var effectIsEnabled: Bool {
        guard let keys = TemplateEditorSchema.effectFields[processor] else { return true }
        return effectExpanded ?? draft.effectIsEnabled(at: path, keys: keys)
    }

    private var blockSection: some View {
        Section("水印文字区块") {
            ForEach(TemplateEditorSchema.blockNames, id: \.0) { key, title in
                let blockPath = path + [.key("blocks"), .key(key)]
                if draft.value(blockPath)?.members != nil {
                    NavigationLink(title) { TemplateNodeView(draft: draft, path: blockPath, title: title) }
                        .contextMenu { Button("移除区块，沿用默认", role: .destructive) { draft.set(nil, at: blockPath) } }
                } else {
                    Button("设置\(title)") {
                        if node?["blocks"]?.members == nil { draft.set(.object([]), at: path + [.key("blocks")]) }
                        draft.set(TemplateEditorSchema.newNode(.richText), at: blockPath)
                    }
                }
            }
            if let blocks = node?["blocks"]?.members {
                ForEach(blocks.filter { member in !TemplateEditorSchema.blockNames.contains { $0.0 == member.key } }, id: \.key) { member in
                    NavigationLink(member.key) {
                        TemplateNodeView(draft: draft, path: path + [.key("blocks"), .key(member.key)], title: member.key)
                    }
                }
            }
        }
    }
}

struct TemplateSegmentsView: View {
    @Bindable var draft: TemplateEditorDraft
    let path: TemplatePath
    private var segments: [TemplateJSON] { draft.value(path)?.elements ?? [] }
    var body: some View {
        List {
            Section {
                ForEach(segments.indices, id: \.self) { index in
                    NavigationLink {
                        TemplateSegmentView(draft: draft, path: path + [.index(index)], title: "第 \(index + 1) 段")
                    } label: {
                        VStack(alignment: .leading) {
                            Text("第 \(index + 1) 段")
                            Text(segments[index]["text"]?.string ?? "空文字").lineLimit(2).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { draft.editArray(at: path, deleting: $0, minimumCount: 1) }
                .onMove { draft.moveArray(at: path, from: $0, to: $1) }
            } footer: { Text("各段按顺序拼接，可分别设置字体、颜色和加粗。多段文字节点至少需要一段。") }
            Section {
                Button("添加文字分段", systemImage: "plus") { draft.append(.object([("text", .string("文字"))]), at: path) }
                    .disabled(segments.count >= 50)
            }
        }
        .navigationTitle("文字分段").navigationBarTitleDisplayMode(.inline)
        .toolbar { EditButton() }
    }
}

struct TemplateSegmentView: View {
    @Bindable var draft: TemplateEditorDraft
    let path: TemplatePath
    let title: String
    var body: some View {
        Form {
            Section {
                ForEach(TemplateEditorSchema.segmentFields, id: \.self) { key in
                    if let field = TemplateEditorSchema.field(key) { TemplateParameterRow(draft: draft, parent: path, field: field) }
                }
            }
            Section { Text("此段的其他属性保持原样，保存时不会重新生成整段配置。").font(.footnote).foregroundStyle(.secondary) }
        }
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
    }
}
