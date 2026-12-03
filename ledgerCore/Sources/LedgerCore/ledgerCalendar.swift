/*
Author: wilbur
Version: 1.1
Date: 2026-12-03
Description: 定义自然周期、夏令时分桶和日期导航规则。
*/
import Foundation

/// 共享日历：固定 Gregorian、周一为首日、首周至少 4 天，时区随设备。
///
/// 技术方案规定固定 Gregorian 保证自然年、周一至周日和公历闰日与 PRD 一致；
/// 即使系统偏好为非 Gregorian 日历，所有周期计算都显式使用该日历。
public struct LedgerCalendar: Sendable, Equatable {
    /// 设备时区下的共享 Gregorian 日历。
    public static func device(_ timeZone: TimeZone = .current) -> LedgerCalendar {
        LedgerCalendar(timeZone: timeZone)
    }

    public let calendar: Calendar
    public let timeZone: TimeZone

    public init(timeZone: TimeZone = .current) {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2
        cal.minimumDaysInFirstWeek = 4
        cal.timeZone = timeZone
        self.calendar = cal
        self.timeZone = timeZone
    }

    /// 本地日期时间分量转绝对 `Date`。
    public func date(year: Int, month: Int, day: Int,
                     hour: Int = 0, minute: Int = 0) -> Date {
        var comp = DateComponents()
        comp.year = year
        comp.month = month
        comp.day = day
        comp.hour = hour
        comp.minute = minute
        comp.second = 0
        return calendar.date(from: comp) ?? Date.distantPast
    }

    // MARK: 周期

    /// 周期粒度。
    public enum Period: String, CaseIterable, Sendable {
        case day
        case week
        case month
        case year
    }

    /// 周期半开区间：`start <= date && date < end`。
    public struct Interval: Sendable, Equatable, CustomStringConvertible {
        public let start: Date
        public let end: Date
        /// 建立区间时使用的日历（导航与标题按此时区计算）。
        public let ledgerCalendar: LedgerCalendar

        public init(start: Date, end: Date,
                    ledgerCalendar: LedgerCalendar = .device()) {
            self.start = start
            self.end = end
            self.ledgerCalendar = ledgerCalendar
        }

        /// 周期判定（半开）。
        public func contains(_ date: Date) -> Bool {
            date >= start && date < end
        }

        /// 周期内的自然日数（日粒度恒为 1，月粒度含闰日）。
        public var dayCount: Int {
            let cal = ledgerCalendar.calendar
            let days = cal.dateComponents([.day], from: start, to: end).day ?? 0
            return max(1, days)
        }

        public var description: String {
            "(\(start) – \(end))"
        }
    }

    /// 包含 `date` 的周期半开区间。
    public func interval(of period: Period, containing date: Date) -> Interval {
        let cal = calendar
        let (start, end): (Date, Date)
        switch period {
        case .day:
            start = cal.startOfDay(for: date)
            end = cal.date(byAdding: .day, value: 1, to: start)!
        case .week:
            guard let week = cal.dateInterval(of: .weekOfYear, for: date) else {
                return Interval(start: date, end: date, ledgerCalendar: self)
            }
            start = week.start
            end = cal.date(byAdding: .weekOfYear, value: 1, to: start)!
        case .month:
            guard let month = cal.dateInterval(of: .month, for: date) else {
                return Interval(start: date, end: date, ledgerCalendar: self)
            }
            start = month.start
            end = cal.date(byAdding: .month, value: 1, to: start)!
        case .year:
            guard let year = cal.dateInterval(of: .year, for: date) else {
                return Interval(start: date, end: date, ledgerCalendar: self)
            }
            start = year.start
            end = cal.date(byAdding: .year, value: 1, to: start)!
        }
        return Interval(start: start, end: end, ledgerCalendar: self)
    }

    // MARK: 桶

    /// 周期内桶键总数：日 24、周 7、月为当月自然日数（含闰日）、年 12。
    public func bucketCount(period: Period, anchor: Date) -> Int {
        switch period {
        case .day:
            return 24
        case .week:
            return 7
        case .month:
            let cal = calendar
            return cal.range(of: .day, in: .month, for: anchor)?.count ?? 30
        case .year:
            return 12
        }
    }

