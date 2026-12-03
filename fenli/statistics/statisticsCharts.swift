/*
Author: wilbur
Version: 1.2
Date: 2026-12-03
Description: 绘制周期趋势、类别分布和排行，提供进入明细的入口。
*/
import SwiftUI
import SwiftData
import Charts
import LedgerCore

/// 一个有序环形扇区。图形和点击命中都使用同一角度区间。
struct SectorSegment: Identifiable {
    /// 类别 UUID（命中后按此路由明细）。
    let id: UUID
    /// 该类别当前的显示信息，含归档类别。
    let category: LedgerCategory?
    var name: String { category?.name ?? "未知类别" }
    /// Decimal 最小单位金额（当前类型，精确累计）。
    let amount: Decimal
    /// 精确占比文本（一位小数四舍五入，如 "38.0%"）。
    let shareText: String
    /// 显示颜色（由底色派生）。
    let displayColor: Color
    /// 角度域下界（度，闭）。
    let lower: Double
    /// 角度域上界（度，开；绘制）。
    let upper: Double
}

// MARK: - 柱状图

/// 时间趋势柱状图：周 7 天、月每日、年 12 月，均保留零桶。
///
/// 点柱子或下方日期金额进入相应明细。下方列表也提供零金额时段的入口。
struct StatisticsBarChart: View {
    /// 当前类型趋势桶（含零桶，键升序）。
    let buckets: [LedgerBucket]
    /// 周期（决定横轴标签）。
    let period: StatisticsPeriod
    /// 当前类型（颜色语义）。
    let type: LedgerType
    /// 桶点击路由（桶键 → 明细）。
    let onBucketTap: (Int) -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var typeColor: Color {
        AppTheme.amountColor(for: type)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Chart {
                ForEach(buckets, id: \.key) { bucket in
                    BarMark(
                        x: .value("时段", Double(bucket.key)),
                        y: .value("金额", bucket.amount / Decimal(100)))
                    .foregroundStyle(typeColor.opacity(0.9))
                    .cornerRadius(3)
                    .accessibilityLabel(Text(label(for: bucket.key)))
                }
            }
            .chartXScale(
                domain: -0.5...(Double(buckets.last?.key ?? 0) + 0.5),
                range: .plotDimension(startPadding: 4, endPadding: 4)
            )
            .chartXAxis {
                AxisMarks(values: axisKeys.map { Double($0) }) { mark in
                    AxisTick()
                    if let position = mark.as(Double.self) {
                        AxisValueLabel(label(for: Int(position)), centered: false, anchor: .top,
                                       collisionResolution: .greedy, offsetsMarks: false, orientation: .horizontal)
                    }
                }
            }
            .chartOverlay { chart in
                GeometryReader { geometry in
                    Rectangle()
                        .fill(.clear)
                        .contentShape(Rectangle())
                        .onTapGesture { location in
                            guard let frame = chart.plotFrame.map({ geometry[$0] }), frame.contains(location),
                                  let position = chart.value(atX: location.x - frame.minX, as: Double.self) else {
                                return
                            }
                            let key = Int(position.rounded())
                            if buckets.contains(where: { $0.key == key }) {
                                onBucketTap(key)
                            }
                        }
                        .accessibilityHidden(true)
                }
            }
            .frame(height: 150)
            .accessibilityLabel(barAccessibilityLabel)

            // 等效可点列表：零桶也可由此进入。
            bucketSelectionList
        }
    }

    /// 等效可点列表（与图表同桶键、同顺序）。
    private var bucketSelectionList: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(buckets, id: \.key) { bucket in
                    Button {
                        onBucketTap(bucket.key)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(label(for: bucket.key))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text(MoneySum(minorUnits: bucket.amount).formatted(locale: .current))
                                .font(.caption2)
                                .fontWeight(.semibold)
                                .foregroundStyle(typeColor)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(typeColor.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(label(for: bucket.key))，\(MoneySum(minorUnits: bucket.amount).formatted(locale: .current))")
                    .accessibilityHint("查看该时段账单")
                }
            }
            .padding(.horizontal, 2)
        }
    }

    /// 横轴显示有代表性的日期和月份。较大字号进一步减少刻度。
    private var axisKeys: [Int] {
        let isLargeText = dynamicTypeSize.isAccessibilitySize
        switch period {
        case .week:
            return isLargeText ? [0, 2, 4, 6] : Array(0..<7)
        case .month:
            return isLargeText ? [0, 9, 19, 26] : [0, 4, 9, 14, 19, 24]
        case .year:
            return isLargeText ? [0, 3, 6, 9] : [0, 2, 4, 6, 8, 10]
        }
    }

    private func label(for key: Int) -> String {
        switch period {
        case .week:
            let names = ["一", "二", "三", "四", "五", "六", "日"]
            return names.indices.contains(key) ? names[key] : "?"
        case .month:
            return "\(key + 1)"
        case .year:
            return "\(key + 1)月"
        }
    }

    /// VoiceOver 等效文本。
    private var barAccessibilityLabel: String {
        let total = buckets.reduce(Decimal(0)) { $0 + $1.amount }
        return "\(type.displayName)时间趋势，共 \(buckets.count) 个时段，合计 \(MoneySum(minorUnits: total).formatted(locale: .current))"
    }
}

