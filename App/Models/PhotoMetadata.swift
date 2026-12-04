import Foundation
import ImageIO

struct PhotoMetadata: Sendable {
    let rawWidth: Int
    let rawHeight: Int
    let orientation: Int32
    let values: [String: String]
    var orientedWidth: Int { (5...8).contains(orientation) ? rawHeight : rawWidth }
    var orientedHeight: Int { (5...8).contains(orientation) ? rawWidth : rawHeight }

    init(properties: [CFString: Any]) {
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        rawWidth = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 1
        rawHeight = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 1
        orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.int32Value ?? 1
        var fields: [String: String] = [:]
        func string(_ value: Any?) -> String? {
            guard let value else { return nil }
            let text = String(describing: value).unicodeScalars.filter { $0.isASCII }.map { String($0) }.joined()
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : text
        }
        func put(_ name: String, _ value: Any?) { fields[name] = string(value) }
        put("Make", tiff[kCGImagePropertyTIFFMake])
        put("CameraModelName", tiff[kCGImagePropertyTIFFModel])
        put("LensModel", exif[kCGImagePropertyExifLensModel])
        if fields["LensModel"] == nil,
           let auxiliary = properties[kCGImagePropertyExifAuxDictionary] as? [CFString: Any] {
            put("LensModel", auxiliary[kCGImagePropertyExifAuxLensModel])
        }
        if let focal = exif[kCGImagePropertyExifFocalLength] as? NSNumber, focal.doubleValue > 0 {
            fields["FocalLength"] = Self.decimal(focal.doubleValue)
        }
        if let focal = exif[kCGImagePropertyExifFocalLenIn35mmFilm] as? NSNumber, focal.doubleValue > 0 {
            // EXIF 的 35mm 焦距是整数标签；ExifTool 不会补 .0。
            fields["FocalLengthIn35mmFormat"] = String(focal.intValue) + " mm"
        }
        if let fNumber = exif[kCGImagePropertyExifFNumber] as? NSNumber {
            fields["FNumber"] = DesktopMetadataFormat.fNumber(fNumber.doubleValue)
        } else if let aperture = exif[kCGImagePropertyExifApertureValue] as? NSNumber {
            fields["FNumber"] = DesktopMetadataFormat.fNumber(pow(2, aperture.doubleValue / 2))
        }
        if let seconds = exif[kCGImagePropertyExifExposureTime] as? NSNumber {
            fields["ShutterSpeed"] = Self.shutter(seconds.doubleValue)
            fields["ExposureTime"] = Self.shutter(seconds.doubleValue)
        } else if let apex = exif[kCGImagePropertyExifShutterSpeedValue] as? NSNumber {
            fields["ShutterSpeedValue"] = Self.shutter(pow(2, -apex.doubleValue))
        }
        if let iso = (exif[kCGImagePropertyExifISOSpeedRatings] as? [NSNumber])?.first {
            fields["ISO"] = iso.stringValue
        }
        fields["DateTimeOriginal"] = Self.date(string(exif[kCGImagePropertyExifDateTimeOriginal]))
        fields["CreateDate"] = Self.date(string(exif[kCGImagePropertyExifDateTimeDigitized]))
        fields["DateTimeCreated"] = Self.date(string(tiff[kCGImagePropertyTIFFDateTime]))
        fields["ImageWidth"] = String((5...8).contains(orientation) ? rawHeight : rawWidth)
        fields["ImageHeight"] = String((5...8).contains(orientation) ? rawWidth : rawHeight)
        values = fields
    }

    init(rawWidth: Int, rawHeight: Int, orientation: Int32 = 1, values: [String: String]) {
        self.rawWidth = rawWidth
        self.rawHeight = rawHeight
        self.orientation = orientation
        self.values = values
    }

    static func decimal(_ value: Double, minimum: Int = 0) -> String {
        guard value.isFinite else { return "-" }
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.minimumFractionDigits = minimum
        formatter.maximumFractionDigits = max(minimum, 1)
        return formatter.string(from: NSNumber(value: value)) ?? "-"
    }

