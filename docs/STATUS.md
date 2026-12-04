# 实施状态

当前更新：2026-12-04。可视化编辑器和全部修改版桌面模板/公共修复已完成本地迁移，详见 [DESKTOP-PARITY.md](DESKTOP-PARITY.md)。随后完成一次整体复查并修复模板升级回退、精确数字、保存文件 id、异常 EXIF 和导出后预览问题，详见 [REVIEW-20261204.md](REVIEW-20261204.md)。Windows 250 项源码检查（包含 80 项编辑器覆盖与保护检查）、91 组解析对照通过；上一阶段用户原图的 7 套实际桌面参数对照通过，并生成了 28 张桌面 golden 和布局/品牌测试基准，本次复查未改动这些图像基准。本次迁移基于提交 `4e7b994`；现已获准推送并运行 GitHub Actions，新增 Swift 测试的 Apple SDK 检查和运行结果以后续对应提交的云端记录为准。用户已安装旧构建，旧构建的真机水印有差异，不能作为本轮新代码效果证明。

最新云端验证：修复提交 `4a1f314` 的 [Actions 47270727365](https://github.com/fywywan1029-coder/SemiUtils.app/actions/runs/47270727365) 已成功，47 项 XCTest 全部通过，Release 归档和未签名 IPA 上传完成。首次构建的唯一失败为测试字段选择错误，已修正，未改变水印运行时代码。IPA 已下载并验证包结构与摘要，完整记录见 [CI-20261204.md](CI-20261204.md)。真机安装与成片视觉验收尚待进行。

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
