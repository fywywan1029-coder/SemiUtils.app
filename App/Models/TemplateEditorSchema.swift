import Foundation

struct TemplateField: Identifiable, Sendable {
    enum Kind: Sendable {
        case text, number, dimension, boolean, color, font, logo
        case choice([String]), integers, dimensions, offsets, sources
    }
    let id: String
    let title: String
    let kind: Kind
    let initial: TemplateJSON
}

/// 只描述编辑控件；initial 仅在用户点击“自定义”时写入，不是渲染默认值。
enum TemplateEditorSchema {
    static let fonts = ["AlibabaPuHuiTi-2-45-Light.otf", "AlibabaPuHuiTi-2-85-Bold.otf",
                        "Roboto-Regular.ttf", "Roboto-Light.ttf", "Roboto-Medium.ttf", "Roboto-Bold.ttf",
                        "SpecialAlphabets P04 Regular.otf"]
    static let logos = ["apple.png", "canon.png", "default.png", "DJI.jpg", "fujifilm.png", "hasselblad.png",
                        "leica_logo.png", "nikon.png", "olympus_blue_gold.png", "olympus_white_gold.png",
                        "panasonic.png", "panasonic2.png", "pentax.png", "ricoh.png", "sony.png", "sony_dark.png", "xmage.png"]
    static let placeholders: [(String, String)] = [
        ("相机型号", "camera"), ("镜头型号", "lens"), ("拍摄参数", "parameters"), ("拍摄时间", "date"),
        ("实际焦距参数", "parametersStyled"), ("仅日期", "dateOnly"), ("实际焦距", "focalLength"),
        ("主题名称", "theme"), ("照片名称", "filename"), ("原始参数格式", "parametersStrict"),
        ("修改版镜头名称", "desktopLens"), ("修改版相机型号", "desktopCamera"),
        ("修改版拍摄参数", "desktopParameters"), ("修改版日期", "desktopDate"),
        ("型号 Z 前文字", "modelBeforeZ"), ("型号 Z 后文字", "modelAfterZ")
    ]
    static let blockNames = [("left_top", "左上文字"), ("left_bottom", "左下文字"),
                             ("right_top", "右上文字"), ("right_bottom", "右下文字")]

    static let fields: [TemplateField] = [
        field("text", "文字内容", .text, .string("")),
        field("font_path", "字体", .font, .string(fonts[0])),
        field("is_bold", "加粗", .boolean, .bool(false)),
        field("trim", "裁去文字上下空白", .boolean, .bool(false)),
        field("color", "颜色", .color, .string("white")),
        field("width", "宽度", .dimension, .number("100")),
        field("height", "高度", .dimension, .number("100")),
        field("scale", "缩放倍数", .number, .number("1")),
        field("logo_scale", "Logo 缩放倍数", .number, .number("1")),
        field("text_alignment", "分段对齐", .choice(["bottom", "center", "top"]), .string("bottom")),
        field("text_spacing", "分段间距", .dimension, .number("0")),
        field("blur_radius", "模糊半径", .dimension, .number("5")),
        field("border_radius", "圆角半径", .dimension, .number("10")),
        field("shadow_radius", "阴影半径", .dimension, .number("30")),
        field("shadow_color", "阴影颜色", .color, .string("black")),
        field("left_margin", "左边距", .dimension, .number("0")),
        field("right_margin", "右边距", .dimension, .number("0")),
        field("top_margin", "上边距", .dimension, .number("0")),
        field("bottom_margin", "下边距", .dimension, .number("0")),
        field("margin_color", "留白颜色", .color, .string("white")),
        field("middle_spacing", "上下行间距", .dimension, .number("0")),
        field("common_spacing", "兼容字段（桌面固定按画布宽度 2% 留距）", .dimension, .number("0")),
        field("delimiter_width", "分割线宽度", .dimension, .number("1")),
        field("delimiter_color", "分割线颜色", .color, .string("black")),
        field("left_logo", "左侧 Logo", .logo, .string("auto")),
        field("right_logo", "右侧 Logo", .logo, .string("auto")),
        field("center_logo", "居中 Logo", .logo, .string("auto")),
        field("center_logo_height", "居中 Logo 高度", .dimension, .number("100")),
        field("right_alignment", "右侧文字对齐", .choice(["left", "right"]), .string("right")),
        field("direction", "方向", .choice(["horizontal", "vertical", "diagonal", "radial"]), .string("horizontal")),
        field("alignment", "拼接对齐", .choice(["bottom", "center", "top", "left", "right", "start", "end"]), .string("bottom")),
        field("horizontal_alignment", "水平对齐", .choice(["center", "left", "right", "start", "end"]), .string("center")),
        field("vertical_alignment", "垂直对齐", .choice(["center", "top", "bottom", "start", "end"]), .string("center")),
        field("spacing", "拼接间距", .dimension, .number("10")),
        field("background", "画布背景色", .color, .string("transparent")),
        field("offset", "裁剪偏移", .dimensions, TemplateJSON(.array([.number("0"), .number("0")]))),
        field("offsets", "叠加偏移", .offsets, TemplateJSON(.array([]))),
        field("weights", "叠放权重", .integers, TemplateJSON(.array([]))),
        field("select", "输入节点", .integers, TemplateJSON(.array([.number("0")]))),
        field("sources", "图片来源", .sources, TemplateJSON(.array([.string("source")]))),
        field("trim_left", "裁去左侧空白", .boolean, .bool(true)),
        field("trim_right", "裁去右侧空白", .boolean, .bool(true)),
        field("trim_top", "裁去顶部空白", .boolean, .bool(true)),
        field("trim_bottom", "裁去底部空白", .boolean, .bool(true)),
        field("ratio", "宽高比", .text, .string("3:2")),
        field("start_color", "渐变起始色", .color, .string("white")),
        field("end_color", "渐变结束色", .color, .string("black")),
        field("interpolate_method", "渐变曲线", .choice(["linear", "ease_in", "ease_out", "ease_in_out"]), .string("linear"))
    ]

