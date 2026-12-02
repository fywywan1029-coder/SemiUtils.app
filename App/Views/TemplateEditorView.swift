import SwiftUI

struct TemplateEditorView: View {
    let template: TemplateDocument
    let store: TemplateStore
    let onSave: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var json = ""
    @State private var error: String?
    @State private var showingName = false
    @State private var newName = ""
    @State private var creatingBlank = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                TextEditor(text: $json)
                    .font(.system(.caption, design: .monospaced))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .padding(.horizontal, 8)
                if let error { Text(error).font(.footnote).foregroundStyle(.red).padding().frame(maxWidth: .infinity, alignment: .leading) }
            }
            .navigationTitle("模板配置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("保存") { save(existingID: template.id) } }
                ToolbarItem(placement: .bottomBar) {
                    HStack {
                        Button("新建空白模板") { creatingBlank = true; newName = ""; showingName = true }
                        Spacer()
                        Button("另存为") { creatingBlank = false; newName = ""; showingName = true }
                    }
                }
            }
            .alert(creatingBlank ? "新建模板" : "另存为模板", isPresented: $showingName) {
                TextField("模板名称", text: $newName)
                Button("取消", role: .cancel) { }
                Button("保存") { saveAs() }
            } message: { Text("新建空白模板会原样输出照片；可以随后编辑节点。") }
            .onAppear {
                if json.isEmpty { json = String(data: (try? template.encoded()) ?? Data(), encoding: .utf8) ?? "" }
            }
        }
    }

    private func save(existingID: String?) {
        do { let id = try store.save(json: json, existingID: existingID); onSave(id); dismiss() }
        catch { self.error = error.localizedDescription }
    }

    private func saveAs() {
        do {
            let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { throw SemiError.invalid("模板名称不能为空。") }
            let original = try TemplateDocument.decode(Data(json.utf8))
            let copy = TemplateDocument(schemaVersion: 1, id: "custom_" + UUID().uuidString.lowercased(),
                                        name: name, nodes: creatingBlank ? [] : original.nodes)
            let id = try store.save(json: String(decoding: copy.encoded(), as: UTF8.self), existingID: nil)
            onSave(id); dismiss()
        } catch { self.error = error.localizedDescription }
    }
}
