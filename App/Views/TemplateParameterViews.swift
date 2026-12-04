import SwiftUI
import UIKit

struct TemplateParameterRow: View {
    @Bindable var draft: TemplateEditorDraft
    let parent: TemplatePath
    let field: TemplateField
    private var path: TemplatePath { parent + [.key(field.id)] }

    var body: some View {
        Group {
            if let value = draft.value(path), !isNull(value) {
                control(value)
            } else {
                HStack {
                    Text(field.title)
                    Spacer()
                    Text(draft.value(path) == nil ? "沿用默认" : "空值").foregroundStyle(.secondary)
                    Button("自定义") { draft.set(field.initial, at: path) }.buttonStyle(.borderless)
                }
            }
        }
        .contextMenu {
            if draft.value(path) != nil {
                Button("移除自定义值，沿用默认", systemImage: "arrow.uturn.backward") { draft.set(nil, at: path) }
            }
        }
    }

    @ViewBuilder private func control(_ value: TemplateJSON) -> some View {
        switch field.kind {
        case .text:
            if value.string != nil {
                VStack(alignment: .leading, spacing: 8) {
                    TextField(field.title, text: stringBinding, axis: .vertical)
                        .autocorrectionDisabled().textInputAutocapitalization(.never)
                    if field.id == "text" { TemplatePlaceholderMenu(draft: draft, path: path) }
                }
            } else { preservedType }
        case .number:
            if value.number != nil { TemplateNumberRow(draft: draft, path: path, title: field.title) }
            else { preservedType }
        case .dimension:
            TemplateDimensionRow(draft: draft, path: path, title: field.title)
        case .boolean:
            if value.bool != nil {
                Toggle(field.title, isOn: Binding(get: { draft.value(path)?.bool ?? false }, set: { draft.set(.bool($0), at: path) }))
            } else { preservedType }
        case .color:
            if value.string != nil {
                VStack(alignment: .leading, spacing: 3) {
                    ColorPicker(field.title, selection: colorBinding, supportsOpacity: field.id != "shadow_color")
                    Text(value.string ?? "").font(.caption).foregroundStyle(.secondary)
                    if field.id == "shadow_color" { Text("阴影透明度由原有算法决定。").font(.caption).foregroundStyle(.secondary) }
                }
            } else { preservedType }
        case .choice(let options): choice(options: options)
        case .font: choice(options: TemplateEditorSchema.fonts)
        case .logo: choice(options: ["", "auto"] + TemplateEditorSchema.logos)
        case .integers, .dimensions, .offsets, .sources:
            if let elements = value.elements {
                NavigationLink {
                    TemplateArrayView(draft: draft, path: path, kind: field.kind, title: field.title,
                                      minimumCount: ["select", "sources"].contains(field.id) ? 1 : 0)
                } label: { LabeledContent(field.title, value: "\(elements.count) 项") }
            } else { preservedType }
        }
    }

    private var stringBinding: Binding<String> {
        Binding(get: { draft.value(path)?.string ?? "" }, set: { draft.set(.string($0), at: path) })
    }
    private var preservedType: some View {
        LabeledContent(field.title, value: "保留原有类型；可在高级页面编辑").font(.footnote)
    }
    @ViewBuilder private func choice(options: [String]) -> some View {
        if let current = draft.value(path)?.string {
            Picker(field.title, selection: stringBinding) {
                if !options.contains(current) { Text(label(current)).tag(current) }
                ForEach(options, id: \.self) { Text(label($0)).tag($0) }
            }
        } else { preservedType }
    }
    private func label(_ value: String) -> String {
        if value.isEmpty { return "不显示" }
        if value == "auto" { return "自动识别品牌" }
        if value == "SpecialAlphabets P04 Regular.otf" { return "原版 Z 字形兼容字体" }
        let fonts = ["AlibabaPuHuiTi-2-45-Light.otf": "阿里巴巴普惠体 · Light",
                     "AlibabaPuHuiTi-2-85-Bold.otf": "阿里巴巴普惠体 · Bold"]
        return fonts[value] ?? TemplateEditorSchema.choiceTitles[value] ?? value
    }
    private var colorBinding: Binding<Color> {
        Binding(get: {
            let rgba = (try? RGBA.parse(draft.value(path)?.string)) ?? .clear
            return Color(.sRGB, red: rgba.r, green: rgba.g, blue: rgba.b, opacity: rgba.a)
        }, set: { color in
            var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
            guard UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return }
            let channels = [red, green, blue, alpha].map { Int((max(0, min(1, $0)) * 255).rounded()) }
            let hex = String(format: "#%02X%02X%02X%02X", channels[0], channels[1], channels[2], channels[3])
            draft.set(.string(hex), at: path)
        })
    }
    private func isNull(_ value: TemplateJSON) -> Bool { if case .null = value.value { return true }; return false }
}

