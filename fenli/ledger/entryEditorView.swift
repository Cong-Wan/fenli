/*
Author: wilbur
Version: 1.1
Date: 2026-12-03
Description: 录入和编辑账单，支持金额算式、日期与独立类别选择。
*/
import SwiftUI
import SwiftData
import LedgerCore

/// 账单新增/编辑表单。
///
/// 以值草稿（`EntryDraft`）提交，成功后仅回传一次 `SavedEntry`。失败保留草稿，
/// 币种冲突触发明确确认。切换收支清空类别选择，仅显示匹配类型的活动类别。
///
/// 日期控件使用共享 Gregorian 日历、设备时区与当前 Locale。
///
/// 关闭通过 `onDismiss` 回调交回父视图（避免依赖 `@Environment(\.dismiss)` 跨 sheet 层级）。
struct EntryEditorView: View {
    let store: LedgerStore
    /// 原账单 UUID；`nil` 表示新增。
    let initialID: UUID?
    /// 成功保存后回传一次。
    let onSaved: (SavedEntry) -> Void
    /// 关闭表单（取消或成功后）。
    let onDismiss: () -> Void
    /// 共享 Gregorian 日历（含具体时区）。
    let calendar: LedgerCalendar

    // 草稿字段
    private enum Field: Hashable {
        case amount
        case note
    }

    @State private var type: LedgerType = .expense
    @State private var amountText: String = ""
    @FocusState private var focusedField: Field?
    @State private var categoryID: UUID?
    @State private var originalCategoryID: UUID?
    @State private var occurredAt: Date
    @State private var originalOccurredAt: Date?
    @State private var note: String = ""
    /// 用户看到并确认的币种（启动时取 Store 当前币种）。
    @State private var expectedCurrency: LedgerCurrency
    /// 是否正在提交（防止快速双击）。
    @State private var isSubmitting = false
    /// 成功后保持禁用直至关闭。
    @State private var isSaved = false
    /// 提交失败提示。
    @State private var errorMessage: String?
    /// 币种冲突确认。
    @State private var currencyMismatchCurrent: LedgerCurrency?
    /// 编辑目标（用于回填空值）。
    @State private var loaded = false

    /// 完整类别集合（含归档）。
    @Query private var categories: [LedgerCategory]

