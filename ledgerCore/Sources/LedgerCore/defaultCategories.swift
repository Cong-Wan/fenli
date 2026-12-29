/*
Author: wilbur
Version: 1.3
Date: 2026-12-29
Description: 定义默认收支类别和逐版补充的支出类别，包含瓶装饮用水。
*/
import Foundation

/// 单个默认类别预设。
public struct DefaultCategoryPreset: Sendable, Equatable {
    public let type: LedgerType
    public let name: String
    public let iconType: LedgerIconType
    public let icon: String
    /// 6 位十六进制底色。
    public let colorHex: String

    init(type: LedgerType, name: String, iconType: LedgerIconType = .emoji, icon: String, colorHex: String) {
        self.type = type
        self.name = name
        self.iconType = iconType
        self.icon = icon
        self.colorHex = colorHex
    }
}

/// 按预设版本补齐类别。已应用的批次随账本记录。
let categoryPresetUpdates: [[DefaultCategoryPreset]] = [
    [
        .init(type: .expense, name: "买菜", iconType: .symbol, icon: "carrot.fill", colorHex: "E4F5F5"),
        .init(type: .expense, name: "山姆", iconType: .asset, icon: "samsClubLogo", colorHex: "EAF1FF"),
    ],
    [
        .init(type: .expense, name: "烟", icon: "🚬", colorHex: "DFE9FF"),
    ],
    [
        .init(type: .expense, name: "饮用水", iconType: .asset, icon: "bottledWater", colorHex: "EAF1FF")
    ],
]

/// 首次播种的默认类别，按类型保持各自顺序。
public let defaultCategoryPresets: [DefaultCategoryPreset] = [
    // 支出
    .init(type: .expense, name: "餐饮", icon: "🍜", colorHex: "FFF0E6"),
    .init(type: .expense, name: "交通", icon: "🚕", colorHex: "EAF1FF"),
    .init(type: .expense, name: "购物", icon: "🛍️", colorHex: "FFF3DD"),
    .init(type: .expense, name: "住房", icon: "🏠", colorHex: "E9F4EC"),
    .init(type: .expense, name: "生活缴费", icon: "🧹", colorHex: "E8F4ED"),
    .init(type: .expense, name: "娱乐", icon: "🎮", colorHex: "DFE9FF"),
    .init(type: .expense, name: "医疗", icon: "💊", colorHex: "E4F5F5"),
    .init(type: .expense, name: "教育", icon: "📚", colorHex: "FFF2DF"),
    .init(type: .expense, name: "旅行", icon: "✈️", colorHex: "EAF1FF"),
    .init(type: .expense, name: "礼物", icon: "🎁", colorHex: "FFF0E6"),
    .init(type: .expense, name: "其他", icon: "📦", colorHex: "EDF0F5"),
    // 收入
    .init(type: .income, name: "工资", icon: "💼", colorHex: "E6F7EF"),
    .init(type: .income, name: "奖金", icon: "🎁", colorHex: "FFF3DD"),
    .init(type: .income, name: "退款", icon: "↩️", colorHex: "EAF1FF"),
    .init(type: .income, name: "礼金", icon: "💵", colorHex: "E6F7EF"),
    .init(type: .income, name: "利息", icon: "🏦", colorHex: "F0EAFF"),
    .init(type: .income, name: "其他", icon: "✨", colorHex: "EDF0F5"),
] + categoryPresetUpdates.flatMap { $0 }
