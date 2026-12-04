# 照片水印 · SemiUtils iOS

SemiUtils 是一个个人使用的 iOS 照片水印应用，将仓库内用户修改版 Semi-Utils 桌面项目的模板和渲染行为移植到 Swift 与 SwiftUI。目标系统为 iOS 27 或更高版本。应用运行时使用系统框架，不依赖第三方包、服务器或网络连接。

## 功能

- 从系统照片图库单选或批量导入图片，并逐张查看水印预览。
- 点按预览进入全屏大图查看。
- 提供原项目七套内置模板及“经典留白”样式；支持可视化编辑、新建空白模板和另存为。
- 支持原有滤镜、模糊、阴影、边距、拼接和相机 Logo 等渲染配置，复用原项目字体与 Logo 资源。
- 调节输出质量并批量保存成片到系统照片图库；保留原项目对应的图像编码和 EXIF 读取处理行为。
- 以“主题名称”替代桌面环境依赖的父文件夹名；不读取照片所属相簿来充当文件夹名。
- 使用 iOS 原生标签栏在“水印”和“关于”两页间切换，显示系统液态玻璃标签栏；只显示图标，当前页使用原色图案，未选中页使用白色图案。
- 关于页列出原项目与本项目源码入口及许可说明。

## 使用方法

1. 安装自签版本后，打开“照片水印”页面，从系统相册选择一张或多张图片。
2. 点选缩略图切换当前预览；点按成片预览可全屏查看。
3. 选择水印模板。模板需要主题名称时，填写对应输入框。
4. 按需设置 JPEG 输出质量（60–100，默认 60）。
5. 点击“处理并保存”，首次使用时允许应用向照片图库添加照片。每张结果都会作为新照片保存。
6. 批量导出期间保持应用在前台；页面会显示进度和失败详情。

PNG 使用无损输出；JPEG/HEIF 等格式按输入类型和系统 ImageIO 能力编码。水印文字可从输入图片的元数据读取拍摄信息。导出不会主动复制原图 EXIF、GPS 定位等元数据。实际处理范围以应用内模板配置和当前版本实现为准。

## 项目与许可

- 原桌面项目： [Semi-Utils](https://github.com/leslievan/semi-utils)。原项目及其随附许可证采用 Apache License 2.0；许可证文件位于 `reference/semi-utils-main/LICENSE`，并打包进应用。
- 本 iOS 移植项目：[SemiUtils.app](https://github.com/fywywan1029-coder/SemiUtils.app)。仓库公开应用源码、模板转换与校验脚本、桌面对照基准及 CI 定义。本仓库目前没有为新增 iOS 代码单独声明许可证；原项目的许可证及归属说明仍适用于对应的原项目代码与资源。
- 当前移植依据、桌面视觉对照和已知验收边界见 [`docs/DESKTOP-PARITY.md`](docs/DESKTOP-PARITY.md)、[`docs/COMPATIBILITY.md`](docs/COMPATIBILITY.md) 和 [`docs/STATUS.md`](docs/STATUS.md)。

## 从源码构建

工程由根目录的 `project.yml` 管理，使用 XcodeGen 生成 Xcode 工程。SwiftUI、照片导入与导出、图像处理和元数据读取使用 Apple 系统框架；没有 Swift Package、CocoaPods 或 Carthage 依赖。源代码在 Windows 上维护，完整的 Xcode 编译与 XCTest 由 GitHub Actions macOS Runner 执行。

### 获取可自签安装的 IPA

1. 在 GitHub 仓库打开 **Actions → Build iOS**。
2. 选择最近一次成功运行，打开 **Artifacts** 并下载 `SemiUtils-unsigned`。
3. 解压下载的 ZIP，取得 `SemiUtils-unsigned.ipa`。
4. 使用你选择的自签工具签名后安装到设备。该 IPA 未签名，不能直接安装；此仓库的工作流不需要 Apple Developer 证书或账号。

推送到 `main`/`master`、创建 Pull Request 或手动运行工作流都会触发 CI。工作流在 Xcode 27 macOS Runner 上检查工具链，使用 XcodeGen 2.44.1 生成工程，运行 iOS 模拟器 XCTest，通过后执行 Release 真机归档并上传未签名 IPA。源码检查还会验证模板转换、原始资源快照和打包结构。IPA 构建产物保留 14 天。

最近一次成功构建、IPA 摘要和校验记录见 [`docs/CI-20261204.md`](docs/CI-20261204.md)；当前应用状态见 [`docs/STATUS.md`](docs/STATUS.md)。

### Windows 本地源码检查

需要 Python 3.14。下列命令检查模板、资源、Swift 语法和 IPA 打包脚本，不会代替 Xcode 的类型检查或模拟器测试：

```powershell
python -m pip install --target .tools/python -r scripts/requirements-dev.txt
python scripts/check_project.py
python scripts/verify_conversion.py
```

实际 Xcode 编译、XCTest 和真机视觉验收仍需分别由云端工作流和设备安装完成。构建通过不等于已经完成真机效果验收。

## 目录结构

```text
App/                       SwiftUI 页面、模型、照片 I/O 与原生渲染器
App/Resources/Templates/   转换后的内置模板
App/Resources/Assets.xcassets/ 应用图标及原生标签栏图标状态资源
branding/                   两张用户提供的原始品牌图
reference/semi-utils-main/ 用户修改版桌面项目、字体、Logo 和许可证
Tests/                     XCTest、桌面对照图与迁移基准
scripts/                   源码检查、模板转换、图标资源生成和 IPA 封装脚本
docs/                      兼容性、迁移状态和 CI 验证记录
.github/workflows/ios.yml  Xcode 27 云端构建流程
project.yml                XcodeGen 工程定义
```
