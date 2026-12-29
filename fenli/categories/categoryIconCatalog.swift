/*
Author: wilbur
Version: 1.4
Date: 2026-12-29
Description: 提供可按关键词搜索的类别图标，包括瓶装饮用水图标。
*/
import SwiftUI
import LedgerCore

/// 单个图标条目（目录项）。
struct CategoryIconItem: Identifiable, Equatable {
    /// 图标类型（`LedgerIconType`）。
    let type: LedgerIconType
    /// SF Symbol 名称、Emoji 字符或 App 资源名称。
    let value: String
    /// 中文关键词（搜索用）。
    let keywords: [String]

    var id: String { "\(type.rawValue)-\(value)" }

    /// 是否匹配搜索词（不区分大小写）。
    func matches(_ query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return true }
        // SF Symbol 按名称搜索。
        if type == .symbol && value.localizedCaseInsensitiveContains(trimmed) {
            return true
        }
        // 中文关键词匹配。
        if keywords.contains(where: { $0.localizedCaseInsensitiveContains(trimmed) }) { return true }
        // Emoji 也允许按字符直接匹配（少数用户会输入）。
        if type == .emoji && value.contains(trimmed) { return true }
        return false
    }
}

/// 类别图标目录：SF Symbols 与 Emoji 两个目录，支持中文关键词和图标名搜索。
///
/// SF Symbols 目录与 T02 播种的每个 SF Symbol 一致；Emoji 目录与 T02 播种的
/// 每个 Emoji 一致，另补充常用 Emoji 以覆盖 PRD §4.2 CA-04 的"可搜索的
/// SF Symbols / Emoji 图标库"要求。
enum CategoryIconCatalog {
    /// SF Symbols 目录（与 T02 播种图标一致 + 常用补充）。
    static let symbols: [CategoryIconItem] = [
        .init(type: .symbol, value: "fork.knife", keywords: ["餐饮", "吃饭", "食物"]),
        .init(type: .symbol, value: "car.fill", keywords: ["交通", "打车", "汽车"]),
        .init(type: .symbol, value: "cart.fill", keywords: ["购物", "商品"]),
        .init(type: .symbol, value: "carrot.fill", keywords: ["买菜", "蔬菜", "胡萝卜"]),
        .init(type: .symbol, value: "house.fill", keywords: ["住房", "家"]),
        .init(type: .symbol, value: "bolt.fill", keywords: ["生活缴费", "水电", "缴费"]),
        .init(type: .symbol, value: "gamecontroller.fill", keywords: ["娱乐", "游戏"]),
        .init(type: .symbol, value: "cross.case.fill", keywords: ["医疗", "药品"]),
        .init(type: .symbol, value: "book.fill", keywords: ["教育", "学习"]),
        .init(type: .symbol, value: "airplane", keywords: ["旅行", "飞机"]),
        .init(type: .symbol, value: "gift.fill", keywords: ["礼物", "送礼"]),
        .init(type: .symbol, value: "shippingbox.fill", keywords: ["其他", "包裹"]),
        .init(type: .symbol, value: "banknote.fill", keywords: ["工资", "薪水"]),
        .init(type: .symbol, value: "creditcard.fill", keywords: ["奖金", "卡"]),
        .init(type: .symbol, value: "arrow.uturn.backward", keywords: ["退款", "退回"]),
        .init(type: .symbol, value: "envelope.fill", keywords: ["礼金", "红包"]),
        .init(type: .symbol, value: "building.columns.fill", keywords: ["利息", "银行"]),
        .init(type: .symbol, value: "sparkles", keywords: ["其他", "闪"]),
        .init(type: .symbol, value: "cup.and.saucer.fill", keywords: ["饮品", "咖啡"]),
        .init(type: .symbol, value: "bus.fill", keywords: ["公交", "巴士"]),
        .init(type: .symbol, value: "suitcase.fill", keywords: ["旅行", "行李"]),
        .init(type: .symbol, value: "scissors", keywords: ["理发", "剪发", "剪刀"]),
        .init(type: .symbol, value: "comb.fill", keywords: ["理发", "梳子", "头发"]),
    ]

    /// Emoji 目录（与 T02 播种图标一致 + 常用补充）。
    static let emojis: [CategoryIconItem] = [
        .init(type: .emoji, value: "🍜", keywords: ["餐饮", "面", "碗"]),
        .init(type: .emoji, value: "🚕", keywords: ["交通", "出租车"]),
        .init(type: .emoji, value: "🛍️", keywords: ["购物", "袋"]),
        .init(type: .emoji, value: "🏠", keywords: ["住房", "家"]),
        .init(type: .emoji, value: "🧹", keywords: ["生活缴费", "清洁"]),
        .init(type: .emoji, value: "🎮", keywords: ["娱乐", "游戏"]),
        .init(type: .emoji, value: "💊", keywords: ["医疗", "药"]),
        .init(type: .emoji, value: "📚", keywords: ["教育", "书"]),
        .init(type: .emoji, value: "✈️", keywords: ["旅行", "飞机"]),
        .init(type: .emoji, value: "🎁", keywords: ["礼物", "奖金"]),
        .init(type: .emoji, value: "📦", keywords: ["其他", "包裹"]),
        .init(type: .emoji, value: "💼", keywords: ["工资", "工作"]),
        .init(type: .emoji, value: "↩️", keywords: ["退款", "退回"]),
        .init(type: .emoji, value: "💵", keywords: ["礼金", "钱"]),
        .init(type: .emoji, value: "🏦", keywords: ["利息", "银行"]),
        .init(type: .emoji, value: "✨", keywords: ["其他", "闪"]),
        .init(type: .emoji, value: "🍕", keywords: ["餐饮", "披萨"]),
        .init(type: .emoji, value: "🍔", keywords: ["餐饮", "汉堡"]),
        .init(type: .emoji, value: "☕", keywords: ["饮品", "咖啡"]),
        .init(type: .emoji, value: "🚗", keywords: ["交通", "汽车"]),
        .init(type: .emoji, value: "🚌", keywords: ["公交", "巴士"]),
        .init(type: .emoji, value: "🎬", keywords: ["娱乐", "电影"]),
        .init(type: .emoji, value: "🚬", keywords: ["烟", "香烟", "烟草"]),
        .init(type: .emoji, value: "🎵", keywords: ["娱乐", "音乐"]),
        .init(type: .emoji, value: "💈", keywords: ["理发", "美发", "发廊"]),
        .init(type: .emoji, value: "✂️", keywords: ["理发", "剪发", "剪刀"]),
    ]

    /// 全部目录项（搜索用）。
    static let all: [CategoryIconItem] =
        [
            .init(type: .asset, value: "samsClubLogo", keywords: ["山姆", "山姆会员商店", "Sam's Club"]),
            .init(
                type: .asset, value: "bottledWater",
                keywords: ["饮用水", "瓶装水", "矿泉水", "纯净水", "直饮水", "山泉水", "农夫山泉", "长白山"]
            ),
        ] + symbols + emojis
}
