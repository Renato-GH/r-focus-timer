//
//  YearlyStatsView.swift
//  FocusTimer
//
//  年度统计视图（月度柱状图）
//

import SwiftUI
import SwiftData

/// 年度统计视图：导航行 + 按所选年份查询的内容
struct YearlyStatsView: View {
    @Binding var year: Int

    var body: some View {
        VStack(spacing: DesignTokens.Spacing.lg) {
            PeriodNavigator(
                title: StatsFormat.year(year),
                previousLabel: "Previous Year",
                nextLabel: "Next Year",
                onPrevious: { year -= 1 },
                onNext: { year += 1 }
            )

            YearlyStatsContent(year: year)
        }
    }
}

// MARK: - 年度内容

private struct YearlyStatsContent: View {
    @Query private var records: [FocusRecord]
    private let range: Range<Date>

    private static let months = Array(1...12)

    init(year: Int) {
        let calendar = Calendar.current
        let start = calendar.date(from: DateComponents(year: year, month: 1, day: 1)) ?? .distantPast
        let end = calendar.date(byAdding: .year, value: 1, to: start) ?? start
        range = start..<end
        _records = FocusRecord.workRecordsQuery(in: range)
    }

    /// 每月完成数（1...12，含 0）
    private var monthlyCounts: [(month: Int, count: Int)] {
        let counts = StatsAggregator.monthlyCounts(records.dailyTotals(in: range), calendar: .current)
        return Self.months.map { ($0, counts[$0] ?? 0) }
    }

    var body: some View {
        // 横轴只显示数字，12 个标签在窄屏上不拥挤；列表里仍是「1月」
        let items = monthlyCounts.map { month in
            CountItem(axisLabel: "\(month.month)", title: StatsFormat.month(month.month), count: month.count)
        }
        VStack(spacing: DesignTokens.Spacing.lg) {
            StatCard(
                title: "Year Total",
                value: "\(items.reduce(0) { $0 + $1.count })",
                icon: "calendar.badge.clock",
                color: .workPrimary
            )
            .padding(.horizontal)

            CountBarChartCard(title: "By Month", items: items)
            CountListCard(title: "Monthly Details", items: items)
        }
    }
}

// MARK: - 预览

#Preview {
    @Previewable @State var year = Calendar.current.component(.year, from: .now)
    ScrollView {
        YearlyStatsView(year: $year)
    }
    .modelContainer(Persistence.shared.container)
}
