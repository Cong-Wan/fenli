/*
Author: wilbur
Version: 1.0
Date: 2026-12-03
Description: 将类别的十六进制色值转换成 SwiftUI 颜色。
*/
import SwiftUI

extension Color {
    /// 以 6 位十六进制字符串构造颜色（如 "FF9500"）。
    init(hex: String) {
        var value: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&value)
        self.init(
            red: Double((value & 0xFF0000) >> 16) / 255,
            green: Double((value & 0x00FF00) >> 8) / 255,
            blue: Double(value & 0x0000FF) / 255
        )
    }
}
