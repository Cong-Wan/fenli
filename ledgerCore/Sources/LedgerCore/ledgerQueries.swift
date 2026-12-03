/*
Author: wilbur
Version: 1.0
Date: 2026-12-03
Description: 定义账单、统计区间和分类明细使用的查询规则。
*/
import Foundation
import SwiftData

/// 深钻明细范围：点击时捕获绝对半开区间、类型、可选类别 UUID 或本地小时，
/// 以及建立范围时的共享日历与时区。返回统计父页时按设备当前时区重算。
public struct LedgerScope: Sendable, Equatable {
    /// 周期半开区间（点击时的绝对时间）。
    public let start: Date
    public let end: Date
    /// 收支类型筛选。
    public let type: LedgerType?
    /// 类别 UUID 筛选（与小时互斥，深钻类别环图时使用整个周期范围）。
    public let categoryId: UUID?
    /// 本地小时键（0–23，深钻小时桶时使用）。
    public let localHour: Int?
    /// 建立范围时的共享日历（含具体时区），标题与小时过滤共用。
    public let calendar: LedgerCalendar

    public init(start: Date, end: Date,
                type: LedgerType? = nil,
                categoryId: UUID? = nil,
                localHour: Int? = nil,
                calendar: LedgerCalendar = .device()) {
        self.start = start
        self.end = end
        self.type = type
        self.categoryId = categoryId
        self.localHour = localHour
        self.calendar = calendar
    }


    /// 范围判定的纯函数（与 SwiftData 谓词同源）。
    public func matches(_ entry: LedgerEntry) -> Bool {
        guard entry.occurredAt >= start, entry.occurredAt < end else { return false }
        if let type, entry.type != type { return false }
        if let categoryId, entry.categoryId != categoryId { return false }
        if let localHour, calendar.localHour(of: entry.occurredAt) != localHour {
            return false
        }
        return true
    }

    /// 值快照同源过滤（Host 聚合与明细一致性用）。
    public func matches(_ snapshot: EntrySnapshot) -> Bool {
        guard snapshot.occurredAt >= start, snapshot.occurredAt < end else { return false }
        if let type, snapshot.type != type { return false }
        if let categoryId, snapshot.categoryId != categoryId { return false }
        if let localHour, calendar.localHour(of: snapshot.occurredAt) != localHour {
            return false
        }
        return true
    }
}

// MARK: - 描述符

public enum LedgerQueries {
    /// 值层收尾排序：`occurredAt`、`createdAt` 降序，相同时间键按 UUID 字符串升序。
    public static func sortedByTimeDesc(_ entries: [LedgerEntry]) -> [LedgerEntry] {
        entries.sorted { a, b in
            if a.occurredAt != b.occurredAt {
                return a.occurredAt > b.occurredAt
            }
            if a.createdAt != b.createdAt {
                return a.createdAt > b.createdAt
            }
            return a.id.uuidString < b.id.uuidString
        }
    }

    /// 月份查询：`occurredAt` 在 `[start, end)` 内，按时间降序。
    public static func month(start: Date, end: Date) -> FetchDescriptor<LedgerEntry> {
        let start = start
        let end = end
        let typeRawExpense = LedgerType.expense.rawValue
        let typeRawIncome = LedgerType.income.rawValue
        return FetchDescriptor<LedgerEntry>(
            predicate: #Predicate { entry in
                entry.occurredAt >= start && entry.occurredAt < end &&
                (entry.typeRaw == typeRawExpense || entry.typeRaw == typeRawIncome)
            },
            sortBy: [
                SortDescriptor(\LedgerEntry.occurredAt, order: .reverse),
                SortDescriptor(\LedgerEntry.createdAt, order: .reverse)
            ])
    }

    /// 首页月查询：半开区间 + 类型筛选（`type` 为 `nil` 时为全部）。
    ///
    /// 与 `month` 相同的时间排序；类型筛选在谓词层完成，使 `@Query` 直接按筛选取数。
    public static func month(start: Date, end: Date,
                             type: LedgerType?) -> FetchDescriptor<LedgerEntry> {
        let start = start
        let end = end
        if let type {
            let typeRaw = type.rawValue
            return FetchDescriptor<LedgerEntry>(
                predicate: #Predicate { entry in
                    entry.occurredAt >= start && entry.occurredAt < end &&
                    entry.typeRaw == typeRaw
                },
                sortBy: [
                    SortDescriptor(\LedgerEntry.occurredAt, order: .reverse),
                    SortDescriptor(\LedgerEntry.createdAt, order: .reverse)
                ])
        }
        return month(start: start, end: end)
    }

    /// 周期查询：与月查询相同的半开区间规则，`type` 为 `nil` 时不过滤类型。
    public static func period(start: Date, end: Date,
                              type: LedgerType? = nil) -> FetchDescriptor<LedgerEntry> {
        let start = start
        let end = end
        if let type {
            let typeRaw = type.rawValue
            return FetchDescriptor<LedgerEntry>(
                predicate: #Predicate { entry in
                    entry.occurredAt >= start && entry.occurredAt < end &&
                    entry.typeRaw == typeRaw
                },
                sortBy: [
                    SortDescriptor(\LedgerEntry.occurredAt, order: .reverse),
                    SortDescriptor(\LedgerEntry.createdAt, order: .reverse)
                ])
        }
        let typeRawExpense = LedgerType.expense.rawValue
        let typeRawIncome = LedgerType.income.rawValue
        return FetchDescriptor<LedgerEntry>(
            predicate: #Predicate { entry in
                entry.occurredAt >= start && entry.occurredAt < end &&
                (entry.typeRaw == typeRawExpense || entry.typeRaw == typeRawIncome)
            },
            sortBy: [
                SortDescriptor(\LedgerEntry.occurredAt, order: .reverse),
                SortDescriptor(\LedgerEntry.createdAt, order: .reverse)
            ])
    }

    /// 明细查询：绝对区间 + 类型原始值 + 适用类别 UUID 标量；
    /// 本地小时由取数后的 `LedgerScope.matches` 纯函数过滤。
    public static func detail(_ scope: LedgerScope) -> FetchDescriptor<LedgerEntry> {
        let start = scope.start
        let end = scope.end
        let categoryID = scope.categoryId
        let typeRaw = scope.type?.rawValue
        return FetchDescriptor<LedgerEntry>(
            predicate: #Predicate { entry in
                entry.occurredAt >= start && entry.occurredAt < end &&
                (typeRaw == nil || entry.typeRaw == typeRaw!) &&
                (categoryID == nil || entry.categoryId == categoryID!)
            },
            sortBy: [
                SortDescriptor(\LedgerEntry.occurredAt, order: .reverse),
                SortDescriptor(\LedgerEntry.createdAt, order: .reverse)
            ])
    }
}

// MARK: - 取数

/// 从 `ModelContext` 按描述符取数并做值层收尾排序（Host 测试与查询一致性用）。
@MainActor
public func fetchEntries(_ descriptor: FetchDescriptor<LedgerEntry>,
                         in context: ModelContext) throws -> [LedgerEntry] {
    LedgerQueries.sortedByTimeDesc(try context.fetch(descriptor))
}

/// 取数后按范围纯函数过滤（小时桶等谓词不可表达的条件）。
public func filterEntries(_ entries: [LedgerEntry],
                          scope: LedgerScope) -> [LedgerEntry] {
    LedgerQueries.sortedByTimeDesc(entries.filter { scope.matches($0) })
}
