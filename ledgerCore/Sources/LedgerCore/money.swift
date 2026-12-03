/*
Author: wilbur
Version: 1.1
Date: 2026-12-03
Description: 解析和计算金额输入，并以最小货币单位精确显示。
*/
import Foundation

/// 精确金额：以最小货币单位（Int64）表示的正金额。
///
/// 解析规则：去除首尾空白，接受 Unicode 十进制数字与至多一个小数分隔符
/// （当前 Locale 的小数符、`.`、`．` 或 `。`），小数部分最多两位。
/// 加减算式逐项沿用相同规则。
public struct Money: Sendable, Equatable {
    /// 最小货币单位数量（正数）。
    public let minorUnits: Int64

    public init(minorUnits: Int64) {
        self.minorUnits = minorUnits
    }

    private static let additionSigns: Set<Character> = ["+", "＋"]
    private static let subtractionSigns: Set<Character> = ["-", "−", "－"]

    public static func isArithmeticOperator(_ character: Character) -> Bool {
        additionSigns.contains(character) || subtractionSigns.contains(character)
    }

    /// 从十进制文本解析正金额。`locale` 决定接受的本地小数分隔符。
    public static func parse(_ text: String, locale: Locale = .current) -> Int64? {
        guard let amount = parseOperand(text, locale: locale), amount > 0 else { return nil }
        return amount
    }

    /// 由左到右计算加减算式。返回最小单位结果，包含零和负值。
    /// 单项必须是非负金额，非法格式或溢出时返回 `nil`。
    public static func evaluate(_ text: String, locale: Locale = .current) -> Int64? {
        let operands = text.split(omittingEmptySubsequences: false, whereSeparator: isArithmeticOperator)
        guard let first = operands.first,
              var total = parseOperand(String(first), locale: locale) else { return nil }

        let operators = text.filter(isArithmeticOperator)
        for (operation, operand) in zip(operators, operands.dropFirst()) {
            guard let amount = parseOperand(String(operand), locale: locale) else { return nil }
            let (result, overflow) = additionSigns.contains(operation)
                ? total.addingReportingOverflow(amount)
                : total.subtractingReportingOverflow(amount)
            guard !overflow else { return nil }
            total = result
        }
        return total
    }

    private static func parseOperand(_ text: String, locale: Locale) -> Int64? {
        let digits = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !digits.isEmpty else { return nil }

        let decimalSeparators: Set<String> = [".", "．", "。", locale.decimalSeparator ?? "."]
        var integerPart = ""
        var fractionPart = ""
        var seenSeparator = false
        for scalar in digits.unicodeScalars {
            if scalar.properties.numericType == .decimal, let value = scalar.properties.numericValue {
                let digit = String(Int(value))
                if seenSeparator {
                    fractionPart.append(digit)
                } else {
                    integerPart.append(digit)
                }
            } else if !seenSeparator && decimalSeparators.contains(String(scalar)) {
                seenSeparator = true
            } else {
                return nil
            }
        }
        // 裸分隔符（无数字）或无数字均非法。
        guard !integerPart.isEmpty || !fractionPart.isEmpty else { return nil }
        guard fractionPart.count <= 2 else { return nil }

        // 用溢出检查的整数乘加：major * 100 + minor。
        let majorText = integerPart.isEmpty ? "0" : integerPart
        guard let major = Int64(majorText), major >= 0 else { return nil }
        // 小数补位：一位小数 ×10，两位小数直接取。
        let minor: Int
        switch fractionPart.count {
        case 0: minor = 0
        case 1: minor = (Int(fractionPart) ?? 0) * 10
        default: minor = Int(fractionPart) ?? 0
        }
        guard minor >= 0, minor < 100 else { return nil }
        guard major <= (Int64.max - Int64(minor)) / 100 else { return nil }
        return major * 100 + Int64(minor)
    }

    /// 用整数商和余数生成两位小数的回填文本（无千分组）。
    ///
    /// - Parameter locale: 决定使用的小数分隔符；缺省使用 `.`。
    public func formatted(locale: Locale = Locale(identifier: "en_US_POSIX")) -> String {
        let magnitude = minorUnits.magnitude
        let major = magnitude / 100
        let minor = magnitude % 100
        let separator = locale.decimalSeparator ?? "."
        let sign = minorUnits < 0 ? "-" : ""
        return sign + String(major) + separator + String(format: "%02d", Int(minor))
    }

    /// 从最小单位精确构造的 `Decimal` 主要单位数值。
    public var mainUnits: Decimal {
        Decimal(minorUnits) / 100
    }

    /// 按币种符号与两位精度生成显示文本。
    ///
    /// - Parameters:
    ///   - currency: 账本货币。
    ///   - signed: 收入加正号、支出加负号；`nil` 不加符号。
    ///   - locale: 显示用区域设置。
    public func displayed(currency: LedgerCurrency,
                          signed: LedgerType? = nil,
                          locale: Locale = .current) -> String {
        var sign = ""
        if let signed {
            sign = signed == .expense ? "-" : "+"
        }
        return sign + currency.symbol + formatted(locale: locale)
    }

}
