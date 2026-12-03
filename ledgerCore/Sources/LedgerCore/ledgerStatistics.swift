/*
Author: wilbur
Version: 1.1
Date: 2026-12-03
Description: 计算精确收支、自然周期趋势和类别金额排行。
*/
import Foundation

/// 账单值快照（与 SwiftData 模型同字段的值类型，供跨模块聚合）。
public struct EntrySnapshot: Sendable, Equatable {
    public let id: UUID
    public let type: LedgerType
    /// 最小货币单位数量（正数）。
    public let amountMinorUnits: Int64
    public let categoryId: UUID
    public let occurredAt: Date
    public let createdAt: Date
    public let note: String?

    public init(id: UUID,
                type: LedgerType,
                amountMinorUnits: Int64,
                categoryId: UUID,
                occurredAt: Date,
                createdAt: Date,
                note: String?) {
        self.id = id
        self.type = type
        self.amountMinorUnits = amountMinorUnits
        self.categoryId = categoryId
        self.occurredAt = occurredAt
        self.createdAt = createdAt
        self.note = note
    }
}

/// 类别值快照。
public struct CategorySnapshot: Sendable, Equatable {
    public let id: UUID
    public let type: LedgerType
    public let name: String
    public let iconType: LedgerIconType
    public let iconValue: String
    public let colorHex: String
    public let isArchived: Bool

    public init(id: UUID,
                type: LedgerType,
                name: String,
                iconType: LedgerIconType,
                iconValue: String,
                colorHex: String,
                isArchived: Bool) {
        self.id = id
        self.type = type
        self.name = name
        self.iconType = iconType
        self.iconValue = iconValue
        self.colorHex = colorHex
        self.isArchived = isArchived
    }
}

/// 精确累计（Decimal 最小单位，精确表示，不溢出）。
///
/// 单笔金额仍为 Int64 最小单位；跨笔累计（日、月、周期、桶、类别、净额）
/// 全部使用 Decimal 最小单位，只在图表绘制时进入 Double 域。
public struct MoneySum: Sendable, Equatable {
    public var minorUnits: Decimal

    public init(minorUnits: Decimal = 0) {
        self.minorUnits = minorUnits
    }

    /// 显示用文本（可负）：符号 + 两位小数（无币种符号）。
    public func formatted(locale: Locale = .current) -> String {
        let negative = minorUnits < 0
        let absValue = negative ? -minorUnits : minorUnits
        // 用字符串解析避免 Int64 溢出（Decimal 可表示超过 Int64.max 的值）。
        let absString = absValue.description
        // 主要单位 = 字符串前 N-2 位（N >= 3 时），否则 0。
        let majorString: String
        let minorString: String
        if absString.count >= 3 {
            majorString = String(absString.dropLast(2))
            minorString = String(absString.suffix(2))
        } else {
            majorString = "0"
            // 补前导零到两位。
            minorString = String(format: "%02d", Int(absString) ?? 0)
        }
        let separator = (locale.decimalSeparator?.isEmpty == false) ? locale.decimalSeparator! : "."
        return (negative ? "-" : "") + majorString + separator + minorString
    }

    /// 显示用文本（可负）：符号 + 币种符号 + 两位小数。
    public func displayed(currency: LedgerCurrency,
                          locale: Locale = .current) -> String {
        let formatted = formatted(locale: locale)
        if formatted.hasPrefix("-") {
            return "-" + currency.symbol + formatted.dropFirst()
        }
        return currency.symbol + formatted
    }

}

// MARK: - 统计

/// 全量收支总览（当前类型之外仍按范围全量计算）。
public struct LedgerTotals: Sendable, Equatable {
    public var income: MoneySum
    public var expense: MoneySum
    /// 净额 = 收入 − 支出（可为负）。
    public var net: MoneySum
    /// 平均日支出 = 支出 / 周期自然日数（累计精度保留，显示时四舍五入两位）。
    public var averageDailyExpense: MoneySum

    public init(income: MoneySum, expense: MoneySum,
                net: MoneySum, averageDailyExpense: MoneySum) {
        self.income = income
        self.expense = expense
        self.net = net
        self.averageDailyExpense = averageDailyExpense
    }
}

/// 单个整数桶（键与范围见 LedgerCalendar）。
public struct LedgerBucket: Sendable, Equatable {
    public let key: Int
    public let interval: LedgerCalendar.Interval
    /// 当前类型合计（Decimal 最小单位；收入类型下为收入，支出类型下为支出）。
    public var amount: Decimal

    public init(key: Int, interval: LedgerCalendar.Interval) {
        self.key = key
        self.interval = interval
        self.amount = 0
    }
}

/// 一个类别在周期内的累计（当前类型）。
public struct LedgerCategoryTotal: Sendable, Equatable {
    public let categoryID: UUID
    public var minorUnits: Decimal

