# 原生模板编辑器

可视化编辑器阶段以 Git 提交 `4e7b994` 的手机行为为基线，只改编辑交互和无损保存。用户随后明确要求所有模板迁移到其修改版桌面效果，并同步公共 bug 修复；该后续迁移单独记录在 [DESKTOP-PARITY.md](DESKTOP-PARITY.md)。编辑器无损读写约束继续有效，XcodeGen、Actions 和相册导入导出配置保持不变。

## 页面

进入模板配置后，Form 显示模板名称、处理顺序、添加节点和高级入口。点按节点进入参数页。节点支持删除、拖动排序；节点名使用中文，处理器类型保持原值。四个水印区块进入独立编辑页，多段文字提供可排序列表。

文字用 TextField 编辑，菜单插入已有 EXIF 占位符；Picker 选择字体、Logo、对齐和方向；Toggle 调节布尔属性和效果启用；ColorPicker 调节颜色与支持的透明度；尺寸提供像素、原图宽度百分比、原图高度百分比、最小值候选列表。数组以列表逐项编辑。所有缺失值显示“沿用默认”，仅点按“自定义”后写入示例值。长按已设置属性可移除自定义值。

取消关闭草稿；保存与另存为采用已有名称/id校验；新建空白模板保持空节点输出原图的语义。高级 JSON 编辑独立暂存，应用成功才替换草稿。保存后沿用首页现有预览；未引入第二条预览管线。

## 完整映射

所有节点均可设置 `select` 输入索引、`sources` 图片来源。来源提供当前原图、批次索引、品牌 Logo。处理器共 17 种，内置使用 13 种。

| processor_name | 专用表单字段 |
| --- | --- |
| rich_text | text、font_path、color、is_bold、trim、height |
| multi_rich_text | text_segments、height、text_alignment、text_spacing |
| watermark_with_timestamp | text_segments、height、text_alignment、text_spacing |
| solid_color | width、height、color |
| gradient_color | width、height、start_color、end_color、direction、interpolate_method |
| image | sources |
| blur | 启用开关、blur_radius |
| resize | width、height、scale |
| trim | trim_left、trim_right、trim_top、trim_bottom |
| margin | 启用开关、left_margin、right_margin、top_margin、bottom_margin、margin_color |
| margin_with_ratio | ratio、margin_color、四侧边距 |
| watermark | color、right_alignment、left_logo、right_logo、center_logo、center_logo_height、logo_scale、delimiter_color、delimiter_width、middle_spacing、common_spacing（兼容保留，桌面不读取）、四侧边距、blocks 中四区块与扩展区块 |
| rounded_corner | 启用开关、border_radius |
| shadow | 启用开关、shadow_radius、shadow_color |
| crop | width、height、offset |
| alignment | horizontal_alignment、vertical_alignment、offsets、weights、background |
| concat | direction、alignment、spacing、background |

文字段逐一编辑 `text`、`font_path`、`is_bold`、`color`、`trim`。6 个内置字体、17 个品牌图片全部列出；缺失的 SpecialAlphabets 字体保留原有 Z 字形兼容选项。Logo 支持无、自动、手动文件名；已有 `auto:品牌` 字符串也不会自动改写。

模板已有但当前处理器未使用的已知字段，显示在“其他已存参数”；未知字段提示保留，并通过高级入口查看/编辑。未知处理器会被原解析器拒绝，与改造前一致，不扩展节点解析规则。

## 无损读写

`TemplateJSON` 是编辑器的独立语法树。独立扫描器检查完整 JSON 语法（字符串转义交给系统解码器校验），记录每个子树的原文、对象键顺序、字符串原始转义、数字原始 token；未知字段中的数字不会被强制转换成浮点数。编辑只替换目标路径的叶子及其祖先容器；未触碰的字段/子树继续使用原文。无操作和重复设置相同文字时，整个模板字节不变。原有重复键完整透传；可视化编辑遇到歧义路径会拒绝操作，提示在高级页面明确修改。

