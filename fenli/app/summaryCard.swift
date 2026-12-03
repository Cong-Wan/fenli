/*
Author: wilbur
Version: 1.0
Date: 2026-12-03
Description: 展示账单和统计页的收支摘要卡片。
*/
import SwiftUI

/// 共享总览卡片：蓝色渐变底、白色文字，用于账单与统计页的收支汇总。
struct SummaryCard: View {
    /// 主标题（如“本月支出”）。
    let title: String
    /// 主金额文本。
    let amount: String
    /// 可选副标题。
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.9))
            Text(amount)
                .font(.system(size: 34, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
            if let subtitle {
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.85))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(
            LinearGradient(colors: [AppTheme.cardTop, AppTheme.cardBottom],
                           startPoint: .topLeading,
                           endPoint: .bottomTrailing)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
