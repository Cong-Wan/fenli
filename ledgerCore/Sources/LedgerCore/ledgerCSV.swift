/*
Author: wilbur
Version: 1.0
Date: 2026-12-03
Description: 生成全库导出的 CSV 字节并按表格规则转义字段。
*/
import Foundation

/// CSV 导出值快照：在同一 Store 调用中捕获的已提交货币、全部账单与完整类别映射（含归档）。
public struct CSVExportSnapshot: Sendable, Equatable {
    /// 快照建立时的账本货币代码（如 "CNY"）。
    public let currency: LedgerCurrency
    /// 全部已提交账单（含两类记账）。
    public let entries: [EntrySnapshot]
    /// 完整类别映射（含归档），用于按 UUID 显示当前名称。
    public let categories: [CategorySnapshot]

    public init(currency: LedgerCurrency,
                entries: [EntrySnapshot],
                categories: [CategorySnapshot]) {
        self.currency = currency
        self.entries = entries
        self.categories = categories
    }
}

// MARK: - 纯编码

public enum LedgerCSV {
    /// 六列固定表头：日期、类型、金额、货币、类别、备注。
    public static let header = "日期,类型,金额,货币,类别,备注"

    /// 表头字节序（UTF-8，便于逐字节断言）。
    static let headerBytes: [UInt8] = Array(header.utf8)

    /// 导出 UTF-8 字节序：带 BOM 的 CSV 文本（空库仍有表头）。
    public static func export(_ snapshot: CSVExportSnapshot) -> [UInt8] {
        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.timeZone = TimeZone(identifier: "UTC")
        // RFC 3339：末尾附加固定字面量 `Z`（UTC），时间主体用 `yyyy-MM-dd'T'HH:mm:ss`。
        dateFormatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss" + "\'Z'"
        dateFormatter.calendar = Calendar(identifier: .gregorian)

        var bytes: [UInt8] = [0xEF, 0xBB, 0xBF]
        bytes.append(contentsOf: headerBytes)
        bytes.append(contentsOf: [0x0D, 0x0A])
        let ordered = sortedEntries(snapshot.entries)
        let categoryNames: [UUID: String] = Dictionary(uniqueKeysWithValues:
            snapshot.categories.map { ($0.id, $0.name) })
        for entry in ordered {
            let date = dateFormatter.string(from: entry.occurredAt)
            let type = entry.type == .income ? "收入" : "支出"
            let amount = Money(minorUnits: entry.amountMinorUnits).formatted(locale: Locale(identifier: "en_US_POSIX"))
            let currency = snapshot.currency.rawValue
            let category = categoryNames[entry.categoryId] ?? ""
            let note = entry.note ?? ""
            bytes.append(contentsOf: escapeField(date))
            bytes.append(0x2C)
            bytes.append(contentsOf: escapeField(type))
            bytes.append(0x2C)
            bytes.append(contentsOf: escapeField(amount))
            bytes.append(0x2C)
            bytes.append(contentsOf: escapeField(currency))
            bytes.append(0x2C)
            bytes.append(contentsOf: escapeField(category))
            bytes.append(0x2C)
            bytes.append(contentsOf: escapeField(note))
            bytes.append(contentsOf: [0x0D, 0x0A])
        }
        return bytes
    }

    /// 快照排序：`occurredAt` 降序，相同时间键按 `createdAt` 降序、UUID 字符串升序。
    public static func sortedEntries(_ entries: [EntrySnapshot]) -> [EntrySnapshot] {
        entries.sorted { a, b in
            if a.occurredAt != b.occurredAt { return a.occurredAt > b.occurredAt }
            if a.createdAt != b.createdAt { return a.createdAt > b.createdAt }
            return a.id.uuidString < b.id.uuidString
        }
    }

    /// CSV 字段转义（UTF-8 字节）：
    ///
    /// - 类别与备注若首个非空白字符是 `=`、`+`、`-`、`@`，或第一个标量是
    ///   制表、回车、换行，则先添加一个 ASCII 单引号（`0x27`），保留原前导空白；
    /// - 含逗号、双引号、回车或换行的字段用双引号包裹，内部双引号加倍。
    static func escapeField(_ field: String) -> [UInt8] {
        var output = field
        if needsPrequote(field) {
            output = "'" + field
        }
        let needsQuotes = output.unicodeScalars.contains {
            $0 == "," || $0 == "\"" || $0 == "\r" || $0 == "\n"
        }
        guard needsQuotes else { return Array(output.utf8) }
        // 双引号包裹，内部双引号加倍。
        var bytes: [UInt8] = [0x22]
        for byte in output.utf8 {
            if byte == 0x22 { bytes.append(0x22) }
            bytes.append(byte)
        }
        bytes.append(0x22)
        return bytes
    }

    /// 首字符规则（技术方案第 6 节）：首个非空白是 `=`、`+`、`-`、`@`，
    /// 或第一个标量是制表、回车、换行。
    static func needsPrequote(_ field: String) -> Bool {
        // 按标量识别首字符，避免 `\r\n` 被合并为单 `Character` 时漏判。
        if let first = field.unicodeScalars.first,
           first == "\t" || first == "\r" || first == "\n" {
            return true
        }
        let firstNonSpace = field.first { !$0.isWhitespace }
        guard let firstNonSpace else { return false }
        return firstNonSpace == "=" || firstNonSpace == "+" || firstNonSpace == "-" || firstNonSpace == "@"
    }
}
