/*
Author: wilbur
Version: 1.1
Date: 2026-12-29
Description: 验证默认收支类别、账单关联、排序、回滚和币种锁定。
*/
import XCTest
import Foundation
import SwiftData
@testable import LedgerCore

/// 隔离的测试 Store：每次调用返回独立内存容器，避免跨测试共享。
@MainActor
private enum TestStore {
    static var counter = 0

    static func make() throws -> LedgerStore {
        counter += 1
        let store = try LedgerStore.makeTestContainer(name: "t\(counter)")
        try store.bootstrap()
        return store
    }
}

@MainActor
final class ledgerStoreTests: XCTestCase {
    private let expectedExpenseCount = 15

    private func expenseCat(_ store: LedgerStore, index: Int = 0) throws -> LedgerCategory {
        let all = try store.container.mainContext.fetch(FetchDescriptor<LedgerCategory>())
        let expense = all.filter { $0.typeRaw == "expense" && !$0.isArchived }
            .sorted { $0.sortOrder < $1.sortOrder }
        return expense[index]
    }

    private func incomeCat(_ store: LedgerStore, index: Int = 0) throws -> LedgerCategory {
        let all = try store.container.mainContext.fetch(FetchDescriptor<LedgerCategory>())
        let income = all.filter { $0.typeRaw == "income" && !$0.isArchived }
            .sorted { $0.sortOrder < $1.sortOrder }
        return income[index]
    }

    // MARK: 默认类别与播种

    func testDefaultCategoriesSeeded() throws {
        let store = try TestStore.make()
        let all = try store.container.mainContext.fetch(FetchDescriptor<LedgerCategory>())
        XCTAssertEqual(all.count, defaultCategoryPresets.count)
        let expense = all.filter { $0.typeRaw == "expense" }.sorted { $0.sortOrder < $1.sortOrder }
        let income = all.filter { $0.typeRaw == "income" }.sorted { $0.sortOrder < $1.sortOrder }
        XCTAssertEqual(expense.count, expectedExpenseCount)
        XCTAssertEqual(income.count, 6)
        XCTAssertEqual(expense[0].name, "餐饮")
        XCTAssertEqual(expense[0].iconValue, "🍜")
        XCTAssertEqual(income[0].name, "工资")
        XCTAssertEqual(income[5].name, "其他")
        // 按类型独立从 0 编号（T05 一致性）：两类各自 sortOrder 从 0 连续。
        for (index, c) in expense.enumerated() {
            XCTAssertEqual(c.sortOrder, index)
        }
        for (index, c) in income.enumerated() {
            XCTAssertEqual(c.sortOrder, index)
        }
    }

    func testBootstrapIdempotent() throws {
        let store = try TestStore.make()
        // 重复 bootstrap 不重复播种
        try store.bootstrap()
        XCTAssertEqual(store.categoryCount, defaultCategoryPresets.count)
        XCTAssertEqual(store.settingsCount, 1)
    }

    // MARK: 金额校验

    func testEmptyAndZeroAmountRejected() throws {
        let store = try TestStore.make()
        let cat = try expenseCat(store)
        XCTAssertThrowsError(try store.saveEntry(
            EntryDraft(type: .expense, amountText: "  ",
                       categoryId: cat.id, occurredAt: Date(),
                       expectedCurrency: .cny))) {
            XCTAssertEqual($0 as? LedgerError, LedgerError.emptyAmount)
        }
        XCTAssertThrowsError(try store.saveEntry(
            EntryDraft(type: .expense, amountText: "0.00",
                       categoryId: cat.id, occurredAt: Date(),
                       expectedCurrency: .cny))) {
            XCTAssertEqual($0 as? LedgerError, LedgerError.zeroAmount)
        }
        XCTAssertEqual(store.entryCount, 0)
    }

    func testInvalidAmountRejected() throws {
        let store = try TestStore.make()
        let cat = try expenseCat(store)
        XCTAssertThrowsError(try store.saveEntry(
            EntryDraft(type: .expense, amountText: "abc",
                       categoryId: cat.id, occurredAt: Date(),
                       expectedCurrency: .cny))) {
            guard case .invalidAmount = ($0 as? LedgerError) else {
                return XCTFail("应为 invalidAmount")
            }
        }
    }

