/*
Author: wilbur
Version: 1.0
Date: 2026-12-03
Description: 验证四周期统计、日期边界和精确累计。
*/
import XCTest
import Foundation
import SwiftData
@testable import LedgerCore

/// 纽约时区四笔账单夹具（技术方案 T03 周期夹具）。
@MainActor
private enum Fixture {
    static let calendar = LedgerCalendar(timeZone: TimeZone(identifier: "America/New_York")!)

    static func makeStore() throws -> LedgerStore {
        let store = try LedgerStore.makeTestContainer(name: "stats\(UUID().uuidString)")
        try store.bootstrap()
        return store
    }

    /// 存入四笔夹具账单，返回 [支出 1.25, 收入 3.00, 支出 2.75, 支出 5.00] 的 UUID。
    static func saveFourEntries(_ store: LedgerStore) throws -> [UUID] {
        let cats = try store.container.mainContext.fetch(FetchDescriptor<LedgerCategory>())
        let expense = cats.first { $0.typeRaw == "expense" && !$0.isArchived }!
        let income = cats.first { $0.typeRaw == "income" && !$0.isArchived }!

        let rows: [(Date, LedgerType, String, UUID)] = [
            (calendar.date(year: 2024, month: 2, day: 29, hour: 12), .expense, "1.25", expense.id),
            (calendar.date(year: 2024, month: 2, day: 29, hour: 12), .income, "3", income.id),
            (calendar.date(year: 2024, month: 3, day: 1, hour: 0), .expense, "2.75", expense.id),
            (calendar.date(year: 2025, month: 1, day: 1, hour: 0), .expense, "5", expense.id)
        ]
        var ids: [UUID] = []
        for (occurred, type, text, catID) in rows {
            let saved = try store.saveEntry(
                EntryDraft(type: type, amountText: text,
                           categoryId: catID, occurredAt: occurred,
                           expectedCurrency: .cny))
            ids.append(saved.id)
        }
        return ids
    }

    /// 从 Store 读取快照（值类型，与查询同数据源）。
    static func snapshots(_ store: LedgerStore) throws -> [EntrySnapshot] {
        let entries = try store.container.mainContext.fetch(FetchDescriptor<LedgerEntry>())
        return entries.map {
            EntrySnapshot(id: $0.id, type: $0.type,
                          amountMinorUnits: $0.amountMinorUnits,
                          categoryId: $0.categoryId,
                          occurredAt: $0.occurredAt,
                          createdAt: $0.createdAt, note: $0.note)
        }
    }

    static func categorySnapshots(_ store: LedgerStore) throws -> [CategorySnapshot] {
        let cats = try store.container.mainContext.fetch(FetchDescriptor<LedgerCategory>())
        return cats.map {
            CategorySnapshot(id: $0.id, type: $0.type, name: $0.name,
                             iconType: $0.iconType, iconValue: $0.iconValue,
                             colorHex: $0.colorHex, isArchived: $0.isArchived)
        }
    }
}

@MainActor
final class ledgerStatisticsTests: XCTestCase {

    // MARK: 四周期夹具

    func testFebruaryLeapDayTotals() throws {
        let store = try Fixture.makeStore()
        _ = try Fixture.saveFourEntries(store)
        let cal = Fixture.calendar
        let interval = cal.interval(of: .month, containing: cal.date(year: 2024, month: 2, day: 29))
        // 只取 2 月范围内的快照（全库取数后按范围过滤）
        let all = try Fixture.snapshots(store)
        let entries = all.filter { interval.contains($0.occurredAt) }
        let cats = try Fixture.categorySnapshots(store)
        let scope = LedgerScope(start: interval.start, end: interval.end, calendar: cal)
        let snap = makeStatisticsSnapshot(entries: entries, categories: cats,
                                          scope: scope, period: .month, type: .expense)

        // 2 月收入 3.00 / 支出 1.25 / 净额 1.75（全量）
        XCTAssertEqual(snap.totals.income.minorUnits, Decimal(300))
        XCTAssertEqual(snap.totals.expense.minorUnits, Decimal(125))
        XCTAssertEqual(snap.totals.net.minorUnits, Decimal(175))
        // 2 月 29 天，平均支出 = 1.25/29 元 ≈ 0.04 元 = 4 最小单位
        let expectedAvg = roundHalfAwayFromZero(Decimal(125) / Decimal(29 * 100) * 100)
        XCTAssertEqual(snap.totals.averageDailyExpense.minorUnits, expectedAvg)
        // 2 月 29 桶，29 号桶（key 28）支出 125
        XCTAssertEqual(snap.buckets.count, 29)
        let day29 = snap.buckets.first { $0.key == 28 }!
        XCTAssertEqual(day29.amount, Decimal(125))
    }