    init(store: LedgerStore,
         initialID: UUID? = nil,
         initialOccurredAt: Date = Date(),
         onSaved: @escaping (SavedEntry) -> Void,
         onDismiss: @escaping () -> Void,
         calendar: LedgerCalendar = .device()) {
        self.store = store
        self.initialID = initialID
        self.onSaved = onSaved
        self.onDismiss = onDismiss
        self.calendar = calendar
        self._occurredAt = State(initialValue: initialOccurredAt)
        // 新增默认支出；编辑在 loadIfNeeded 中直接设 type（不经过 Picker
        // 的 Binding setter），避免清空刚回填的类别。
        self._type = State(initialValue: .expense)
        self._expectedCurrency = State(initialValue: store.currentCurrency)
        _categories = Query(FetchDescriptor<LedgerCategory>())
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Picker("类型", selection: typeBinding) {
                    ForEach(LedgerType.allCases, id: \.self) { type in
                        Text(type.displayName).tag(type)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("entryTypeSelector")

                amountAndNote

                VStack(alignment: .leading, spacing: 12) {
                    Text("类别")
                        .font(.subheadline.weight(.semibold))
                    if availableCategories.isEmpty {
                        Text("没有可用类别")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        categoryGrid
                    }
                    Divider()
                    NavigationLink {
                        CategoryManagementView(store: store, initialType: type)
                    } label: {
                        Label("管理类别", systemImage: "square.grid.2x2")
                            .font(.subheadline)
                            .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                }
                .padding(14)
                .background(.background, in: RoundedRectangle(cornerRadius: 16))

                DatePicker("日期", selection: $occurredAt, displayedComponents: .date)
                    .environment(\.calendar, calendar.calendar)
                    .environment(\.timeZone, calendar.timeZone)
                    .padding(14)
                    .background(.background, in: RoundedRectangle(cornerRadius: 16))
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(initialID == nil ? "记一笔" : "编辑账单")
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
            ToolbarItemGroup(placement: .keyboard) {
                if focusedField != nil {
                    Spacer()
                    Button("完成") { focusedField = nil }
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear { loadIfNeeded() }
        .alert("币种已变更",
               isPresented: currencyMismatchAlertBinding,
               actions: {
                    Button("使用新币种") {
                        if let current = currencyMismatchCurrent {
                            expectedCurrency = current
                            currencyMismatchCurrent = nil
                            // 重新提交（保留草稿）。
                            submit()
                        }
                    }
                    Button("取消", role: .cancel) {
                        currencyMismatchCurrent = nil
                    }
                },
               message: {
                    Text("账本币种已变更，是否使用新币种继续保存？")
                })
        .interactiveDismissDisabled(isSubmitting)
    }

    // MARK: 派生

    /// 类型切换的用户 Binding：仅在用户主动切换时清空类别选择。
    ///
    /// 初始化/回填（`loadIfNeeded`）直接设 `type`，不经过此 setter，
    /// 避免清空刚回填的原单类别（含原归档类别）。
    private var typeBinding: Binding<LedgerType> {
        Binding(
            get: { type },
            set: { newValue in
                if newValue != type {
                    type = newValue
                    categoryID = nil
                }
            }
        )
    }

    /// 当前类型的可用类别（按 sortOrder 升序）。
    ///
    /// - 活动类别始终可选。
    /// - 编辑原单时，原单保留的同类型归档类别作为已选可见项保留，
    ///   但不允许选择其他归档类别（与 Store 侧规则一致：新单或换类拒绝归档）。
    private var availableCategories: [LedgerCategory] {
        let raw = type.rawValue
        return categories
            .filter { $0.typeRaw == raw && (!$0.isArchived || $0.id == originalCategoryID) }
            .sorted { $0.sortOrder < $1.sortOrder }
    }

    private var calculatedAmount: Int64? {
        Money.evaluate(amountText, locale: .current)
    }

    private var dateForSaving: Date {
        if let originalOccurredAt, calendar.calendar.isDate(originalOccurredAt, inSameDayAs: occurredAt) {
            return originalOccurredAt
        }
        return calendar.calendar.startOfDay(for: occurredAt)
    }

    /// 归档类别仅允许原账单保留。
    private var canSubmit: Bool {
        guard !isSubmitting, !isSaved, let calculatedAmount, calculatedAmount > 0 else {
            return false
        }
        guard let categoryID,
              let category = availableCategories.first(where: { $0.id == categoryID }) else {
            return false
        }
        return !category.isArchived || category.id == originalCategoryID
    }

    private var currencyMismatchAlertBinding: Binding<Bool> {
        Binding(
            get: { currencyMismatchCurrent != nil },
            set: { if !$0 { currencyMismatchCurrent = nil } }
        )
    }

    // MARK: 视图构建

    private var amountAndNote: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(expectedCurrency.symbol)
                    .font(.title2)
                    .foregroundStyle(.secondary)
                TextField("金额", text: $amountText)
                    .keyboardType(.decimalPad)
                    .focused($focusedField, equals: .amount)
                    .accessibilityLabel("金额")
                    .font(.title2.weight(.semibold))
                    .monospacedDigit()
                    .autocorrectionDisabled()
                operatorButton("+", icon: "plus", label: "加")
                operatorButton("−", icon: "minus", label: "减")
            }
            if let calculatedAmount, amountText.contains(where: Money.isArithmeticOperator) {
                Text(calculatedAmount > 0
                     ? "= \(Money(minorUnits: calculatedAmount).displayed(currency: expectedCurrency))"
                     : "金额须大于 0")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(AppTheme.amountColor(for: type))
                    .monospacedDigit()
            }
            if let errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(AppTheme.expense)
            }
            Divider()
            TextField("备注（选填）", text: $note, axis: .vertical)
                .focused($focusedField, equals: .note)
                .accessibilityLabel("备注（选填）")
                .lineLimit(1...4)
                .frame(minHeight: 36, alignment: .leading)
        }
        .padding(14)
        .background(.background, in: RoundedRectangle(cornerRadius: 16))
    }

    private func operatorButton(_ operation: String, icon: String, label: String) -> some View {
        Button {
            let text = amountText.trimmingCharacters(in: .whitespacesAndNewlines)
            if let last = text.last {
                let operand = Money.isArithmeticOperator(last) ? String(text.dropLast()) : text
                amountText = operand + operation
            }
            focusedField = .amount
        } label: {
            Image(systemName: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(AppTheme.expense)
                .frame(width: 46, height: 44)
                .background(AppTheme.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var categoryGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 66), spacing: 8)], spacing: 8) {
            ForEach(availableCategories, id: \.id) { category in
                let isSelected = categoryID == category.id
                Button {
                    categoryID = category.id
                    focusedField = nil
                } label: {
                    CategoryBadge(category: category)
                        .padding(.vertical, 7)
                        .frame(maxWidth: .infinity, minHeight: 70)
                        .background(isSelected ? AppTheme.accent.opacity(0.12) : .clear,
                                    in: RoundedRectangle(cornerRadius: 12))
                        .overlay {
                            RoundedRectangle(cornerRadius: 12)
                                .strokeBorder(isSelected ? AppTheme.expense : .clear, lineWidth: 1.5)
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(category.name)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }

    // MARK: 数据

    private func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        guard let id = initialID else { return }
        if let entry = store.findEntry(id: id) {
            type = entry.type
            amountText = Money(minorUnits: entry.amountMinorUnits).formatted(locale: .current)
            originalCategoryID = entry.categoryId
            categoryID = entry.categoryId
            originalOccurredAt = entry.occurredAt
            occurredAt = entry.occurredAt
            note = entry.note ?? ""
        }
    }

    private func submit() {
        guard !isSubmitting, !isSaved else { return }
        guard let categoryID else {
            errorMessage = "请选择类别"
            return
        }
        isSubmitting = true
        errorMessage = nil
        let draft = EntryDraft(
            id: initialID,
            type: type,
            amountText: amountText,
            categoryId: categoryID,
            occurredAt: dateForSaving,
            note: note.isEmpty ? nil : note,
            expectedCurrency: expectedCurrency)
        do {
            let saved = try store.saveEntry(draft, locale: .current)
            // 成功后保持禁用直至关闭，仅回传一次。
            isSaved = true
            isSubmitting = false
            onSaved(saved)
            close()
        } catch let error as LedgerError {
            // 币种冲突：明确确认流程。
            if case .currencyMismatch(let current) = error {
                currencyMismatchCurrent = current
                isSubmitting = false
                return
            }
            errorMessage = error.localizedDescription
            isSubmitting = false
        } catch {
            errorMessage = error.localizedDescription
            isSubmitting = false
        }
    }

    private func close() {
        onDismiss()
    }
}
