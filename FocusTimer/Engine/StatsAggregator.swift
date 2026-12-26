//
//  StatsAggregator.swift
//  FocusTimer
//
//  统计聚合（纯函数）：先按秒累计，再换算分钟
//
//  口径（番茄工作法：番茄不可分割，暂停即打断）：
//  - 番茄数、专注时长只算 completed 的工作记录
//  - 打断次数 = completed 记录的暂停次数 + 每个 abandoned 记录 1 次及其暂停次数
//  - 连续完成 = 按开始时间相邻、全程未暂停的 completed 番茄最长连续数；暂停过或放弃即断开
//  - 休息阶段不入库，不参与统计
//

import Foundation

/// 聚合用的记录样本（与 @Model 解耦，便于测试）
nonisolated struct RecordSample: Equatable, Sendable {
    var phase: Phase
    var outcome: RecordOutcome
    var startDate: Date
    var actualSeconds: Int
    var pauseCount: Int
}

/// 单日汇总
nonisolated struct DayTotal: Equatable, Sendable {
    /// 完成的番茄数
    var count = 0
    /// 完成番茄的专注秒数
    var seconds = 0
    /// 打断次数（暂停 + 放弃）
    var interruptions = 0
    /// 最长连续完成（相邻且全程未暂停的完成番茄数）
    var longestStreak = 0

    var minutes: Int { seconds / 60 }
}

/// 月历网格中的一天
nonisolated struct CalendarDay: Identifiable, Equatable, Sendable {
    var id: Date { date }
    let date: Date
    let count: Int
    let isCurrentMonth: Bool
}

nonisolated enum StatsAggregator {
    /// 月历网格固定 6 行 × 7 天
    static let monthGridCellCount = 42

    /// 热力图强度分档：(番茄数下限, 强度)，从高到低匹配
    static let heatLevels: [(minimumCount: Int, intensity: Double)] = [
        (6, 1.0), (4, 0.75), (2, 0.5), (1, 0.25)
    ]

    /// 把 range 内的工作记录按开始日期分组汇总（键为当天 0 点）
    static func aggregate(records: [RecordSample], calendar: Calendar, range: Range<Date>) -> [Date: DayTotal] {
        var byDay: [Date: [RecordSample]] = [:]
        for record in records where record.phase == .work && range.contains(record.startDate) {
            byDay[calendar.startOfDay(for: record.startDate), default: []].append(record)
        }
        return byDay.mapValues(dayTotal)
    }

    /// 汇总同一天的工作记录
    static func dayTotal(of records: [RecordSample]) -> DayTotal {
        var total = DayTotal()
        var streak = 0
        for record in records.sorted(by: { $0.startDate < $1.startDate }) {
            switch record.outcome {
            case .completed:
                total.count += 1
                total.seconds += record.actualSeconds
                total.interruptions += record.pauseCount
                streak = record.pauseCount == 0 ? streak + 1 : 0
                total.longestStreak = max(total.longestStreak, streak)
            case .abandoned:
                total.interruptions += 1 + record.pauseCount
                streak = 0
            }
        }
        return total
    }

    /// 以 today 结尾的最近 dayCount 天（每天 0 点，按时间先后）
    static func recentDays(endingOn today: Date, count dayCount: Int, calendar: Calendar) -> [Date] {
        let end = calendar.startOfDay(for: today)
        return (0..<dayCount).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: end) }
    }

    /// 热力图强度（0 表示不着色）
    static func heatIntensity(for count: Int) -> Double {
        heatLevels.first { count >= $0.minimumCount }?.intensity ?? 0
    }

    /// 把按天汇总再按月分组（键为 1...12）
    static func monthlyCounts(_ totals: [Date: DayTotal], calendar: Calendar) -> [Int: Int] {
        var result: [Int: Int] = [:]
        for (day, total) in totals {
            result[calendar.component(.month, from: day), default: 0] += total.count
        }
        return result
    }

    /// 包含 month 的月历网格范围：首格（按 firstWeekday 对齐）到末格的下一天
    static func monthGridRange(containing month: Date, calendar: Calendar) -> Range<Date>? {
        guard let firstDay = calendar.dateInterval(of: .month, for: month)?.start else { return nil }
        let weekday = calendar.component(.weekday, from: firstDay)
        let offset = (weekday - calendar.firstWeekday + 7) % 7
        guard let gridStart = calendar.date(byAdding: .day, value: -offset, to: firstDay),
              let gridEnd = calendar.date(byAdding: .day, value: monthGridCellCount, to: gridStart) else { return nil }
        return gridStart..<gridEnd
    }

    /// 生成 42 格月历
    static func monthGrid(containing month: Date, calendar: Calendar, totals: [Date: DayTotal]) -> [CalendarDay] {
        guard let range = monthGridRange(containing: month, calendar: calendar) else { return [] }
        return (0..<monthGridCellCount).compactMap { index in
            guard let date = calendar.date(byAdding: .day, value: index, to: range.lowerBound) else { return nil }
            return CalendarDay(
                date: date,
                count: totals[calendar.startOfDay(for: date)]?.count ?? 0,
                isCurrentMonth: calendar.isDate(date, equalTo: month, toGranularity: .month)
            )
        }
    }
}