    func testWeekContainingLeapDayAndYearTotals() throws {
        let store = try Fixture.makeStore()
        _ = try Fixture.saveFourEntries(store)
        let cal = Fixture.calendar
        let all = try Fixture.snapshots(store)
        let cats = try Fixture.categorySnapshots(store)

        // 含闰日的周：2024-02-26（周一）到 2024-03-03（周日）
        // 收入 3.00 / 支出 4.00 / 净额 -1.00
        let week = cal.interval(of: .week, containing: cal.date(year: 2024, month: 2, day: 29))
        XCTAssertEqual(week.start, cal.date(year: 2024, month: 2, day: 26))
        XCTAssertEqual(week.end, cal.date(year: 2024, month: 3, day: 4)) // 下周一（含周日 3 月 3 日）
        let weekEntries = all.filter { week.contains($0.occurredAt) }
        let weekScope = LedgerScope(start: week.start, end: week.end, calendar: cal)
        let weekSnap = makeStatisticsSnapshot(entries: weekEntries, categories: cats,
                                              scope: weekScope, period: .week,
                                              type: .expense)
        XCTAssertEqual(weekSnap.totals.income.minorUnits, Decimal(300))
        XCTAssertEqual(weekSnap.totals.expense.minorUnits, Decimal(400))
        XCTAssertEqual(weekSnap.totals.net.minorUnits, Decimal(-100))
        // 周桶键：周一 = 0, 周四 = 3, 周五 = 4
        let thu = weekSnap.buckets.first { $0.key == 3 }!
        XCTAssertEqual(thu.amount, Decimal(125)) // 2024-02-29 周四
        let fri = weekSnap.buckets.first { $0.key == 4 }!
        XCTAssertEqual(fri.amount, Decimal(275)) // 2024-03-01 周五

        // 2024 年：收入 300 / 支出 400 / 净额 -100
        let year = cal.interval(of: .year, containing: cal.date(year: 2024, month: 6, day: 1))
        let yearEntries = all.filter { year.contains($0.occurredAt) }
        let yearScope = LedgerScope(start: year.start, end: year.end, calendar: cal)
        let yearSnap = makeStatisticsSnapshot(entries: yearEntries, categories: cats,
                                              scope: yearScope, period: .year,
                                              type: .expense)
        XCTAssertEqual(yearSnap.totals.income.minorUnits, Decimal(300))
        XCTAssertEqual(yearSnap.totals.expense.minorUnits, Decimal(400))
        XCTAssertEqual(yearSnap.totals.net.minorUnits, Decimal(-100))
        // 12 个月桶
        XCTAssertEqual(yearSnap.buckets.count, 12)
        // 2 月桶（key 1）支出 125
        let febBucket = yearSnap.buckets.first { $0.key == 1 }!
        XCTAssertEqual(febBucket.amount, Decimal(125))
        // 3 月桶（key 2）支出 275
        let marBucket = yearSnap.buckets.first { $0.key == 2 }!
        XCTAssertEqual(marBucket.amount, Decimal(275))
    }

