//
//  StatsAggregatorTests.swift
//  FocusTimerTests
//
//  统计：先按秒累计再换算分钟、按天分组、番茄数只算 completed、打断次数与连续完成的口径、
//  近 7 天、热力图分档、月历网格按 firstWeekday 偏移
//

import Foundation
import Testing
@testable import FocusTimer

struct StatsAggregatorTests {
    /// 固定时区与日历，避免依赖运行机器的设置
    private func calendar(firstWeekday: Int = 2) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Rome")!
        calendar.firstWeekday = firstWeekday
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar().date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private func sample(
        _ start: Date, seconds: Int, pauses: Int = 0,
        phase: Phase = .work, outcome: RecordOutcome = .completed
    ) -> RecordSample {
        RecordSample(phase: phase, outcome: outcome, startDate: start, actualSeconds: seconds, pauseCount: pauses)
    }

    private var september: Range<Date> { date(2026, 9, 1)..<date(2026, 10, 1) }

    @Test func sumsSecondsBeforeConvertingToMinutes() {
        // 3 × 90 秒：逐条取整会得到 3 分钟，先累计秒数得到 270 秒 = 4 分钟
        let records = (0..<3).map { sample(date(2026, 9, 28, 9, $0 * 10), seconds: 90) }
        let totals = StatsAggregator.aggregate(records: records, calendar: calendar(), range: september)
        let day = totals[date(2026, 9, 28)]

        #expect(day?.seconds == 270)
        #expect(day?.minutes == 4)
        #expect(day?.count == 3)
    }

    @Test func groupsByLocalDayOfStartDate() {
        let records = [
            sample(date(2026, 9, 27, 23, 50), seconds: 1500),   // 跨午夜的番茄算在开始那天
            sample(date(2026, 9, 28, 0, 5), seconds: 1500, pauses: 2),
            sample(date(2026, 9, 28, 14, 0), seconds: 1500)
        ]
        let totals = StatsAggregator.aggregate(records: records, calendar: calendar(), range: september)

        #expect(totals[date(2026, 9, 27)]?.count == 1)
        #expect(totals[date(2026, 9, 28)] == DayTotal(count: 2, seconds: 3000, interruptions: 2, longestStreak: 1))
    }

    @Test func countsOnlyCompletedWorkInsideRange() {
        let records = [
            sample(date(2026, 9, 28, 9), seconds: 1500),
            sample(date(2026, 9, 28, 10), seconds: 600, outcome: .abandoned),
            sample(date(2026, 9, 28, 11), seconds: 300, phase: .rest),
            sample(date(2026, 10, 1, 9), seconds: 1500)   // 范围外
        ]
        let totals = StatsAggregator.aggregate(records: records, calendar: calendar(), range: september)

        #expect(totals.count == 1)
        #expect(totals[date(2026, 9, 28)]?.count == 1)
        // 放弃的番茄不计番茄数和时长
        #expect(totals[date(2026, 9, 28)]?.seconds == 1500)
    }

    @Test func interruptionsCountPausesAndAbandonedSessions() {
        let records = [
            sample(date(2026, 9, 28, 9), seconds: 1500, pauses: 2),                   // 暂停 2 次
            sample(date(2026, 9, 28, 10), seconds: 600, outcome: .abandoned),         // 放弃：1 次
            sample(date(2026, 9, 28, 11), seconds: 900, pauses: 1, outcome: .abandoned), // 放弃 + 暂停：2 次
            sample(date(2026, 9, 28, 12), seconds: 300, pauses: 3, phase: .rest)      // 休息不计
        ]
        let day = StatsAggregator.aggregate(records: records, calendar: calendar(), range: september)[date(2026, 9, 28)]

        #expect(day?.interruptions == 5)
        #expect(day?.count == 1)
    }

    @Test func abandonedOnlyDayHasInterruptionsButNoCount() {
        let records = [sample(date(2026, 9, 28, 9), seconds: 600, outcome: .abandoned)]
        let day = StatsAggregator.aggregate(records: records, calendar: calendar(), range: september)[date(2026, 9, 28)]

        #expect(day == DayTotal(count: 0, seconds: 0, interruptions: 1, longestStreak: 0))
    }