    static let nodeFields: [String: [String]] = [
        "rich_text": ["text", "font_path", "is_bold", "color", "height", "trim"],
        "multi_rich_text": ["height", "text_alignment", "text_spacing"],
        "watermark_with_timestamp": ["height", "text_alignment", "text_spacing"],
        "solid_color": ["width", "height", "color"],
        "gradient_color": ["width", "height", "start_color", "end_color", "direction", "interpolate_method"],
        "image": [],
        "resize": ["width", "height", "scale"],
        "trim": ["trim_left", "trim_right", "trim_top", "trim_bottom"],
        "blur": ["blur_radius"], "rounded_corner": ["border_radius"], "shadow": ["shadow_radius", "shadow_color"],
        "margin": ["left_margin", "right_margin", "top_margin", "bottom_margin", "margin_color"],
        "margin_with_ratio": ["ratio", "margin_color", "left_margin", "right_margin", "top_margin", "bottom_margin"],
        "crop": ["width", "height", "offset"],
        "concat": ["direction", "alignment", "spacing", "background"],
        "alignment": ["horizontal_alignment", "vertical_alignment", "offsets", "weights", "background"],
        "watermark": ["color", "right_alignment", "left_logo", "right_logo", "center_logo", "center_logo_height",
                      "logo_scale",
                      "delimiter_color", "delimiter_width", "middle_spacing", "common_spacing",
                      "left_margin", "right_margin", "top_margin", "bottom_margin"]
    ]
    static let segmentFields = ["text", "font_path", "is_bold", "color", "trim"]
    static let effectFields: [String: [String]] = [
        "blur": ["blur_radius"], "shadow": ["shadow_radius"], "rounded_corner": ["border_radius"],
        "margin": ["left_margin", "right_margin", "top_margin", "bottom_margin"]
    ]
    static let processorTitles: [String: String] = [
        "rich_text": "文字", "multi_rich_text": "多段文字", "solid_color": "纯色画布", "gradient_color": "渐变画布",
        "image": "读取图片", "blur": "背景模糊", "resize": "缩放", "trim": "裁去空白", "margin": "白边与边距",
        "margin_with_ratio": "按比例补边", "watermark": "底栏水印", "watermark_with_timestamp": "角落文字水印",
        "rounded_corner": "圆角", "shadow": "阴影", "crop": "裁剪", "alignment": "图片叠加", "concat": "图片拼接"
    ]
    static let choiceTitles: [String: String] = [
        "horizontal": "横向", "vertical": "纵向", "diagonal": "对角", "radial": "径向",
        "top": "顶部", "bottom": "底部", "left": "左侧", "right": "右侧", "center": "居中",
        "start": "起点", "end": "终点", "linear": "线性", "ease_in": "渐入", "ease_out": "渐出", "ease_in_out": "渐入渐出"
    ]

    static func field(_ key: String, processor: String? = nil) -> TemplateField? {
        guard let field = fields.first(where: { $0.id == key }) else { return nil }
        // 渐变支持四种方向；拼接引擎只有横向与纵向。
        if key == "direction", processor == "concat" {
            return TemplateField(id: field.id, title: field.title, kind: .choice(["horizontal", "vertical"]), initial: field.initial)
        }
        return field
    }
    private static func field(_ key: String, _ title: String, _ kind: TemplateField.Kind, _ initial: TemplateJSON) -> TemplateField {
        TemplateField(id: key, title: title, kind: kind, initial: initial)
    }

    static func newNode(_ processor: Processor) -> TemplateJSON {
        var pairs: [(String, TemplateJSON)] = [("processor_name", .string(processor.rawValue))]
        let text = TemplateJSON.object([("text", .string("文字")), ("color", .string("black"))])
        switch processor {
        case .richText: pairs += [("text", .string("文字")), ("height", .number("40")), ("color", .string("black"))]
        case .multiRichText, .watermarkWithTimestamp: pairs += [("text_segments", TemplateJSON(.array([text])))]
        case .solidColor, .gradientColor:
            pairs += [("width", .number("100")), ("height", .number("100"))]
            if processor == .solidColor { pairs += [("color", .string("white"))] }
        case .image: pairs += [("sources", TemplateJSON(.array([.string("source")])))]
        case .margin: pairs += [("left_margin", .number("20")), ("right_margin", .number("20")),
                                 ("top_margin", .number("20")), ("bottom_margin", .number("20"))]
        default: break
        }
        return TemplateJSON.object(pairs)
    }
}
