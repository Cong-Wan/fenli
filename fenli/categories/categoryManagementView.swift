/*
Author: wilbur
Version: 1.1
Date: 2026-12-03
Description: 在网格中管理收入和支出类别，支持排序、归档和恢复。
*/
import SwiftUI
import SwiftData
import LedgerCore

struct CategoryManagementView: View {
    let store: LedgerStore

    @State private var type: LedgerType
    @State private var editorState: EditorState?
    @State private var isSorting = false
    @State private var pendingRemoveID: UUID?
    @State private var removeIsArchived = false
    @State private var errorMessage: String?
    @Query private var categories: [LedgerCategory]

    init(store: LedgerStore, initialType: LedgerType = .expense) {
        self.store = store
        _type = State(initialValue: initialType)
        _categories = Query(FetchDescriptor<LedgerCategory>(sortBy: [SortDescriptor(\.sortOrder)]))
    }

    private enum EditorState: Identifiable {
        case new
        case edit(UUID)

        var id: String {
            switch self {
            case .new: "new"
            case .edit(let id): id.uuidString
            }
        }

        var categoryID: UUID? {
            if case .edit(let id) = self { return id }
            return nil
        }
    }

    private let columns = [GridItem(.adaptive(minimum: 104), spacing: 10)]

    private var activeCategories: [LedgerCategory] {
        categories.filter { $0.type == type && !$0.isArchived }
    }

    private var archivedCategories: [LedgerCategory] {
        categories.filter { $0.type == type && $0.isArchived }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Picker("类型", selection: $type) {
                    ForEach(LedgerType.allCases, id: \.self) { type in
                        Text("\(type.displayName)类别").tag(type)
                    }
                }
                .pickerStyle(.segmented)

                if isSorting {
                    Text("拖动类别调整顺序")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if activeCategories.isEmpty {
                    Text("还没有\(type.displayName)类别")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    activeGrid
                }

                Button {
                    editorState = .new
                } label: {
                    Label("添加新类别", systemImage: "plus.circle")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .padding(.horizontal, 14)
                        .background(.background, in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
                .foregroundStyle(AppTheme.expense)

                if !archivedCategories.isEmpty {
                    Text("已归档")
                        .font(.subheadline.weight(.semibold))
                    archivedGrid
                }
                if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(AppTheme.expense)
                }
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("类别管理")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isSorting || activeCategories.count > 1 {
                ToolbarItem(placement: .primaryAction) {
                    Button(isSorting ? "完成" : "排序") { isSorting.toggle() }
                }
            }
        }
        .onChange(of: type) {
            isSorting = false
            errorMessage = nil
        }
        .sheet(item: $editorState) { state in
            NavigationStack {
                CategoryEditorView(
                    store: store,
                    categoryID: state.categoryID,
                    type: type,
                    onSaved: { _ in errorMessage = nil },
                    onDismiss: { editorState = nil }
                )
            }
        }
        .confirmationDialog(
            removeIsArchived ? "归档类别" : "删除类别",
            isPresented: removeConfirmBinding,
            titleVisibility: .visible
        ) {
            Button(removeIsArchived ? "归档" : "删除") { performRemove() }
            Button("取消", role: .cancel) {}
        } message: {
            if let id = pendingRemoveID,
               let category = categories.first(where: { $0.id == id }) {
                if removeIsArchived {
                    Text("「\(category.name)」已有历史账单，归档后历史账单保留类别关联，新单不可再选该类别。")
                } else {
                    Text("「\(category.name)」没有历史账单，删除后不可恢复。")
                }
            }
        }
    }

    private var activeGrid: some View {
        LazyVGrid(columns: columns, spacing: 10) {
            ForEach(activeCategories, id: \.id) { category in
                if isSorting {
                    tile(for: category)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(category.name)
                        .accessibilityAdjustableAction { direction in
                            adjustOrder(of: category.id, direction: direction)
                        }
                        .draggable(category.id.uuidString)
                        .dropDestination(for: String.self) { items, _ in
                            guard let item = items.first, let id = UUID(uuidString: item) else { return false }
                            return moveCategory(id, to: category.id)
                        }
                } else {
                    Button {
                        editorState = .edit(category.id)
                    } label: {
                        tile(for: category)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(category.name)
                    .accessibilityHint("编辑类别")
                    .contextMenu {
                        Button("移除类别", systemImage: "trash") { showRemoveConfirm(for: category) }
                    }
                }
            }
        }
    }

    private var archivedGrid: some View {
        LazyVGrid(columns: columns, spacing: 10) {
            ForEach(archivedCategories, id: \.id) { category in
                Menu {
                    Button("恢复", systemImage: "arrow.uturn.backward") { performRestore(category) }
                    if !isReferenced(category.id) {
                        Button("删除", systemImage: "trash") { showRemoveConfirm(for: category) }
                    }
                } label: {
                    tile(for: category)
                        .opacity(0.75)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(category.name)，已归档")
            }
        }
    }

    private func tile(for category: LedgerCategory) -> some View {
        CategoryBadge(category: category)
            .padding(8)
            .frame(maxWidth: .infinity, minHeight: 84)
            .background(.background, in: RoundedRectangle(cornerRadius: 14))
            .contentShape(Rectangle())
    }

    private func moveCategory(_ source: UUID, to target: UUID) -> Bool {
        var order = activeCategories.map(\.id)
        guard source != target,
              let fromIndex = order.firstIndex(of: source),
              let toIndex = order.firstIndex(of: target) else { return false }
        order.remove(at: fromIndex)
        order.insert(source, at: toIndex)
        do {
            try store.reorderCategories(type: type, order: order)
            errorMessage = nil
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    private func adjustOrder(of id: UUID, direction: AccessibilityAdjustmentDirection) {
        let active = activeCategories
        guard let index = active.firstIndex(where: { $0.id == id }) else { return }
        let target = direction == .increment ? index + 1 : index - 1
        if active.indices.contains(target) {
            _ = moveCategory(id, to: active[target].id)
        }
    }

    private var removeConfirmBinding: Binding<Bool> {
        Binding(
            get: { pendingRemoveID != nil },
            set: { if !$0 { pendingRemoveID = nil } }
        )
    }

    private func showRemoveConfirm(for category: LedgerCategory) {
        removeIsArchived = isReferenced(category.id)
        pendingRemoveID = category.id
    }

    private func isReferenced(_ categoryID: UUID) -> Bool {
        let descriptor = FetchDescriptor<LedgerEntry>(
            predicate: #Predicate { $0.categoryId == categoryID }
        )
        return ((try? store.container.mainContext.fetchCount(descriptor)) ?? 0) > 0
    }

    private func performRemove() {
        guard let id = pendingRemoveID else { return }
        defer { pendingRemoveID = nil }
        do {
            _ = try store.removeCategory(id: id)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func performRestore(_ category: LedgerCategory) {
        do {
            try store.restoreCategory(id: category.id)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
