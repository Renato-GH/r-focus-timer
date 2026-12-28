//
//  MonthlyStatsView.swift
//  FocusTimer
//
//  月度统计视图（日历热力图）
//

import SwiftUI
import SwiftData

/// 月度统计视图：导航行 + 按所选月份查询的内容
struct MonthlyStatsView: View {
    @Binding var month: Date

    var body: some View {
        VStack(spacing: DesignTokens.Spacing.lg) {
            PeriodNavigator(
                title: StatsFormat.yearMonth(month),
                previousLabel: "Previous Month",
                nextLabel: "Next Month",
                onPrevious: { changeMonth(by: -1) },
                onNext: { changeMonth(by: 1) }
            )

            MonthlyStatsContent(month: month)
        }
    }

    private func changeMonth(by value: Int) {
        if let newMonth = Calendar.current.date(byAdding: .month, value: value, to: month) {
            month = newMonth
        }
    }
}

// MARK: - 月度内容

private struct MonthlyStatsContent: View {
    @Query private var records: [FocusRecord]
    private let month: Date
    private let range: Range<Date>

    init(month: Date) {
        self.month = month
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: month)
        range = StatsAggregator.monthGridRange(containing: month, calendar: calendar) ?? start..<start
        _records = FocusRecord.workRecordsQuery(in: range)
    }

    /// 星期表头：按用户日历的每周首日旋转，
    /// 与网格偏移（calendar.firstWeekday）保持一致，避免整月错位一列
    private var weekdayHeaders: [String] {
        let base = StatsFormat.weekdayHeaders
        let offset = Calendar.current.firstWeekday - 1
        return Array(base[offset...] + base[..<offset])
    }

    private var grid: [CalendarDay] {
        StatsAggregator.monthGrid(containing: month, calendar: .current, totals: records.dailyTotals(in: range))
    }

    var body: some View {
        let grid = grid
        let currentMonthDays = grid.filter(\.isCurrentMonth)
        VStack(spacing: DesignTokens.Spacing.lg) {
            // 日历热力图
            VStack(spacing: DesignTokens.Spacing.sm) {
                // 星期标题行
                HStack {
                    // 英文表头有重复字母（S、T），用位置作标识
                    ForEach(Array(weekdayHeaders.enumerated()), id: \.offset) { _, day in
                        Text(day)
                            .font(AppFont.detail)
                            .fontWeight(.medium)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                    }
                }
                .accessibilityHidden(true)

                // 日历网格
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible()), count: weekdayHeaders.count),
                    spacing: DesignTokens.Spacing.xs
                ) {
                    ForEach(grid) { day in
                        CalendarDayCell(day: day)
                    }
                }
            }
            .padding()
            .cardBackground()
            .padding(.horizontal)

            // 图例（0 计数的单元格不着色，所以从最浅一档开始）
            HStack(spacing: DesignTokens.Spacing.md) {
                Text("Less")
                    .font(AppFont.detail)
                    .foregroundStyle(.secondary)

                HStack(spacing: DesignTokens.Spacing.xxs) {
                    ForEach(StatsAggregator.heatLevels.map(\.intensity).reversed(), id: \.self) { intensity in
                        RoundedRectangle(cornerRadius: DesignTokens.Radius.tiny)
                            .fill(CalendarDayCell.heatColor(intensity: intensity))
                            .frame(width: DesignTokens.Stats.legendSwatch, height: DesignTokens.Stats.legendSwatch)
                    }
                }

                Text("More")
                    .font(AppFont.detail)
                    .foregroundStyle(.secondary)
            }
            .accessibilityHidden(true)

            // 本月统计
            HStack(spacing: DesignTokens.Spacing.md) {
                StatCard(
                    title: "Month Total",
                    value: "\(currentMonthDays.reduce(0) { $0 + $1.count })",
                    icon: "calendar",
                    color: .workPrimary
                )

                StatCard(
                    title: "Active Days",
                    value: "\(currentMonthDays.filter { $0.count > 0 }.count)",
                    icon: "flame",
                    color: .workSecondary
                )
            }
            .padding(.horizontal)
        }
    }
}

// MARK: - 日历日期单元格

struct CalendarDayCell: View {
    let day: CalendarDay

    @ScaledMetric(relativeTo: .caption) private var height = DesignTokens.Stats.calendarCellHeight

    /// 热力图颜色：番茄越多越接近工作色
    static func heatColor(intensity: Double) -> Color {
        let base = DesignTokens.Stats.heatmapBaseOpacity
        return .workPrimary.opacity(base + intensity * (1 - base))
    }

    private var intensity: Double { StatsAggregator.heatIntensity(for: day.count) }

    private var textStyle: AnyShapeStyle {
        if !day.isCurrentMonth {
            return AnyShapeStyle(.secondary.opacity(DesignTokens.Opacity.dimmed))
        }
        return day.count > 0 ? AnyShapeStyle(.onAccent) : AnyShapeStyle(.primary)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: DesignTokens.Radius.small)
        Text("\(Calendar.current.component(.day, from: day.date))")
            .font(AppFont.detail)
            .fontWeight(day.isCurrentMonth ? .medium : .regular)
            .foregroundStyle(textStyle)
            .frame(maxWidth: .infinity, minHeight: height)
            .background(day.count > 0 ? Self.heatColor(intensity: intensity) : .clear, in: shape)
            .overlay {
                if Calendar.current.isDateInToday(day.date) {
                    shape.stroke(.workPrimary, lineWidth: DesignTokens.Stroke.emphasis)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(StatsFormat.monthDay(day.date))
            .accessibilityValue("\(day.count) focus sessions")
    }
}

// MARK: - 预览

#Preview {
    @Previewable @State var month = Date.now
    ScrollView {
        MonthlyStatsView(month: $month)
    }
    .modelContainer(Persistence.shared.container)
}
