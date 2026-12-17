/*
Author: wilbur
Version: 1.5
Date: 2026-12-17
Description: 绘制带折线与金额标注的自适应趋势图、带外引线标注的类别环形图和排行。
*/
import SwiftUI
import SwiftData
import UIKit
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

/// 柱图在给定宽度下的几何：时段宽度、柱宽、横轴刻度与金额标注范围。
private struct barChartLayout {
    /// 单个时段的宽度（卡片宽度 / 时段数）。
    let slotWidth: CGFloat
    /// 柱宽。
    let barWidth: CGFloat
    /// 柱顶圆角。
    let cornerRadius: CGFloat
    /// 横轴刻度（桶键）。
    let ticks: [Double]
    /// 是否标注每个非零时段（否则只标注峰值）。
    let labelsAllNonZero: Bool
    /// 逐时段标注时的标注宽度（与时段等宽，相邻标注不重叠）。
    let annotationWidth: CGFloat
}

// MARK: - 柱状图

/// 时间趋势柱状图：周 7 天、月每日、年 12 月，均保留零桶。
///
/// 全部时段等分卡片宽度，不横向滚动；柱宽随时段宽度自适应，零金额时段保留
/// 基线短柱。柱体上叠加折线与数据点，金额标注在数据点上方：每个时段宽度
/// 放得下时逐时段标注，否则只标注峰值。点击柱体、折线区域或横轴标签进入
/// 相应明细。
struct StatisticsBarChart: View {
    /// 当前类型趋势桶（含零桶，键升序）。
    let buckets: [LedgerBucket]
    /// 周期（决定横轴标签）。
    let period: StatisticsPeriod
    /// 当前类型（颜色语义）。
    let type: LedgerType
    /// 当前币种（金额标注符号）。
    let currency: LedgerCurrency
    /// 桶点击路由（桶键 → 明细）。
    let onBucketTap: (Int) -> Void

    @ScaledMetric(relativeTo: .caption2) private var labelFontSize: CGFloat = 11

    /// 图表总高度（含横轴标签）。
    private static let chartHeight: CGFloat = 196
    /// 柱宽占时段宽度的比例。
    private static let barWidthRatio: CGFloat = 0.68
    /// 柱宽上限（时段少时避免柱子过宽）。
    private static let maxBarWidth: CGFloat = 38

    private var typeColor: Color {
        AppTheme.amountColor(for: type)
    }

    private var maxAmount: Decimal {
        buckets.map(\.amount).max() ?? 0
    }

    /// 峰值桶（并列取最早时段；全零时为 nil）。
    private var peakBucket: LedgerBucket? {
        guard maxAmount > 0 else { return nil }
        return buckets.first { $0.amount == maxAmount }
    }

    /// 横轴标签占用的高度。
    private var axisLabelHeight: CGFloat {
        labelFontSize * 1.5 + 6
    }

    /// 绘图区高度。
    private var plotHeight: CGFloat {
        max(Self.chartHeight - axisLabelHeight, 1)
    }

    /// 纵轴上界：为数据点上方的金额标注预留高度。
    private var yAxisUpper: Double {
        guard maxAmount > 0 else { return 1 }
        let peak = NSDecimalNumber(decimal: maxAmount).doubleValue / 100
        let labelSpace = min(0.5, (Double(labelFontSize) * 1.4 + 8) / Double(plotHeight))
        return peak / (1 - labelSpace)
    }

    /// 标注缩放下限：缩放后字号不低于 8pt。
    private var minimumLabelScale: CGFloat {
        min(1, 8 / max(labelFontSize, 1))
    }