    func testBoundaryEntriesLandInOwnPeriods() throws {
        let store = try Fixture.makeStore()
        _ = try Fixture.saveFourEntries(store)
        let cal = Fixture.calendar
        let all = try Fixture.snapshots(store)
        let cats = try Fixture.categorySnapshots(store)

        // 2024-03-01 00:00 归 3 月（不在 2 月）
        let feb = cal.interval(of: .month, containing: cal.date(year: 2024, month: 2, day: 1))
        let febEntries = all.filter { feb.contains($0.occurredAt) }
        let febSnap = makeStatisticsSnapshot(
            entries: febEntries, categories: cats,
            scope: LedgerScope(start: feb.start, end: feb.end, calendar: cal),
            period: .month, type: .expense)
        XCTAssertEqual(febSnap.totals.expense.minorUnits, Decimal(125))
        XCTAssertEqual(febSnap.totals.income.minorUnits, Decimal(300))

        // 2025-01-01 00:00 归 2025 年（不在 2024 年）
        let year2024 = cal.interval(of: .year, containing: cal.date(year: 2024, month: 1, day: 1))
        let y2024Entries = all.filter { year2024.contains($0.occurredAt) }
        let y2024 = makeStatisticsSnapshot(
            entries: y2024Entries, categories: cats,
            scope: LedgerScope(start: year2024.start, end: year2024.end, calendar: cal),
            period: .year, type: .expense)
        XCTAssertEqual(y2024.totals.expense.minorUnits, Decimal(400))
        let year2025 = cal.interval(of: .year, containing: cal.date(year: 2025, month: 1, day: 1))
        let y2025Entries = all.filter { year2025.contains($0.occurredAt) }
        let y2025 = makeStatisticsSnapshot(
            entries: y2025Entries, categories: cats,
            scope: LedgerScope(start: year2025.start, end: year2025.end, calendar: cal),
            period: .year, type: .expense)
        XCTAssertEqual(y2025.totals.expense.minorUnits, Decimal(500))
    }

    func testFebruaryHas29BucketsAndAverageUses29Days() throws {
        let store = try Fixture.makeStore()
        _ = try Fixture.saveFourEntries(store)
        let cal = Fixture.calendar
        let all = try Fixture.snapshots(store)
        let cats = try Fixture.categorySnapshots(store)
        let feb = cal.interval(of: .month, containing: cal.date(year: 2024, month: 2, day: 15))
        let entries = all.filter { feb.contains($0.occurredAt) }
        let snap = makeStatisticsSnapshot(
            entries: entries, categories: cats,
            scope: LedgerScope(start: feb.start, end: feb.end, calendar: cal),
            period: .month, type: .expense)
        XCTAssertEqual(snap.buckets.count, 29)
        // 平均支出 = 1.25 元 / 29 天 ≈ 0.04 元 = 4 最小单位
        let expected = roundHalfAwayFromZero(Decimal(125) / Decimal(29 * 100) * 100)
        XCTAssertEqual(snap.totals.averageDailyExpense.minorUnits, expected)
    }

    // MARK: 周/月/年逐桶明细

    func testWeeklyBucketsPerDay() throws {
        let store = try Fixture.makeStore()
        _ = try Fixture.saveFourEntries(store)
        let cal = Fixture.calendar
        let all = try Fixture.snapshots(store)
        let cats = try Fixture.categorySnapshots(store)
        let week = cal.interval(of: .week, containing: cal.date(year: 2024, month: 2, day: 29))
        let entries = all.filter { week.contains($0.occurredAt) }
        let snap = makeStatisticsSnapshot(
            entries: entries, categories: cats,
            scope: LedgerScope(start: week.start, end: week.end, calendar: cal),
            period: .week, type: .expense)
        XCTAssertEqual(snap.buckets.count, 7)
        // 2024-02-29 周四 = key 3（周一为 0）
        let thu = snap.buckets.first { $0.key == 3 }!
        XCTAssertEqual(thu.amount, Decimal(125))
        // 2024-03-01 周五 = key 4
        let fri = snap.buckets.first { $0.key == 4 }!
        XCTAssertEqual(fri.amount, Decimal(275))
        // 周期结束整点排除：2024-03-04 00:00 不在周内
        XCTAssertFalse(week.contains(week.end))
    }

