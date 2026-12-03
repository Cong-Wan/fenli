/*
Author: wilbur
Version: 1.1
Date: 2026-12-03
Description: 展示账单的类别、备注和金额，支持整行点击。
*/
import SwiftUI
import LedgerCore

/// 账单行：左侧类别图标，中间类别名 + 备注（次级），右侧带符号金额。
///
/// 金额以两位小数精确显示，支出和收入使用不同蓝色及正负号。
struct EntryRowView: View {
    let entry: LedgerEntry
    let category: LedgerCategory?
    let currency: LedgerCurrency

    var body: some View {
        HStack(spacing: 12) {
            CategoryIcon(category: category)
            VStack(alignment: .leading, spacing: 2) {
                Text(category?.name ?? "未知类别")
                    .font(.body)
                    .fontWeight(.medium)
                    .lineLimit(1)
                if let note = entry.note, !note.isEmpty {
                    Text(note)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(amountText)
                .font(.body)
                .fontWeight(.semibold)
                .foregroundStyle(amountColor)
                .monospacedDigit()
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
    }

    /// 带符号金额文本（支出 `-¥xx.xx`，收入 `+¥xx.xx`）。
    private var amountText: String {
        Money(minorUnits: entry.amountMinorUnits)
            .displayed(currency: currency,
                       signed: entry.type,
                       locale: .current)
    }

    private var amountColor: Color {
        AppTheme.amountColor(for: entry.type)
    }

    private var accessibilityText: String {
        let cat = category?.name ?? "未知类别"
        let note = (entry.note?.isEmpty == false) ? "，\(entry.note!)" : ""
        let type = entry.type == .expense ? "支出" : "收入"
        return "\(cat)\(note)，\(type) \(amountText)"
    }
}
