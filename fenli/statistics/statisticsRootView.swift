/*
Author: wilbur
Version: 1.2
Date: 2026-12-03
Description: 显示各统计周期并导航到对应账单明细。
*/
import SwiftUI
import SwiftData
import LedgerCore

/// 明细导航路由（按固定范围）。
struct ScopedRoute: Equatable, Hashable {
    let scope: LedgerScope
    let title: String

    static func == (lhs: ScopedRoute, rhs: ScopedRoute) -> Bool {
        lhs.scope == rhs.scope && lhs.title == rhs.title
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(scope.start)
        hasher.combine(scope.end)
        hasher.combine(scope.type)
        hasher.combine(scope.categoryId)
        hasher.combine(scope.localHour)
        hasher.combine(title)
    }
}

/// 统计页可选周期。
enum StatisticsPeriod: String, CaseIterable {
    case week
    case month
    case year

    var calendarPeriod: LedgerCalendar.Period {
        switch self {
        case .week: .week
        case .month: .month
        case .year: .year
        }
    }

    var displayName: String {
        switch self {
        case .week: "周"
        case .month: "月"
        case .year: "年"
        }
    }
}

/// 统计标签根视图。
///
/// 支持周、月、年统计，默认跟随本月支出。日期或时区变化时按当前导航模式重算范围。
/// 趋势柱按整数桶键进入明细，类别分布和排行按类别 UUID 进入明细。
struct StatisticsRootView: View {
    let store: LedgerStore

    /// 周期导航状态（默认月，跟随本期）。
    @State private var navigation: LedgerCalendar.Navigation =
        .init(period: .month)
    /// 当前收支类型（默认支出）。
    @State private var type: LedgerType = .expense
    /// 共享 Gregorian 日历（含时区）。
    @State private var calendar: LedgerCalendar = .device()
    @State private var now = Date()
    /// 导航路径（明细）。
    @State private var path: [ScopedRoute] = []

    /// 单例设置（币种）。
    @Query private var settings: [LedgerSettings]

    init(store: LedgerStore) {
        self.store = store
        _settings = Query(FetchDescriptor<LedgerSettings>())
    }

    // MARK: 派生

    /// 当前币种（取单例设置，回退 CNY）。
    private var currency: LedgerCurrency {
        settings.first?.currency ?? .cny
    }

    /// 当前周期的半开区间。
    private var interval: LedgerCalendar.Interval {
        navigation.interval(now: now, calendar: calendar)
    }

    private var period: StatisticsPeriod {
        StatisticsPeriod(rawValue: navigation.period.rawValue) ?? .month
    }

    /// 周期标题使用区间的第一个和最后一个自然日。
    private var periodTitle: String {
        let start = calendar.ymd(interval.start)
        switch period {
        case .week:
            let end = calendar.ymd(interval.end.addingTimeInterval(-1))
            if start.year != end.year {
                return "\(start.year)年\(start.month)月\(start.day)日–\(end.year)年\(end.month)月\(end.day)日"
            }
            if start.month != end.month {
                return "\(start.month)月\(start.day)日–\(end.month)月\(end.day)日"
            }
            return "\(start.month)月\(start.day)日–\(end.day)日"
        case .month:
            return "\(start.year)年\(start.month)月"
        case .year:
            return "\(start.year)年"
        }
    }

    /// 是否跟随本期（用于显示"回到本期"）。
    private var isFollowingCurrent: Bool {
        navigation.mode == .followCurrent
    }

    // MARK: 视图