    // MARK: 类别校验

    func testMismatchedCategoryTypeRejected() throws {
        let store = try TestStore.make()
        let incomeCat = try incomeCat(store)
        XCTAssertThrowsError(try store.saveEntry(
            EntryDraft(type: .expense, amountText: "1",
                       categoryId: incomeCat.id, occurredAt: Date(),
                       expectedCurrency: .cny))) {
            guard case .invalidCategory = ($0 as? LedgerError) else {
                return XCTFail("应为 invalidCategory")
            }
        }
    }

    func testArchivedCategoryRejectedForNew() throws {
        let store = try TestStore.make()
        let cat = try expenseCat(store)
        // 先建一笔账单使类别被引用
        _ = try store.saveEntry(
            EntryDraft(type: .expense, amountText: "1",
                       categoryId: cat.id, occurredAt: Date(),
                       expectedCurrency: .cny))
        // 归档
        let result = try store.removeCategory(id: cat.id)
        XCTAssertTrue(result.archived)
        // 新单用归档类别应拒绝
        XCTAssertThrowsError(try store.saveEntry(
            EntryDraft(type: .expense, amountText: "2",
                       categoryId: cat.id, occurredAt: Date(),
                       expectedCurrency: .cny))) {
            guard case .invalidCategory = ($0 as? LedgerError) else {
                return XCTFail("应为 invalidCategory")
            }
        }
    }

    func testArchivedKeptForExistingEntry() throws {
        let store = try TestStore.make()
        let cat = try expenseCat(store)
        let saved = try store.saveEntry(
            EntryDraft(type: .expense, amountText: "5",
                       categoryId: cat.id, occurredAt: Date(),
                       expectedCurrency: .cny))
        let result = try store.removeCategory(id: cat.id)
        XCTAssertTrue(result.archived)
        // 编辑原单保留归档类别应成功
        _ = try store.saveEntry(
            EntryDraft(id: saved.id, type: .expense, amountText: "6",
                       categoryId: cat.id, occurredAt: Date(),
                       expectedCurrency: .cny))
        // 新单用归档类别应拒绝
        XCTAssertThrowsError(try store.saveEntry(
            EntryDraft(type: .expense, amountText: "7",
                       categoryId: cat.id, occurredAt: Date(),
                       expectedCurrency: .cny))) {
            guard case .invalidCategory = ($0 as? LedgerError) else {
                return XCTFail("应为 invalidCategory")
            }
        }
    }

    // MARK: 未引用删除

    func testUnreferencedCategoryDeleted() throws {
        let store = try TestStore.make()
        let cat = try expenseCat(store)
        let result = try store.removeCategory(id: cat.id)
        XCTAssertFalse(result.archived)
        // 类别已删除
        let all = try store.container.mainContext.fetch(FetchDescriptor<LedgerCategory>())
        XCTAssertFalse(all.contains { $0.id == cat.id })
    }

    // MARK: 重排

    func testReorderValidation() throws {
        let store = try TestStore.make()
        let all = try store.container.mainContext.fetch(FetchDescriptor<LedgerCategory>())
        let expense = all.filter { $0.typeRaw == "expense" && !$0.isArchived }
            .sorted { $0.sortOrder < $1.sortOrder }
        let ids = expense.map(\.id)
        // 完整排列成功
        let reversed = Array(ids.reversed())
        try store.reorderCategories(type: .expense, order: reversed)
        let after = try store.container.mainContext.fetch(FetchDescriptor<LedgerCategory>())
            .filter { $0.typeRaw == "expense" && !$0.isArchived }
            .sorted { $0.sortOrder < $1.sortOrder }
        XCTAssertEqual(after.map(\.id), reversed)
        // 缺项
        XCTAssertThrowsError(try store.reorderCategories(
            type: .expense, order: Array(reversed.dropLast()))) {
            XCTAssertEqual($0 as? LedgerError, LedgerError.invalidReorder)
        }
        // 重复
        let dupID = reversed.last!
        XCTAssertThrowsError(try store.reorderCategories(
            type: .expense, order: reversed + [dupID])) {
            XCTAssertEqual($0 as? LedgerError, LedgerError.invalidReorder)
        }
    }