    func testYearBucketsPerMonth() throws {
        let store = try Fixture.makeStore()
        _ = try Fixture.saveFourEntries(store)
        let cal = Fixture.calendar
        let all = try Fixture.snapshots(store)
        let cats = try Fixture.categorySnapshots(store)
        let year = cal.interval(of: .year, containing: cal.date(year: 2024, month: 2, day: 29))
        let entries = all.filter { year.contains($0.occurredAt) }
        let snap = makeStatisticsSnapshot(
            entries: entries, categories: cats,
            scope: LedgerScope(start: year.start, end: year.end, calendar: cal),
            period: .year, type: .expense)
        XCTAssertEqual(snap.buckets.count, 12)
        let feb = snap.buckets.first { $0.key == 1 }!
        XCTAssertEqual(feb.amount, Decimal(125))
        let mar = snap.buckets.first { $0.key == 2 }!
        XCTAssertEqual(mar.amount, Decimal(275))
        // 其余月零桶
        XCTAssertEqual(snap.buckets.first { $0.key == 3 }!.amount, Decimal(0))
    }

    // MARK: 查询与纯聚合一致性

    func testQueryMatchesPureAggregation() throws {
        let store = try Fixture.makeStore()
        _ = try Fixture.saveFourEntries(store)
        let cal = Fixture.calendar
        let month = cal.interval(of: .month, containing: cal.date(year: 2024, month: 2, day: 29))

        // 同一存储：SwiftData 查询与纯聚合比对
        let descriptor = LedgerQueries.month(start: month.start, end: month.end)
        let queried = try fetchEntries(descriptor, in: store.container.mainContext)
        XCTAssertEqual(queried.count, 2)

        let all = try Fixture.snapshots(store)
        let entries = all.filter { month.contains($0.occurredAt) }
        let cats = try Fixture.categorySnapshots(store)
        let scope = LedgerScope(start: month.start, end: month.end, calendar: cal)
        let snap = makeStatisticsSnapshot(entries: entries, categories: cats,
                                          scope: scope, period: .month, type: .expense)
        // 查询结果 UUID 集 == 聚合范围内 UUID 集
        let queriedIDs = Set(queried.map(\.id))
        let inRange = Set(entries.filter { scope.matches($0) }.map(\.id))
        XCTAssertEqual(queriedIDs, inRange)
        XCTAssertEqual(snap.totals.expense.minorUnits, Decimal(125))
        XCTAssertEqual(snap.totals.income.minorUnits, Decimal(300))
    }

    func testTypeFilterConsistency() throws {
        let store = try Fixture.makeStore()
        _ = try Fixture.saveFourEntries(store)
        let cal = Fixture.calendar
        let month = cal.interval(of: .month, containing: cal.date(year: 2024, month: 2, day: 29))
        let desc = LedgerQueries.period(start: month.start, end: month.end, type: .income)
        let queried = try fetchEntries(desc, in: store.container.mainContext)
        XCTAssertEqual(queried.count, 1)
        XCTAssertEqual(queried[0].amountMinorUnits, 300)
    }

    func testDetailScopeHourFilterConsistency() throws {
        let store = try Fixture.makeStore()
        _ = try Fixture.saveFourEntries(store)
        let cal = Fixture.calendar
        let day = cal.interval(of: .day, containing: cal.date(year: 2024, month: 2, day: 29))
        let scope = LedgerScope(start: day.start, end: day.end,
                                type: .expense, localHour: 12, calendar: cal)
        let desc = LedgerQueries.detail(scope)
        let queried = try filterEntries(
            fetchEntries(desc, in: store.container.mainContext), scope: scope)
        XCTAssertEqual(queried.count, 1)
        XCTAssertEqual(queried[0].amountMinorUnits, 125)

        // 同源纯过滤（全库取数后按范围过滤）
        let all = try fetchEntries(FetchDescriptor<LedgerEntry>(),
                                   in: store.container.mainContext)
        let pure = filterEntries(all, scope: scope).map(\.id)
        XCTAssertEqual(pure, queried.map(\.id))
    }

    // MARK: DST 明细