    var body: some View {
        GeometryReader { proxy in
            let layout = makeLayout(width: proxy.size.width)
            Chart {
                ForEach(buckets, id: \.key) { bucket in
                    BarMark(
                        x: .value("时段", Double(bucket.key)),
                        y: .value("金额", plottedAmount(bucket.amount)),
                        width: .fixed(layout.barWidth))
                    .foregroundStyle(barFill(for: bucket.amount))
                    .cornerRadius(layout.cornerRadius)
                }
                ForEach(buckets, id: \.key) { bucket in
                    LineMark(
                        x: .value("时段", Double(bucket.key)),
                        y: .value("金额", plottedAmount(bucket.amount)))
                    .foregroundStyle(typeColor)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                }
                ForEach(buckets, id: \.key) { bucket in
                    PointMark(
                        x: .value("时段", Double(bucket.key)),
                        y: .value("金额", plottedAmount(bucket.amount)))
                    .symbol {
                        Circle()
                            .fill(typeColor)
                            .frame(width: 5, height: 5)
                    }
                    .annotation(position: .top, spacing: 2,
                                overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        if showsAmountLabel(for: bucket, layout: layout) {
                            amountLabel(for: bucket, layout: layout)
                        }
                    }
                }
            }
            .chartXScale(
                domain: -0.5...(Double(buckets.last?.key ?? 0) + 0.5),
                range: .plotDimension(startPadding: 0, endPadding: 0))
            .chartYScale(domain: 0...yAxisUpper)
            .chartYAxis {
                AxisMarks(position: .leading) { _ in
                    AxisGridLine()
                        .foregroundStyle(.secondary.opacity(0.2))
                }
            }
            .chartXAxis {
                AxisMarks(values: layout.ticks) { value in
                    AxisValueLabel {
                        if let key = value.as(Double.self) {
                            Text(label(for: Int(key)))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            // 柱体与横轴标签共用同一命中：按横坐标落点换算时段。
            .chartOverlay { chart in
                GeometryReader { geometry in
                    Rectangle()
                        .fill(.clear)
                        .contentShape(Rectangle())
                        .onTapGesture { location in
                            guard !buckets.isEmpty,
                                  let frame = chart.plotFrame.map({ geometry[$0] }) else { return }
                            let slot = Int(((location.x - frame.minX) / layout.slotWidth).rounded(.down))
                            let index = min(max(slot, 0), buckets.count - 1)
                            onBucketTap(buckets[index].key)
                        }
                        .accessibilityHidden(true)
                }
            }
            .accessibilityRepresentation {
                VStack {
                    Text(barAccessibilityLabel)
                    ForEach(buckets, id: \.key) { bucket in
                        Button {
                            onBucketTap(bucket.key)
                        } label: {
                            Text("\(accessibilityLabel(for: bucket.key))，金额 \(MoneySum(minorUnits: bucket.amount).displayed(currency: currency, locale: .current))")
                        }
                        .accessibilityHint("查看该时段账单")
                    }
                }
            }
        }
        .frame(height: Self.chartHeight)
        .overlay {
            if maxAmount <= 0 {
                Text("本周期暂无\(type.displayName)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: 布局

    /// 给定卡片宽度下的柱图几何。
    private func makeLayout(width: CGFloat) -> barChartLayout {
        let slotWidth = max(width / CGFloat(max(buckets.count, 1)), 1)
        let barWidth = min(max(slotWidth * Self.barWidthRatio, 2), Self.maxBarWidth)
        return barChartLayout(
            slotWidth: slotWidth,
            barWidth: barWidth,
            cornerRadius: min(6, barWidth / 2),
            ticks: axisTicks(slotWidth: slotWidth),
            labelsAllNonZero: allAmountLabelsFit(slotWidth: slotWidth),
            annotationWidth: max(slotWidth - 2, 1))
    }

    /// 每个非零时段的金额标注缩进本时段宽度后字号仍不低于下限时为 true。
    private func allAmountLabelsFit(slotWidth: CGFloat) -> Bool {
        let font = UIFont.monospacedDigitSystemFont(ofSize: labelFontSize, weight: .medium)
        let available = max(slotWidth - 6, 1)
        var hasLabel = false
        for bucket in buckets where bucket.amount > 0 {
            let width = (slotCurrencyText(bucket.amount) as NSString).size(withAttributes: [.font: font]).width
            if width * minimumLabelScale > available { return false }
            hasLabel = true
        }
        return hasLabel
    }

    /// 横轴刻度：标签放不下时按最小间隔抽稀；月周期固定取 1、5、10…25 日与月末。
    private func axisTicks(slotWidth: CGFloat) -> [Double] {
        let count = buckets.count
        guard count > 0 else { return [] }
        let font = UIFont.systemFont(ofSize: labelFontSize)
        let widths = Dictionary(uniqueKeysWithValues: buckets.map { bucket in
            (bucket.key, (label(for: bucket.key) as NSString).size(withAttributes: [.font: font]).width)
        })
        let labelWidth = widths.values.max() ?? 0
        let minStep = max(1, Int(ceil((labelWidth + 4) / max(slotWidth, 1))))
        var days: [Int] = []
        if period == .month, minStep <= 5 {
            days = [1, 5, 10, 15, 20, 25, count].filter { $0 <= count }
        } else {
            days = Array(stride(from: 1, through: count, by: minStep))
            if let last = days.last, count - last >= minStep {
                days.append(count)
            }
        }
        var kept: [Int] = []
        for day in days where kept.last.map({ day - $0 >= minStep }) ?? true {
            kept.append(day)
        }
        // 首尾标签宽于所在时段时会被图表边缘裁切，直接去掉。
        if let last = kept.last, last < count, (widths[last - 1] ?? 0) > slotWidth {
            kept.removeLast()
        }
        if let first = kept.first, (widths[first - 1] ?? 0) > slotWidth {
            kept.removeFirst()
        }
        return kept.map { Double($0 - 1) }
    }

    // MARK: 柱体

    /// 绘图高度：零金额时段保留 2pt 基线短柱，其余按主要单位取值。
    private func plottedAmount(_ amount: Decimal) -> Double {
        guard amount > 0 else { return yAxisUpper * 2 / Double(plotHeight) }
        return NSDecimalNumber(decimal: amount).doubleValue / 100
    }

    /// 柱体填充：非零时段为语义色浅色纵向渐变（让折线保持前景），零金额时段为灰色短柱。
    private func barFill(for amount: Decimal) -> AnyShapeStyle {
        guard amount > 0 else { return AnyShapeStyle(Color.secondary.opacity(0.25)) }
        return AnyShapeStyle(LinearGradient(colors: [typeColor.opacity(0.5), typeColor.opacity(0.22)],
                                            startPoint: .top, endPoint: .bottom))
    }

    /// 是否在该数据点上方标注金额：时段宽度足够时标注全部非零时段，否则只标注峰值。
    private func showsAmountLabel(for bucket: LedgerBucket, layout: barChartLayout) -> Bool {
        guard bucket.amount > 0 else { return false }
        return layout.labelsAllNonZero || bucket.key == peakBucket?.key
    }

    private func amountLabel(for bucket: LedgerBucket, layout: barChartLayout) -> some View {
        Text(layout.labelsAllNonZero ? slotCurrencyText(bucket.amount) : compactCurrencyText(bucket.amount))
            .font(.caption2.weight(.medium))
            .monospacedDigit()
            .foregroundStyle(typeColor)
            .lineLimit(1)
            .minimumScaleFactor(minimumLabelScale)
            .padding(.horizontal, 2)
            .background(.background.opacity(0.9), in: RoundedRectangle(cornerRadius: 3))
            .frame(width: layout.labelsAllNonZero ? layout.annotationWidth : nil)
    }

    // MARK: 文本

    /// 峰值标注用的金额文本：币种符号 + 数值，整数值省略小数部分。
    private func compactCurrencyText(_ amount: Decimal) -> String {
        let text = MoneySum(minorUnits: amount).formatted(locale: .current)
        let separator = Locale.current.decimalSeparator.flatMap { $0.isEmpty ? nil : $0 } ?? "."
        let fraction = separator + "00"
        let number = text.hasSuffix(fraction) ? String(text.dropLast(fraction.count)) : text
        return currency.symbol + number
    }

    /// 逐时段标注用的金额文本：去掉小数末尾的零；满一万元改用“万”，限制标注宽度。
    private func slotCurrencyText(_ amount: Decimal) -> String {
        let number = NSDecimalNumber(decimal: amount).doubleValue / 100
        guard number >= 10000 else {
            let separator = Locale.current.decimalSeparator.flatMap { $0.isEmpty ? nil : $0 } ?? "."
            var text = compactCurrencyText(amount)
            guard text.contains(separator) else { return text }
            while text.hasSuffix("0") { text.removeLast() }
            if text.hasSuffix(separator) { text.removeLast() }
            return text
        }
        let wan = number / 10000
        let fractionDigits = wan >= 1000 ? 0 : (wan >= 100 ? 1 : 2)
        let text = wan.formatted(.number.precision(.fractionLength(fractionDigits)))
        return currency.symbol + text + "万"
    }

    private func label(for key: Int) -> String {
        switch period {
        case .week:
            let names = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]
            return names.indices.contains(key) ? names[key] : "?"
        case .month:
            return "\(key + 1)"
        case .year:
            return "\(key + 1)"
        }
    }

    private func accessibilityLabel(for key: Int) -> String {
        switch period {
        case .week: label(for: key)
        case .month: "\(key + 1)日"
        case .year: "\(key + 1)月"
        }
    }

    /// VoiceOver 等效文本。
    private var barAccessibilityLabel: String {
        let total = buckets.reduce(Decimal(0)) { $0 + $1.amount }
        return "\(type.displayName)时间趋势，共 \(buckets.count) 个时段，合计 \(MoneySum(minorUnits: total).displayed(currency: currency, locale: .current))"
    }
}

// MARK: - 环形图

/// 类别分布环形图：手工绘制环带、外引线与类别名称标注。
///
/// 引线从扇区中点沿径向引出，折到环带两侧放置类别名称；占比过小
/// （不足 4%，最大类别除外）或超出数量上限的类别不引线，避免拥挤，
/// 完整金额与占比见下方类别排行。环带内（含 12pt 外扩容差）点击按角度
/// 命中进入明细。
struct StatisticsDonutChart: View {
    let segments: [SectorSegment]
    /// 当前类型总额（Decimal 最小单位；零则空状态）。
    let total: Decimal
    /// 扇区命中路由（类别 UUID → 明细）。
    let onCategoryTap: (UUID) -> Void

    @ScaledMetric(relativeTo: .caption2) private var calloutHeight: CGFloat = 16

    /// 图表高度（含上下引线标注空间）。
    private static let chartHeight: CGFloat = 250

    var body: some View {
        if total <= 0 {
            VStack(spacing: 12) {
                Image(systemName: "chart.pie")
                    .font(.system(size: 40))
                    .foregroundStyle(.secondary)
                Text("本周期没有类别数据")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 180)
        } else {
            GeometryReader { geo in
                let layout = donutLayout(size: geo.size)
                ZStack {
                    ForEach(layout.sectors) { segment in
                        donutSectorShape(
                            center: layout.center,
                            innerRadius: layout.innerRadius,
                            outerRadius: layout.outerRadius,
                            startAngle: segment.lower,
                            endAngle: segment.upper)
                        .fill(segment.displayColor)
                    }
                    ForEach(layout.callouts) { callout in
                        donutCalloutView(callout)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .contentShape(Rectangle())
                .onTapGesture { location in
                    if let id = layout.hitSegmentId(at: location) {
                        onCategoryTap(id)
                    }
                }
            }
            .frame(height: Self.chartHeight)
            .accessibilityElement()
            .accessibilityLabel(donutAccessibilityLabel)
            .accessibilityIdentifier("categoryDonutChart")
        }
    }

    // MARK: 布局与标注

    private func donutLayout(size: CGSize) -> donutChartLayout {
        donutChartLayout(
            size: size,
            segments: segments.filter { $0.upper > $0.lower },
            total: total,
            slotHeight: calloutHeight)
    }

    /// 单条引线标注：折线 + 类别名称（名称向边缘对齐，超宽截断）。
    @ViewBuilder
    private func donutCalloutView(_ callout: donutCallout) -> some View {
        calloutLineShape(points: callout.linePoints)
            .stroke(callout.color, style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
        Text(callout.text)
            .font(.caption2.weight(.medium))
            .foregroundStyle(.primary)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(width: callout.textWidth, height: callout.slotHeight,
                   alignment: callout.isRightSide ? .leading : .trailing)
            .position(x: callout.isRightSide
                      ? callout.textStartX + callout.textWidth / 2
                      : callout.textStartX - callout.textWidth / 2,
                      y: callout.textY)
    }

    private var donutAccessibilityLabel: String {
        segments
            .filter { $0.amount > 0 }
            .map { "\($0.name) \($0.shareText)" }
            .joined(separator: "，")
    }
}

/// 环形区段（角度 0 = 顶部，顺时针为正）。
private struct donutSectorShape: Shape {
    let center: CGPoint
    let innerRadius: CGFloat
    let outerRadius: CGFloat
    /// 起始角（度，含）。
    let startAngle: Double
    /// 结束角（度，不含）。
    let endAngle: Double

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard outerRadius > innerRadius, endAngle > startAngle else { return path }
        func point(_ angle: Double, _ radius: CGFloat) -> CGPoint {
            let radian = angle * .pi / 180
            return CGPoint(x: center.x + radius * sin(radian),
                           y: center.y - radius * cos(radian))
        }
        path.move(to: point(startAngle, innerRadius))
        // SwiftUI 路径在屏幕坐标下的顺时针方向与数学角度相反。
        path.addArc(center: center, radius: innerRadius,
                    startAngle: .degrees(startAngle - 90), endAngle: .degrees(endAngle - 90),
                    clockwise: false)
        path.addLine(to: point(endAngle, outerRadius))
        path.addArc(center: center, radius: outerRadius,
                    startAngle: .degrees(endAngle - 90), endAngle: .degrees(startAngle - 90),
                    clockwise: true)
        path.closeSubpath()
        return path
    }
}

/// 引线折线。
private struct calloutLineShape: Shape {
    let points: [CGPoint]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)
        for point in points.dropFirst() {
            path.addLine(to: point)
        }
        return path
    }
}

/// 单条引线标注的几何。
private struct donutCallout: Identifiable {
    let id: UUID
    /// 类别名称。
    let text: String
    /// 引线与关联色。
    let color: Color
    /// 引线折点（环边 → 径向肘点 → 标注引线 → 文本起点）。
    let linePoints: [CGPoint]
    /// 文本起点 X（右侧向右延伸、左侧向左延伸）。
    let textStartX: CGFloat
    /// 文本中心 Y（碰撞避让后）。
    let textY: CGFloat
    /// 文本可用宽度（超出截断）。
    let textWidth: CGFloat
    /// 文本行高。
    let slotHeight: CGFloat
    let isRightSide: Bool
}

/// 环形图布局（角度 0 = 顶部，顺时针为正）：环带几何、引线标注与命中检测。
private struct donutChartLayout {
    let center: CGPoint
    let innerRadius: CGFloat
    let outerRadius: CGFloat
    let sectors: [SectorSegment]
    let callouts: [donutCallout]

    /// 引线门槛：占比不低于该值的类别才引线（最大类别兜底）。
    private static let shareThreshold = Decimal(4) / Decimal(100)
    /// 引线标注数量上限。
    private static let calloutLimit = 10

    init(size: CGSize, segments: [SectorSegment], total: Decimal, slotHeight: CGFloat) {
        let width = max(size.width, 1)
        let height = max(size.height, 1)
        // 左右预留引线与名称宽度，上下留少量边距。
        let outerRadius = min(width / 2 - 88, height / 2 - 14)
        let center = CGPoint(x: width / 2, y: height / 2)
        self.center = center
        self.outerRadius = max(outerRadius, 1)
        self.innerRadius = max(outerRadius * 0.62, 1)
        self.sectors = segments
        self.callouts = Self.makeCallouts(
            segments: segments,
            total: total,
            center: center,
            outerRadius: self.outerRadius,
            width: width,
            height: height,
            slotHeight: slotHeight)
    }

    /// 环带命中（含 12pt 外扩容差）：按顶部顺时针角度找所属区段。
    func hitSegmentId(at point: CGPoint) -> UUID? {
        let dx = point.x - center.x
        let dy = point.y - center.y
        let distance = hypot(dx, dy)
        guard distance >= innerRadius, distance <= outerRadius + 12 else { return nil }
        var angle = atan2(dx, -dy) * 180 / .pi
        if angle < 0 { angle += 360 }
        return sectors.first { angle >= $0.lower && angle < $0.upper }?.id
    }

    // MARK: 引线计算

    private static func makeCallouts(segments: [SectorSegment],
                                     total: Decimal,
                                     center: CGPoint,
                                     outerRadius: CGFloat,
                                     width: CGFloat,
                                     height: CGFloat,
                                     slotHeight: CGFloat) -> [donutCallout] {
        guard total > 0, !segments.isEmpty else { return [] }
        var candidates = segments.filter { $0.amount / total >= shareThreshold }
        if candidates.isEmpty, let largest = segments.max(by: { $0.amount < $1.amount }) {
            candidates = [largest]
        }
        candidates.sort { $0.amount > $1.amount }

        let slotHeight = max(1, slotHeight)
        let verticalMargin: CGFloat = 8
        let minY = verticalMargin + slotHeight / 2
        let maxY = max(minY, height - verticalMargin - slotHeight / 2)
        let sideLimit = max(1, Int((maxY - minY) / slotHeight) + 1)
        var leftCount = 0
        var rightCount = 0
        var selected: [SectorSegment] = []
        for segment in candidates {
            let isRight = sin((segment.lower + segment.upper) * .pi / 360) >= 0
            if isRight {
                guard rightCount < sideLimit else { continue }
                rightCount += 1
            } else {
                guard leftCount < sideLimit else { continue }
                leftCount += 1
            }
            selected.append(segment)
            if selected.count == calloutLimit { break }
        }
        guard !selected.isEmpty else { return [] }

        // 首步：每条引线的肘点与目标文本位置。
        struct draft {
            let segment: SectorSegment
            let anchor: CGPoint
            let elbow: CGPoint
            let isRightSide: Bool
            let lineX: CGFloat
            var textY: CGFloat
        }
        var drafts: [draft] = selected.map { segment in
            let midAngle = (segment.lower + segment.upper) / 2
            let radian = midAngle * .pi / 180
            let dirX = sin(radian)
            let dirY = -cos(radian)
            let anchor = CGPoint(x: center.x + outerRadius * dirX,
                                 y: center.y + outerRadius * dirY)
            let elbow = CGPoint(x: center.x + (outerRadius + 10) * dirX,
                                y: center.y + (outerRadius + 10) * dirY)
            let isRightSide = dirX >= 0
            let side = isRightSide ? CGFloat(1) : CGFloat(-1)
            let lineX = center.x + side * (outerRadius + 12)
            let desiredY = min(max(elbow.y, minY), maxY)
            return draft(segment: segment, anchor: anchor, elbow: elbow,
                         isRightSide: isRightSide, lineX: lineX, textY: desiredY)
        }

        // 碰撞避让：左右分别按目标 Y 排序，自上而下推挤，再自下而上回推。
        for isRight in [true, false] {
            var group = drafts.filter { $0.isRightSide == isRight }.sorted { $0.textY < $1.textY }
            guard !group.isEmpty else { continue }
            for index in 1..<group.count {
                let above = group[index - 1].textY + slotHeight
                if group[index].textY < above {
                    group[index].textY = above
                }
            }
            if let last = group.last, last.textY > maxY {
                group[group.count - 1].textY = maxY
                for index in stride(from: group.count - 2, through: 0, by: -1) {
                    let below = group[index + 1].textY - slotHeight
                    if group[index].textY > below {
                        group[index].textY = below
                    }
                }
                group[0].textY = max(group[0].textY, minY)
            }
            for member in group {
                if let position = drafts.firstIndex(where: { $0.segment.id == member.segment.id }) {
                    drafts[position].textY = member.textY
                }
            }
        }

        return drafts.map { draft in
            let side: CGFloat = draft.isRightSide ? 1 : -1
            let textStartX = draft.lineX + side * 6
            let textWidth = draft.isRightSide
                ? max(width - 6 - textStartX, 10)
                : max(textStartX - 6, 10)
            return donutCallout(
                id: draft.segment.id,
                text: draft.segment.name,
                color: draft.segment.displayColor,
                linePoints: [
                    draft.anchor,
                    draft.elbow,
                    CGPoint(x: draft.lineX, y: draft.textY),
                    CGPoint(x: textStartX, y: draft.textY)
                ],
                textStartX: textStartX,
                textY: draft.textY,
                textWidth: textWidth,
                slotHeight: slotHeight,
                isRightSide: draft.isRightSide)
        }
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