    func testReorderAfterArchiveRenumber() throws {
        let store = try TestStore.make()
        let cat = try expenseCat(store, index: 0)
        // 未引用 → 实际删除
        _ = try store.removeCategory(id: cat.id)
        let all = try store.container.mainContext.fetch(FetchDescriptor<LedgerCategory>())
        let remaining = all.filter { $0.typeRaw == "expense" && !$0.isArchived }
            .sorted { $0.sortOrder < $1.sortOrder }
        XCTAssertEqual(remaining.count, expectedExpenseCount - 1)
        for (index, c) in remaining.enumerated() {
            XCTAssertEqual(c.sortOrder, index)
        }
    }

    func testRestoreAppendsToTail() throws {
        let store = try TestStore.make()
        let cat = try expenseCat(store, index: 0)
        // 建一笔账单使其被引用
        _ = try store.saveEntry(
            EntryDraft(type: .expense, amountText: "1",
                       categoryId: cat.id, occurredAt: Date(),
                       expectedCurrency: .cny))
        let result = try store.removeCategory(id: cat.id) // 归档
        XCTAssertTrue(result.archived)
        // 恢复
        try store.restoreCategory(id: cat.id)
        let all = try store.container.mainContext.fetch(FetchDescriptor<LedgerCategory>())
        let active = all.filter { $0.typeRaw == "expense" && !$0.isArchived }
            .sorted { $0.sortOrder < $1.sortOrder }
        XCTAssertEqual(active.count, expectedExpenseCount)
        // 强化断言：恢复项必须为原 UUID（T05 一致性），且在活动列表末尾。
        let restored = active.last
        XCTAssertEqual(restored?.id, cat.id)
        for (index, c) in active.enumerated() {
            XCTAssertEqual(c.sortOrder, index)
        }
    }

    /// 恢复必须在取消归档前取当前类型活动数量，保证追加到末尾（即使原 sortOrder 为 0）。
    func testRestoreOfLeadingItemGoesToTail() throws {
        let store = try TestStore.make()
        // 先归档首项（sortOrder 0）。
        let first = try expenseCat(store, index: 0)
        let result = try store.removeCategory(id: first.id) // 未引用 → 实际删除
        XCTAssertFalse(result.archived)
        // 再建一笔被引用类别使 removeCategory 可归档（这里用第二个类别，归档它）。
        let second = try expenseCat(store, index: 1)
        _ = try store.saveEntry(
            EntryDraft(type: .expense, amountText: "1",
                       categoryId: second.id, occurredAt: Date(),
                       expectedCurrency: .cny))
        let result2 = try store.removeCategory(id: second.id)
        XCTAssertTrue(result2.archived)
        // 归档后恢复：second 原 sortOrder 为 1，恢复后必须到末尾（sortOrder = active.count）。
        try store.restoreCategory(id: second.id)
        let all = try store.container.mainContext.fetch(FetchDescriptor<LedgerCategory>())
        let active = all.filter { $0.typeRaw == "expense" && !$0.isArchived }
            .sorted { $0.sortOrder < $1.sortOrder }
        XCTAssertEqual(active.count, expectedExpenseCount - 1)
        XCTAssertEqual(active.last?.id, second.id)
        for (index, c) in active.enumerated() {
            XCTAssertEqual(c.sortOrder, index)
        }
    }

    // MARK: 同名类别（T05 一致性：按 UUID 关联，允许两类各自存在同名）

