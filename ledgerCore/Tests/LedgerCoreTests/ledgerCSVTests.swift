/*
Author: wilbur
Version: 1.0
Date: 2026-12-03
Description: 验证账本导出快照、CSV 格式、字段转义和精确金额。
*/
//
// 说明：Swift 6.3 会把 `\r\n` 读作单个 `Character`，因此按 `Character` 逐位解析
// CSV 会漏判换行。本测试按 UTF-8 字节遍历解析（`0x22`/`0x2C`/`0x0D`/`0x0A` 均为
// 单字节 ASCII），并对完整预期 CSV 字符串的字节序做断言。
import XCTest
import Foundation
import SwiftData
@testable import LedgerCore

@MainActor
final class ledgerCSVTests: XCTestCase {

    @MainActor
    private enum Fixtures {
        static let utc = TimeZone(identifier: "UTC")!
        static let utcCal = LedgerCalendar(timeZone: utc)

        /// 独立内存容器并播种。
        static func makeStore() throws -> LedgerStore {
            let store = try LedgerStore.makeTestContainer(name: "csv\(UUID().uuidString)")
            try store.bootstrap()
            return store
        }

        static func expenseCat(_ store: LedgerStore) throws -> LedgerCategory {
            let all = try store.container.mainContext.fetch(FetchDescriptor<LedgerCategory>())
            return all.first { $0.typeRaw == "expense" && !$0.isArchived }!
        }

        static func incomeCat(_ store: LedgerStore) throws -> LedgerCategory {
            let all = try store.container.mainContext.fetch(FetchDescriptor<LedgerCategory>())
            return all.first { $0.typeRaw == "income" && !$0.isArchived }!
        }
    }

    // MARK: 字节级 CSV 解析（测试用）

    /// 解析单个 CSV 字段的 UTF-8 字节为字符串（处理双引号包裹与内部双引号加倍）。
    private func parseField(_ bytes: [UInt8]) -> String {
        var result: [UInt8] = []
        var inQuotes = false
        var i = 0
        while i < bytes.count {
            let b = bytes[i]
            if inQuotes {
                if b == 0x22 {
                    if i + 1 < bytes.count && bytes[i + 1] == 0x22 {
                        result.append(0x22)
                        i += 2
                        continue
                    }
                    inQuotes = false
                    i += 1
                    continue
                }
                result.append(b)
                i += 1
            } else if b == 0x22 {
                inQuotes = true
                i += 1
            } else {
                result.append(b)
                i += 1
            }
        }
        return String(bytes: result, encoding: .utf8) ?? ""
    }

    /// 解析完整 CSV 文本为字段二维数组（去 BOM，按 CRLF/LF 分行、逗号分列）。
    /// 引号转义（加倍引号）在分列时已处理，字段字节直接转字符串。
    private func parseRows(_ bytes: [UInt8]) -> [[String]] {
        var data = bytes
        if data.count >= 3, data[0] == 0xEF, data[1] == 0xBB, data[2] == 0xBF {
            data = Array(data.dropFirst(3))
        }
        var rows: [[String]] = []
        var currentRow: [String] = []
        var field: [UInt8] = []
        var inQuotes = false
        var i = 0
        while i < data.count {
            let b = data[i]
            if inQuotes {
                if b == 0x22 {
                    if i + 1 < data.count && data[i + 1] == 0x22 {
                        // 加倍引号 → 一个引号
                        field.append(0x22)
                        i += 2
                        continue
                    }
                    // 结束引号
                    inQuotes = false
                    i += 1
                    continue
                }
                field.append(b)
                i += 1
            } else {
                switch b {
                case 0x22:
                    inQuotes = true
                    i += 1
                case 0x2C:
                    currentRow.append(String(bytes: field, encoding: .utf8) ?? "")
                    field = []
                    i += 1
                case 0x0D:
                    if i + 1 < data.count && data[i + 1] == 0x0A {
                        currentRow.append(String(bytes: field, encoding: .utf8) ?? "")
                        field = []
                        rows.append(currentRow)
                        currentRow = []
                        i += 2
                    } else {
                        field.append(b)
                        i += 1
                    }
                case 0x0A:
                    currentRow.append(String(bytes: field, encoding: .utf8) ?? "")
                    field = []
                    rows.append(currentRow)
                    currentRow = []
                    i += 1
                default:
                    field.append(b)
                    i += 1
                }
            }
        }
        if !field.isEmpty || !currentRow.isEmpty {
            currentRow.append(String(bytes: field, encoding: .utf8) ?? "")
            rows.append(currentRow)
        }
        return rows
    }

