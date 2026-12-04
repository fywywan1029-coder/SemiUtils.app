# 照片水印 · SemiUtils iOS

将仓库内用户修改版 Semi-Utils 移植到 Swift + SwiftUI，目标 iOS 27.0。应用运行时只使用系统框架，没有 Swift Package、CocoaPods、Python 或网络服务依赖。

## 当前交付状态

- 已提供原有七套原生模板及“经典留白”参考样式、17 种原有处理器、原字体和 Logo、模板编辑/新建/另存为、相册单选/多选、预览、批量保存源码。
- 已提供 XcodeGen 工程定义和 GitHub Actions 未签名 IPA 工作流。
- 已用用户修改版 Python 处理器生成 28 张对照图和 12 份文字探针，7 套模板与公共修复的迁移说明见 [docs/DESKTOP-PARITY.md](docs/DESKTOP-PARITY.md)。
- 本地已验证模板转换语义、Swift 语法树、资源引用、原文件哈希及 IPA 封装脚本。
- 既有版本已上传 GitHub 并由用户完成安装。本轮可视化编辑器与桌面效果迁移已获准推送并进行云端编译；具体 Xcode/XCTest 结果以对应提交的 Actions 记录为准，实际手机效果仍需用新构建验证。

具体边界及验收项见 [docs/STATUS.md](docs/STATUS.md)。

## 使用流程

1. 从系统相册选择一张或多张照片，点击缩略图切换预览。
2. 选择模板、设置质量（60–100，默认 60）。使用“主题名称＋拍摄时间”时填写主题名称。
3. 点击“处理并保存”，首次操作允许添加到相册；每张输出创建一份新照片。
4. 处理过程中保持应用在前台。结果区显示成功、失败数量以及具体错误。

“主题名称”替代桌面的父文件夹名，不读取照片所属相簿。

输出格式跟随输入的 JPEG、PNG 或 HEIC/HEIF；其他 ImageIO 可解码格式回退 JPEG。PNG 不应用有损质量。输出不主动复制原始 EXIF/GPS；水印文字从输入文件读取元数据。

## Windows 维护与 GitHub 构建

### 首次上传

在 GitHub 新建一个空仓库，然后在本项目根目录执行（替换你的远程地址）：

```powershell
git init -b main
git add .
git commit -m "Add native SemiUtils iOS port"
git remote add origin https://github.com/YOUR-NAME/YOUR-REPOSITORY.git
git push -u origin main
```

`.tools/`、`build/`、`outputs/` 和生成的 `.xcodeproj` 已加入忽略规则，不需要上传。`reference/` 和 `Tests/Fixtures/` 必须上传。

### 获取 IPA

打开仓库的 **Actions → Build iOS → Run workflow**；推送 main/master 或创建 PR 也会触发。

工作流使用 `xcode-27` Apple Silicon Runner，明确选择 Xcode 27.2：

1. 核验 Xcode/iOS SDK。
2. 下载固定版本 XcodeGen 2.44.1，生成工程。
3. 选择可用的 iOS 27+ iPhone 模拟器，运行 XCTest；另一个 Linux 作业检查源码、资源与模板转换。
4. 测试通过后，关闭签名，对真机目标执行 Release Archive。
5. 封装 `Payload/SemiUtils.app`，上传 `SemiUtils-unsigned` 构建产物。

下载并解压产物 ZIP，里面才是 `.ipa`。未签名 IPA 必须经过你使用的自签工具签名后安装；本工作流不需要 Apple 账户、证书或密码。签名工具的配置与证书有效期由该工具管理。

构建失败时下载 `ios-diagnostics`，其中包含日志和 `.xcresult`；测试附件包含原版/原生对照图。工作流固定的 Xcode 版本如果被 Runner 移除，应先查官方工具清单，再更新 `DEVELOPER_DIR`，不要悄悄退回旧 SDK。

### 本地只读检查

使用 Python 3.14，可把开发依赖装在本目录，不修改全局环境：

```powershell
python -m pip install --target .tools/python -r scripts/requirements-dev.txt
python scripts/check_project.py
python scripts/verify_conversion.py
```

这些命令不编译 iOS，也不运行相册操作。Swift 类型检查和系统 API 校验仍以 Xcode 为准。

只有需要重建基准资源时才执行：

```powershell
python scripts/convert_templates.py
python scripts/generate_fixtures.py
python scripts/generate_layout_fixtures.py
python scripts/prepare_icon.py
```

字体、Logo 直接来自 `reference/semi-utils-main/config/`；应用图标由原 `static/logo.ico` 转换。

## 工程结构

```text
App/Models/             配置、元数据和界面状态
App/Rendering/          CoreGraphics/CoreText/CoreImage 渲染
App/PhotoLibrary/       PhotosPicker 导入、ImageIO 编码、PhotoKit 保存
App/Views/              系统原生页面
App/Resources/          原生模板、兼容资源、应用图标
Tests/                 XCTest 和原版对照资源
scripts/               转换、校验、基准生成及 IPA 封装
project.yml            唯一维护的 Xcode 工程定义
reference/             用户修改版桌面完整源码，按 SHA256 快照保护
```

模板格式见 [docs/TEMPLATES.md](docs/TEMPLATES.md)，对齐方法见 [docs/COMPATIBILITY.md](docs/COMPATIBILITY.md)。

## 原项目

原项目：https://github.com/leslievan/semi-utils 。保留其 Apache-2.0 许可证及原始资源；本仓库新增的 iOS 实现属于移植代码，`reference/` 保留用户同步的桌面修改。应用包随附原始许可证。
