/*
Author: wilbur
Version: 1.0
Date: 2026-12-03
Description: 验证周期边界、夏令时、时区变更和日期导航。
*/
import XCTest
import Foundation
@testable import LedgerCore

/// 固定纽约时区的测试日历（与夹具一致）。
private let nyCalendar: LedgerCalendar = {
    LedgerCalendar(timeZone: TimeZone(identifier: "America/New_York")!)
}()

private func nyDate(_ y: Int, _ m: Int, _ d: Int,
                    _ h: Int = 0, _ min: Int = 0) -> Date {
    nyCalendar.date(year: y, month: m, day: d, hour: h, minute: min)
}

final class ledgerCalendarTests: XCTestCase {

    // MARK: 非 Gregorian 系统偏好

    func testFixedGregorianIgnoresSystemPreference() {
        // LedgerCalendar 始终构造 Gregorian（周一、4 天首周），
        // 与系统偏好（如日语/伊斯兰历）无关。
        let cal = LedgerCalendar(timeZone: TimeZone(identifier: "America/New_York")!)
        XCTAssertEqual(cal.calendar.identifier, .gregorian)
        XCTAssertEqual(cal.calendar.firstWeekday, 2)
        XCTAssertEqual(cal.calendar.minimumDaysInFirstWeek, 4)
    }

    // MARK: 周期区间

    func testDayIntervalIsHalfOpen() {
        let start = nyDate(2024, 2, 29, 12)
        let interval = nyCalendar.interval(of: .day, containing: start)
        let midnight = nyDate(2024, 2, 29, 0)
        let nextMidnight = nyDate(2024, 3, 1, 0)
        XCTAssertEqual(interval.start, midnight)
        XCTAssertEqual(interval.end, nextMidnight)
        XCTAssertTrue(interval.contains(nyDate(2024, 2, 29, 23, 59)))
        XCTAssertFalse(interval.contains(nextMidnight)) // 结束整点排除
    }

    func testMonthIntervalFebruaryIncludesLeapDay() {
        let interval = nyCalendar.interval(of: .month, containing: nyDate(2024, 2, 29))
        XCTAssertEqual(interval.start, nyDate(2024, 2, 1))
        XCTAssertEqual(interval.end, nyDate(2024, 3, 1))
        XCTAssertEqual(interval.dayCount, 29) // 闰日
    }

    func testMonthIntervalExcludesEnd() {
        let interval = nyCalendar.interval(of: .month, containing: nyDate(2024, 2, 15))
        // 2024-03-01 00:00 归新周期
        XCTAssertFalse(interval.contains(nyDate(2024, 3, 1, 0)))
        // 2024-02-29 23:59 在 2 月
        XCTAssertTrue(interval.contains(nyDate(2024, 2, 29, 23, 59)))
    }

    // MARK: 跨年

    func testYearIntervalCrossesYearBoundary() {
        let interval = nyCalendar.interval(of: .year, containing: nyDate(2024, 12, 31, 23))
        XCTAssertEqual(interval.start, nyDate(2024, 1, 1))
        XCTAssertEqual(interval.end, nyDate(2025, 1, 1))
        XCTAssertTrue(interval.contains(nyDate(2024, 12, 31, 23, 59)))
        // 2025-01-01 00:00 归新年度
        XCTAssertFalse(interval.contains(nyDate(2025, 1, 1, 0)))
    }

    func testWeekCrossingYearBoundary() {
        // 2024-12-30（周一，纽约）所在周跨到 2025-01-05（周日）
        let week = nyCalendar.interval(of: .week, containing: nyDate(2024, 12, 31))
        XCTAssertEqual(week.start, nyDate(2024, 12, 30))
        XCTAssertEqual(week.end, nyDate(2025, 1, 6))
        XCTAssertTrue(week.contains(nyDate(2025, 1, 1)))
        // 跨年周包含 2024 年末与 2025 年 1 月 1–5 日
        XCTAssertTrue(week.contains(nyDate(2024, 12, 31, 23, 59)))
        XCTAssertTrue(week.contains(nyDate(2025, 1, 5, 23, 59)))
    }

    // MARK: 午夜跨期