    /// 取某行的某列（越界返回 nil，避免失败后越界崩溃）。
    private func cell(_ rows: [[String]], _ row: Int, _ col: Int) -> String? {
        guard row < rows.count, col < rows[row].count else { return nil }
        return rows[row][col]
    }

    // MARK: 快照

    func testExportSnapshotCapturesCommittedState() throws {
        let store = try Fixtures.makeStore()
        let expense = try Fixtures.expenseCat(store)
        let income = try Fixtures.incomeCat(store)
        let e = Fixtures.utcCal.date(year: 2024, month: 2, day: 29, hour: 12)
        let i = Fixtures.utcCal.date(year: 2024, month: 3, day: 1, hour: 0)
        try store.saveEntry(EntryDraft(type: .expense, amountText: "1.25",
                                       categoryId: expense.id, occurredAt: e,
                                       expectedCurrency: .cny))
        try store.saveEntry(EntryDraft(type: .income, amountText: "3",
                                       categoryId: income.id, occurredAt: i,
                                       expectedCurrency: .cny))

        let snapshot = try store.exportSnapshot()
        XCTAssertEqual(snapshot.currency, .cny)
        XCTAssertEqual(snapshot.entries.count, 2)
        // 完整类别映射含全部默认类别（归档与否都在）。
        XCTAssertEqual(snapshot.categories.count, defaultCategoryPresets.count)
        // 快照包含两条账单（排序在 export 时完成，此处仅验证内容）。
        let types = Set(snapshot.entries.map { $0.type })
        XCTAssertEqual(types, [.income, .expense])
        // 导出后的排序：occurredAt 降序（3 月 1 日收入在前，2 月 29 日支出在后）。
        let rows = parseRows(LedgerCSV.export(snapshot))
        XCTAssertEqual(cell(rows, 1, 1) ?? "", "收入")
        XCTAssertEqual(cell(rows, 2, 1) ?? "", "支出")
    }

    // MARK: 基础编码

    func testEmptyStoreHasHeaderOnly() {
        let snapshot = CSVExportSnapshot(currency: .cny, entries: [], categories: [])
        let bytes = LedgerCSV.export(snapshot)
        let rows = parseRows(bytes)
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(cell(rows, 0, 0) ?? "", "日期")
        XCTAssertEqual(cell(rows, 0, 5) ?? "", "备注")
        // BOM + CRLF 收尾。
        XCTAssertEqual(Array(bytes.prefix(3)), [0xEF, 0xBB, 0xBF])
        XCTAssertEqual(Array(bytes.suffix(2)), [0x0D, 0x0A])
        // 完整预期字符串（BOM + 表头 + CRLF）。
        let bom: [UInt8] = [0xEF, 0xBB, 0xBF]
        let expected = bom + Array(LedgerCSV.header.utf8) + [0x0D, 0x0A]
        XCTAssertEqual(bytes, expected)
    }