    var body: some View {
        let start = interval.start
        let end = interval.end
        return NavigationStack(path: $path) {
            VStack(spacing: 12) {
                Picker("周期", selection: periodBinding) {
                    ForEach(StatisticsPeriod.allCases, id: \.self) { period in
                        Text(period.displayName).tag(period)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("statisticsPeriodSelector")
                .padding(.horizontal, 16)

                // 日期导航。
                periodNavigationBar

                // 收支类型切换。
                Picker("类型", selection: $type) {
                    ForEach(LedgerType.allCases, id: \.self) { t in
                        Text(t == .expense ? "支出" : "收入").tag(t)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)

                // 查询子视图（周期描述符 + 值层聚合）；纵向可滚，
                // 完整环图与排行均可滚到。
                ScrollView {
                    StatisticsQueryView(
                        start: start,
                        end: end,
                        period: period,
                        type: type,
                        calendar: calendar,
                        currency: currency,
                        onBucketTap: { key in
                            pushBucketDetail(bucket: key)
                        },
                        onCategoryTap: { id in
                            pushCategoryDetail(category: id)
                        }
                    )
                }
            }
            .padding(.top, 8)
            .toolbarVisibility(.hidden, for: .navigationBar)
            .navigationDestination(for: ScopedRoute.self) { route in
                ScopedEntriesView(store: store, scope: route.scope, title: route.title)
                    .toolbarVisibility(.visible, for: .navigationBar)
            }
        }
        .onReceive(NotificationCenter.default.publisher(
            for: UIApplication.willEnterForegroundNotification)) { _ in refreshClock() }
        .onReceive(NotificationCenter.default.publisher(
            for: UIApplication.significantTimeChangeNotification)) { _ in refreshClock() }
        .onReceive(NotificationCenter.default.publisher(
            for: .NSSystemTimeZoneChanged)) { _ in refreshClock() }
    }

    // MARK: 周期选择绑定（切换粒度保留锚点）

    private var periodBinding: Binding<StatisticsPeriod> {
        Binding(
            get: { period },
            set: { newPeriod in
                navigation = navigation.switching(to: newPeriod.calendarPeriod)
            }
        )
    }

    // MARK: 日期导航

    @ViewBuilder
    private var periodNavigationBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                Button {
                    movePeriod(by: -1)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.body)
                }
                .accessibilityLabel("上一期")

                Spacer()

                Text(periodTitle)
                    .font(.title3)
                    .fontWeight(.semibold)

                Spacer()

                Button {
                    movePeriod(by: 1)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.body)
                }
                .accessibilityLabel("下一期")
            }
            .padding(.horizontal, 16)

            if !isFollowingCurrent {
                Button {
                    navigation = navigation.resetToCurrent()
                } label: {
                    Label("回到本期", systemImage: "calendar")
                        .font(.footnote)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(.top, 4)
    }

    private func movePeriod(by steps: Int) {
        refreshClock()
        navigation = navigation.moved(by: steps, now: now, calendar: calendar)
    }

    // MARK: 深钻路由

    /// 打开所点趋势柱对应的账单。
    private func pushBucketDetail(bucket: Int) {
        let target = calendar.bucketInterval(period: period.calendarPeriod, anchor: interval.start, bucket: bucket)
        let scope = LedgerScope(start: target.start, end: target.end, type: type, calendar: calendar)
        let date = calendar.ymd(target.start)
        let title = period == .year ? "\(date.month)月" : "\(date.month)月\(date.day)日"
        path.append(ScopedRoute(scope: scope, title: title))
    }

    /// 类别点击：整个选中周期范围 + 类别 UUID（类型过滤保持当前类型）。
    private func pushCategoryDetail(category: UUID) {
        let cal = calendar
        let start = interval.start
        let end = interval.end
        let scope = LedgerScope(start: start, end: end,
                                type: type, categoryId: category,
                                calendar: cal)
        let name = store.findCategory(id: category)?.name ?? "类别"
        path.append(ScopedRoute(scope: scope, title: name))
    }

    // MARK: 刷新

    private func refreshClock() {
        let currentCalendar = LedgerCalendar.device()
        navigation = navigation.rebased(from: calendar, to: currentCalendar)
        calendar = currentCalendar
        now = Date()
    }
}
