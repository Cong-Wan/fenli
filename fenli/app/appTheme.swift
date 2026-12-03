/*
Author: wilbur
Version: 1.1
Date: 2026-12-03
Description: 定义界面主色和收入、支出语义色。
*/
import SwiftUI
import UIKit
import LedgerCore

/// 主色、收支语义色及类别图表配色。
enum AppTheme {
    static let accent = Color(red: 0.20, green: 0.47, blue: 0.96)
    static let expense = adaptiveColor(light: "2356BE", dark: "8BB4FF")
    static let income = adaptiveColor(light: "176583", dark: "72CBE6")
    static let cardTop = accent
    static let cardBottom = Color(red: 0.35, green: 0.58, blue: 1.00)

    static let chartColors = [
        "3168DF", "58AEC5", "274B99", "86A8F4", "267186",
        "A5CFF6", "5276C7", "73CDD9", "46679A", "639BD6",
    ].map { Color(hex: $0) }

    static func amountColor(for type: LedgerType) -> Color {
        type == .expense ? expense : income
    }

    private static func adaptiveColor(light: String, dark: String) -> Color {
        Color(uiColor: UIColor { traits in
            UIColor(Color(hex: traits.userInterfaceStyle == .dark ? dark : light))
        })
    }
}