    /// 周期内桶键（0 起）。
    public func bucketKeys(period: Period, anchor: Date) -> [Int] {
        Array(0..<bucketCount(period: period, anchor: anchor))
    }

    /// 周期内某桶键的绝对半开区间。
    ///
    /// 日粒度：该自然日第 bucket 个本地小时的半开区间；前拨跳过的小时
    /// （如纽约 2025-03-09 的 02 时）返回空区间（零桶），回拨重复的钟面
    /// 小时合并为同一区间。周/月粒度：对应自然日的半开区间；年粒度：
    /// 对应自然月的半开区间。
    public func bucketInterval(period: Period, anchor: Date,
                               bucket: Int) -> Interval {
        let cal = calendar
        let periodStart = interval(of: period, containing: anchor).start
        switch period {
        case .day:
            let dayStart = cal.startOfDay(for: anchor)
            let (lower, upper) = hourInterval(dayStart: dayStart, hour: bucket)
            if lower == nil || upper == nil {
                // 前拨跳过的小时：空区间即零桶。
                return Interval(start: dayStart, end: dayStart, ledgerCalendar: self)
            }
            return Interval(start: lower!, end: upper!, ledgerCalendar: self)
        case .week:
            let dayStart = cal.date(byAdding: .day, value: bucket, to: periodStart)
                ?? periodStart
            let dayEnd = cal.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart
            return Interval(start: dayStart, end: dayEnd, ledgerCalendar: self)
        case .month:
            let comp = DateComponents(
                year: cal.component(.year, from: periodStart),
                month: cal.component(.month, from: periodStart),
                day: bucket + 1)
            let dayStart = cal.date(from: comp) ?? periodStart
            let dayEnd = cal.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart
            return Interval(start: dayStart, end: dayEnd, ledgerCalendar: self)
        case .year:
            let monthStart = cal.date(from: DateComponents(
                year: cal.component(.year, from: periodStart),
                month: bucket + 1, day: 1)) ?? periodStart
            let monthEnd = cal.date(byAdding: .month, value: 1, to: monthStart) ?? monthStart
            return Interval(start: monthStart, end: monthEnd, ledgerCalendar: self)
        }
    }

    /// 本地小时（0–23）。DST 回拨重复的钟面小时返回同一值，聚合时合并。
    public func localHour(of date: Date) -> Int {
        calendar.component(.hour, from: date)
    }

    /// 本地日期分量（用于日分组与标题）。
    public func ymd(_ date: Date) -> (year: Int, month: Int, day: Int) {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return (c.year!, c.month!, c.day!)
    }

    /// 指定时刻后的下一个本地午夜（日界刷新用）。
    public func nextLocalMidnight(after date: Date) -> Date {
        calendar.date(byAdding: .day,
                      value: 1,
                      to: calendar.startOfDay(for: date))!
    }

    // MARK: 导航

    /// 导航模式：跟随本期或锁定历史锚点。
    public enum NavigationMode: Equatable, Sendable {
        case followCurrent
        case locked(anchor: Date)
    }

    /// 周期导航状态：粒度 + 模式；前后移动按日历，粒度切换保留锚点。
    public struct Navigation: Equatable, Sendable {
        public var period: Period
        public var mode: NavigationMode

        public init(period: Period, mode: NavigationMode = .followCurrent) {
            self.period = period
            self.mode = mode
        }

        /// 当前周期锚点日期（跟随时取 `now`，锁定时取锚点）。
        public func anchor(now: Date) -> Date {
            switch mode {
            case .followCurrent: return now
            case .locked(let anchor): return anchor
            }
        }

        /// 当前周期的半开区间。
        public func interval(now: Date,
                             calendar: LedgerCalendar = .device()) -> Interval {
            calendar.interval(of: period, containing: anchor(now: now))
        }

        /// 上一期／下一期（`steps` 为 -1 或 1）。
        /// 到达本期时恢复跟随，其他日期按周期起点锁定。
        public func moved(by steps: Int, now: Date,
                          calendar: LedgerCalendar = .device()) -> Navigation {
            guard steps != 0 else { return self }
            let cal = calendar.calendar
            let anchor = self.anchor(now: now)
            guard let periodInterval = cal.dateInterval(of: component, for: anchor) else {
                return self
            }
            let start = periodInterval.start
            guard let movedStart = cal.date(byAdding: component,
                                            value: steps, to: start) else {
                return self
            }
            let current = calendar.interval(of: period, containing: now)
            if current.contains(movedStart) {
                return resetToCurrent()
            }
            return Navigation(period: period, mode: .locked(anchor: movedStart))
        }