    public init(categoryID: UUID, minorUnits: Decimal) {
        self.categoryID = categoryID
        self.minorUnits = minorUnits
    }
}

/// 日分组：该自然日的全量收支（日小计），再按类型筛选出可见行。
public struct LedgerDayGroup: Sendable, Equatable {
    public let dayKey: Int
    public let interval: LedgerCalendar.Interval
    /// 全量收入（Decimal 最小单位）。
    public var income: Decimal
    /// 全量支出（Decimal 最小单位）。
    public var expense: Decimal
    /// 该日全部账单快照。
    public var entries: [EntrySnapshot]

    public init(dayKey: Int, interval: LedgerCalendar.Interval) {
        self.dayKey = dayKey
        self.interval = interval
        self.income = 0
        self.expense = 0
        self.entries = []
    }

    public var net: Decimal { income - expense }
}

/// 周期统计快照：全量总览、当前类型桶、类别占比与排行。
public struct StatisticsSnapshot: Sendable, Equatable {
    /// 建立快照时的范围（标题、时区固定）。
    public let scope: LedgerScope
    /// 周期粒度（桶键域）。
    public let period: LedgerCalendar.Period
    /// 全量收支净额与平均日支出（类型切换不变）。
    public let totals: LedgerTotals
    /// 当前类型桶（含零桶，键升序）。
    public let buckets: [LedgerBucket]
    /// 当前类型类别排行：金额降序，同额按 UUID 字符串升序；归档类别参与。
    public let categoryRanking: [LedgerCategoryTotal]
    /// 当前类型总合计（占比分母；零总额给空状态）。
    public let currentTypeTotal: Decimal

    public init(scope: LedgerScope,
                period: LedgerCalendar.Period,
                totals: LedgerTotals,
                buckets: [LedgerBucket],
                categoryRanking: [LedgerCategoryTotal],
                currentTypeTotal: Decimal) {
        self.scope = scope
        self.period = period
        self.totals = totals
        self.buckets = buckets
        self.categoryRanking = categoryRanking
        self.currentTypeTotal = currentTypeTotal
    }

    /// 当前类型占该类型合计的精确百分比（Decimal，未舍入）。
    public func share(of categoryID: UUID) -> Decimal? {
        guard currentTypeTotal > 0 else { return nil }
        guard let total = categoryRanking.first(where: { $0.categoryID == categoryID })
        else { return 0 }
        let hundred = Decimal(100)
        let amount = total.minorUnits
        let base = currentTypeTotal
        return amount * hundred / base
    }

    /// 按类别键格式化占比。
    public func shareText(of categoryID: UUID, locale: Locale = .current) -> String {
        let amount = categoryRanking.first { $0.categoryID == categoryID }?.minorUnits ?? 0
        return shareText(forAmount: amount, locale: locale)
    }

    /// 格式化已知类别金额的占比，避免重复查找排行。
    public func shareText(forAmount amount: Decimal, locale: Locale = .current) -> String {
        guard currentTypeTotal > 0 else { return "0.0%" }
        let share = amount * 100 / currentTypeTotal
        let rounded = roundHalfAwayFromZero(share * Decimal(10)) / Decimal(10)
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 1
        formatter.maximumFractionDigits = 1
        return (formatter.string(from: rounded as NSDecimalNumber) ?? "0.0") + "%"
    }
}

// MARK: - 纯聚合

