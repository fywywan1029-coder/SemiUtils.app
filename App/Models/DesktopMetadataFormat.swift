import Foundation

/// 对应修改版 core/jinja2renders.py；不把 35mm 等效焦距当成真实焦距。
enum DesktopMetadataFormat {
    static func focal(_ value: String?) -> String {
        guard let value, let range = value.range(of: #"\d+(?:\.\d+)?"#, options: .regularExpression) else { return "-" }
        var number = String(value[range])
        if number.contains(".") {
            while number.hasSuffix("0") { number.removeLast() }
            if number.hasSuffix(".") { number.removeLast() }
        }
        return number + "mm"
    }

    static func aperture(_ value: String?) -> String {
        var value = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if value.lowercased().hasPrefix("f/") { value = String(value.dropFirst(2)).trimmingCharacters(in: .whitespacesAndNewlines) }
        return "f/" + (value.isEmpty ? "-" : value)
    }

    static func shutter(_ value: String?) -> String {
        var value = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        while value.hasSuffix("s") || value.hasSuffix("S") { value.removeLast() }
        value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "-" : value
    }

    static func date(_ value: String?) -> String {
        let value = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if value.count >= 10 { return String(value.prefix(10)).replacingOccurrences(of: ":", with: "-") }
        return value.isEmpty ? "-" : value
    }

    /// ExifTool PrintFNumber 的显示精度，不能把 f/8.0 静默变成 f/8。
    static func fNumber(_ value: Double) -> String {
        guard value.isFinite, value > 0 else { return "-" }
        return String(format: value < 1 ? "%.2f" : "%.1f", locale: Locale(identifier: "en_US_POSIX"), value)
    }
}
