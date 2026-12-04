# 修改版桌面行为迁移（2026-12-04）

用户要求所有模板及公共修复跟随修改后的桌面源码，范围不限于两套标准模板。唯一基准为 `reference/semi-utils-main`，由 `docs/reference-sha256.json` 固定 73 个源文件。核对用户目录 `E:\反重力项目\水印\semi-utils-main` 后，唯一差异是此前已修复的 `core/util.py`：必须先注册自定义 Jinja filters 再编译模板，否则新模板无法打开。该修复保留。

## 迁移规则

- 全部 7 套模板直接从当前 reference 转换，包含 vmin 短边尺寸、两套标准模板的字体/颜色/留白、0.9 Logo 缩放，以及标准水印2删除末尾额外白边。已有“经典留白”模板继续保留。
- 所有 watermark 节点共用修改版整数排版：非正方形 Logo 等比缩放、银行家舍入、实际 Logo 宽度参与布局、长文字防重叠、最小 1 像素间距/分割线、左右文字底线对齐和精确的负数居中规则。没有仅限两套模板的兼容开关。
- 自动品牌 Logo 的有序别名、文件名排序、Make 缺失时用 CameraModelName、缺失文件不崩溃，均跟随修改版；路径逃逸仍拒绝。
- vw/vh 取 EXIF 方向校正后的宽高，圆角半径不大于 0 直接返回原图。
- ImageIO 读取真实 FocalLength，不读覆盖它的 Composite 等效焦距；35mm 整数焦距不补 `.0`，FNumber/快门显示采用 ExifTool 精度与 1/4 秒边界。新增 desktopLens、desktopCamera、desktopParameters、desktopDate 占位符精确表达新模板的 fallback 和 fmt_* 规则，旧占位符继续支持。
- 桌面 `common_spacing` 实际未被读取，保留字段及原值，表单明确标注它；不新增桌面不存在的可调行为。

## 保存和升级

可视化编辑器仍保留原始 JSON，打开/保存不补字段、不重排、不改数字类型。安装升级时仅当磁盘覆盖文件在完整结构上等于旧版出厂标准模板时，先备份到应用支持目录 `SemiUtils/Templates/BeforeDesktopMigration`，再原子替换为新内置版本。改名、改参数或存在任一未知字段的用户模板均保留，不猜测用户意图。没有覆盖文件时直接使用新内置模板；另存的模板不迁移。

数字判等直接比较规范化后的十进制有效数字和指数，不经过 Double 或 Decimal；极微小的用户改动也不会被舍入掉。超出可比较指数范围时保守保留原配置。备份或替换失败时，内存和磁盘都继续使用已保存的旧模板，并提示错误。已有不同内容的备份不会被覆盖，当前配置会另建备份。

## 验证范围

- `verify_conversion.py`：当前 Jinja 与原生配置语义的 91 组对照，包含四类输入、品牌和缺字段回退。这是参数解析对照，不是手机渲染。
- `generate_fixtures.py`：当前桌面处理器生成 28 张合成图，记录源码哈希；横图、竖图、EXIF 旋转和缺 EXIF。迁移前 golden 已备份到忽略目录 `.tools/backups/desktop-style-migration/pre-migration-fixtures`。
- `generate_layout_fixtures.py`：截获当前桌面 WatermarkFilter 实际 paste 调用，固定 8 组几何坐标和 32 组品牌选择结果；不修改 reference 源码。
- `DesktopCompatibilityTests`：Swift 布局逐项对照以上坐标，并覆盖 formatter、方向、零圆角、缺 Logo、升级备份和自定义保留。
- `RenderingTests`：28 张桌面 golden 的尺寸/图像误差及单独底栏误差；8 套内置配置无操作保存前后完整 RGBA 相等。后者证明编辑器不改成片，不代表 Swift 与 Pillow 逐像素相等。
- `check_project.py`：Windows 可执行的 Swift 语法、字段/资源映射、转换、源文件哈希、工程/工作流和打包脚本检查。迁移授权记录在 `Tests/Fixtures/desktop-migration.json`，保留原哈希基线。

后续整体复查记录在 [REVIEW-20261204.md](REVIEW-20261204.md)，`review-fixes.json` 接续校验迁移后的哈希，不重写历史基线。

当前 Windows 无 Apple SDK，未执行 Swift 类型检查、模拟器/XCTest 或真机对照。CoreText 与 Pillow 字体栅格化、CoreGraphics 与 Pillow 重采样、CoreImage 与 Pillow 模糊仍可能产生像素差异。必须在现有云端 Xcode 环境运行测试并对照真实 iOS 导出后，才能认定实际一致；迁移完成时尚未推送或构建 IPA；用户随后已授权推送并进行云端编译，结果以对应提交的 Actions 记录为准。
