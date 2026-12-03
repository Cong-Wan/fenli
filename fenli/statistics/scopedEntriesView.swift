/*
Author: wilbur
Version: 1.1
Date: 2026-12-03
Description: 展示统计范围内的账单，支持打开详情并编辑或删除。
*/
import SwiftUI
import SwiftData
import LedgerCore

/// 统计明细视图：按点击时的固定区间、类型或类别查询账单。
///
/// - 打开时范围、时区与标题固定（`LedgerScope` 捕获建立时的日历与时区）。
/// - 使用周期查询和 `LedgerScope.matches` 保持明细与统计一致。
/// - 继续观察范围内账单、完整类别与单例设置；账单移出范围时自动消失。
/// - 复用 T04 详情、编辑、确认删除与 T05 类别管理入口；保存后回到本明细并刷新，
///   移出该范围的账单消失。
/// - 返回父统计页时父页按设备当前时区重算（由父视图负责）。
struct ScopedEntriesView: View {
    let store: LedgerStore
    /// 固定范围（点击时捕获）。
    let scope: LedgerScope
    /// 固定标题（范围建立时生成）。
    let title: String
    /// 共享日历（固定，来自 scope）。
    var calendar: LedgerCalendar { scope.calendar }

    @State private var selectedEntryID: UUID?
    /// 编辑 sheet 状态。
    @State private var editorState: EditorState?
    /// 删除确认的账单 UUID。
    @State private var pendingDeleteID: UUID?

    /// 所选范围内的账单。
    @Query private var rangeEntries: [LedgerEntry]
    @Query private var categories: [LedgerCategory]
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

    init(store: LedgerStore,
         scope: LedgerScope,
         title: String) {
        self.store = store
        self.scope = scope
        self.title = title
        _rangeEntries = Query(LedgerQueries.detail(scope))
        _categories = Query(FetchDescriptor<LedgerCategory>())
        _settings = Query(FetchDescriptor<LedgerSettings>())
    }

    // MARK: 派生

    /// 值层过滤后的可见账单。
    private var visibleEntries: [LedgerEntry] {
        filterEntries(rangeEntries, scope: scope)
    }

    private var currency: LedgerCurrency { settings.first?.currency ?? .cny }

    private func category(for id: UUID) -> LedgerCategory? {
        categories.first { $0.id == id }
    }

    // MARK: 视图

    var body: some View {
        Group {
            if visibleEntries.isEmpty {
                emptyState
            } else {
                List {
                    ForEach(visibleEntries, id: \.id) { entry in
                        Button {
                            selectedEntryID = entry.id
                        } label: {
                            EntryRowView(entry: entry,
                                         category: category(for: entry.categoryId),
                                         currency: currency)
                        }
                        .buttonStyle(.plain)
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button {
                                pendingDeleteID = entry.id
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                            .tint(AppTheme.expense)
                        }
                    }
                }
                .listStyle(.plain)
                .environment(\.defaultMinListRowHeight, 44)
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    editorState = .new
                } label: {
                    Image(systemName: "plus")
                        .font(.title3)
                }
                .accessibilityLabel("新增账单")
            }
        }
        .navigationDestination(item: $selectedEntryID) { id in
            entryDetail(for: id)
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

    // MARK: 路由视图

    @ViewBuilder
    private func entryDetail(for id: UUID) -> some View {
        if let entry = store.findEntry(id: id) {
            EntryDetailView(
                entryID: id,
                store: store,
                currency: currency,
                calendar: calendar,
                onDeleted: { _ in selectedEntryID = nil },
                onEdit: { editorState = .edit(entry) }
            )
        } else {
            Text("账单不存在")
        }
    }

    // MARK: 子视图

    @ViewBuilder
    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "tray")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text("该范围内没有账单")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button {
                editorState = .new
            } label: {
                Label("记一笔", systemImage: "plus.circle")
            }
            .buttonStyle(.borderedProminent)
            .accessibilityHint("为该范围记一笔账单")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func editorSheet(for state: EditorState) -> some View {
        NavigationStack {
            EntryEditorView(
                store: store,
                initialID: state.entry?.id,
                initialOccurredAt: Date(),
                onSaved: { _ in
                    // 保存成功：@Query 自动刷新本明细；移出范围的账单消失。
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
        } catch {
            // 删除失败：保持现状，允许重试。
        }
        pendingDeleteID = nil
    }
}