    func testBOMColumnOrderCurrencyAndRows() throws {
        let store = try Fixtures.makeStore()
        let expense = try Fixtures.expenseCat(store)
        let income = try Fixtures.incomeCat(store)
        // 跨月两条（2 月与 3 月，UTC 时刻使 RFC 3339 与本地一致）。
        try store.saveEntry(EntryDraft(type: .expense, amountText: "1.25",
                                       categoryId: expense.id,
                                       occurredAt: Fixtures.utcCal.date(year: 2024, month: 2, day: 29, hour: 12),
                                       expectedCurrency: .cny))
        try store.saveEntry(EntryDraft(type: .income, amountText: "3",
                                       categoryId: income.id,
                                       occurredAt: Fixtures.utcCal.date(year: 2024, month: 3, day: 1, hour: 0),
                                       expectedCurrency: .cny))
        let snapshot = try store.exportSnapshot()
        let bytes = LedgerCSV.export(snapshot)

        let rows = parseRows(bytes)
        XCTAssertEqual(rows.count, 3) // 表头 + 2 行
        // 倒序：3 月收入在前（类别名按快照 UUID 关联）。
        XCTAssertEqual(cell(rows, 1, 0) ?? "", "2024-03-01T00:00:00Z")
        XCTAssertEqual(cell(rows, 1, 1) ?? "", "收入")
        XCTAssertEqual(cell(rows, 1, 2) ?? "", "3.00")
        XCTAssertEqual(cell(rows, 1, 3) ?? "", "CNY")
        XCTAssertEqual(cell(rows, 1, 5) ?? "", "")
        XCTAssertEqual(cell(rows, 2, 0) ?? "", "2024-02-29T12:00:00Z")
        XCTAssertEqual(cell(rows, 2, 1) ?? "", "支出")
        XCTAssertEqual(cell(rows, 2, 2) ?? "", "1.25")
        // 真实行数 = 账单数 + 表头。
        XCTAssertEqual(rows.count, 1 + snapshot.entries.count)
    }

    // MARK: 归档类别

    func testArchivedCategoryKeptByName() throws {
        let store = try Fixtures.makeStore()
        // 新建一个支出类别，记账后归档。
        let id = try store.saveCategory(CategoryDraft(type: .expense, name: "临时项",
                                                      iconType: .emoji, iconValue: "🧪",
                                                      colorHex: "FF0000"))
        try store.saveEntry(EntryDraft(type: .expense, amountText: "1",
                                       categoryId: id,
                                       occurredAt: Fixtures.utcCal.date(year: 2024, month: 5, day: 5),
                                       expectedCurrency: .cny))
        let removal = try store.removeCategory(id: id)
        XCTAssertTrue(removal.archived)

        let snapshot = try store.exportSnapshot()
        let name = snapshot.categories.first { $0.id == id }?.name
        XCTAssertEqual(name, "临时项")
        let bytes = LedgerCSV.export(snapshot)
        let rows = parseRows(bytes)
        let entryID = snapshot.entries.first!.id
        // 行内类别列按 UUID 关联到该账单的类别名（含归档）。
        let expectedName = snapshot.categories.first {
            snapshot.entries.first { $0.id == entryID }!.categoryId == $0.id
        }!.name
        let row = rows.first { $0.count > 5 && $0[4] == expectedName }
        XCTAssertNotNil(row)
        XCTAssertEqual(row?[2], "1.00")
        XCTAssertEqual(row?[5], "")
    }

    // MARK: 精确金额

    func testExactAmountsVerbatim() {
        let c1 = EntrySnapshot(id: UUID(), type: .expense,
                               amountMinorUnits: 9_223_372_036_854_775_807,
                               categoryId: UUID(),
                               occurredAt: Fixtures.utcCal.date(year: 2024, month: 1, day: 1),
                               createdAt: Date(), note: nil)
        let c2 = EntrySnapshot(id: UUID(), type: .income,
                               amountMinorUnits: 9_007_199_254_740_993,
                               categoryId: UUID(),
                               occurredAt: Fixtures.utcCal.date(year: 2024, month: 1, day: 2),
                               createdAt: Date(), note: nil)
        let snapshot = CSVExportSnapshot(currency: .cny, entries: [c1, c2], categories: [])
        let rows = parseRows(LedgerCSV.export(snapshot))
        // 倒序：day2 在前，金额逐字精确（Int64 上限与 2^53 末位分）。
        XCTAssertEqual(cell(rows, 1, 2) ?? "", "90071992547409.93")
        XCTAssertEqual(cell(rows, 2, 2) ?? "", "92233720368547758.07")
    }

    // MARK: 中文与空备注

