/*
Author: wilbur
Version: 1.1
Date: 2026-12-03
Description: 通过同一个月份查询展示收支汇总、账单筛选和按日分组。
*/
import SwiftUI
import SwiftData
import LedgerCore

/// 首页类型筛选。
enum LedgerTypeFilter: String, CaseIterable, Identifiable {
    case all
    case expense
    case income

    var id: String { rawValue }

    /// 与 `LedgerType` 的映射；`all` 为 `nil`。
    var ledgerType: LedgerType? {
        switch self {
        case .all: nil
        case .expense: .expense
        case .income: .income
        }
    }

    var title: String {
        switch self {
        case .all: "全部"
        case .expense: "支出"
        case .income: "收入"
        }
    }
}

/// 按所选月份查询账单，日期组的小计和顶部汇总使用筛选前的同一份数据。
struct LedgerMonthQueryView: View {
    let calendar: LedgerCalendar
    let now: Date
    @Binding var filter: LedgerTypeFilter
    let currency: LedgerCurrency
    /// 删除确认后调用（父视图已执行 `store.deleteEntry` 并处理回执）。
    let onDeleted: (UUID) -> Void
    /// 行点击回调（T05：父视图推入详情路由）。
    let onEntryTap: (LedgerEntry) -> Void

    /// 月内全部账单（`occurredAt` 在 `[start, end)`，不过滤类型）。
    @Query private var entries: [LedgerEntry]

    /// 完整类别集合（含归档）。
    @Query private var categories: [LedgerCategory]

    init(start: Date, end: Date,
         calendar: LedgerCalendar,
         now: Date,
         filter: Binding<LedgerTypeFilter>,
         currency: LedgerCurrency,
         onDeleted: @escaping (UUID) -> Void,
         onEntryTap: @escaping (LedgerEntry) -> Void) {
        self.calendar = calendar
        self.now = now
        self._filter = filter
        self.currency = currency
        self.onDeleted = onDeleted
        self.onEntryTap = onEntryTap
        _entries = Query(LedgerQueries.month(start: start, end: end))
        _categories = Query(FetchDescriptor<LedgerCategory>())
    }

    var body: some View {
        let full = makeFullDayGroups()
        let visible = full.compactMap { group -> LedgerMonthDayGroup? in
            var filtered = group
            filtered.entries = group.entries.filter(matchesFilter)
            return filtered.entries.isEmpty ? nil : filtered
        }
        let categoriesById = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })

        VStack(spacing: 12) {
            monthSummary(for: full)
            Picker("筛选", selection: $filter) {
                ForEach(LedgerTypeFilter.allCases) { filter in
                    Text(filter.title).tag(filter)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("ledgerTypeFilter")
            .padding(.horizontal, 16)

            if visible.isEmpty {
                emptyState
            } else {
                List {
                    ForEach(visible) { group in
                        Section {
                            ForEach(group.entries, id: \.id) { entry in
                                Button {
                                    onEntryTap(entry)
                                } label: {
                                    EntryRowView(entry: entry,
                                                 category: categoriesById[entry.categoryId],
                                                 currency: currency)
                                }
                                .buttonStyle(.plain)
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    Button {
                                        onDeleted(entry.id)
                                    } label: {
                                        Label("删除", systemImage: "trash")
                                    }
                                    .tint(AppTheme.expense)
                                }
                            }
                        } header: {
                            dayGroupHeader(group)
                        }
                    }
                }
                .listStyle(.plain)
                .environment(\.defaultMinListRowHeight, 44)
            }
        }
    }

    private func monthSummary(for groups: [LedgerMonthDayGroup]) -> some View {
        let income = groups.reduce(Decimal(0)) { $0 + $1.income }
        let expense = groups.reduce(Decimal(0)) { $0 + $1.expense }
        let net = income - expense
        return SummaryCard(
            title: "本月支出",
            amount: MoneySum(minorUnits: expense).displayed(currency: currency),
            subtitle: "收入 \(MoneySum(minorUnits: income).displayed(currency: currency)) · 净额 \(MoneySum(minorUnits: net).displayed(currency: currency))"
        )
        .padding(.horizontal, 16)
    }

    /// 按自然日分组（按日期降序，全量）。
    private func makeFullDayGroups() -> [LedgerMonthDayGroup] {
        var byKey: [String: LedgerMonthDayGroup] = [:]
        var order: [String] = []
        for entry in LedgerQueries.sortedByTimeDesc(entries) {
            let y = calendar.ymd(entry.occurredAt)
            let key = String(format: "%04d-%02d-%02d", y.year, y.month, y.day)
            if byKey[key] == nil {
                byKey[key] = LedgerMonthDayGroup(
                    key: key,
                    year: y.year,
                    month: y.month,
                    day: y.day,
                    interval: calendar.interval(of: .day, containing: entry.occurredAt))
                order.append(key)
            }
            byKey[key]?.append(entry: entry)
        }
        return order.sorted { a, b in a > b }.compactMap { byKey[$0] }
    }

    private func matchesFilter(_ entry: LedgerEntry) -> Bool {
        switch filter {
        case .all: return true
        case .expense: return entry.type == .expense
        case .income: return entry.type == .income
        }
    }

    // MARK: 视图构建

    @ViewBuilder
    private var emptyState: some View {
        let filtered = !entries.isEmpty
        VStack(spacing: 16) {
            Image(systemName: "tray")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text(filtered ? "该筛选下没有账单" : "还没有记录，记下第一笔账吧。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func dayGroupHeader(_ full: LedgerMonthDayGroup) -> some View {
        HStack {
            Text(dayTitle(for: full))
                .font(.subheadline)
                .fontWeight(.medium)
            Spacer()
            // 日小计：全量收支（与筛选无关；Decimal 最小单位）。
            if full.expense > 0 && full.income > 0 {
                Text("收入 \(MoneySum(minorUnits: full.income).displayed(currency: currency, locale: .current)) / 支出 \(MoneySum(minorUnits: full.expense).displayed(currency: currency, locale: .current))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else if full.expense > 0 {
                Text("支出 \(MoneySum(minorUnits: full.expense).displayed(currency: currency, locale: .current))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else if full.income > 0 {
                Text("收入 \(MoneySum(minorUnits: full.income).displayed(currency: currency, locale: .current))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    /// 日组标题：今天 / 昨天 / X月Y日。
    private func dayTitle(for group: LedgerMonthDayGroup) -> String {
        let today = calendar.calendar.startOfDay(for: now)
        let target = calendar.date(year: group.year, month: group.month, day: group.day)
        let days = calendar.calendar.dateComponents([.day], from: today, to: target).day ?? 0
        let md = String(format: "%d月%d日", group.month, group.day)
        if days == 0 { return "今天 · \(md)" }
        if days == -1 { return "昨天 · \(md)" }
        return md
    }
}

// MARK: - 日分组

/// 首页日分组（值类型）。
struct LedgerMonthDayGroup: Identifiable {
    let key: String
    let year: Int
    let month: Int
    let day: Int
    let interval: LedgerCalendar.Interval
    var entries: [LedgerEntry] = []
    var income: Decimal = 0
    var expense: Decimal = 0

    var id: String { key }

    mutating func append(entry: LedgerEntry) {
        entries.append(entry)
        switch entry.type {
        case .income: income += Decimal(entry.amountMinorUnits)
        case .expense: expense += Decimal(entry.amountMinorUnits)
        }
    }
}

// MARK: - 溢出保护（与 LedgerCore 内部函数同规则）


