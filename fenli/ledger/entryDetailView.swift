/*
Author: wilbur
Version: 1.1
Date: 2026-12-03
Description: 展示账单详情并提供编辑和删除确认。
*/
import SwiftUI
import SwiftData
import LedgerCore

/// 账单详情视图：按 UUID 打开，展示全部字段并提供编辑与删除入口。
///
/// 删除需确认，确认成功后调用 `onDeleted`；编辑通过 `onEdit` 交回父视图打开
/// `EntryEditorView` sheet。
struct EntryDetailView: View {
    /// 观察的账单（用于编辑后刷新）。
    @Query private var entries: [LedgerEntry]

    private var entry: LedgerEntry? {
        entries.first
    }
    let store: LedgerStore
    let currency: LedgerCurrency
    let calendar: LedgerCalendar
    let onDeleted: (UUID) -> Void
    let onEdit: () -> Void

    /// 完整类别映射（含归档，按 UUID 显示）。
    @Query private var categories: [LedgerCategory]

    @State private var showDeleteConfirm = false

    init(entryID: UUID,
         store: LedgerStore,
         currency: LedgerCurrency,
         calendar: LedgerCalendar,
         onDeleted: @escaping (UUID) -> Void,
         onEdit: @escaping () -> Void) {
        self.store = store
        self.currency = currency
        self.calendar = calendar
        self.onDeleted = onDeleted
        self.onEdit = onEdit
        _entries = Query(FetchDescriptor<LedgerEntry>(
            predicate: #Predicate<LedgerEntry> { $0.id == entryID }))
        _categories = Query(FetchDescriptor<LedgerCategory>())
    }

    var body: some View {
        if let entry {
            content(entry: entry)
        } else {
            // 账单可能已被删除。
            ContentUnavailableView("账单不存在",
                                   systemImage: "tray",
                                   description: Text("该账单可能已被删除。"))
        }
    }

    @ViewBuilder
    private func content(entry: LedgerEntry) -> some View {
        List {
            Section {
                HStack(spacing: 16) {
                    CategoryIcon(category: category(for: entry.categoryId), size: 56)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(categoryName(for: entry))
                            .font(.title3)
                            .fontWeight(.semibold)
                        Text(amountText(for: entry))
                            .font(.title2)
                            .fontWeight(.bold)
                            .foregroundStyle(AppTheme.amountColor(for: entry.type))
                            .monospacedDigit()
                    }
                    Spacer()
                }
            }

            Section {
                LabeledContent("类型") {
                    Text(entry.type == .expense ? "支出" : "收入")
                        .foregroundStyle(AppTheme.amountColor(for: entry.type))
                }
                LabeledContent("日期") {
                    Text(dateText(for: entry))
                        .foregroundStyle(.secondary)
                }
                if let note = entry.note, !note.isEmpty {
                    LabeledContent("备注") {
                        Text(note).foregroundStyle(.secondary)
                    }
                }
            }

            Section {
                Button {
                    onEdit()
                } label: {
                    Label("编辑", systemImage: "pencil")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                Button {
                    showDeleteConfirm = true
                } label: {
                    Label("删除", systemImage: "trash")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .navigationTitle("账单详情")
        .confirmationDialog("确认删除",
                            isPresented: $showDeleteConfirm,
                            titleVisibility: .visible) {
            Button("删除") {
                performDelete(entry.id)
            }
            .accessibilityIdentifier("confirmEntryDeletion")
            Button("取消", role: .cancel) {}
        } message: {
            Text("删除后无法恢复。")
        }
    }

    private func category(for id: UUID) -> LedgerCategory? {
        categories.first { $0.id == id }
    }

    private func categoryName(for entry: LedgerEntry) -> String {
        category(for: entry.categoryId)?.name ?? "未知类别"
    }

    private func amountText(for entry: LedgerEntry) -> String {
        Money(minorUnits: entry.amountMinorUnits)
            .displayed(currency: currency,
                       signed: entry.type,
                       locale: .current)
    }

    private func dateText(for entry: LedgerEntry) -> String {
        let date = calendar.ymd(entry.occurredAt)
        return "\(date.year)年\(date.month)月\(date.day)日"
    }

    private func performDelete(_ id: UUID) {
        do {
            try store.deleteEntry(id: id)
            onDeleted(id)
        } catch {
            // 删除失败：保持现状，允许重试。
        }
    }
}