    @Test func longestStreakBreaksOnPauseOrAbandon() {
        // 按开始时间：✓ ✓ 暂停过 ✓ ✓ ✓ 放弃 ✓ —— 最长连续 3 个；输入故意乱序
        let records = [
            sample(date(2026, 9, 28, 15), seconds: 1500),
            sample(date(2026, 9, 28, 9), seconds: 1500),
            sample(date(2026, 9, 28, 10), seconds: 1500),
            sample(date(2026, 9, 28, 11), seconds: 1500, pauses: 1),
            sample(date(2026, 9, 28, 12), seconds: 1500),
            sample(date(2026, 9, 28, 13), seconds: 1500),
            sample(date(2026, 9, 28, 13, 30), seconds: 1500),
            sample(date(2026, 9, 28, 14), seconds: 300, outcome: .abandoned)
        ]
        let day = StatsAggregator.aggregate(records: records, calendar: calendar(), range: september)[date(2026, 9, 28)]

        #expect(day?.longestStreak == 3)
        #expect(day?.count == 7)
    }

    @Test func restRecordsDoNotBreakStreak() {
        let records = [
            sample(date(2026, 9, 28, 9), seconds: 1500),
            sample(date(2026, 9, 28, 9, 25), seconds: 300, pauses: 1, phase: .rest),
            sample(date(2026, 9, 28, 9, 30), seconds: 1500)
        ]
        let day = StatsAggregator.aggregate(records: records, calendar: calendar(), range: september)[date(2026, 9, 28)]

        #expect(day?.longestStreak == 2)
    }

    @Test func recentDaysEndsTodayInOrder() {
        let days = StatsAggregator.recentDays(endingOn: date(2026, 9, 28, 15), count: 7, calendar: calendar())

        #expect(days.count == 7)
        #expect(days.first == date(2026, 9, 22))
        #expect(days.last == date(2026, 9, 28))
    }

    @Test(arguments: [(0, 0.0), (1, 0.25), (2, 0.5), (3, 0.5), (4, 0.75), (5, 0.75), (6, 1.0), (20, 1.0)])
    func heatIntensityLevels(count: Int, intensity: Double) {
        #expect(StatsAggregator.heatIntensity(for: count) == intensity)
    }

    @Test func monthlyCountsGroupsDaysByMonth() {
        let records = [
            sample(date(2026, 1, 5, 9), seconds: 1500),
            sample(date(2026, 1, 20, 9), seconds: 1500),
            sample(date(2026, 9, 28, 9), seconds: 1500)
        ]
        let year = date(2026, 1, 1)..<date(2027, 1, 1)
        let totals = StatsAggregator.aggregate(records: records, calendar: calendar(), range: year)
        #expect(StatsAggregator.monthlyCounts(totals, calendar: calendar()) == [1: 2, 9: 1])
    }

    @Test(arguments: [
        // 2026-09-01 是星期二
        (2, 8, 31),   // 周一为每周首日：前面补 1 天（8 月 31 日）
        (1, 8, 30),   // 周日为每周首日：前面补 2 天（8 月 30 日）
        (3, 9, 1)     // 周二为每周首日：无需补齐
    ])
    func monthGridAlignsToFirstWeekday(firstWeekday: Int, startMonth: Int, startDay: Int) {
        let cal = calendar(firstWeekday: firstWeekday)
        let totals = [date(2026, 9, 28): DayTotal(count: 3, seconds: 4500)]
        let grid = StatsAggregator.monthGrid(containing: date(2026, 9, 15), calendar: cal, totals: totals)

        #expect(grid.count == StatsAggregator.monthGridCellCount)
        #expect(grid.first?.date == date(2026, startMonth, startDay))
        #expect(grid.first.map { cal.component(.weekday, from: $0.date) } == firstWeekday)
        #expect(grid.filter { $0.isCurrentMonth }.count == 30)
        #expect(grid.first { $0.date == date(2026, 9, 28) }?.count == 3)
    }
}