    /// 新增：两类各自可存在同名类别（不再拒绝 duplicateCategoryName）。
    func testAllowDuplicateNamesAcrossTypes() throws {
        let store = try TestStore.make()
        // 两类都建名为 "X" 的新类别。
        let id1 = try store.saveCategory(CategoryDraft(
            type: .expense, name: "X",
            iconType: .emoji, iconValue: "🅟", colorHex: "FFF0E6"))
        let id2 = try store.saveCategory(CategoryDraft(
            type: .income, name: "X",
            iconType: .emoji, iconValue: "🅟", colorHex: "E6F7EF"))
        XCTAssertNotEqual(id1, id2)
        let c1 = store.findCategory(id: id1)
        let c2 = store.findCategory(id: id2)
        XCTAssertEqual(c1?.type, .expense)
        XCTAssertEqual(c2?.type, .income)
        // 新增类别追加到同类型活动列表末尾（按类型独立 sortOrder）。
        let all = try store.container.mainContext.fetch(FetchDescriptor<LedgerCategory>())
        let expense = all.filter { $0.typeRaw == "expense" && !$0.isArchived }
            .sorted { $0.sortOrder < $1.sortOrder }
        let income = all.filter { $0.typeRaw == "income" && !$0.isArchived }
            .sorted { $0.sortOrder < $1.sortOrder }
        XCTAssertEqual(expense.last?.id, id1)
        XCTAssertEqual(income.last?.id, id2)
        // 两类各自 sortOrder 从 0 连续。
        for (index, c) in expense.enumerated() {
            XCTAssertEqual(c.sortOrder, index)
        }
        for (index, c) in income.enumerated() {
            XCTAssertEqual(c.sortOrder, index)
        }
    }

    /// 编辑：允许改名为已存在的名称（两类各自，不拒绝 duplicateCategoryName）。
    func testAllowRenameToExistingName() throws {
        let store = try TestStore.make()
        let expenseCat = try expenseCat(store, index: 0) // 餐饮
        let incomeCat = try incomeCat(store, index: 0) // 工资
        // 支出类别改名为 "工资"（收入已有该名称）。
        try store.saveCategory(CategoryDraft(
            id: expenseCat.id, type: .expense, name: "工资",
            iconType: .emoji, iconValue: "🍜", colorHex: "FFF0E6"))
        // 收入类别改名为 "餐饮"（支出已有该名称）。
        try store.saveCategory(CategoryDraft(
            id: incomeCat.id, type: .income, name: "餐饮",
            iconType: .emoji, iconValue: "💼", colorHex: "E6F7EF"))
        let c1 = store.findCategory(id: expenseCat.id)
        let c2 = store.findCategory(id: incomeCat.id)
        XCTAssertEqual(c1?.name, "工资")
        XCTAssertEqual(c2?.name, "餐饮")
    }

    // MARK: 币种

    func testCurrencyMismatchError() throws {
        let store = try TestStore.make()
        let cat = try expenseCat(store)
        XCTAssertThrowsError(try store.saveEntry(
            EntryDraft(type: .expense, amountText: "1",
                       categoryId: cat.id, occurredAt: Date(),
                       expectedCurrency: .usd))) {
            XCTAssertEqual($0 as? LedgerError,
                           LedgerError.currencyMismatch(current: .cny))
        }
    }

    func testCurrencyLockedAfterEntry() throws {
        let store = try TestStore.make()
        let cat = try expenseCat(store)
        _ = try store.saveEntry(
            EntryDraft(type: .expense, amountText: "1",
                       categoryId: cat.id, occurredAt: Date(),
                       expectedCurrency: .cny))
        XCTAssertThrowsError(try store.updateCurrency(.usd)) {
            XCTAssertEqual($0 as? LedgerError, LedgerError.currencyLocked)
        }
        // 成功删除最后一笔后可改币
        let entries = try store.container.mainContext.fetch(FetchDescriptor<LedgerEntry>())
        _ = try store.deleteEntry(id: entries[0].id)
        try store.updateCurrency(.usd)
        XCTAssertEqual(store.currentCurrency, .usd)
    }

    func testEntrySaveBeforeCurrencyChange() throws {
        let store = try TestStore.make()
        let cat = try expenseCat(store)
        let oldDate = Date(timeIntervalSince1970: 0)
        _ = try store.saveEntry(
            EntryDraft(type: .expense, amountText: "1",
                       categoryId: cat.id, occurredAt: oldDate,
                       expectedCurrency: .cny))
        XCTAssertThrowsError(try store.updateCurrency(.eur)) {
            XCTAssertEqual($0 as? LedgerError, LedgerError.currencyLocked)
        }
    }