    func testMidnightCrossingMovesToNextPeriod() {
        let day = nyCalendar.interval(of: .day, containing: nyDate(2024, 3, 1, 0))
        // 2024-03-01 00:00 属于 3 月日与 3 月
        XCTAssertEqual(day.start, nyDate(2024, 3, 1))
        let month = nyCalendar.interval(of: .month, containing: nyDate(2024, 3, 1, 0))
        XCTAssertEqual(month.start, nyDate(2024, 3, 1))
        // 2 月末最后时刻在 2 月
        let feb = nyCalendar.interval(of: .month, containing: nyDate(2024, 2, 29, 23, 59))
        XCTAssertEqual(feb.end, nyDate(2024, 3, 1))
        XCTAssertFalse(feb.contains(nyDate(2024, 3, 1, 0)))
    }

    // MARK: DST

    func testDSTForwardSpringDayHas24BucketsWithSkippedZeroBucket() {
        // 纽约 2025-03-09：02:00 EST 前拨到 03:00 EDT，02 桶为 0，全天 24 桶。
        let day = nyDate(2025, 3, 9, 12)
        XCTAssertEqual(nyCalendar.bucketCount(period: .day, anchor: day), 24)
        // 02 桶：前拨跳过的小时 → 空区间（零桶）
        let h2 = nyCalendar.bucketInterval(period: .day, anchor: day, bucket: 2)
        XCTAssertEqual(h2.start, h2.end) // 空区间
        // 01 桶（01:00-02:00 EST）正常
        let h1 = nyCalendar.bucketInterval(period: .day, anchor: day, bucket: 1)
        XCTAssertEqual(h1.start, nyDate(2025, 3, 9, 1))
        // 03 桶（03:00 EDT 起）正常
        let h3 = nyCalendar.bucketInterval(period: .day, anchor: day, bucket: 3)
        XCTAssertEqual(h3.start, nyDate(2025, 3, 9, 3))
    }

    func testDSTFallbackRepeatedHourMergesIntoOneBucket() {
        // 纽约 2025-11-02 回拨：02:00 EDT → 01:00 EST，01:00 钟面出现两次。
        // 01:30 EDT = 05:30:00Z (epoch 1762061400)，01:30 EST = 06:30:00Z (epoch 1762065000)
        let day = nyDate(2025, 11, 2, 12)
        let tz = TimeZone(identifier: "America/New_York")!
        let d1 = Date(timeIntervalSince1970: 1762061400) // 2025-11-02 05:30:00Z = 01:30 EDT
        let d2 = Date(timeIntervalSince1970: 1762065000) // 2025-11-02 06:30:00Z = 01:30 EST
        XCTAssertEqual(nyCalendar.localHour(of: d1), 1)
        XCTAssertEqual(nyCalendar.localHour(of: d2), 1)
        // 01 桶：起始 01:00 EDT (05:00Z)，结束 02:00 EST (07:00Z)，覆盖两半
        let bucket = nyCalendar.bucketInterval(period: .day, anchor: day, bucket: 1)
        XCTAssertEqual(bucket.start, Date(timeIntervalSince1970: 1762059600)) // 05:00Z
        XCTAssertEqual(bucket.end, Date(timeIntervalSince1970: 1762066800)) // 07:00Z
        XCTAssertTrue(bucket.contains(d1))
        XCTAssertTrue(bucket.contains(d2))
        // 01:30 EDT（首次）与 01:30 EST（第二次）
        let comps = nyCalendar.calendar.dateComponents([.hour, .minute], from: d1)
        XCTAssertEqual(comps.hour, 1)
        XCTAssertEqual(comps.minute, 30)
        XCTAssertEqual(tz.secondsFromGMT(for: d1), -4 * 3600)
        XCTAssertEqual(tz.secondsFromGMT(for: d2), -5 * 3600)
    }

    // MARK: 时区切换后的跨日交易

    func testTimeZoneChangeRecomputesDayAssignment() {
        // 同一绝对时刻在纽约与洛杉矶分属不同本地日期。
        // 2025-11-02 05:30:00Z (epoch 1762061400)：纽约 = 01:30 EDT (11-02)，
        // 洛杉矶 (UTC-8) = 21:30 (11-01)。
        let instant = Date(timeIntervalSince1970: 1762061400)
        let la = LedgerCalendar(timeZone: TimeZone(identifier: "America/Los_Angeles")!)
        let nyDay = nyCalendar.ymd(instant)
        let laDay = la.ymd(instant)
        XCTAssertEqual(nyDay.year, 2025); XCTAssertEqual(nyDay.month, 11); XCTAssertEqual(nyDay.day, 2)
        XCTAssertEqual(laDay.year, 2025); XCTAssertEqual(laDay.month, 11); XCTAssertEqual(laDay.day, 1)
    }