    static func shutter(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "-" }
        if seconds < 0.25001 {
            guard let denominator = Int(exactly: (0.5 + 1 / seconds).rounded(.towardZero)) else { return "-" }
            return "1/\(denominator)"
        }
        return decimal(seconds)
    }

    static func date(_ value: String?) -> String? {
        guard let value else { return nil }
        // 只替换日期中的冒号，保留时间中的冒号；不引入本机时区换算。
        if value.count >= 10 {
            let prefix = String(value.prefix(10)).replacingOccurrences(of: ":", with: "-")
            return prefix + value.dropFirst(10)
        }
        return value
    }

    func expand(_ text: String, theme: String, filename: String) -> String {
        let model = values["CameraModelName"] ?? "-"
        let pieces = model.components(separatedBy: "Z")
        let keys = ["DateTimeOriginal", "CreateDate", "DigitalCreationDate", "DateCreated", "DateTimeCreated", "DigitalCreationDateTime"]
        let date = keys.compactMap { values[$0] }.first { !$0.isEmpty } ?? "0"
        func parameters(fallback: String, compactFocal: Bool) -> String {
            // 原版先 replace 再 default；缺失的焦距实际展开为空字符串。
            let focalValue = values["FocalLengthIn35mmFormat"] ?? ""
            let focal = compactFocal ? focalValue.replacingOccurrences(of: " ", with: "") : focalValue
            let aperture = values["AperatureValue"] ?? values["FNumber"] ?? fallback
            let shutter = values["ShutterSpeed"] ?? values["ShutterSpeedValue"] ?? fallback
            return "\(focal) f/\(aperture) \(shutter)s ISO\(values["ISO"] ?? (fallback.isEmpty ? "" : "0"))"
        }
        let actualFocal = values["FocalLength"].map { value in
            value.hasSuffix(".0") ? String(value.dropLast(2)) : value
        }
        let aperture = values["AperatureValue"] ?? values["FNumber"].map { value in
            value.contains(".") ? value : value + ".0"
        } ?? "-"
        let shutter = values["ShutterSpeed"] ?? values["ShutterSpeedValue"] ?? "-"
        func first(_ keys: [String], fallback: String = "-") -> String {
            keys.compactMap { values[$0] }.first { !$0.isEmpty } ?? fallback
        }
        let desktopParameters = [
            DesktopMetadataFormat.focal(first(["FocalLength", "FocalLengthIn35mmFormat"])),
            DesktopMetadataFormat.aperture(first(["FNumber", "ApertureValue", "AperatureValue"])),
            DesktopMetadataFormat.shutter(first(["ExposureTime", "ShutterSpeed", "ShutterSpeedValue"])),
            "ISO" + first(["ISO"], fallback: "0")
        ].joined(separator: " ")
        let tokens: [String: String] = [
            "desktopLens": first(["LensModel", "Lens", "LensType"]),
            "desktopCamera": first(["CameraModelName", "Model"]).replacingOccurrences(of: "_", with: ""),
            "desktopParameters": desktopParameters,
            "desktopDate": DesktopMetadataFormat.date(first(keys)),
            "camera": model.replacingOccurrences(of: "_", with: ""),
            "lens": values["LensModel"] ?? "-",
            "parameters": parameters(fallback: "-", compactFocal: true),
            "parametersStrict": parameters(fallback: "", compactFocal: false),
            "parametersStyled": "\(actualFocal.map { $0 + "mm" } ?? "-") f/\(aperture) \(shutter) ISO\(values["ISO"] ?? "-")",
            "focalLength": actualFocal ?? "-", "date": String(date.prefix(16)), "dateOnly": String(date.prefix(10)),
            "theme": theme, "filename": filename,
            "modelBeforeZ": pieces.count > 1 ? pieces[0] : (values["CameraModelName"] ?? ""),
            "modelAfterZ": pieces.count > 1 ? pieces.dropFirst().joined(separator: "Z").replacingOccurrences(of: "_", with: "") : ""
        ]
        // 一次扫描，替换后的用户文字不会被再次解释为模板。
        var result = "", remainder = text[...]
        while let start = remainder.range(of: "${"), let end = remainder[start.upperBound...].firstIndex(of: "}") {
            result += remainder[..<start.lowerBound]
            let key = String(remainder[start.upperBound..<end])
            if key.hasPrefix("exif:") { result += values[String(key.dropFirst(5))] ?? "" }
            else { result += tokens[key] ?? String(remainder[start.lowerBound...end]) }
            remainder = remainder[remainder.index(after: end)...]
        }
        return result + remainder
    }
}