// MARK: - 环形图

/// 类别分布环形图：`SectorMark` 绘制与点击命中共用同一份 `SectorSegment` 角度域。
///
/// 零总额显示空状态。仅实绘环带内的可见扇区接受点击（`chartAngleSelection` +
/// 角度域判定）；边界重合的正金额类别从图形命中移除，但排行仍按 UUID 可点。
struct StatisticsDonutChart: View {
    let segments: [SectorSegment]
    /// 当前类型总额（Decimal 最小单位；零则空状态）。
    let total: Decimal
    /// 扇区命中路由（类别 UUID → 明细）。
    let onCategoryTap: (UUID) -> Void

    var body: some View {
        if total <= 0 {
            VStack(spacing: 12) {
                Image(systemName: "chart.pie")
                    .font(.system(size: 40))
                    .foregroundStyle(.secondary)
                Text("本周期没有\(segmentsCountText)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 180)
        } else {
            Chart(segments.filter { $0.upper > $0.lower }) { segment in
                SectorMark(
                    angle: .value("角度", segment.upper - segment.lower),
                    innerRadius: .ratio(0.6),
                    outerRadius: .ratio(1))
                .foregroundStyle(segment.displayColor)
            }
            .chartLegend(.hidden)
            // 环形命中：plotFrame 空间 tap + atan2 角度 + 环带半径 [0.6r, r)。
            .chartOverlay { proxy in
                GeometryReader { geo in
                    let anchor = proxy.plotFrame
                    Rectangle()
                        .fill(.clear)
                        .contentShape(Rectangle())
                        .onTapGesture { location in
                            guard let anchor else { return }
                            let frame = geo[anchor]
                            guard frame.width > 0, frame.height > 0 else { return }
                            let cx = frame.midX
                            let cy = frame.midY
                            let dx = location.x - cx
                            let dy = location.y - cy
                            let r = min(frame.width, frame.height) / 2
                            let distance = sqrt(dx * dx + dy * dy)
                            // 仅实绘环带内接受点击：[0.6r, r)。
                            guard distance >= 0.6 * r, distance < r else { return }
                            // 从顶部顺时针角度（度）：atan2(dx, -dy)。
                            var angle = atan2(dx, -dy) * 180 / .pi
                            if angle < 0 { angle += 360 }
                            if let id = segmentID(forAngle: angle) {
                                onCategoryTap(id)
                            }
                        }
                }
            }
            .frame(height: 200)
            .accessibilityLabel(donutAccessibilityLabel)
            .accessibilityIdentifier("categoryDonutChart")
        }
    }

    private var segmentsCountText: String { "类别数据" }

    private func segmentID(forAngle angle: Double) -> UUID? {
        segments.first { angle >= $0.lower && angle < $0.upper }?.id
    }

    private var donutAccessibilityLabel: String {
        segments
            .filter { $0.amount > 0 }
            .map { "\($0.name) \($0.shareText)" }
            .joined(separator: "，")
    }
}

// MARK: - 类别排行

/// 类别金额排行：从高到低，每行显示图标、名称、精确金额与占比，按 UUID 路由明细。
///
/// 每个类别（含归档与图形命中被移除的极小份额）都有可点入口，构成 VoiceOver 等效路径。
struct CategoryRankingView: View {
    let segments: [SectorSegment]
    let currency: LedgerCurrency
    let type: LedgerType
    let onCategoryTap: (UUID) -> Void

    var body: some View {
        if segments.isEmpty {
            Text("本周期没有类别数据")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 8)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(segments) { seg in
                    Button {
                        onCategoryTap(seg.id)
                    } label: {
                        HStack(spacing: 10) {
                            CategoryIcon(category: seg.category, size: 32)
                            Text(seg.name)
                                .font(.subheadline)
                                .fontWeight(.medium)
                                .lineLimit(1)
                            Spacer()
                            Text(seg.shareText)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            Text(MoneySum(minorUnits: seg.amount).displayed(currency: currency, locale: .current))
                                .font(.subheadline)
                                .fontWeight(.semibold)
                                .foregroundStyle(AppTheme.amountColor(for: type))
                                .monospacedDigit()
                        }
                        .padding(.vertical, 7)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(seg.name)，\(MoneySum(minorUnits: seg.amount).displayed(currency: currency, locale: .current))，占比 \(seg.shareText)")
                    .accessibilityHint("查看该类别账单")
                }
            }
        }
    }
}
