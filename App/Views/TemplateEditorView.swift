import SwiftUI

struct TemplateEditorView: View {
    let template: TemplateDocument
    let store: TemplateStore
    let onSave: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var draft: TemplateEditorDraft?
    @State private var error: String?
    @State private var showingName = false
    @State private var showingAdvanced = false
    @State private var newName = ""
    @State private var creatingBlank = false

    var body: some View {
        NavigationStack {
            Group {
                if let draft { editor(draft) }
                else { ContentUnavailableView("正在读取模板", systemImage: "slider.horizontal.3") }
            }
            .navigationTitle("模板配置").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }.disabled(draft == nil || draft?.canSave == false)
                }
                ToolbarItem(placement: .bottomBar) {
                    HStack {
                        Button("新建空白模板") { creatingBlank = true; newName = ""; showingName = true }
                        Spacer()
                        Button("另存为") { creatingBlank = false; newName = ""; showingName = true }
                    }.disabled(draft == nil || draft?.canSave == false)
                }
            }
            .alert(creatingBlank ? "新建模板" : "另存为模板", isPresented: $showingName) {
                TextField("模板名称", text: $newName)
                Button("取消", role: .cancel) { }
                Button("保存") { saveAs() }
            } message: { Text(creatingBlank ? "空白模板会原样输出照片，之后可添加处理节点。" : "保留当前所有配置，以新名称保存。") }
            .sheet(isPresented: $showingAdvanced) {
                if let draft { AdvancedTemplateJSONView(draft: draft) }
            }
            .task {
                guard draft == nil else { return }
                do { draft = try TemplateEditorDraft(data: store.editingData(for: template)) }
                catch { self.error = error.localizedDescription }
            }
        }
        .alert("无法完成操作", isPresented: Binding(get: { error != nil || draft?.error != nil }, set: {
            if !$0 { error = nil; draft?.error = nil }
        })) {
            Button("好", role: .cancel) { error = nil; draft?.error = nil }
        } message: { Text(error ?? draft?.error ?? "未知错误") }
    }

    private func editor(_ draft: TemplateEditorDraft) -> some View {
        Form {
            Section("模板") {
                TextField("名称", text: Binding(get: { draft.value([.key("name")])?.string ?? "" }, set: {
                    draft.set(.string($0), at: [.key("name")])
                }))
            }
            Section {
                ForEach(draft.nodes.indices, id: \.self) { index in
                    let node = draft.nodes[index]
                    let processor = node["processor_name"]?.string ?? ""
                    NavigationLink {
                        TemplateNodeView(draft: draft, path: [.key("nodes"), .index(index)],
                                         title: TemplateEditorSchema.processorTitles[processor] ?? processor)
                    } label: {
                        HStack {
                            Text("\(index + 1)").monospacedDigit().foregroundStyle(.secondary).frame(width: 24)
                            VStack(alignment: .leading) {
                                Text(TemplateEditorSchema.processorTitles[processor] ?? processor)
                                if let keys = TemplateEditorSchema.effectFields[processor] {
                                    Text(draft.effectIsEnabled(at: [.key("nodes"), .index(index)], keys: keys) ? "已开启" : "已关闭")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                .onDelete { offsets in
                    do { try draft.reorderNodes(draft.nodes.indices.filter { !offsets.contains($0) }) }
                    catch { self.error = error.localizedDescription }
                }
                .onMove { source, destination in
                    let old = Array(draft.nodes.indices)
                    let moving = source.sorted()
                    var order = old.filter { !source.contains($0) }
                    order.insert(contentsOf: moving, at: max(0, min(order.count, destination - source.filter { $0 < destination }.count)))
                    do { try draft.reorderNodes(order) }
                    catch { self.error = error.localizedDescription }
                }
                Menu {
                    ForEach(Processor.allCases, id: \.rawValue) { processor in
                        Button(TemplateEditorSchema.processorTitles[processor.rawValue] ?? processor.rawValue) { draft.appendNode(processor) }
                    }
                } label: { Label("添加处理节点", systemImage: "plus.circle") }
            } header: {
                HStack { Text("处理顺序"); Spacer(); EditButton().font(.subheadline) }
            } footer: {
                Text("按顺序执行。点按节点调节参数；使用“编辑”删除或拖动排序。未设置的参数继续沿用原有默认值。")
            }
            Section {
                Button("高级：查看／编辑原始 JSON", systemImage: "curlybraces") { showingAdvanced = true }
                    .disabled(!draft.canSave)
                if !draft.canSave {
                    Text("有数值尚未填写完整。请返回对应参数修正，或长按参数恢复默认。").font(.footnote).foregroundStyle(.red)
                }
            } footer: {
                Text("保存后返回首页，即可使用当前照片查看成片预览。")
            }
        }
    }

    private func save() {
        guard let draft else { return }
        do {
            let data = try draft.dataForSaving()
            let id = try store.save(json: String(decoding: data, as: UTF8.self), existingID: template.id)
            onSave(id); dismiss()
        } catch { self.error = error.localizedDescription }
    }

    private func saveAs() {
        guard let draft else { return }
        do {
            let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { throw SemiError.invalid("模板名称不能为空。") }
            let data = try draft.copyData(name: name, blank: creatingBlank)
            let id = try store.save(json: String(decoding: data, as: UTF8.self), existingID: nil)
            onSave(id); dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

private struct AdvancedTemplateJSONView: View {
    @Bindable var draft: TemplateEditorDraft
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var error: String?

    init(draft: TemplateEditorDraft) {
        self.draft = draft
        _text = State(initialValue: draft.root.serialized)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading) {
                TextEditor(text: $text).font(.system(.caption, design: .monospaced))
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
                if let error { Text(error).font(.footnote).foregroundStyle(.red).padding() }
            }
            .navigationTitle("原始 JSON").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("应用") {
                        do { try draft.replaceFromAdvanced(text); dismiss() }
                        catch { self.error = error.localizedDescription }
                    }
                }
            }
        }
    }
}
