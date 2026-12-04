import SwiftUI

struct AboutView: View {
    private let originalProject = URL(string: "https://github.com/leslievan/semi-utils")!
    private let appRepository = URL(string: "https://github.com/fywywan1029-coder/SemiUtils.app")!

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    var body: some View {
        Form {
            Section {
                LabeledContent("应用", value: "照片水印 · SemiUtils")
                LabeledContent("版本", value: version)
                LabeledContent("平台", value: "iOS 27 或更高版本")
            }

            Section("功能") {
                Text("从系统相册单选或批量选择照片，使用内置水印模板生成预览，并将成片保存为新的相册照片。")
                Text("支持质量设置、可视化模板编辑、批量处理和原项目字体及相机 Logo。")
            }

            Section("开源项目") {
                Link(destination: originalProject) {
                    LabeledContent("原项目 Semi-Utils", value: "GitHub")
                }
                Link(destination: appRepository) {
                    LabeledContent("iOS 移植项目", value: "GitHub")
                }
                Text("本项目基于原项目制作 iOS 原生移植，模板和渲染行为以仓库内的用户修改版源码为准。")
                    .font(.footnote).foregroundStyle(.secondary)
            }

            Section("许可") {
                LabeledContent("原项目源码与随附资源", value: "Apache License 2.0")
                Text("原项目许可证随应用源码仓库一并提供。iOS 移植新增代码公开在本仓库；目前未另行声明独立许可证。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}