    func testDSTFallbackTwoEntriesSameBucketAndDetail() throws {
        let store = try Fixture.makeStore()
        let cats = try store.container.mainContext.fetch(FetchDescriptor<LedgerCategory>())
        let expense = cats.first { $0.typeRaw == "expense" && !$0.isArchived }!
        // 2025-11-02 回拨：01:30 EDT 与 01:30 EST 进入同一 01 桶。
        // 01:30 EDT = 05:30:00Z (epoch 1762061400)，01:30 EST = 06:30:00Z (epoch 1762065000)
        let d1 = Date(timeIntervalSince1970: 1762061400) // 01:30 EDT
        let d2 = Date(timeIntervalSince1970: 1762065000) // 01:30 EST
        _ = try store.saveEntry(EntryDraft(type: .expense, amountText: "1",
                                           categoryId: expense.id, occurredAt: d1,
                                           expectedCurrency: .cny))
        _ = try store.saveEntry(EntryDraft(type: .expense, amountText: "1",
                                           categoryId: expense.id, occurredAt: d2,
                                           expectedCurrency: .cny))

        let entries = try Fixture.snapshots(store)
        let catSnaps = try Fixture.categorySnapshots(store)
        let cal = Fixture.calendar
        // 用 d1 的本地日（纽约）
        let day = cal.interval(of: .day, containing: d1)
        let dayEntries = entries.filter { day.contains($0.occurredAt) }
        let snap = makeStatisticsSnapshot(entries: dayEntries, categories: catSnaps,
                                          scope: LedgerScope(start: day.start, end: day.end,
                                                             calendar: cal),
                                          period: .day, type: .expense)
        // 01 桶合并两笔
        let bucket1 = snap.buckets.first { $0.key == 1 }!
        XCTAssertEqual(bucket1.amount, Decimal(200))
        // 24 桶（含零桶）
        XCTAssertEqual(snap.buckets.count, 24)

        // 明细：同一 01 小时范围
        let scope = LedgerScope(start: day.start, end: day.end,
                                type: .expense, localHour: 1, calendar: cal)
        let desc = LedgerQueries.detail(scope)
        let detail = try filterEntries(
            fetchEntries(desc, in: store.container.mainContext), scope: scope)
        XCTAssertEqual(detail.count, 2)
        XCTAssertEqual(Set(detail.map(\.amountMinorUnits)), Set([100, 100]))
    }

    // MARK: 零桶

    func testZeroBucketsPreserved() throws {
        let store = try Fixture.makeStore()
        _ = try Fixture.saveFourEntries(store)
        let cal = Fixture.calendar
        let all = try Fixture.snapshots(store)
        let cats = try Fixture.categorySnapshots(store)
        // 2024 年 4 月无任何账单：30 个日期桶全零，桶仍存在
        let apr = cal.interval(of: .month, containing: cal.date(year: 2024, month: 4, day: 15))
        let entries = all.filter { apr.contains($0.occurredAt) }
        XCTAssertEqual(entries.count, 0)
        let snap = makeStatisticsSnapshot(
            entries: entries, categories: cats,
            scope: LedgerScope(start: apr.start, end: apr.end, calendar: cal),
            period: .month, type: .expense)
        XCTAssertEqual(snap.buckets.count, 30)
        XCTAssertTrue(snap.buckets.allSatisfy { $0.amount == 0 })
    }

    // MARK: 精确累计

    func testInt64BoundaryAccumulation() throws {
        // 两笔 Int64 上限支出加 0.01 收入
        let maxMinor = Int64.max // 9223372036854775807
        let a = EntrySnapshot(id: UUID(), type: .expense, amountMinorUnits: maxMinor,
                              categoryId: UUID(), occurredAt: Date(), createdAt: Date(),
                              note: nil)
        let b = EntrySnapshot(id: UUID(), type: .expense, amountMinorUnits: maxMinor,
                              categoryId: UUID(), occurredAt: Date(), createdAt: Date(),
                              note: nil)
        let c = EntrySnapshot(id: UUID(), type: .income, amountMinorUnits: 1,
                              categoryId: UUID(), occurredAt: Date(), createdAt: Date(),
                              note: nil)
        let cal = Fixture.calendar
        let day = cal.interval(of: .day, containing: Date())
        let scope = LedgerScope(start: day.start, end: day.end, calendar: cal)
        let snap = makeStatisticsSnapshot(entries: [a, b, c], categories: [],
                                          scope: scope, period: .day, type: .expense)
        // 2×Int64.max 精确累计（Decimal 不溢出）= 2^64 - 2 = 18446744073709551614
        let maxMinorDecimal = Decimal(string: String(maxMinor))!
        let expected = maxMinorDecimal + maxMinorDecimal
        XCTAssertEqual(snap.totals.expense.minorUnits, expected)
        // 净额 = 收入(1) − 支出(2×max) = -(2^64 - 3) = -18446744073709551613
        XCTAssertEqual(snap.totals.net.minorUnits, NSDecimalNumber(value: 1).decimalValue - expected)
        // 桶内累计同样精确
        let hour = cal.localHour(of: Date())
        XCTAssertEqual(snap.buckets.first { $0.key == hour }!.amount, expected)
    }