struct TemplatePlaceholderMenu: View {
    @Bindable var draft: TemplateEditorDraft
    let path: TemplatePath
    var body: some View {
        Menu {
            ForEach(TemplateEditorSchema.placeholders, id: \.1) { title, key in
                Button(title) {
                    draft.set(.string((draft.value(path)?.string ?? "") + "${" + key + "}"), at: path)
                }
            }
        } label: { Label("插入拍摄信息", systemImage: "plus.circle").font(.caption) }
    }
}

struct TemplateNumberRow: View {
    @Bindable var draft: TemplateEditorDraft
    let path: TemplatePath
    let title: String
    var integer = false
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title)
                Spacer()
                TextField("数值", text: Binding(get: {
                    draft.numberText[path] ?? draft.value(path)?.number ?? ""
                }, set: { draft.setNumber($0, at: path, integer: integer) }))
                .multilineTextAlignment(.trailing).keyboardType(.numbersAndPunctuation)
                .autocorrectionDisabled().textInputAutocapitalization(.never)
                .accessibilityLabel(title)
                Stepper("微调\(title)", onIncrement: { step(1) }, onDecrement: { step(-1) })
                    .labelsHidden().disabled(draft.numberIsInvalid(path))
            }
            if draft.numberIsInvalid(path) { Text(integer ? "请输入有效整数。" : "请输入有效数值，使用英文小数点。").font(.caption).foregroundStyle(.red) }
        }
    }

    private func step(_ delta: Double) {
        draft.stepNumber(at: path, by: Int(delta), integer: integer)
    }
}

struct TemplateDimensionRow: View {
    @Bindable var draft: TemplateEditorDraft
    let path: TemplatePath
    let title: String

    private var unit: String {
        let value = draft.value(path)
        if value?.number != nil { return "pixels" }
        return value?.members?.first?.key ?? "unknown"
    }
    private var scalarPath: TemplatePath { unit == "pixels" ? path : path + [.key(unit)] }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                Picker("单位", selection: Binding(get: { unit }, set: changeUnit)) {
                    Text("像素").tag("pixels")
                    Text("原图宽度 %").tag("vw")
                    Text("原图高度 %").tag("vh")
                    Text("取最小值").tag("min")
                    if !["pixels", "vw", "vh", "min"].contains(unit) { Text("保留原有结构").tag(unit) }
                }.labelsHidden()
            }
            if unit == "min", draft.value(path + [.key("min")])?.elements != nil {
                NavigationLink("编辑各个候选尺寸") {
                    TemplateArrayView(draft: draft, path: path + [.key("min")], kind: .dimensions, title: title, minimumCount: 1)
                }
            } else if draft.value(scalarPath)?.number != nil {
                TemplateNumberRow(draft: draft, path: scalarPath, title: "数值")
            } else {
                Text("原有结构已保留，可在高级页面编辑。").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func changeUnit(_ newUnit: String) {
        guard newUnit != unit else { return }
        guard draft.canSave else { draft.error = "请先修正标红的数值。"; return }
        let previous = draft.value(path) ?? .number("0")
        let scalar = draft.value(scalarPath)?.number ?? "0"
        let replacement: TemplateJSON
        switch newUnit {
        case "pixels": replacement = .number(scalar)
        case "vw", "vh": replacement = .object([(newUnit, .number(scalar))])
        case "min": replacement = .object([("min", TemplateJSON(.array([previous])))])
        default: return
        }
        draft.set(replacement, at: path)
        draft.numberText.removeValue(forKey: scalarPath)
    }
}

struct TemplateArrayView: View {
    @Bindable var draft: TemplateEditorDraft
    let path: TemplatePath
    let kind: TemplateField.Kind
    let title: String
    var minimumCount = 0
    private var elements: [TemplateJSON] { draft.value(path)?.elements ?? [] }

