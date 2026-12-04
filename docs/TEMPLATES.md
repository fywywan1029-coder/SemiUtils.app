# 原生模板格式 v1

原版 JSON 中的 Jinja2 表达式已经转换为原生绑定，不在手机中执行 Python/Jinja。原 JSON 文件保持在 `reference/`，转换脚本位于 `scripts/convert_templates.py`。

## 文档与节点

```json
{
  "schema_version": 1,
  "id": "my_template",
  "name": "我的水印",
  "nodes": [
    {
      "processor_name": "rich_text",
      "text": "${camera}  ${parameters}",
      "font_path": "AlibabaPuHuiTi-2-85-Bold.otf",
      "height": {"vh": 3},
      "trim": true,
      "color": "white"
    },
    {
      "processor_name": "alignment",
      "horizontal_alignment": "right",
      "vertical_alignment": "bottom",
      "offsets": [[0, 0], [{"vh": 5}, {"vh": 5}]]
    }
  ]
}
```

`nodes: []` 原样输出照片。`id` 只接受英文字母、数字、连字符和下划线；编辑已有模板时保持 id。新建和另存为由应用分配新 id。修改存于应用沙盒，不能改写 Bundle 中的原模板。

节点索引 0 是输入照片；第一个节点的输出是 1，以此类推。`select: [0, 2]` 引用原图和第二个节点结果。未显式 select 的普通节点处理上一个节点结果；未显式 select 的 merger 按原项目规则收集上一隐式 merger 之后的结果。

## 尺寸和颜色

- `100`：固定 100 个原始像素。
- `{"vw": 3}`、`{"vh": 3}`：输入照片经 EXIF 方向旋正后的宽、高的 3%，对应修改版桌面 app.py。
- `{"min":[{"vw":2},{"vh":2}]}`：取最小值。
- 预览按比例缩放固定像素和百分比尺寸；导出按原始像素计算。
- 颜色为 CSS 名称、`#RGB`、`#RGBA`、`#RRGGBB`、`#RRGGBBAA` 或字符串 `"(232,141,52)"`。

## 文字绑定

| 绑定 | 内容 |
|---|---|
| `${camera}` | 型号，删除下划线；缺失为 `-` |
| `${lens}` | 镜头型号；缺失为 `-` |
| `${parameters}` | 紧凑焦距、光圈、快门、ISO，使用原模板的回退规则 |
| `${parametersStrict}` | 右下角参数模板的原始形式，保留焦距中的空格 |
| `${parametersStyled}` | 经典留白样式：镜头实际焦距、保留一位小数的光圈、快门值及 ISO；例如 `9mm f/8.0 1/160 ISO125` |
| `${desktopLens}`、`${desktopCamera}` | 修改版标准模板的镜头/机身字段回退链 |
| `${desktopParameters}` | 当前桌面 fmt_focal / fmt_aperture / fmt_shutter 格式，真实焦距优先，缺 ISO 为 0 |
| `${desktopDate}` | 当前桌面 fmt_date，日期前 10 字符、冒号改横线、缺失为 `-` |
| `${focalLength}` | 镜头实际焦距，不含单位；缺失为 `-` |
| `${date}` | 首个可用拍摄/创建日期的前 16 字符，缺失为 `0` |
| `${dateOnly}` | 首个可用拍摄/创建日期的日期部分，缺失为 `0` |
| `${theme}` | 本批主题名称，替代原父目录名 |
| `${filename}` | 相册提供的文件名，不含扩展名；系统提供的名称未必等于最初相机文件名 |
| `${modelBeforeZ}`、`${modelAfterZ}` | 按第一个 Z 切分型号，后半段去掉下划线 |
| `${exif:ISO}` 等 | 已归一化的元数据字段；不支持任意 ExifTool/MakerNotes 字段 |

绑定只替换一遍，主题名称中的 `${...}` 不会再次执行。

## 处理器参数

| processor_name | 主要参数 |
|---|---|
| `rich_text` | text、font_path、height、color、trim、is_bold |
| `multi_rich_text` | text_segments、height、text_alignment、text_spacing |
| `solid_color` | width、height、color |
| `gradient_color` | width、height、start_color、end_color、direction、interpolate_method |
| `image` | sources |
| `blur` | blur_radius |
| `resize` | width、height 或 scale |
| `trim` | trim_left、trim_right、trim_top、trim_bottom |
| `margin` | left_margin、right_margin、top_margin、bottom_margin、margin_color |
| `margin_with_ratio` | ratio（例如 `"3:2"`）、margin_color |
| `watermark` | blocks、四边边距、middle_spacing、left_logo/right_logo/center_logo、center_logo_height、logo_scale、delimiter_width/color、right_alignment、color |
| `watermark_with_timestamp` | text_segments、height、text_alignment、text_spacing |
| `rounded_corner` | border_radius |
| `shadow` | shadow_radius、shadow_color |
| `crop` | width、height、offset |
| `alignment` | horizontal_alignment、vertical_alignment、offsets、weights、background |
| `concat` | direction、alignment、spacing、background |

`blocks` 是包含 `left_top`、`left_bottom`、`right_top`、`right_bottom` 的对象，每项是一个文字节点。`text_segments` 中的每段有 text、font_path、color、trim、is_bold；统一采用父节点 height。

`sources: ["source"]` 从原图重新分支；`sources: ["selected:0", "selected:1"]` 引用本批第一、第二张照片，供原有拼接处理器使用；`sources: ["logo:sony.png"]` 引用内置 Logo，不访问任意桌面路径。Logo 字段使用 `"auto"`、`"auto:Sony"` 或完整文件名如 `"leica_logo.png"`。原版文件名包含额外后缀的一些 Logo 不会被品牌字符串自动匹配，仍可在模板中直接指定。

对齐值接受 start/center/end，以及 left/right/top/bottom/middle；正 offsets 按原 alignment 规则向左、上移动。渐变支持 horizontal、vertical、diagonal、radial，以及 linear、ease_in、ease_out、ease_in_out。

JSON 内不使用旧的字符串化数组，数字不需要加引号。固定缩放使用 `scale: 2`，不把 scale 作为像素尺寸。
