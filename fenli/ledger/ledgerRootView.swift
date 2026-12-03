/*
Author: wilbur
Version: 1.2
Date: 2026-12-03
Description: 展示月份账单并提供首页新增、查看、编辑与删除入口。
*/
import SwiftUI
import SwiftData
import LedgerCore

/// 月份导航、账单列表和账单操作入口。
struct LedgerRootView: View {
    let store: LedgerStore

    /// 月份导航状态（T03 导航：跟随本期或锁定历史锚点）。
    @State private var navigation: LedgerCalendar.Navigation =
        .init(period: .month)
    /// 类型筛选。
    @State private var filter: LedgerTypeFilter = .all
    /// 编辑 sheet 状态：`nil` 关闭；`.new` 新增；`.edit(LedgerEntry)` 编辑。
    @State private var editorState: EditorState?
    /// 删除确认的账单 UUID。
    @State private var pendingDeleteID: UUID?
    /// 共享 Gregorian 日历（含具体时区）。
    @State private var calendar: LedgerCalendar = .device()
    @State private var now = Date()
    // 已保存账单的详情路由使用同一个账单 UUID。
    @State private var path: [UUID] = []

    @Query private var settings: [LedgerSettings]

    private enum EditorState: Identifiable {
        case new
        case edit(LedgerEntry)

        var id: String {
            switch self {
            case .new: "new"
            case .edit(let e): "edit-\(e.id.uuidString)"
            }
        }

        var entry: LedgerEntry? {
            if case .edit(let e) = self { return e }
            return nil
        }
    }

    init(store: LedgerStore) {
        self.store = store
        _settings = Query(FetchDescriptor<LedgerSettings>())
    }

    // MARK: 派生

    /// 当前月份区间（按导航状态与当前时间计算）。
    private var monthInterval: LedgerCalendar.Interval {
        navigation.interval(now: now, calendar: calendar)
    }

    /// 当前币种（取单例设置，回退 CNY）。
    private var currency: LedgerCurrency {
        settings.first?.currency ?? .cny
    }

    /// 当前月份标题（如 "2026年12月"）。
    private var monthTitle: String {
        let ymd = calendar.ymd(monthInterval.start)
        return String(format: "%d年%d月", ymd.year, ymd.month)
    }

    /// 历史月份才显示回到本月的操作。
    private var isCurrentMonth: Bool {
        monthInterval.contains(now)
    }

    // MARK: 视图

    var body: some View {
        let interval = monthInterval
        return NavigationStack(path: $path) {
            VStack(spacing: 12) {
                monthNavigationBar
                LedgerMonthQueryView(
                    start: interval.start,
                    end: interval.end,
                    calendar: calendar,
                    now: now,
                    filter: $filter,
                    currency: currency,
                    onDeleted: { pendingDeleteID = $0 },
                    onEntryTap: { path.append($0.id) }
                )
            }
            .padding(.top, 8)
            .safeAreaInset(edge: .bottom, alignment: .trailing, spacing: 0) {
                addEntryButton
            }
            .toolbarVisibility(.hidden, for: .navigationBar)
            .navigationDestination(for: UUID.self) { id in
                entryDetail(for: id)
                    .toolbarVisibility(.visible, for: .navigationBar)
            }
            .sheet(item: $editorState) { state in
                editorSheet(for: state)
            }
            .confirmationDialog("确认删除",
                                isPresented: deleteConfirmBinding,
                                titleVisibility: .visible) {
                Button("删除") {
                    performDelete()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("删除后无法恢复。")
            }
        }
        .onReceive(NotificationCenter.default.publisher(
            for: UIApplication.willEnterForegroundNotification)) { _ in refreshClock() }
        .onReceive(NotificationCenter.default.publisher(
            for: UIApplication.significantTimeChangeNotification)) { _ in refreshClock() }
        .onReceive(NotificationCenter.default.publisher(
            for: .NSSystemTimeZoneChanged)) { _ in refreshClock() }
    }

    // MARK: 路由视图

    @ViewBuilder
    private func entryDetail(for id: UUID) -> some View {
        if let entry = store.findEntry(id: id) {
            EntryDetailView(
                entryID: id,
                store: store,
                currency: currency,
                calendar: calendar,
                onDeleted: { deletedID in path.removeAll { $0 == deletedID } },
                onEdit: { editorState = .edit(entry) }
            )
        } else {
            Text("账单不存在")
        }
    }

    private var addEntryButton: some View {
        Button {
            editorState = .new
        } label: {
            Image(systemName: "plus")
                .font(.title2.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 54, height: 54)
                .background(AppTheme.accent, in: Circle())
        }
        .buttonStyle(.plain)
        .shadow(color: AppTheme.accent.opacity(0.3), radius: 8, y: 3)
        .padding(.trailing, 18)
        .padding(.bottom, 8)
        .accessibilityLabel("新增账单")
    }

    // MARK: 子视图

    @ViewBuilder
    private var monthNavigationBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                Button {
                    moveMonth(by: -1)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.body)
                }
                .accessibilityLabel("上月")

                Spacer()

                Text(monthTitle)
                    .font(.title3)
                    .fontWeight(.semibold)

                Spacer()

                Button {
                    moveMonth(by: 1)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.body)
                }
                .accessibilityLabel("下月")
            }
            .padding(.horizontal, 16)

            if !isCurrentMonth {
                Button {
                    refreshClock()
                    navigation = navigation.resetToCurrent()
                } label: {
                    Label("回到本月", systemImage: "calendar")
                        .font(.footnote)
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private func moveMonth(by steps: Int) {
        refreshClock()
        navigation = navigation.moved(by: steps, now: now, calendar: calendar)
    }

    @ViewBuilder
    private func editorSheet(for state: EditorState) -> some View {
        NavigationStack {
            EntryEditorView(
                store: store,
                initialID: state.entry?.id,
                initialOccurredAt: Date(),
                onSaved: { saved in
                    navigateToMonth(containing: saved.occurredAt)
                    if state.entry == nil {
                        filter = .all
                    }
                    editorState = nil
                },
                onDismiss: {
                    editorState = nil
                },
                calendar: calendar
            )
        }
    }

    // MARK: 动作

    /// 删除确认。
    private var deleteConfirmBinding: Binding<Bool> {
        Binding(
            get: { pendingDeleteID != nil },
            set: { if !$0 { pendingDeleteID = nil } }
        )
    }

    private func performDelete() {
        guard let id = pendingDeleteID else { return }
        do {
            try store.deleteEntry(id: id)
            pendingDeleteID = nil
        } catch {
            pendingDeleteID = nil
        }
    }

    /// 按发生时刻定位月份（编辑跨月或新增时）。
    private func navigateToMonth(containing date: Date) {
        refreshClock()
        let target = calendar.interval(of: .month, containing: date)
        let current = calendar.interval(of: .month, containing: now)
        navigation = target.start == current.start
            ? .init(period: .month)
            : .init(period: .month, mode: .locked(anchor: target.start))
    }

    private func refreshClock() {
        let currentCalendar = LedgerCalendar.device()
        navigation = navigation.rebased(from: calendar, to: currentCalendar)
        calendar = currentCalendar
        now = Date()
    }
}

// MARK: - NSSystemTimeZoneChanged

extension Notification.Name {
    /// 系统时区变化。
    static let NSSystemTimeZoneChanged = Notification.Name(
        rawValue: "NSSystemTimeZoneDidChange"
    )
}