    var body: some View {
        List {
            Section {
                ForEach(elements.indices, id: \.self) { index in
                    elementRow(index)
                }
                .onDelete { offsets in
                    draft.editArray(at: path, deleting: offsets, minimumCount: minimumCount)
                }
                .onMove { draft.moveArray(at: path, from: $0, to: $1) }
            } footer: { Text(explanation) }
            Section { Button("添加一项", systemImage: "plus") { draft.append(initialItem, at: path) } }
        }
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .toolbar { EditButton() }
    }

    @ViewBuilder private func elementRow(_ index: Int) -> some View {
        let itemPath = path + [.index(index)]
        switch kind {
        case .integers:
            TemplateNumberRow(draft: draft, path: itemPath, title: "第 \(index + 1) 项", integer: true)
        case .dimensions:
            TemplateDimensionRow(draft: draft, path: itemPath, title: axisLabel(index))
        case .offsets:
            NavigationLink("第 \(index + 1) 层") {
                TemplateArrayView(draft: draft, path: itemPath, kind: .dimensions, title: "第 \(index + 1) 层偏移")
            }
        case .sources: TemplateSourceRow(draft: draft, path: itemPath, title: "第 \(index + 1) 张")
        default: Text("保留原有内容")
        }
    }
    private func axisLabel(_ index: Int) -> String {
        if path.last == .key("offset") || path.contains(.key("offsets")) {
            if index == 0 { return "水平偏移 X" }
            if index == 1 { return "垂直偏移 Y" }
        }
        return "第 \(index + 1) 项"
    }
    private var initialItem: TemplateJSON {
        switch kind {
        case .sources: .string("source")
        case .offsets: TemplateJSON(.array([.number("0"), .number("0")]))
        default: .number("0")
        }
    }
    private var explanation: String {
        if path.last == .key("select") { return "0 表示原图，1 表示第一个节点的输出，以此类推。只能引用当前节点之前的结果。" }
        if path.last == .key("weights") { return "数值越大的图片绘制越靠上；顺序与原有叠加规则一致。" }
        if path.last == .key("sources") { return "设置图片来源会覆盖此节点的常规输入。批量照片序号从 0 开始。" }
        return "尺寸始终相对于输入原图计算。编辑列表不会自动补齐或删除其他项。"
    }
}

struct TemplateSourceRow: View {
    @Bindable var draft: TemplateEditorDraft
    let path: TemplatePath
    let title: String
    private var current: String { draft.value(path)?.string ?? "" }
    private var mode: String {
        if current == "source" { return "source" }
        if current.hasPrefix("selected:") { return "selected" }
        if current.hasPrefix("logo:") { return "logo" }
        return "custom"
    }
    var body: some View {
        VStack(alignment: .leading) {
            Picker(title, selection: Binding(get: { mode }, set: { mode in
                let value = mode == "source" ? "source" : mode == "selected" ? "selected:0" : mode == "logo" ? "logo:default.png" : current
                draft.set(.string(value), at: path)
            })) {
                Text("当前原图").tag("source")
                Text("本批照片").tag("selected")
                Text("品牌 Logo").tag("logo")
                if mode == "custom" { Text("原有来源").tag("custom") }
            }
            if mode == "selected" {
                TextField("批次索引（从 0 开始）", text: Binding(get: {
                    draft.numberText[path] ?? String(current.dropFirst(9))
                }, set: {
                    draft.setSelectedSourceIndex($0, at: path)
                })).keyboardType(.numberPad)
                if draft.numberIsInvalid(path) {
                    Text("请输入从 0 开始的照片序号。").font(.caption).foregroundStyle(.red)
                }
            } else if mode == "logo" {
                Picker("Logo", selection: Binding(get: { String(current.dropFirst(5)) }, set: { draft.set(.string("logo:" + $0), at: path) })) {
                    let filename = String(current.dropFirst(5))
                    if !TemplateEditorSchema.logos.contains(filename) { Text(filename).tag(filename) }
                    ForEach(TemplateEditorSchema.logos, id: \.self) { Text($0).tag($0) }
                }
            } else if mode == "custom" { Text(current).font(.footnote).foregroundStyle(.secondary) }
        }
    }
}
