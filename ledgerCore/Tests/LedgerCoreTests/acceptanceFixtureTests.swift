/*
Author: wilbur
Version: 1.0
Date: 2026-12-03
Description: 用一万条账单验证文件存储重开、周期统计和明细。
*/
// 使用 America/New_York，两类各一个活动类别，4,000 对分布在 2024 年 6 月
// （k % 30 轮转到自然日，当地中午），另 1,000 对从 2022 年 7 月起 20 个自然月
// （k % 20 轮转到月首当地中午）。持久化至独立文件后关闭并重开，核对整库与
// 6 月区间的行数、日期组与金额，抽查跨期区间。
import XCTest
import Foundation
import SwiftData
@testable import LedgerCore

@MainActor
final class acceptanceFixtureTests: XCTestCase {

    private static let calendar = LedgerCalendar(
        timeZone: TimeZone(identifier: "America/New_York")!)

    /// 生成 10,000 条夹具并写入独立文件存储，关闭后重开同一文件。
    /// 返回重开后的 Store 与两个活动类别 UUID。
    private func makeReopenedFixture() throws -> (store: LedgerStore,
                                                  expenseID: UUID,
                                                  incomeID: UUID,
                                                  fileURL: URL) {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("SaveMoneyT08\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("Ledger.sqlite")
        let store = try LedgerStore.makeFileContainer(url: fileURL)
        try store.bootstrap()

        let cats = try store.container.mainContext.fetch(FetchDescriptor<LedgerCategory>())
        let expense = cats.first { $0.typeRaw == "expense" && !$0.isArchived }!
        let income = cats.first { $0.typeRaw == "income" && !$0.isArchived }!

        // 4,000 对：2024 年 6 月，k % 30 轮转到自然日，当地中午。
        for k in 0..<4000 {
            let day = k % 30 + 1
            let (occurred) = Self.calendar.date(year: 2024, month: 6, day: day, hour: 12)
            _ = try store.saveEntry(EntryDraft(type: .expense, amountText: "1.00",
                                               categoryId: expense.id, occurredAt: occurred,
                                               expectedCurrency: .cny))
            _ = try store.saveEntry(EntryDraft(type: .income, amountText: "2.00",
                                              categoryId: income.id, occurredAt: occurred,
                                              expectedCurrency: .cny))
        }
        // 1,000 对：2022 年 7 月起 20 个自然月，k % 20 轮转到月首当地中午。
        for k in 0..<1000 {
            let monthOffset = k % 20
            let comp = DateComponents(year: 2022, month: 7 + monthOffset, day: 1)
            let (occurred) = Self.calendar.calendar.date(from: comp)!
                .addingTimeInterval(12 * 3600)
            _ = try store.saveEntry(EntryDraft(type: .expense, amountText: "1.00",
                                               categoryId: expense.id, occurredAt: occurred,
                                               expectedCurrency: .cny))
            _ = try store.saveEntry(EntryDraft(type: .income, amountText: "2.00",
                                              categoryId: income.id, occurredAt: occurred,
                                              expectedCurrency: .cny))
        }

        // 重新打开同一独立文件（模拟常规重启后的冷启动；不持有已释放的模型实例）。
        let reopened = try LedgerStore.makeFileContainer(url: fileURL)
        _ = try reopened.bootstrap()
        return (reopened, expense.id, income.id, fileURL)
    }

    /// 整库 10,000 行、收入 10000.00、支出 5000.00、净额 5000.00。
    func testWholeLedgerTotalsAfterReopen() throws {
        let (store, _, _, fileURL) = try makeReopenedFixture()
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let entries = try store.container.mainContext.fetch(FetchDescriptor<LedgerEntry>())
        XCTAssertEqual(entries.count, 10000)
        let income = entries.filter { $0.type == .income }
            .reduce(Int64(0)) { $0 + $1.amountMinorUnits }
        let expense = entries.filter { $0.type == .expense }
            .reduce(Int64(0)) { $0 + $1.amountMinorUnits }
        XCTAssertEqual(income, 1_000_000)   // 10,000 × 200 最小单位
        XCTAssertEqual(expense, 500_000)    // 5,000 × 100 最小单位
        XCTAssertEqual(income - expense, 500_000)
        XCTAssertEqual(store.currentCurrency, .cny)
        XCTAssertEqual(store.categoryCount, defaultCategoryPresets.count)
    }

    /// 6 月区间 8,000 行、30 个日期组、收入 8000.00、支出 4000.00、净额 4000.00。
    func testJuneInterval() throws {
        let (store, _, _, fileURL) = try makeReopenedFixture()
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let jun = Self.calendar.interval(of: .month,
                                         containing: Self.calendar.date(year: 2024, month: 6, day: 15))
        let junEntries = try store.container.mainContext
            .fetch(LedgerQueries.month(start: jun.start, end: jun.end))
        XCTAssertEqual(junEntries.count, 8000)
        let junIncome = junEntries.filter { $0.type == .income }
            .reduce(Int64(0)) { $0 + $1.amountMinorUnits }
        let junExpense = junEntries.filter { $0.type == .expense }
            .reduce(Int64(0)) { $0 + $1.amountMinorUnits }
        XCTAssertEqual(junIncome, 800_000)
        XCTAssertEqual(junExpense, 400_000)

        // 30 个日期组（按 occurredAt 自然日归组）。
        let dayGroups = Dictionary(grouping: junEntries) { entry -> Int in
            let c = Self.calendar.calendar.dateComponents(
                [.year, .month, .day], from: entry.occurredAt)
            return (c.year ?? 0) * 10000 + (c.month ?? 0) * 100 + (c.day ?? 0)
        }
        XCTAssertEqual(dayGroups.count, 30)
        // 月末最后一分钟与下月起点各归一月（2024-06-30 全在 6 月，7 月为空）。
        let jul = Self.calendar.interval(of: .month,
                                         containing: Self.calendar.date(year: 2024, month: 7, day: 1))
        let julEntries = try store.container.mainContext
            .fetch(LedgerQueries.month(start: jul.start, end: jul.end))
        XCTAssertEqual(julEntries.count, 0)
    }

    /// 跨期区间抽查：2022 年 7 月起 20 个自然月每月 50 对，共 1,000 对。
    func testCrossYearMonthIntervals() throws {
        let (store, _, _, fileURL) = try makeReopenedFixture()
        defer { try? FileManager.default.removeItem(at: fileURL) }

        for monthOffset in [0, 9, 19] {
            let comp = DateComponents(year: 2022, month: 7 + monthOffset, day: 1)
            let monthStart = Self.calendar.calendar.date(from: comp)!
            let monthEnd = Self.calendar.calendar.date(
                byAdding: DateComponents(month: 1), to: monthStart)!
            let monthEntries = try store.container.mainContext
                .fetch(LedgerQueries.period(start: monthStart, end: monthEnd))
            XCTAssertEqual(monthEntries.count, 100,
                           "2022 年 7 月 + \(monthOffset) 个月应含 100 条")
            let mIncome = monthEntries.filter { $0.type == .income }
                .reduce(Int64(0)) { $0 + $1.amountMinorUnits }
            let mExpense = monthEntries.filter { $0.type == .expense }
                .reduce(Int64(0)) { $0 + $1.amountMinorUnits }
            XCTAssertEqual(mIncome, 10_000)
            XCTAssertEqual(mExpense, 5_000)
        }
    }

    /// 明细与桶抽查：6 月按日明细过滤与周期描述符结果一致。
    func testDetailScopeMatchesBuckets() throws {
        let (store, _, _, fileURL) = try makeReopenedFixture()
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let jun = Self.calendar.interval(of: .month,
                                         containing: Self.calendar.date(year: 2024, month: 6, day: 15))
        let scope = LedgerScope(start: jun.start, end: jun.end,
                                type: .expense, categoryId: nil, localHour: nil,
                                calendar: Self.calendar)
        let desc = LedgerQueries.detail(scope)
        let detailed = try store.container.mainContext.fetch(desc)
        XCTAssertEqual(detailed.count, 4000)
        XCTAssertEqual(detailed.reduce(Int64(0)) { $0 + $1.amountMinorUnits }, 400_000)
        // 源过滤与描述符结果 UUID 集合一致。
        let monthEntries = try store.container.mainContext
            .fetch(LedgerQueries.month(start: jun.start, end: jun.end))
        let filtered = filterEntries(monthEntries, scope: scope)
        XCTAssertEqual(Set(filtered.map(\.id)), Set(detailed.map(\.id)))
    }
}