    func testChineseFieldsAndEmptyNote() {
        let cat = CategorySnapshot(id: UUID(), type: .expense, name: "餐饮",
                                   iconType: .emoji, iconValue: "🍜",
                                   colorHex: "FF9500", isArchived: false)
        let entry = EntrySnapshot(id: UUID(), type: .expense,
                                  amountMinorUnits: 125,
                                  categoryId: cat.id,
                                  occurredAt: Fixtures.utcCal.date(year: 2024, month: 6, day: 15, hour: 9),
                                  createdAt: Date(), note: nil)
        let snapshot = CSVExportSnapshot(currency: .cny, entries: [entry], categories: [cat])
        let rows = parseRows(LedgerCSV.export(snapshot))
        XCTAssertEqual(cell(rows, 1, 0) ?? "", "2024-06-15T09:00:00Z")
        XCTAssertEqual(cell(rows, 1, 1) ?? "", "支出")
        XCTAssertEqual(cell(rows, 1, 2) ?? "", "1.25")
        XCTAssertEqual(cell(rows, 1, 3) ?? "", "CNY")
        XCTAssertEqual(cell(rows, 1, 4) ?? "", "餐饮")
        XCTAssertEqual(cell(rows, 1, 5) ?? "", "")
    }

    // MARK: 转义

    func testCommaQuoteAndEmbeddedNewlines() {
        // (原字段, 完整预期转义后的字段字节)
        let cases: [(String, String)] = [
            ("a,b", "\"a,b\""),
            ("a\"b", "\"a\"\"b\""),
            ("a\"b,c", "\"a\"\"b,c\""),
            ("a\r", "\"a\r\""),
            ("a\n", "\"a\n\""),
            ("line1\r\nline2", "\"line1\r\nline2\""),
        ]
        for (field, expectedBytes) in cases {
            let bytes = LedgerCSV.escapeField(field)
            XCTAssertEqual(bytes, Array(expectedBytes.utf8), "字段 \(field.debugDescription)")
            // 解析回原值（嵌入的 CR/LF 与引号均保留）。
            XCTAssertEqual(parseField(bytes), field, "字段 \(field.debugDescription)")
        }
    }

    /// 前置字节 0x27 规则：`=`、`+`、`-`、`@`、带前导空白的公式、制表/回车/换行起始。
    func testPrequoteLeadingByte() {
        let cases: [(String, String)] = [
            ("=SUM(A1)", "'=SUM(A1)"),
            ("+1", "'+1"),
            ("-1", "'-1"),
            ("@ref", "'@ref"),
            ("  +1", "'  +1"), // 保留前导空白，引号在最前
            ("\t tab", "'\t tab"),
            ("\r cr", "'\r cr"),
            ("\n lf", "'\n lf"),
        ]
        for (field, expected) in cases {
            let bytes = LedgerCSV.escapeField(field)
            // 前置字节 0x27：若字段需加引号（含逗号/引号/CR/LF），则 0x27 在引号内；
            // 否则 0x27 为第一个字节。
            let firstContentByte: UInt8
            if bytes.first == 0x22 { firstContentByte = bytes[1] }
            else { firstContentByte = bytes[0] }
            XCTAssertEqual(firstContentByte, 0x27, "字段 \(field.debugDescription)")
            let parsed = parseField(bytes)
            XCTAssertEqual(parsed, expected, "字段 \(field.debugDescription)")
        }
    }

    func testNoPrequoteForPlainText() {
        // 普通文本（含前导空白但首个非空白不是公式字符）不加引号。
        let field = "  日常"
        let bytes = LedgerCSV.escapeField(field)
        XCTAssertNotEqual(bytes.first, 0x27)
        XCTAssertEqual(parseField(bytes), field)
    }

    // MARK: 导出字段端到端转义

    func testNoteEscapingEndToEnd() throws {
        let store = try Fixtures.makeStore()
        let expense = try Fixtures.expenseCat(store)
        try store.saveEntry(EntryDraft(type: .expense, amountText: "1",
                                       categoryId: expense.id,
                                       occurredAt: Fixtures.utcCal.date(year: 2024, month: 7, day: 7),
                                       note: "含,逗号和\"引号\"",
                                       expectedCurrency: .cny))
        let snapshot = try store.exportSnapshot()
        let rows = parseRows(LedgerCSV.export(snapshot))
        XCTAssertEqual(cell(rows, 1, 5) ?? "", "含,逗号和\"引号\"")
    }
}
