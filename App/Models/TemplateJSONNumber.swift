import Foundation

/// 只用于精确比较和整数控件，不改变 JSON 原始数字 token。
/// 以十进制有效数字和指数表示，避免 Double/Decimal 舍入吞掉用户的改动。
struct TemplateJSONNumber: Equatable {
    let negative: Bool
    let coefficient: String
    let exponent: Int

    init?(_ spelling: String) {
        guard Self.isValid(spelling) else { return nil }
        let parts = spelling.lowercased().split(separator: "e", omittingEmptySubsequences: false)
        let power: Int
        if parts.count == 2 {
            guard let parsed = Int(parts[1]) else { return nil }
            power = parsed
        } else { power = 0 }
        let mantissa = parts[0]
        let fraction = mantissa.firstIndex(of: ".").map { mantissa.distance(from: mantissa.index(after: $0), to: mantissa.endIndex) } ?? 0
        let digits = Array(mantissa.utf8.filter { $0 != 45 && $0 != 46 })
        var first = 0, last = digits.count
        while first < last, digits[first] == 48 { first += 1 }
        if first == last {
            negative = false; coefficient = "0"; exponent = 0
            return
        }
        while last > first, digits[last - 1] == 48 { last -= 1 }
        let (fractionPower, underflow) = power.subtractingReportingOverflow(fraction)
        let (normalizedPower, overflow) = fractionPower.addingReportingOverflow(digits.count - last)
        guard !underflow, !overflow else { return nil }
        negative = spelling.hasPrefix("-")
        coefficient = String(decoding: digits[first..<last], as: UTF8.self)
        exponent = normalizedPower
    }

    var integer: Int? {
        if coefficient == "0" { return 0 }
        guard exponent >= 0, coefficient.count <= 19, exponent <= 19 - coefficient.count else { return nil }
        return Int((negative ? "-" : "") + coefficient + String(repeating: "0", count: exponent))
    }

    static func isValid(_ text: String) -> Bool {
        text.range(of: #"\A-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?\z"#, options: .regularExpression) != nil
    }
}