        /// 切换粒度：保留锚点日期，模式不变。
        public func switching(to period: Period) -> Navigation {
            var next = self
            next.period = period
            return next
        }

        /// 回到本期：重新跟随当前时间。
        public func resetToCurrent() -> Navigation {
            var next = self
            next.mode = .followCurrent
            return next
        }

        /// 时区变更后保留用户选中的公历日期。
        public func rebased(from oldCalendar: LedgerCalendar, to newCalendar: LedgerCalendar) -> Navigation {
            guard oldCalendar.timeZone != newCalendar.timeZone,
                  case .locked(let anchor) = mode else { return self }
            let date = oldCalendar.ymd(anchor)
            let newAnchor = newCalendar.date(year: date.year, month: date.month, day: date.day)
            return Navigation(period: period, mode: .locked(anchor: newAnchor))
        }

        private var component: Calendar.Component {
            switch period {
            case .day: return .day
            case .week: return .weekOfYear
            case .month: return .month
            case .year: return .year
            }
        }
    }

    // MARK: 内部

    /// 自然日内第 hour 个本地钟面小时的半开区间（DST 安全）。
    ///
    /// - 正常小时：`(起始, 结束)`。
    /// - 前拨跳过的小时（如纽约 2025-03-09 的 02 时）：`(nil, nil)`（零桶）。
    /// - 回拨重复的钟面小时（如纽约 2025-11-02 的 01 时）：起始为首次
    ///   出现（EST 侧），结束为下一次不同钟面小时（次日午夜），两半合并。
    func hourInterval(dayStart: Date, hour: Int) -> (start: Date?, end: Date?) {
        guard (0...23).contains(hour) else { return (nil, nil) }
        let cal = calendar
        let upper = hour + 1
        let searchFrom = dayStart.addingTimeInterval(-1)

        // 起始：该小时的首次出现。
        var start: Date?
        if let candidate = cal.date(from: DateComponents(
            year: cal.component(.year, from: dayStart),
            month: cal.component(.month, from: dayStart),
            day: cal.component(.day, from: dayStart),
            hour: hour, minute: 0, second: 0)),
           cal.component(.hour, from: candidate) == hour {
            // 重复小时（回拨日）：取首次出现（EDT 侧，offset 较大）。
            if let first = cal.nextDate(after: searchFrom,
                                        matching: DateComponents(hour: hour, minute: 0, second: 0),
                                        matchingPolicy: .nextTime),
               first < candidate,
               cal.isDate(first, inSameDayAs: dayStart) {
                start = first
            } else {
                start = candidate
            }
        } else if let first = cal.nextDate(after: searchFrom,
                                            matching: DateComponents(hour: hour, minute: 0, second: 0),
                                            matchingPolicy: .nextTime),
                  cal.isDate(first, inSameDayAs: dayStart) {
            start = first
        }
        if start == nil {
            return (nil, nil)
        }

        // 结束：下一次不同钟面小时的首次出现。
        var end: Date?
        if upper == 24 {
            end = cal.date(byAdding: .day, value: 1, to: dayStart)
        } else if let candidate = cal.date(from: DateComponents(
            year: cal.component(.year, from: dayStart),
            month: cal.component(.month, from: dayStart),
            day: cal.component(.day, from: dayStart),
            hour: upper, minute: 0, second: 0)),
           cal.component(.hour, from: candidate) == upper {
            if let first = cal.nextDate(after: searchFrom,
                                        matching: DateComponents(hour: upper, minute: 0, second: 0),
                                        matchingPolicy: .nextTime),
               first < candidate,
               cal.isDate(first, inSameDayAs: dayStart) {
                end = first
            } else {
                end = candidate
            }
        } else {
            // upper 被前拨跳过：回退到下一次真实小时。
            end = cal.nextDate(after: searchFrom,
                               matching: DateComponents(hour: upper + 1, minute: 0, second: 0),
                               matchingPolicy: .nextTime)
        }
        return (start, end)
    }
}
