/*
Author: wilbur
Version: 1.2
Date: 2026-12-03
Description: 创建和保护本地存储，校验并提交账单、类别与应用设置。
*/
import Foundation
import SwiftData

// MARK: - 草稿与结果

/// 账单草稿（值类型，跨模块可传）。
public struct EntryDraft: Sendable, Equatable {
    /// 原账单 UUID；`nil` 表示新增。
    public var id: UUID?
    public var type: LedgerType
    /// 用户输入的原始金额文本（按 `Money` 校验）。
    public var amountText: String
    public var categoryId: UUID
    public var occurredAt: Date
    public var note: String?
    /// 用户看到并确认的币种；与单例不符时保存被拒。
    public var expectedCurrency: LedgerCurrency

    public init(id: UUID? = nil,
                type: LedgerType,
                amountText: String,
                categoryId: UUID,
                occurredAt: Date,
                note: String? = nil,
                expectedCurrency: LedgerCurrency) {
        self.id = id
        self.type = type
        self.amountText = amountText
        self.categoryId = categoryId
        self.occurredAt = occurredAt
        self.note = note
        self.expectedCurrency = expectedCurrency
    }
}

/// 成功保存的账单回执。
public struct SavedEntry: Sendable, Equatable {
    public let id: UUID
    public let occurredAt: Date

    public init(id: UUID, occurredAt: Date) {
        self.id = id
        self.occurredAt = occurredAt
    }
}

/// 类别草稿（值类型，跨模块可传）。
public struct CategoryDraft: Sendable, Equatable {
    /// 原类别 UUID；`nil` 表示新增。
    public var id: UUID?
    public var type: LedgerType
    /// 名称（去首尾空白后使用）。
    public var name: String
    public var iconType: LedgerIconType
    public var iconValue: String
    /// 6 位十六进制颜色（如 "FF9500"）。
    public var colorHex: String

    public init(id: UUID? = nil,
                type: LedgerType,
                name: String,
                iconType: LedgerIconType,
                iconValue: String,
                colorHex: String) {
        self.id = id
        self.type = type
        self.name = name
        self.iconType = iconType
        self.iconValue = iconValue
        self.colorHex = colorHex
    }
}

/// 移除类别的实际结果：整库有引用时归档，无引用时实体删除。
public struct CategoryRemovalResult: Sendable, Equatable {
    public let categoryID: UUID
    public let archived: Bool
}

// MARK: - 错误

/// 账本写入与校验错误，均为可显示文本。
public enum LedgerError: LocalizedError, Equatable, Sendable {
    /// 金额为空或纯空白。
    case emptyAmount
    /// 金额为零。
    case zeroAmount
    /// 金额格式非法或算式结果为负。
    case invalidAmount(String)
    /// 金额超出 Int64 最小单位表示范围。
    case amountOverflow
    /// 币种与当前账本不符。
    case currencyMismatch(current: LedgerCurrency)
    /// 原编辑 UUID 已不存在。
    case entryNotFound
    /// 上下文仍有未保存改动。
    case pendingChanges
    /// 保存或回滚失败（含写盘失败）。
    case saveFailed(String)
    /// 类别名称为空。
    case emptyCategoryName
    /// 类别名称重复。
    case duplicateCategoryName
    /// 重排输入不是当前类型活动类别的完整排列。
    case invalidReorder
    /// 恢复的类别不存在或已活动。
    case invalidRestore
    /// 移除的类别不存在。
    case invalidRemoval
    /// 整库已有账单，币种被锁定。
    case currencyLocked
    /// 草稿引用的类别不存在或不适用于新单。
    case invalidCategory(String)
}

