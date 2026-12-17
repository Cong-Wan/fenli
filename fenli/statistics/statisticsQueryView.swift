/*
Author: wilbur
Version: 1.3
Date: 2026-12-17
Description: 查询周期内的账单并生成统计汇总、趋势和类别排行。
*/
import SwiftUI
import SwiftData
import LedgerCore

/// 统计查询子视图。
///
/// 通过 `@Query` 用 T03 周期描述符直接取数（全量收支），同时观察完整类别集合
///（含归档）与单例设置。在 `body` 中生成值快照并调用 Core 纯聚合：
///
/// - 全量收入、支出、净额与平均日支出始终可见（不随类型切换）。
/// - 周、月、年均显示趋势柱、类别分布和排行。
///
/// 周期或类型变化只替换当次谓词或值层统计。明细按 `LedgerScope` 推入
///（`ScopedEntriesView`），保存后回到本视图刷新。
struct StatisticsQueryView: View {
    /// 周期半开区间（由父视图按导航状态计算）。
    let start: Date
    let end: Date
    /// 周期粒度（桶键域）。
    let period: StatisticsPeriod
    /// 当前类型（趋势、环图与排行按此统计）。
    let type: LedgerType
    /// 共享日历（含时区）。
    let calendar: LedgerCalendar
    /// 当前币种。
    let currency: LedgerCurrency
    /// 桶点击路由（桶键）。
    let onBucketTap: (Int) -> Void
    /// 类别点击路由（类别 UUID）。
    let onCategoryTap: (UUID) -> Void

    /// 周期内全部账单（`occurredAt` 在 `[start, end)`，不过滤类型）。
    @Query private var entries: [LedgerEntry]
    /// 完整类别集合（含归档）。
    @Query private var categories: [LedgerCategory]

    init(start: Date, end: Date,
         period: StatisticsPeriod,
         type: LedgerType,
         calendar: LedgerCalendar,
         currency: LedgerCurrency,
         onBucketTap: @escaping (Int) -> Void,
         onCategoryTap: @escaping (UUID) -> Void) {
        self.start = start
        self.end = end
        self.period = period
        self.type = type
        self.calendar = calendar
        self.currency = currency
        self.onBucketTap = onBucketTap
        self.onCategoryTap = onCategoryTap
        _entries = Query(LedgerQueries.period(start: start, end: end))
        _categories = Query(FetchDescriptor<LedgerCategory>())
    }

    // MARK: 派生

    /// 当前范围（标题、时区固定）。
    private var scope: LedgerScope {
        LedgerScope(start: start, end: end, calendar: calendar)
    }

    /// 范围值快照。
    private var snapshots: [EntrySnapshot] {
        entries.map {
            EntrySnapshot(id: $0.id, type: $0.type,
                          amountMinorUnits: $0.amountMinorUnits,
                          categoryId: $0.categoryId,
                          occurredAt: $0.occurredAt,
                          createdAt: $0.createdAt, note: $0.note)
        }
    }

    /// 完整类别值快照。
    private var categorySnapshots: [CategorySnapshot] {
        categories.map {
            CategorySnapshot(id: $0.id, type: $0.type, name: $0.name,
                             iconType: $0.iconType, iconValue: $0.iconValue,
                             colorHex: $0.colorHex, isArchived: $0.isArchived)
        }
    }

    /// 当前周期统计快照（全量总览 + 当前类型桶 + 类别排行）。
    private var snapshot: StatisticsSnapshot {
        makeStatisticsSnapshot(entries: snapshots,
                               categories: categorySnapshots,
                               scope: scope,
                               period: period.calendarPeriod,
                               type: type)
    }

    /// 类别排行绘图区段（环图与排行共用同一份有序角度域）。
    ///
    /// 角度域按排行累计占比计算：每段 `[lower, upper)`，首尾接缝归一到 0/360，
    /// 与绘制（按同一有序区段）完全一致。
    private func segments(for snapshot: StatisticsSnapshot) -> [SectorSegment] {
        guard snapshot.currentTypeTotal > 0 else { return [] }
        let categoriesById = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })

        var cumulative: Decimal = 0
        var lower = 0.0
        return snapshot.categoryRanking.enumerated().map { index, item in
            cumulative += item.minorUnits
            let upper = NSDecimalNumber(decimal: cumulative / snapshot.currentTypeTotal * 360).doubleValue
            let segment = SectorSegment(
                id: item.categoryID,
                category: categoriesById[item.categoryID],
                amount: item.minorUnits,
                shareText: snapshot.shareText(forAmount: item.minorUnits),
                displayColor: AppTheme.chartColors[index % AppTheme.chartColors.count],
                lower: lower,
                upper: upper)
            lower = upper
            return segment
        }
    }

    // MARK: 视图

    var body: some View {
        let snap = snapshot
        let segs = segments(for: snap)
        let selectedTotal = type == .expense ? snap.totals.expense : snap.totals.income
        return VStack(alignment: .leading, spacing: 16) {
            SummaryCard(
                title: "本周期\(type.displayName)",
                amount: selectedTotal.displayed(currency: currency),
                subtitle: totalsSubtitle(for: snap.totals)
            )
            .padding(.horizontal, 16)

            chartCard(title: "\(period == .year ? "每月" : "每日")\(type.displayName)趋势") {
                StatisticsBarChart(
                    buckets: snap.buckets,
                    period: period,
                    type: type,
                    currency: currency,
                    onBucketTap: onBucketTap)
            }

            // 类别分布环形图 + 排行。
            chartCard(title: "类别分布") {
                StatisticsDonutChart(
                    segments: segs,
                    total: snap.currentTypeTotal,
                    onCategoryTap: onCategoryTap)
                CategoryRankingView(
                    segments: segs,
                    currency: currency,
                    type: type,
                    onCategoryTap: onCategoryTap)
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 12)
    }

    private func totalsSubtitle(for totals: LedgerTotals) -> String {
        let counterpart = type == .expense
            ? "收入 \(totals.income.displayed(currency: currency))"
            : "支出 \(totals.expense.displayed(currency: currency))"
        return "\(counterpart) · 净额 \(totals.net.displayed(currency: currency)) · 日均支出 \(totals.averageDailyExpense.displayed(currency: currency))"
    }

    @ViewBuilder
    private func chartCard<Content: View>(title: String,
                                          @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.subheadline)
                .fontWeight(.medium)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color(.separator).opacity(0.5), lineWidth: 1)
        )
        .padding(.horizontal, 16)
    }
}