/// 纯聚合：同一遍历生成全量总览、当前类型桶、类别排行。
///
/// - Parameters:
///   - entries: 范围取数后的值快照（已按描述符排序，聚合不依赖顺序）。
///   - categories: 完整类别映射（含归档），用于排行名称与类型归属。
///   - scope: 固定范围与时区（小时过滤已在外层完成，此处仅用日历与时区）。
///   - period: 桶键域（日 0–23、周 0–6、月 1–日数、年 0–11）。
///   - type: 当前类型（桶与排行按该类型统计）。
///   - includesTrend: 是否生成时间桶。日总览可以只读取合计与类别。
public func makeStatisticsSnapshot(entries: [EntrySnapshot],
                                   categories: [CategorySnapshot],
                                   scope: LedgerScope,
                                   period: LedgerCalendar.Period,
                                   type: LedgerType,
                                   includesTrend: Bool = true) -> StatisticsSnapshot {
    let cal = scope.calendar

    // 周期自然日数（平均日支出分母；月粒度含闰日）。
    let dayCount = scope.scope_dayCount(cal: cal)

    // 全量总览（Decimal 最小单位，精确累计，不溢出）。
    var income: Decimal = 0
    var expense: Decimal = 0
    for entry in entries {
        switch entry.type {
        case .income: income += Decimal(entry.amountMinorUnits)
        case .expense: expense += Decimal(entry.amountMinorUnits)
        }
    }
    let net = income - expense

    // 平均日支出：平均金额 = 支出 / 日数（主要单位），两位小数四舍五入；
    // 内部以最小单位累计（0.005 元 → 0.01 元 = 1 最小单位）。
    let avgMinorUnits: Decimal
    if dayCount > 0, expense > 0 {
        let avgMajor = expense / Decimal(dayCount * 100)
        avgMinorUnits = roundHalfAwayFromZero(avgMajor * Decimal(100))
    } else {
        avgMinorUnits = 0
    }
    let totals = LedgerTotals(
        income: MoneySum(minorUnits: income),
        expense: MoneySum(minorUnits: expense),
        net: MoneySum(minorUnits: net),
        averageDailyExpense: MoneySum(minorUnits: avgMinorUnits))

    // 当前类型桶：预建全部桶键（含零桶）。
    let anchor = scope.start
    let keys = includesTrend ? cal.bucketKeys(period: period, anchor: anchor) : []
    var buckets = keys.map { key in
        LedgerBucket(key: key,
                     interval: cal.bucketInterval(period: period, anchor: anchor,
                                                  bucket: key))
    }

    // 类别累计（当前类型，归档类别参与）。
    var categoryTotals: [UUID: Decimal] = [:]

    for entry in entries where entry.type == type {
        let amount = Decimal(entry.amountMinorUnits)
        categoryTotals[entry.categoryId, default: 0] += amount
        guard includesTrend else { continue }

        let bucketKey: Int
        switch period {
        case .day:
            bucketKey = cal.localHour(of: entry.occurredAt)
        case .week:
            // 周桶键：周一 = 0, 周二 = 1, ..., 周日 = 6
            let weekStart = cal.interval(of: .week, containing: entry.occurredAt).start
            let dayOffset = cal.calendar.dateComponents([.day], from: weekStart, to: entry.occurredAt).day ?? 0
            bucketKey = dayOffset % 7
        case .month:
            bucketKey = cal.ymd(entry.occurredAt).day - 1
        case .year:
            bucketKey = cal.ymd(entry.occurredAt).month - 1
        }
        if buckets.indices.contains(bucketKey) {
            buckets[bucketKey].amount += amount
        }
    }

    // 排行：金额降序，同额按 UUID 字符串升序。
    let ranking = categoryTotals
        .map { LedgerCategoryTotal(categoryID: $0.key, minorUnits: $0.value) }
        .sorted { a, b in
            if a.minorUnits != b.minorUnits {
                return a.minorUnits > b.minorUnits
            }
            return a.categoryID.uuidString < b.categoryID.uuidString
        }

    let currentTypeTotal = ranking.reduce(Decimal(0)) {
        $0 + $1.minorUnits
    }

    return StatisticsSnapshot(scope: scope,
                              period: period,
                              totals: totals,
                              buckets: buckets,
                              categoryRanking: ranking,
                              currentTypeTotal: currentTypeTotal)
}

// MARK: - 日分组

/// 按自然日归组：每组全量收支小计 + 全量行；类型筛选在值层对行应用。
public func makeDayGroups(entries: [EntrySnapshot],
                          calendar: LedgerCalendar) -> [LedgerDayGroup] {
    var groups: [String: LedgerDayGroup] = [:]
    var order: [String] = []
    for entry in entries {
        let y = calendar.ymd(entry.occurredAt)
        let key = String(format: "%04d-%02d-%02d", y.year, y.month, y.day)
        if groups[key] == nil {
            groups[key] = LedgerDayGroup(
                dayKey: y.day,
                interval: calendar.interval(of: .day, containing: entry.occurredAt))
            order.append(key)
        }
        switch entry.type {
        case .income:
            groups[key]?.income += Decimal(entry.amountMinorUnits)
        case .expense:
            groups[key]?.expense += Decimal(entry.amountMinorUnits)
        }
        groups[key]?.entries.append(entry)
    }
    // 日组按日期降序（最新在前），稳定排序。
    return order
        .sorted { a, b in a > b }
        .compactMap { groups[$0] }
}

// MARK: - 范围天数

extension LedgerScope {
    /// 范围的自然日数（Gregorian，按范围建立时的日历）。
    func scope_dayCount(cal: LedgerCalendar) -> Int {
        let comps = cal.calendar.dateComponents([.day], from: start, to: end)
        return max(1, comps.day ?? 1)
    }
}

// MARK: - Int64 工具

/// 四舍五入（.toNearestOrAwayFromZero）的 Decimal 实现。
func roundHalfAwayFromZero(_ value: Decimal) -> Decimal {
    var source = value
    var result = Decimal(0)
    NSDecimalRound(&result, &source, 0, .plain)
    return result
}