extension LedgerError {
    public var errorDescription: String? {
        switch self {
        case .emptyAmount:
            "金额不能为空"
        case .zeroAmount:
            "金额不能为 0"
        case .invalidAmount(let text):
            "金额格式无效：\(text)"
        case .amountOverflow:
            "金额超出可表示范围"
        case .currencyMismatch(let current):
            "账本币种已改为 \(current.rawValue)，请确认后重新提交"
        case .entryNotFound:
            "要编辑的账单已不存在"
        case .pendingChanges:
            "有未完成的写入，请重试"
        case .saveFailed(let detail):
            "保存失败：\(detail)"
        case .emptyCategoryName:
            "类别名称不能为空"
        case .duplicateCategoryName:
            "已存在同名类别"
        case .invalidReorder:
            "排序不完整或包含无效类别"
        case .invalidRestore:
            "该类别无法恢复"
        case .invalidRemoval:
            "该类别不存在"
        case .currencyLocked:
            "已有账单后不能修改币种"
        case .invalidCategory(let detail):
            detail
        }
    }
}

// MARK: - 存储

/// 唯一写入口：在主线程同步完成校验、修改与保存，失败回滚。
@MainActor
public final class LedgerStore {
    public let container: ModelContainer
    private let now: () -> Date
    private var failNextSave: Int64 = 0

    /// 注入保存失败次数（测试用）：其后 N 次 `save()` 抛错。
    public var failNextSaveCount: Int64 {
        get { failNextSave }
        set { failNextSave = newValue }
    }

    /// 创建生产容器（Application Support 下 `SaveMoney/Ledger.sqlite`，无 CloudKit）。
    public static func makeProduction() throws -> LedgerStore {
        try makeFileContainer(url: productionStoreURL())
    }