    /// 两笔 Int64 上限支出与 0.01 收入（T03 边界用例，Decimal 精确累计）。
    func testInt64MaxPairAccumulationExact() throws {
        let maxMinor = Int64.max
        let a = EntrySnapshot(id: UUID(), type: .expense, amountMinorUnits: maxMinor,
                              categoryId: UUID(), occurredAt: Date(), createdAt: Date(),
                              note: nil)
        let b = EntrySnapshot(id: UUID(), type: .expense, amountMinorUnits: maxMinor,
                              categoryId: UUID(), occurredAt: Date(), createdAt: Date(),
                              note: nil)
        let c = EntrySnapshot(id: UUID(), type: .income, amountMinorUnits: 1,
                              categoryId: UUID(), occurredAt: Date(), createdAt: Date(),
                              note: nil)
        let cal = Fixture.calendar
        let day = cal.interval(of: .day, containing: Date())
        let scope = LedgerScope(start: day.start, end: day.end, calendar: cal)
        let snap = makeStatisticsSnapshot(entries: [a, b, c], categories: [],
                                          scope: scope, period: .day, type: .expense)
        // 支出 184467440737095516.14（两笔 Int64.max 最小单位）。
        let maxMinorDecimal = Decimal(string: String(maxMinor))!
        XCTAssertEqual(snap.totals.expense.minorUnits,
                       maxMinorDecimal + maxMinorDecimal)
        // 净额 −184467440737095516.13（收入 0.01 减支出）。
        XCTAssertEqual(snap.totals.net.minorUnits,
                       Decimal(string: "1")! - (maxMinorDecimal + maxMinorDecimal))
    }

    func testAverageRoundingHalfAwayFromZero() throws {
        // 平均支出 0.005 元显示为 0.01：支出 500 最小单位（5.00 元），周期 100 天
        // 5.00/100 = 0.05 元… 需 0.005：支出 50 最小单位（0.50 元），100 天 → 0.005 元
        let a = EntrySnapshot(id: UUID(), type: .expense, amountMinorUnits: 50,
                              categoryId: UUID(), occurredAt: Date(), createdAt: Date(),
                              note: nil)
        let cal = Fixture.calendar
        let start = cal.date(year: 2020, month: 1, day: 1)
        let end = start.addingTimeInterval(100 * 86400)
        let scope = LedgerScope(start: start, end: end, calendar: cal)
        let snap = makeStatisticsSnapshot(entries: [a], categories: [],
                                          scope: scope, period: .year, type: .expense)
        // 0.005 元 = 0.5 最小单位 → 两位小数四舍五入 0.01 元 = 1 最小单位
        XCTAssertEqual(snap.totals.averageDailyExpense.minorUnits, Decimal(1))
    }

