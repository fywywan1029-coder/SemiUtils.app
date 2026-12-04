# 实施状态

2026-12-04 最新提交 `4087e9d` 将页面切换改为 iOS 原生液态玻璃标签栏：只显示两个图标，选中页显示原色、未选中页显示白色。其 [Actions 47338545379](https://github.com/fywywan1029-coder/SemiUtils.app/actions/runs/47338545379) 已成功完成 XCTest、Release 归档、未签名 IPA 上传和源码检查。已下载并验证最新 IPA，文件位于 `outputs/cloud/47338545379/SemiUtils-unsigned.ipa`，SHA-256 为 `027c5595d032b10efe5dda13dee923ef15c4d557cd91a202f2c6826cf5e1465a`；完整记录见 [CI-20261204.md](CI-20261204.md)。真机界面与水印效果仍待安装新构建后确认。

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
