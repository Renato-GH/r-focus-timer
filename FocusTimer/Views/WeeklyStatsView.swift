//
//  WeeklyStatsView.swift
//  FocusTimer
//
//  近 7 天统计（含今天，滚动窗口，用来看近期状态）
//

import SwiftUI
import SwiftData

/// 近 7 天统计视图
struct WeeklyStatsView: View {
    @Query private var records: [FocusRecord]
    private let days: [Date]
    private let range: Range<Date>

    init(today: Date) {
        let calendar = Calendar.current
        days = StatsAggregator.recentDays(endingOn: today, count: DesignTokens.Stats.recentDayCount, calendar: calendar)
        let start = days.first ?? calendar.startOfDay(for: today)
        let end = calendar.date(byAdding: .day, value: 1, to: days.last ?? start) ?? start
        range = start..<end
        _records = FocusRecord.workRecordsQuery(in: range)
    }

    /// 每天的完成数（含 0）
    private var dailyCounts: [(date: Date, count: Int)] {
        let totals = records.dailyTotals(in: range)
        return days.map { ($0, totals[$0]?.count ?? 0) }
    }

    private func dayLabel(_ date: Date) -> String {
        Calendar.current.isDateInToday(date) ? String(localized: "Today") : StatsFormat.weekday(date)
    }

    var body: some View {
        let items = dailyCounts.map { day in
            CountItem(
                axisLabel: dayLabel(day.date),
                title: dayLabel(day.date),
                subtitle: StatsFormat.monthDay(day.date),
                count: day.count
            )
        }
        VStack(spacing: DesignTokens.Spacing.lg) {
            StatCard(
                title: "Last 7 Days",
                value: "\(items.reduce(0) { $0 + $1.count })",
                icon: "calendar.badge.clock",
                color: .workPrimary
            )
            .padding(.horizontal)

            CountBarChartCard(title: "By Day", items: items)
            CountListCard(title: "Details", items: items)
        }
    }
}

// MARK: - 预览

#Preview {
    ScrollView {
        WeeklyStatsView(today: .now)
    }
    .modelContainer(Persistence.shared.container)
}