不通过 `TemplateDocument.encoded()` 重建编辑数据，因此扩展字段、null、大整数、浮点词法、数组顺序和类型不会丢失。表单显示和 getter 不写入默认值，不将颜色名称改成十六进制，不将尺寸自动换算，也不将缺失字段补成 false、空数组或 0。用户主动改值或换单位时才写入对应字段；有未完成或非法数字输入时禁止保存。

`TemplateStore` 在载入内置和自定义模板时同时保留原始 Data。渲染仍用现有 `TemplateDocument.decode` 的结果。保存时先调用同一个解析器校验，再将原始编辑 Data 原子写入。内置覆盖、自定义、重新启动和另存为均走相同路径。

节点排序时只重映射显式 `select` 中对应的输出身份。删除被引用节点、产生向前引用会整次拒绝且保留原草稿。隐式连续输入/合并仍由原引擎按新顺序计算，用户主动排序会改变执行顺序。offsets、weights 不会随 select 自动重排，以保留原有配对规则。

关闭效果只显式将对应半径或边距设为 0，不插入 enabled 字段、不移除节点、不修改解析器。当前编辑会话内再次开启会恢复先前的缺失状态/单位/数值；保存关闭状态后重新打开再开启属于主动配置，采用表单的初始值。阴影原算法覆盖 shadow_color 的 alpha，所以 UI 只编辑阴影颜色和半径，不增加无效“强度”参数。

参数区展开状态与半径输入分离，输入 0 或负数不会收起正在编辑的控件。效果状态识别 null 的原有回退逻辑，以及负半径不生效、负边距仍裁切的区别。文字分段、显式输入和图片来源的删除操作至少保留一项。批次照片索引允许暂时清空，未完成时标红并阻止保存，切换来源可清除错误；整数微调使用整数加减和溢出检查，避免大整数精度丢失。拼接方向只列横向/纵向，已有其他字符串仍原样保留。

整数输入包含科学计数法时，也以十进制字符串精确解析，不通过 Double；大整数附近的非整数不会被误判为整数。读取已保存模板时校验 id 与文件名一致且不重复，错误文件保留在磁盘并提示，不会混入其他模板。

## 回归与构建

- `TemplateEditorTests`：8 模板无操作逐字节回环、单字段更改、字段映射、未知值与 null/数字 token、落盘重启、另存为空白、开关恢复、节点引用重映射、非法数字、高级页失败回滚；另覆盖转义文字回写、重复键、畸形 JSON、超大数字、整数精度/溢出、批次索引输入、列表删除边界、空名称另存和效果状态。
- `RenderingTests.testVisualEditorNoOpKeepsEveryBuiltinPixelIdentical`：8 模板保存前后使用同一原引擎比较完整 RGBA 字节，要求完全相同；已有 28 对照图检查继续执行。
- `scripts/check_editor.py`：全部 RenderNode 字段与处理器映射、字体/Logo 清单、18 个受保护运行时/模板/工程文件哈希、原始保存路径检查。
- 原 XcodeGen 自动包含 App 和 Tests 新文件；没有依赖或工作流更改。Apple SDK 类型检查和 XCTest 需要 macOS/Xcode；Windows 检查不冒充它们。

`Tests/Fixtures/TemplateBaseline/` 保留提交 `70430f1` 的旧桌面模板，仅作历史证据。用户授权的后续迁移改为从当前 reference 转换全部 7 套模板，并用当前处理器重新生成 28 张 golden；原编辑器阶段的哈希基线不覆盖，`desktop-migration.json` 记录每项授权变更的旧哈希、新哈希与原因。其余受保护文件继续按原哈希检查。原始编辑 AST 不参与这些渲染规则转换。

整体复查的后续修复由 `review-fixes.json` 在历史哈希之后逐项校验；不重新冻结渲染基线，详见 [REVIEW-20261204.md](REVIEW-20261204.md)。