    // MARK: 闰日

    func testLeapDayBucketInFebruary() {
        let day = nyDate(2024, 2, 29, 12)
        let month = nyCalendar.bucketCount(period: .month, anchor: day)
        XCTAssertEqual(month, 29) // 2 月含 29 桶
        let feb29 = nyCalendar.bucketInterval(period: .month, anchor: day, bucket: 28)
        XCTAssertEqual(feb29.start, nyDate(2024, 2, 29))
        XCTAssertEqual(feb29.end, nyDate(2024, 3, 1))
    }

    // MARK: 导航

    func testNavigationFollowsCurrentThenLocksOnMove() {
        let now = nyDate(2025, 6, 15, 10)
        var nav = LedgerCalendar.Navigation(period: .month, mode: .followCurrent)
        XCTAssertEqual(nav.mode, .followCurrent)
        // 向前一月：转为锁定
        let next = nav.moved(by: -1, now: now, calendar: nyCalendar)
        if case .locked(let anchor) = next.mode {
            XCTAssertEqual(anchor, nyDate(2025, 5, 1))
        } else {
            XCTFail("移动后应锁定")
        }
    }

    func testNavigationLockedMovesPreserveMode() {
        let now = nyDate(2025, 6, 15, 10)
        var nav = LedgerCalendar.Navigation(period: .month)
        nav.mode = .locked(anchor: nyDate(2025, 6, 15))
        let next = nav.moved(by: 1, now: now, calendar: nyCalendar)
        if case .locked(let anchor) = next.mode {
            XCTAssertEqual(anchor, nyDate(2025, 7, 1))
        } else {
            XCTFail("锁定移动应保持锁定")
        }
    }

    func testNavigationSwitchGranularityKeepsAnchor() {
        let now = nyDate(2025, 6, 15, 10)
        var nav = LedgerCalendar.Navigation(period: .month)
        nav.mode = .locked(anchor: nyDate(2025, 6, 15))
        let asYear = nav.switching(to: .year)
        XCTAssertEqual(asYear.period, .year)
        XCTAssertEqual(asYear.mode, nav.mode)
        let interval = asYear.interval(now: now, calendar: nyCalendar)
        XCTAssertEqual(interval.start, nyDate(2025, 1, 1))
        XCTAssertEqual(interval.end, nyDate(2026, 1, 1))
    }

    func testTimeZoneChangePreservesLockedMonth() {
        let tokyo = LedgerCalendar(timeZone: TimeZone(identifier: "Asia/Tokyo")!)
        let anchor = tokyo.date(year: 2026, month: 1, day: 1)
        let navigation = LedgerCalendar.Navigation(period: .month, mode: .locked(anchor: anchor))
        let rebased = navigation.rebased(from: tokyo, to: nyCalendar)
        XCTAssertEqual(rebased.interval(now: anchor, calendar: nyCalendar).start, nyDate(2026, 1, 1))
    }

    func testNavigationResetReturnsToCurrent() {
        let now = nyDate(2025, 6, 15, 10)
        var nav = LedgerCalendar.Navigation(period: .month)
        nav.mode = .locked(anchor: nyDate(2024, 1, 15))
        let reset = nav.resetToCurrent()
        XCTAssertEqual(reset.mode, .followCurrent)
        XCTAssertEqual(reset.interval(now: now, calendar: nyCalendar).start,
                       nyDate(2025, 6, 1))
    }

    func testWeekNavigationMovesSevenDays() {
        let now = nyDate(2025, 6, 15, 10) // 周日
        let nav = LedgerCalendar.Navigation(period: .week, mode: .followCurrent)
        let next = nav.moved(by: 1, now: now, calendar: nyCalendar)
        if case .locked(let anchor) = next.mode {
            // 当前周 2025-06-09（周一）起，下一周 2025-06-16
            XCTAssertEqual(anchor, nyDate(2025, 6, 16))
        } else {
            XCTFail("周导航移动后应锁定")
        }
    }

    // MARK: 日界刷新

    func testNextLocalMidnight() {
        let now = nyDate(2025, 6, 15, 23, 59)
        let midnight = nyCalendar.nextLocalMidnight(after: now)
        XCTAssertEqual(midnight, nyDate(2025, 6, 16, 0))
    }
}