    /// 创建指定本地文件的账本容器，供生产存储及持久化验证共用。
    public static func makeFileContainer(url: URL, name: String = "Ledger") throws -> LedgerStore {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true)
        try Self.applyFileProtection(to: url)
        let descriptor = ModelConfiguration(name,
                                            schema: ledgerSchema,
                                            url: url,
                                            cloudKitDatabase: .none)
        let container = try ModelContainer(for: ledgerSchema,
                                           configurations: [descriptor])
        container.mainContext.autosaveEnabled = false
        return LedgerStore(container: container)
    }

    /// 创建内存测试容器（每个实例独立，互不共享，无 CloudKit）。
    ///
    /// `name` 用于隔离不同测试的数据。Host 测试以内存容器为主，
    /// 重开场景通过同一 `name` 创建新实例验证。
    public static func makeTestContainer(name: String = "test") throws -> LedgerStore {
        let descriptor = ModelConfiguration(name,
                                            schema: ledgerSchema,
                                            isStoredInMemoryOnly: true,
                                            cloudKitDatabase: .none)
        let container = try ModelContainer(for: ledgerSchema,
                                           configurations: [descriptor])
        container.mainContext.autosaveEnabled = false
        return LedgerStore(container: container)
    }


    /// 生产 SQLite 文件的明确路径：Application Support/SaveMoney/Ledger.sqlite。
    public static func productionStoreURL() -> URL {
        let support = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support
            .appendingPathComponent("SaveMoney", isDirectory: true)
            .appendingPathComponent("Ledger.sqlite")
    }

    init(container: ModelContainer, now: @escaping () -> Date = { Date() }) {
        self.container = container
        self.now = now
    }

    /// 实际数据文件保护（仅 iOS 适用条件编译）。
    static func applyFileProtection(to storeURL: URL) throws {
        #if os(iOS)
        let protection: FileProtectionType = .completeUntilFirstUserAuthentication
        let files = FileManager.default
        let directory = storeURL.deletingLastPathComponent()
        try files.setAttributes([.protectionKey: protection], ofItemAtPath: directory.path)
        for path in [storeURL.path, storeURL.path + "-wal", storeURL.path + "-shm"] {
            if files.fileExists(atPath: path) {
                try files.setAttributes([.protectionKey: protection], ofItemAtPath: path)
            }
        }
        #endif
    }

    // MARK: 启动

    /// 初始化新账本，或为已有账本一次性补齐新增预设。
    /// 类别和预设版本在同一次写入中保存，已有或已归档的同名类别保留。
    public func bootstrap() throws {
        try runWrite { context in
            let latestVersion = categoryPresetUpdates.count
            let settings: LedgerSettings
            let presets: [DefaultCategoryPreset]
            if let existing = try context.fetch(FetchDescriptor<LedgerSettings>()).first {
                let installedVersion = max(0, existing.categoryPresetVersion)
                guard installedVersion < latestVersion else { return }
                settings = existing
                presets = categoryPresetUpdates.dropFirst(installedVersion).flatMap { $0 }
            } else {
                settings = LedgerSettings()
                context.insert(settings)
                presets = defaultCategoryPresets
            }

            let categories = try context.fetch(FetchDescriptor<LedgerCategory>())
            for type in LedgerType.allCases {
                let existing = categories.filter { $0.type == type }
                let names = Set(existing.map(\.name))
                let additions = presets.filter { $0.type == type && !names.contains($0.name) }
                let firstOrder = existing.filter { !$0.isArchived }.count
                for (offset, preset) in additions.enumerated() {
                    context.insert(LedgerCategory(
                        type: type,
                        name: preset.name,
                        iconType: preset.iconType,
                        iconValue: preset.icon,
                        colorHex: preset.colorHex,
                        sortOrder: firstOrder + offset,
                        isDefault: true))
                }
            }
            settings.categoryPresetVersion = latestVersion
        }
    }

    /// 当前单例设置（已播种时非空）。
    public var settings: LedgerSettings? {
        try? container.mainContext.fetch(FetchDescriptor<LedgerSettings>()).first
    }

    /// 当前已提交币种（未播种时为默认 CNY）。
    public var currentCurrency: LedgerCurrency {
        settings?.currency ?? .cny
    }

    /// 已提交的账单总数。
    public var entryCount: Int {
        (try? container.mainContext.fetchCount(FetchDescriptor<LedgerEntry>())) ?? 0
    }

    /// 已提交的类别总数。
    public var categoryCount: Int {
        (try? container.mainContext.fetchCount(FetchDescriptor<LedgerCategory>())) ?? 0
    }

    /// 已提交的设置行数（0 = 未播种，1 = 已播种）。
    public var settingsCount: Int {
        (try? container.mainContext.fetchCount(FetchDescriptor<LedgerSettings>())) ?? 0
    }

    // MARK: 账单

    /// 保存账单（新增或编辑）。同步校验、修改并保存。
    public func saveEntry(_ draft: EntryDraft, locale: Locale = .current) throws -> SavedEntry {
        try runWriteVoid { context in
            let currency = try self.requireSettings(context: context).currency
            guard draft.expectedCurrency == currency else {
                throw LedgerError.currencyMismatch(current: currency)
            }
            guard let minorUnits = Money.evaluate(draft.amountText, locale: locale) else {
                if draft.amountText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    throw LedgerError.emptyAmount
                }
                throw LedgerError.invalidAmount(draft.amountText)
            }
            guard minorUnits > 0 else {
                throw minorUnits == 0 ? LedgerError.zeroAmount : LedgerError.invalidAmount(draft.amountText)
            }
            guard let category = self.findCategory(
                id: draft.categoryId, context: context) else {
                throw LedgerError.invalidCategory("类别不存在")
            }
            // 新单必须选活动类别；任何情况下（含保留原归档类别）类别类型
            // 都必须与草稿类型一致，防止支出改收入时沿用归档的支出类别。
            guard category.type == draft.type else {
                throw LedgerError.invalidCategory("类别与收支类型不匹配")
            }
            if category.isArchived {
                if draft.id == nil ||
                    self.findEntry(id: draft.id!, context: context)?.categoryId != draft.categoryId {
                    throw LedgerError.invalidCategory("该类别已归档")
                }
            }

            let timestamp = self.now()
            if let existingID = draft.id {
                guard let entry = self.findEntry(id: existingID, context: context) else {
                    throw LedgerError.entryNotFound
                }
                entry.typeRaw = draft.type.rawValue
                entry.amountMinorUnits = minorUnits
                entry.categoryId = draft.categoryId
                entry.occurredAt = draft.occurredAt
                entry.note = draft.note
                entry.updatedAt = timestamp
                return SavedEntry(id: entry.id, occurredAt: entry.occurredAt)
            }
            let entry = LedgerEntry(type: draft.type,
                                    amountMinorUnits: minorUnits,
                                    categoryId: draft.categoryId,
                                    occurredAt: draft.occurredAt,
                                    note: draft.note,
                                    updatedAt: timestamp)
            context.insert(entry)
            return SavedEntry(id: entry.id, occurredAt: entry.occurredAt)
        }
    }

    /// 按 UUID 删除账单。
    public func deleteEntry(id: UUID) throws {
        try runWrite { context in
            guard let entry = self.findEntry(id: id, context: context) else {
                throw LedgerError.entryNotFound
            }
            context.delete(entry)
        }
    }

    // MARK: 类别

    /// 保存类别（新增或改名/图标/颜色），返回类别 UUID。
    ///
    /// 技术方案允许同名类别（按 UUID 关联，允许两类各自存在同名）。因此本方法
    /// 不拒绝同名：编辑仅更新字段（不校验名称唯一），新增直接追加到同类型
    /// 活动列表末尾（`sortOrder = active.count`）。
    public func saveCategory(_ draft: CategoryDraft) throws -> UUID {
        try runWriteVoid { context in
            let trimmed = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { throw LedgerError.emptyCategoryName }

            if let existingID = draft.id {
                guard let category = self.findCategory(id: existingID, context: context) else {
                    throw LedgerError.invalidRemoval
                }
                category.name = trimmed
                category.iconTypeRaw = draft.iconType.rawValue
                category.iconValue = draft.iconValue
                category.colorHex = draft.colorHex
                return category.id
            }

            let active = try self.activeCategories(of: draft.type, context: context)
            let category = LedgerCategory(type: draft.type,
                                          name: trimmed,
                                          iconType: draft.iconType,
                                          iconValue: draft.iconValue,
                                          colorHex: draft.colorHex,
                                          sortOrder: active.count,
                                          isDefault: false)
            context.insert(category)
            return category.id
        }
    }

    /// 重排：输入必须是当前类型活动类别 UUID 的完整排列。
    public func reorderCategories(type: LedgerType, order: [UUID]) throws {
        try runWrite { context in
            let active = try self.activeCategories(of: type, context: context)
            let expected = Set(active.map(\.id))
            guard Set(order) == expected, order.count == expected.count else {
                throw LedgerError.invalidReorder
            }
            for (index, id) in order.enumerated() {
                active.first { $0.id == id }?.sortOrder = index
            }
        }
    }

    /// 移除：整库有账单引用时归档，否则实体删除，返回实际结果。
    public func removeCategory(id: UUID) throws -> CategoryRemovalResult {
        try runWriteVoid { context in
            guard let category = self.findCategory(id: id, context: context) else {
                throw LedgerError.invalidRemoval
            }
            let referenced = try context.fetch(
                FetchDescriptor<LedgerEntry>(
                    predicate: #Predicate { $0.categoryId == id })
            ).isEmpty == false
            if referenced {
                category.isArchived = true
                try self.renumber(type: category.type, context: context)
                return CategoryRemovalResult(categoryID: id, archived: true)
            }
            let type = category.type
            context.delete(category)
            try self.renumber(type: type, context: context)
            return CategoryRemovalResult(categoryID: id, archived: false)
        }
    }

    /// 恢复：取消归档前取当前类型活动数量，作为恢复后的连续 `sortOrder`，
    /// 保证恢复项始终追加到同类型活动列表末尾（而不是按原 sortOrder 插回原位置）。
    public func restoreCategory(id: UUID) throws {
        try runWrite { context in
            guard let category = self.findCategory(id: id, context: context),
                  category.isArchived else {
                throw LedgerError.invalidRestore
            }
            let type = category.type
            let position = try self.activeCategories(of: type, context: context).count
            category.isArchived = false
            category.sortOrder = position
            try self.renumber(type: type, context: context)
        }
    }

    // MARK: 设置

    /// 更新币种：同一提交内检查整库账单数，有账单即锁定。
    public func updateCurrency(_ currency: LedgerCurrency) throws {
        try runWrite { context in
            let count = try context.fetchCount(FetchDescriptor<LedgerEntry>())
            guard count == 0 else { throw LedgerError.currencyLocked }
            try self.requireSettings(context: context).currencyCode = currency.rawValue
        }
    }

    /// 更新外观。
    public func updateAppearance(_ appearance: LedgerAppearance) throws {
        try runWrite { context in
            try self.requireSettings(context: context).appearanceRaw = appearance.rawValue
        }
    }

    // MARK: 导出

    /// 导出快照（T07）：在同一调用中读取已提交的账本货币、全部账单
    /// 和完整类别映射（含归档），后续编码只使用值快照。
    public func exportSnapshot() throws -> CSVExportSnapshot {
        let context = container.mainContext
        let settings = try self.requireSettings(context: context)
        let entries = try context.fetch(FetchDescriptor<LedgerEntry>())
            .map { entry in
                EntrySnapshot(id: entry.id, type: entry.type,
                              amountMinorUnits: entry.amountMinorUnits,
                              categoryId: entry.categoryId,
                              occurredAt: entry.occurredAt,
                              createdAt: entry.createdAt, note: entry.note)
            }
        let categories = try context.fetch(FetchDescriptor<LedgerCategory>())
            .map { category in
                CategorySnapshot(id: category.id, type: category.type,
                                 name: category.name,
                                 iconType: category.iconType,
                                 iconValue: category.iconValue,
                                 colorHex: category.colorHex,
                                 isArchived: category.isArchived)
            }
        return CSVExportSnapshot(currency: settings.currency,
                                 entries: entries,
                                 categories: categories)
    }

    // MARK: 内部

    /// 按 UUID 查找账单（公开，供测试与 T03 查询复用）。
    public func findEntry(id: UUID) -> LedgerEntry? {
        findEntry(id: id, context: container.mainContext)
    }

    /// 按 UUID 查找类别（公开，供测试与 T05 复用）。
    public func findCategory(id: UUID) -> LedgerCategory? {
        findCategory(id: id, context: container.mainContext)
    }

    private func findEntry(id: UUID, context: ModelContext) -> LedgerEntry? {
        try? context.fetch(FetchDescriptor<LedgerEntry>(
            predicate: #Predicate { $0.id == id })).first
    }

    private func findCategory(id: UUID, context: ModelContext) -> LedgerCategory? {
        try? context.fetch(FetchDescriptor<LedgerCategory>(
            predicate: #Predicate { $0.id == id })).first
    }

    private func requireSettings(context: ModelContext) throws -> LedgerSettings {
        guard let settings = try context.fetch(FetchDescriptor<LedgerSettings>()).first else {
            throw LedgerError.saveFailed("未播种，先调用 bootstrap")
        }
        return settings
    }

    private func activeCategories(of type: LedgerType,
                                  context: ModelContext) throws -> [LedgerCategory] {
        let raw = type.rawValue
        return try context.fetch(FetchDescriptor<LedgerCategory>(
            predicate: #Predicate { $0.typeRaw == raw && $0.isArchived == false })
        ).sorted { $0.sortOrder < $1.sortOrder }
    }

    private func renumber(type: LedgerType, context: ModelContext) throws {
        let active = try self.activeCategories(of: type, context: context)
        for (index, category) in active.enumerated() {
            category.sortOrder = index
        }
    }

    /// 从干净上下文开始，同步校验、修改并保存；失败回滚。
    private func runWrite(_ body: (ModelContext) throws -> Void) throws {
        try runWriteVoid { context in
            try body(context)
        }
    }

    private func runWriteVoid<T>(_ body: (ModelContext) throws -> T) throws -> T {
        let context = container.mainContext
        guard !context.hasChanges else { throw LedgerError.pendingChanges }
        do {
            let result = try body(context)
            try self.save(context)
            return result
        } catch {
            context.rollback()
            throw error
        }
    }

    private func save(_ context: ModelContext) throws {
        if failNextSave > 0 {
            failNextSave -= 1
            throw LedgerError.saveFailed("注入的保存失败")
        }
        do {
            try context.save()
        } catch {
            throw LedgerError.saveFailed(error.localizedDescription)
        }
    }
}
