/*
Author: wilbur
Version: 1.1
Date: 2026-12-03
Description: 编辑类别名称、图标和颜色，并显示实时预览。
*/
import SwiftUI
import LedgerCore

/// 类别编辑器：新增或编辑单个类别。
///
/// 提供名称输入、可搜索的 SF Symbols 与 Emoji 图标目录、命名色板、实时预览、
/// 保存与取消。以值草稿（`CategoryDraft`）提交，成功后回传类别 UUID。
///
/// - 名称为空时禁用保存按钮。
/// - 图标目录支持中文关键词和图标名搜索（CA-04）。
/// - 色板为预设命名底色（CA-05），实时预览更新。
struct CategoryEditorView: View {
    let store: LedgerStore
    /// 原类别 UUID；`nil` 表示新增。
    let categoryID: UUID?
    /// 收支类型（新增时固定；编辑时与类别类型一致）。
    let type: LedgerType
    /// 成功保存后回传类别 UUID。
    let onSaved: (UUID) -> Void
    /// 关闭编辑器（取消或成功后）。
    let onDismiss: () -> Void

    // 草稿字段
    @State private var name: String = ""
    @State private var iconType: LedgerIconType = .emoji
    @State private var iconValue: String = ""
    @State private var colorHex: String = CategoryPalette.swatches[0]
    @State private var isSubmitting = false
    @State private var errorMessage: String?
    @State private var searchQuery: String = ""
    /// 是否已回填编辑值。
    @State private var loaded = false

    init(store: LedgerStore,
         categoryID: UUID? = nil,
         type: LedgerType,
         onSaved: @escaping (UUID) -> Void,
         onDismiss: @escaping () -> Void) {
        self.store = store
        self.categoryID = categoryID
        self.type = type
        self.onSaved = onSaved
        self.onDismiss = onDismiss
        // 初始图标使用目录中的第一个 Emoji。
        if let first = CategoryIconCatalog.all.first(where: { $0.type == .emoji }) {
            self._iconValue = State(initialValue: first.value)
        }
    }

    var body: some View {
        Form {
            // 预览
            Section {
                HStack(spacing: 16) {
                    CategoryIcon(icon: iconValue, iconType: iconType, colorHex: colorHex, size: 56)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(displayName)
                            .font(.title3)
                            .fontWeight(.semibold)
                        Text("类别预览")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
            }

            // 名称
            Section("类别名称") {
                TextField("类别名称", text: $name)
                    .autocorrectionDisabled()
                if let err = errorMessage {
                    Text(err)
                        .font(.footnote)
                        .foregroundStyle(AppTheme.expense)
                }
            }

            // 图标搜索
            Section("选择图标") {
                HStack {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("搜索图标", text: $searchQuery)
                        .autocorrectionDisabled()
                    if !searchQuery.isEmpty {
                        Button {
                            searchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                // 图标网格
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 56), spacing: 8)],
                              spacing: 8) {
                        ForEach(filteredIcons) { item in
                            Button {
                                iconType = item.type
                                iconValue = item.value
                            } label: {
                                iconCell(for: item)
                                    .opacity(iconType == item.type && iconValue == item.value
                                              ? 1 : 0.6)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(iconAccessibilityLabel(for: item))
                            .accessibilityAddTraits(
                                iconType == item.type && iconValue == item.value ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 4)
                }
                .frame(height: 176)
            }

            // 颜色
            Section("选择颜色") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 10)], spacing: 10) {
                    ForEach(CategoryPalette.swatches, id: \.self) { hex in
                        Button {
                            colorHex = hex
                        } label: {
                            Circle()
                                .fill(Color(hex: hex))
                                .frame(width: 36, height: 36)
                                .overlay(
                                    Circle()
                                        .strokeBorder(Color.primary.opacity(0.3),
                                                      lineWidth: colorHex == hex ? 2 : 0.5)
                                )
                                .scaleEffect(colorHex == hex ? 1.15 : 1.0)
                                .animation(.easeOut(duration: 0.15), value: colorHex == hex)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(CategoryPalette.names[hex] ?? hex)
                        .accessibilityAddTraits(colorHex == hex ? .isSelected : [])
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .navigationTitle(categoryID == nil ? "新增类别" : "编辑类别")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("取消") {
                    close()
                }
                .disabled(isSubmitting)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") {
                    submit()
                }
                .disabled(!canSubmit)
            }
        }
        .onAppear {
            loadIfNeeded()
        }
        .interactiveDismissDisabled(isSubmitting)
    }

    // MARK: 派生

    /// 显示名称（空时回退占位）。
    private var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? "类别名称" : trimmed
    }

    /// 是否可提交（名称非空且未提交中）。
    private var canSubmit: Bool {
        guard !isSubmitting else { return false }
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        return !trimmed.isEmpty
    }

    /// 搜索后的图标目录。
    private var filteredIcons: [CategoryIconItem] {
        CategoryIconCatalog.all.filter { $0.matches(searchQuery) }
    }

    // MARK: 视图构建

    private func iconCell(for item: CategoryIconItem) -> some View {
        CategoryIcon(icon: item.value, iconType: item.type, colorHex: colorHex, size: 38)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }

    /// 图标 VoiceOver 标签。
    private func iconAccessibilityLabel(for item: CategoryIconItem) -> String {
        if item.type == .symbol {
            return "SF Symbol \(item.value)"
        }
        return item.keywords.first ?? item.value
    }

    // MARK: 数据

    private func loadIfNeeded() {
        guard !loaded, let id = categoryID else { return }
        if let category = store.findCategory(id: id) {
            name = category.name
            iconType = category.iconType
            iconValue = category.iconValue
            colorHex = CategoryPalette.displayHex(for: category.colorHex)
        }
        loaded = true
    }

    private func submit() {
        guard !isSubmitting else { return }
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            errorMessage = "类别名称不能为空"
            return
        }
        isSubmitting = true
        errorMessage = nil
        let draft = CategoryDraft(
            id: categoryID,
            type: type,
            name: trimmed,
            iconType: iconType,
            iconValue: iconValue,
            colorHex: colorHex)
        do {
            let savedID = try store.saveCategory(draft)
            onSaved(savedID)
            close()
        } catch {
            errorMessage = error.localizedDescription
            isSubmitting = false
        }
    }

    private func close() {
        onDismiss()
    }
}