    func testCurrencyChangeBeforeEntry() throws {
        let store = try TestStore.make()
        try store.updateCurrency(.usd)
        let cat = try expenseCat(store)
        let oldDraft = EntryDraft(type: .expense, amountText: "2",
                                  categoryId: cat.id, occurredAt: Date(),
                                  expectedCurrency: .cny)
        XCTAssertThrowsError(try store.saveEntry(oldDraft)) {
            XCTAssertEqual($0 as? LedgerError,
                           LedgerError.currencyMismatch(current: .usd))
        }
        var confirmed = oldDraft
        confirmed.expectedCurrency = .usd
        _ = try store.saveEntry(confirmed)
        XCTAssertEqual(store.currentCurrency, .usd)
    }

    // MARK: 外观

    func testUpdateAppearance() throws {
        let store = try TestStore.make()
        try store.updateAppearance(.dark)
        XCTAssertEqual(store.settings?.appearance, .dark)
        try store.updateAppearance(.system)
        XCTAssertEqual(store.settings?.appearance, .system)
    }

    // MARK: 失败回滚

    func testFailedSaveRollsBackEntry() throws {
        let store = try TestStore.make()
        let cat = try expenseCat(store)
        let before = store.entryCount
        store.failNextSaveCount = 1
        XCTAssertThrowsError(try store.saveEntry(
            EntryDraft(type: .expense, amountText: "1",
                       categoryId: cat.id, occurredAt: Date(),
                       expectedCurrency: .cny)))
        XCTAssertFalse(store.container.mainContext.hasChanges)
        XCTAssertEqual(store.entryCount, before)
        // 重试成功
        _ = try store.saveEntry(
            EntryDraft(type: .expense, amountText: "1",
                       categoryId: cat.id, occurredAt: Date(),
                       expectedCurrency: .cny))
        XCTAssertEqual(store.entryCount, before + 1)
    }

    func testFailedSaveRollsBackEdit() throws {
        let store = try TestStore.make()
        let cat = try expenseCat(store)
        let saved = try store.saveEntry(
            EntryDraft(type: .expense, amountText: "10",
                       categoryId: cat.id, occurredAt: Date(),
                       expectedCurrency: .cny))
        store.failNextSaveCount = 1
        XCTAssertThrowsError(try store.saveEntry(
            EntryDraft(id: saved.id, type: .expense, amountText: "20",
                       categoryId: cat.id, occurredAt: Date(),
                       expectedCurrency: .cny)))
        let entry = store.findEntry(id: saved.id)
        XCTAssertEqual(entry?.amountMinorUnits, 1000)
        XCTAssertFalse(store.container.mainContext.hasChanges)
    }

    func testFailedSaveRollsBackDelete() throws {
        let store = try TestStore.make()
        let cat = try expenseCat(store)
        let saved = try store.saveEntry(
            EntryDraft(type: .expense, amountText: "1",
                       categoryId: cat.id, occurredAt: Date(),
                       expectedCurrency: .cny))
        store.failNextSaveCount = 1
        XCTAssertThrowsError(try store.deleteEntry(id: saved.id))
        XCTAssertNotNil(store.findEntry(id: saved.id))
        XCTAssertFalse(store.container.mainContext.hasChanges)
    }

    func testFailedSaveRollsBackReorder() throws {
        let store = try TestStore.make()
        let all = try store.container.mainContext.fetch(FetchDescriptor<LedgerCategory>())
        let expense = all.filter { $0.typeRaw == "expense" && !$0.isArchived }
            .sorted { $0.sortOrder < $1.sortOrder }
        let original = expense.map(\.id)
        store.failNextSaveCount = 1
        XCTAssertThrowsError(try store.reorderCategories(
            type: .expense, order: Array(expense.reversed().map(\.id))))
        let after = try store.container.mainContext.fetch(FetchDescriptor<LedgerCategory>())
            .filter { $0.typeRaw == "expense" && !$0.isArchived }
            .sorted { $0.sortOrder < $1.sortOrder }
        XCTAssertEqual(after.map(\.id), original)
    }

    func testFailedSaveRollsBackCurrency() throws {
        let store = try TestStore.make()
        store.failNextSaveCount = 1
        XCTAssertThrowsError(try store.updateCurrency(.usd))
        XCTAssertEqual(store.currentCurrency, .cny)
        XCTAssertFalse(store.container.mainContext.hasChanges)
    }

