# 实施状态

2026-12-04 新增预览全屏查看、双页面图标 Dock、“关于”页及项目 README 使用说明。提交 `eab6e76` 的 [Actions 47330157293](https://github.com/fywywan1029-coder/SemiUtils.app/actions/runs/47330157293) 已成功：XCTest、Release 归档、未签名 IPA 上传和源码检查均通过。已下载核验 IPA，SHA-256 为 `85d7430684b6f218acaf867e5420021723f2f5cda3444efd08420e20a7deb3f9`；完整记录见 [CI-20261204.md](CI-20261204.md)。真机界面与水印效果仍待安装新构建后确认。

当前实现包括可视化模板编辑器、全部用户修改版桌面模板/公共修复的原生迁移和桌面对照基准，详见 [DESKTOP-PARITY.md](DESKTOP-PARITY.md)、[REVIEW-20261204.md](REVIEW-20261204.md)。本次只调整页面交互、品牌资源及说明文档，没有改动渲染器、处理管线或模板解析。

以下为 2026-12-02 的历史构建记录，以本节前的最新结果为准。

| 项目 | 状态与证据 |
|---|---|
| 原项目只读保留 | 73 个原文件 SHA-256 检查通过 |
| 原有七套模板 | 已转换，28 种输入/模板组合与原 Jinja 的有效参数完全一致 |
| 经典留白样式 | 新增按用户参考图排版的预设，镜头/机身分层、实际焦距、留边与默认选择；待云端编译及真机验收 |
| 对照资源 | 28 份原版成片、12 份文字探针、4 个输入和 manifest |
| 原生渲染源码 | 17 种原处理器已实现，云端构建成功，待真机图像验收 |
| 相册与页面源码 | 已实现，待模拟器/真机检查 |
| 工程与工作流 | XcodeGen + Xcode 27.2；测试通过后生成未签名 IPA |
| Windows 检查 | 149 项 Swift 语法树、JSON/YAML、资源、原始哈希及打包脚本检查通过 |
| Xcode 类型检查 / XCTest | 上次提交 `1dce3c9` 的 Actions 截图显示 build 成功；本次新增样式尚待重新运行 XCTest |
| 未签名 IPA | Actions 已生成 SemiUtils-unsigned 产物，截图显示约 13.8 MB |
| 真机效果和权限 | 未验收，需自签安装后检查 |

仓库：https://github.com/fywywan1029-coder/SemiUtils.app 。

构建记录：https://github.com/fywywan1029-coder/SemiUtils.app/actions/runs/46854845000 。用户提供的截图显示提交 `1dce3c9` 的 `build` 与 `source-checks` 均成功，并生成 `SemiUtils-unsigned` 和 `ios-diagnostics`。本地 HEAD 为 `1dce3c970a84717f0edb3c1ea9e66d7da1222689`，与截图中的提交短号一致。GitHub API 核验遇到未认证请求限流，以上云端结果依据截图记录。

下一步：本次样式调整需重新运行 GitHub Actions，成功后下载新 `SemiUtils-unsigned` 并自签安装，核对经典留白样式及七套原模板的预览与成片，再检查相册保存和配置恢复。构建通过不能替代真机验收。无需在聊天中提供 Apple 密码、证书私钥或 GitHub Token。