    func testCategoryShareRounding() throws {
        // 类别占比 0.25% 显示为 0.3%
        let cal = Fixture.calendar
        let day = cal.interval(of: .day, containing: Date())
        let catA = UUID()
        let catB = UUID()
        // 类型合计 400 最小单位，类别 A 1 最小单位 → 0.25%
        let a = EntrySnapshot(id: UUID(), type: .expense, amountMinorUnits: 1,
                              categoryId: catA, occurredAt: Date(), createdAt: Date(),
                              note: nil)
        let b = EntrySnapshot(id: UUID(), type: .expense, amountMinorUnits: 399,
                              categoryId: catB, occurredAt: Date(), createdAt: Date(),
                              note: nil)
        let scope = LedgerScope(start: day.start, end: day.end, calendar: cal)
        let cats = [CategorySnapshot(id: catA, type: .expense, name: "A",
                                     iconType: .emoji, iconValue: "🍜", colorHex: "FFF",
                                     isArchived: false),
                    CategorySnapshot(id: catB, type: .expense, name: "B",
                                     iconType: .emoji, iconValue: "🚕", colorHex: "EEE",
                                     isArchived: false)]
        let snap = makeStatisticsSnapshot(entries: [a, b], categories: cats,
                                          scope: scope, period: .day, type: .expense)
        // 0.25% 一位小数四舍五入 → 0.3%
        XCTAssertEqual(snap.shareText(of: catA, locale: Locale(identifier: "en_US_POSIX")),
                       "0.3%")
        // 聚合值保留精度（未舍入的 Decimal）
        XCTAssertEqual(snap.share(of: catA), Decimal(string: "0.25"))
    }

    func testExactAccumulationPreservesPrecision() throws {
        // 90071992547409.93（2^53 域）末位分保留
        let major = Int64(90071992547409)
        let minor = Int64(93)
        let value = major * 100 + minor
        let a = EntrySnapshot(id: UUID(), type: .expense, amountMinorUnits: value,
                              categoryId: UUID(), occurredAt: Date(), createdAt: Date(),
                              note: nil)
        let cal = Fixture.calendar
        let day = cal.interval(of: .day, containing: Date())
        let scope = LedgerScope(start: day.start, end: day.end, calendar: cal)
        let snap = makeStatisticsSnapshot(entries: [a], categories: [],
                                          scope: scope, period: .day, type: .expense)
        XCTAssertEqual(snap.totals.expense.minorUnits, Decimal(value))
        // Money 回填精确
        XCTAssertEqual(Money(minorUnits: value).formatted(), "90071992547409.93")
    }

    /// 负分净额显示：−184467440737095516.13（可负 Decimal 累计格式化）。
    func testNegativeNetFormatting() throws {
        // 2×Int64.max − 1 = 18446744073709551613（超过 Int64 表示范围，用字符串构造）。
        let expected = Decimal(string: "-18446744073709551613")!
        let posix = Locale(identifier: "en_US_POSIX")
        // −184467440737095516.13
        XCTAssertEqual(MoneySum(minorUnits: expected).formatted(locale: posix),
                       "-184467440737095516.13")
        XCTAssertEqual(MoneySum(minorUnits: expected).displayed(currency: .cny, locale: posix),
                       "-¥184467440737095516.13")
        // 正分与零
        XCTAssertEqual(MoneySum(minorUnits: 1).formatted(locale: posix), "0.01")
        XCTAssertEqual(MoneySum(minorUnits: 0).formatted(locale: posix), "0.00")
        // 单笔 Int64 上限的精确显示（92233720368547758.07）
        XCTAssertEqual(Money(minorUnits: Int64.max).formatted(locale: posix),
                       "92233720368547758.07")
    }

    // MARK: 日分组

    func testDayGroupsFullSubtotalThenFilter() throws {
        let store = try Fixture.makeStore()
        _ = try Fixture.saveFourEntries(store)
        let entries = try Fixture.snapshots(store)
        let groups = makeDayGroups(entries: entries, calendar: Fixture.calendar)
        // 2024-02-29 一组（全量 125/300），2024-03-01 一组（275/0），2025-01-01 一组（500/0）
        XCTAssertEqual(groups.count, 3)
        let feb29 = groups.first { $0.interval.start ==
            Fixture.calendar.date(year: 2024, month: 2, day: 29) }!
        XCTAssertEqual(feb29.income, Decimal(300))
        XCTAssertEqual(feb29.expense, Decimal(125))
        XCTAssertEqual(feb29.entries.count, 2)
    }

    // MARK: 10,000 条纯聚合夹具