    func testFailedBootstrapLeavesEmpty() throws {
        let store = try LedgerStore.makeTestContainer(name: "bootFail")
        store.failNextSaveCount = 1
        XCTAssertThrowsError(try store.bootstrap())
        XCTAssertEqual(store.settingsCount, 0)
        XCTAssertEqual(store.categoryCount, 0)
        // 重试只播种一次
        try store.bootstrap()
        XCTAssertEqual(store.settingsCount, 1)
        XCTAssertEqual(store.categoryCount, defaultCategoryPresets.count)
    }

    // MARK: 错误回执

    func testEditMissingUUIDReturnsError() throws {
        let store = try TestStore.make()
        let cat = try expenseCat(store)
        let missingID = UUID()
        XCTAssertThrowsError(try store.saveEntry(
            EntryDraft(id: missingID, type: .expense, amountText: "1",
                       categoryId: cat.id, occurredAt: Date(),
                       expectedCurrency: .cny))) {
            XCTAssertEqual($0 as? LedgerError, LedgerError.entryNotFound)
        }
    }

    func testDeleteMissingUUIDReturnsError() throws {
        let store = try TestStore.make()
        XCTAssertThrowsError(try store.deleteEntry(id: UUID())) {
            XCTAssertEqual($0 as? LedgerError, LedgerError.entryNotFound)
        }
    }

    // MARK: 类别类型匹配回归

    /// 保留原归档类别时也不得把支出改成收入（类型必须始终匹配）。
    func testTypeChangeRejectedWhenKeepingArchivedCategory() throws {
        let store = try TestStore.make()
        let expenseCat = try expenseCat(store)
        let incomeCat = try incomeCat(store)
        // 新增一笔支出
        let saved = try store.saveEntry(
            EntryDraft(type: .expense, amountText: "5",
                       categoryId: expenseCat.id, occurredAt: Date(),
                       expectedCurrency: .cny))
        // 归档支出类别（有引用 → 归档）
        let removal = try store.removeCategory(id: expenseCat.id)
        XCTAssertTrue(removal.archived)
        // 把原支出改成收入但保留原归档支出类别 → 拒绝（类型不匹配）
        XCTAssertThrowsError(try store.saveEntry(
            EntryDraft(id: saved.id, type: .income, amountText: "5",
                       categoryId: expenseCat.id, occurredAt: Date(),
                       expectedCurrency: .cny))) {
            XCTAssertEqual($0 as? LedgerError, LedgerError.invalidCategory("类别与收支类型不匹配"))
        }
        // 改用同类型的收入活动类别 → 成功
        let ok = try store.saveEntry(
            EntryDraft(id: saved.id, type: .income, amountText: "5",
                       categoryId: incomeCat.id, occurredAt: Date(),
                       expectedCurrency: .cny))
        XCTAssertEqual(ok.id, saved.id)
        XCTAssertEqual(store.findEntry(id: saved.id)?.type, .income)
        // 归档保留原关联（原支出类别仍在库中）
        XCTAssertNotNil(store.findCategory(id: expenseCat.id))
    }

    // MARK: 真实文件容器与重开

    func testFileContainerPersistsAndReopens() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("SaveMoneyT03\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("Ledger.sqlite")
        defer { try? FileManager.default.removeItem(at: url) }

        let store = try LedgerStore.makeFileContainer(url: url)
        try store.bootstrap()
        let cat = try expenseCat(store)
        let saved = try store.saveEntry(
            EntryDraft(type: .expense, amountText: "12.5",
                       categoryId: cat.id,
                       occurredAt: Date(timeIntervalSince1970: 1700000000),
                       expectedCurrency: .cny))

        // 重开同一文件
        let reopened = try LedgerStore.makeFileContainer(url: url)
        let entry = reopened.findEntry(id: saved.id)
        XCTAssertEqual(entry?.amountMinorUnits, 1250)
        XCTAssertEqual(entry?.occurredAt, Date(timeIntervalSince1970: 1700000000))
        XCTAssertEqual(reopened.categoryCount, defaultCategoryPresets.count)
        XCTAssertEqual(reopened.currentCurrency, .cny)
    }
}