    func testTenThousandPureAggregation() throws {
        let cal = Fixture.calendar
        var entries: [EntrySnapshot] = []
        var incomeTotal: Int64 = 0
        var expenseTotal: Int64 = 0
        // 4,000 对分布在 2024 年 6 月（k % 30 轮转到自然日，当地中午）
        for k in 0..<4000 {
            let day = k % 30 + 1
            let occurred = cal.date(year: 2024, month: 6, day: day, hour: 12)
            let e = EntrySnapshot(id: UUID(), type: .expense, amountMinorUnits: 100,
                                  categoryId: UUID(), occurredAt: occurred,
                                  createdAt: occurred, note: nil)
            let i = EntrySnapshot(id: UUID(), type: .income, amountMinorUnits: 200,
                                  categoryId: UUID(), occurredAt: occurred,
                                  createdAt: occurred, note: nil)
            entries.append(e)
            entries.append(i)
            expenseTotal += 100
            incomeTotal += 200
        }
        // 1,000 对从 2022 年 7 月起 20 个自然月（k % 20 轮转到月首当地中午）
        for k in 0..<1000 {
            let monthOffset = k % 20
            let comp = DateComponents(year: 2022, month: 7 + monthOffset, day: 1)
            let occurred = cal.calendar.date(from: comp)!.addingTimeInterval(12 * 3600)
            let e = EntrySnapshot(id: UUID(), type: .expense, amountMinorUnits: 100,
                                  categoryId: UUID(), occurredAt: occurred,
                                  createdAt: occurred, note: nil)
            let i = EntrySnapshot(id: UUID(), type: .income, amountMinorUnits: 200,
                                  categoryId: UUID(), occurredAt: occurred,
                                  createdAt: occurred, note: nil)
            entries.append(e)
            entries.append(i)
            expenseTotal += 100
            incomeTotal += 200
        }
        XCTAssertEqual(entries.count, 10000)
        XCTAssertEqual(incomeTotal, 10000 * 100)
        XCTAssertEqual(expenseTotal, 5000 * 100)

        let start = Date()
        let scope = LedgerScope(start: cal.date(year: 2020, month: 1, day: 1),
                                end: cal.date(year: 2030, month: 1, day: 1),
                                calendar: cal)
        let snap = makeStatisticsSnapshot(entries: entries, categories: [],
                                          scope: scope, period: .year, type: .expense)
        let duration = Date().timeIntervalSince(start)
        print("[T03] 10,000 条纯聚合耗时: \(String(format: "%.3f", duration))s")
        XCTAssertEqual(snap.totals.income.minorUnits, Decimal(incomeTotal))
        XCTAssertEqual(snap.totals.expense.minorUnits, Decimal(expenseTotal))
        XCTAssertEqual(snap.totals.net.minorUnits, Decimal(incomeTotal - expenseTotal))

        // 6 月区间：8,000 行、30 个日期桶、收入 8000.00、支出 4000.00、净额 4000.00
        let jun = cal.interval(of: .month, containing: cal.date(year: 2024, month: 6, day: 15))
        let junScope = LedgerScope(start: jun.start, end: jun.end, calendar: cal)
        let junEntries = entries.filter { junScope.matches($0) }
        XCTAssertEqual(junEntries.count, 8000)
        let junSnap = makeStatisticsSnapshot(entries: junEntries, categories: [],
                                             scope: junScope, period: .month,
                                             type: .expense)
        XCTAssertEqual(junSnap.buckets.count, 30)
        let junExp = junSnap.buckets.reduce(Decimal(0)) { $0 + $1.amount }
        // 6 月支出：4000 笔 × 100 最小单位 = 400000
        XCTAssertEqual(junExp, 4000 * 100)
        // 6 月收入：4000 笔 × 200 最小单位 = 800000
        let junInc = junEntries.filter { $0.type == .income }
            .reduce(Int64(0)) { $0 + $1.amountMinorUnits }
        XCTAssertEqual(junInc, 4000 * 200)
        // 6 月净额 = 800000 - 400000 = 400000
        XCTAssertEqual(junSnap.totals.net.minorUnits, Decimal(400000))
        // 30 个日期组
        let groups = makeDayGroups(entries: junEntries, calendar: cal)
        XCTAssertEqual(groups.count, 30)
    }
}
