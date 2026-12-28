//
//  StatsSupport.swift
//  FocusTimer
//
//  统计视图共用：按时间范围查询工作记录的 @Query、格式化、卡片与行组件
//

import SwiftUI
import SwiftData
import Charts

// MARK: - 查询

extension FocusRecord {
    /// range 内的全部工作记录（completed + abandoned），按开始时间排序
    @MainActor
    static func workRecordsQuery(in range: Range<Date>) -> Query<FocusRecord, [FocusRecord]> {
        let lower = range.lowerBound
        let upper = range.upperBound
        let work = Phase.work.rawValue
        return Query(
            filter: #Predicate<FocusRecord> { record in
                record.startDate >= lower && record.startDate < upper && record.phaseRaw == work
            },
            sort: \.startDate
        )
    }

    /// 转成与 @Model 解耦的样本，交给 StatsAggregator
    var sample: RecordSample {
        RecordSample(
            phase: Phase(rawValue: phaseRaw) ?? .work,
            outcome: RecordOutcome(rawValue: outcomeRaw) ?? .completed,
            startDate: startDate,
            actualSeconds: actualSeconds,
            pauseCount: pauseCount
        )
    }
}

extension [FocusRecord] {
    /// 按天汇总（键为当天 0 点）
    func dailyTotals(in range: Range<Date>, calendar: Calendar = .current) -> [Date: DayTotal] {
        StatsAggregator.aggregate(records: map(\.sample), calendar: calendar, range: range)
    }
}

// MARK: - 格式化

enum StatsFormat {
    /// 日期文字跟随界面语言（系统语言没有对应翻译时，界面和日期都用英文），日月顺序跟随地区
    static let locale: Locale = {
        var components = Locale.Components(locale: .current)
        components.languageComponents = Locale.Language.Components(
            identifier: Bundle.main.preferredLocalizations.first ?? "en"
        )
        return Locale(components: components)
    }()

    private static var calendar: Calendar {
        var calendar = Calendar.current
        calendar.locale = locale
        return calendar
    }

    /// 「日」…「六」，下标 = weekday - 1（周日为 0）
    static var weekdayHeaders: [String] {
        calendar.veryShortStandaloneWeekdaySymbols
    }

    /// 「1月」
    static func month(_ month: Int) -> String {
        calendar.shortStandaloneMonthSymbols[month - 1]
    }

    /// 「2026年」
    static func year(_ year: Int) -> String {
        guard let date = calendar.date(from: DateComponents(year: year, month: 1, day: 1)) else { return "\(year)" }
        return date.formatted(.dateTime.year().locale(locale))
    }

    /// 「周一」
    static func weekday(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).locale(locale))
    }

    /// 「9月28日」
    static func monthDay(_ date: Date) -> String {
        date.formatted(.dateTime.month(.abbreviated).day().locale(locale))
    }

    /// 「2026年9月」
    static func yearMonth(_ date: Date) -> String {
        date.formatted(.dateTime.year().month(.wide).locale(locale))
    }

    /// 「1小时30分钟」
    static func duration(minutes: Int) -> String {
        let hours = minutes / 60
        let rest = minutes % 60
        switch (hours, rest) {
        case (0, _): return String(localized: "\(rest) min")
        case (_, 0): return String(localized: "\(hours) hr")
        default: return String(localized: "\(hours) hr \(rest) min")
        }
    }
}

// MARK: - 统计卡片

struct StatCard: View {
    let title: LocalizedStringKey
    let value: String
    let icon: String
    let color: Color

    @ScaledMetric(relativeTo: .largeTitle) private var minHeight = DesignTokens.Stats.cardMinHeight

    var body: some View {
        VStack(spacing: DesignTokens.Spacing.sm) {
            Image(systemName: icon)
                .font(.title)
                .foregroundStyle(color)
                .accessibilityHidden(true)

            Text(value)
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(DesignTokens.Timer.digitsMinimumScale)

            Text(title)
                .font(AppFont.label)
                .foregroundStyle(.secondary)
        }
        .padding(DesignTokens.Spacing.sm)
        .frame(maxWidth: .infinity, minHeight: minHeight)
        .cardBackground()
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 统计行

struct StatRow: View {
    let title: LocalizedStringKey
    let value: String
    let icon: String
    let color: Color

    var body: some View {
        HStack {
            Label {
                Text(title)
                    .font(AppFont.body)
            } icon: {
                Image(systemName: icon)
                    .foregroundStyle(color)
            }

            Spacer()

            Text(value)
                .font(AppFont.body)
                .fontWeight(.semibold)
                .foregroundStyle(.primary)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 数量条形行

/// 列表里的一行：左侧标签，中间按比例的进度条，右侧数量
struct CountBarRow: View {
    let title: String
    let subtitle: String?
    let count: Int
    /// 进度条满格对应的数量（通常是列表里的最大值）
    let maxCount: Int

    @ScaledMetric(relativeTo: .subheadline) private var labelWidth = DesignTokens.Stats.rowLabelWidth
    @ScaledMetric(relativeTo: .subheadline) private var valueWidth = DesignTokens.Stats.rowValueWidth

    var body: some View {
        HStack(spacing: DesignTokens.Spacing.sm) {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.hairline) {
                Text(title)
                    .font(AppFont.label)
                    .fontWeight(.medium)
                if let subtitle {
                    Text(subtitle)
                        .font(AppFont.detail)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(minWidth: labelWidth, alignment: .leading)

            ProgressView(value: Double(count), total: Double(Swift.max(maxCount, 1)))
                .tint(.workPrimary)

            Text("\(count)")
                .font(AppFont.label)
                .fontWeight(.semibold)
                .monospacedDigit()
                .frame(minWidth: valueWidth, alignment: .trailing)
        }
        .padding(.vertical, DesignTokens.Spacing.xs)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([title, subtitle].compactMap { $0 }.joined(separator: " "))
        .accessibilityValue("\(count) focus sessions")
    }
}

// MARK: - 计数柱状图与列表（近 7 天、年度共用）

/// 一项计数：柱状图横轴标签 + 列表行
struct CountItem {
    /// 柱状图横轴标签（同一组内唯一）
    var axisLabel: String
    var title: String
    var subtitle: String?
    var count: Int
}

/// 带标题的计数柱状图卡片
struct CountBarChartCard: View {
    let title: LocalizedStringKey
    let items: [CountItem]

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
            Text(title)
                .font(AppFont.sectionTitle)
                .padding(.horizontal)

            Chart(items, id: \.axisLabel) { item in
                BarMark(
                    x: .value("Time", item.axisLabel),
                    y: .value("Count", item.count)
                )
                .foregroundStyle(
                    LinearGradient(colors: Phase.work.gradientColors.reversed(), startPoint: .bottom, endPoint: .top)
                )
                .cornerRadius(DesignTokens.Stats.barCornerRadius)
            }
            .frame(height: DesignTokens.Stats.chartHeight)
            .chartYAxis {
                AxisMarks(position: .leading) { _ in
                    AxisGridLine()
                    AxisTick()
                    AxisValueLabel()
                        .font(AppFont.detail)
                }
            }
            .chartXAxis {
                AxisMarks { _ in
                    AxisValueLabel()
                        .font(AppFont.detail)
                }
            }
            .padding(.horizontal)
        }
        .padding(.vertical)
        .cardBackground()
        .padding(.horizontal)
    }
}

/// 带标题的计数列表卡片（进度条按组内最大值归一）
struct CountListCard: View {
    let title: LocalizedStringKey
    let items: [CountItem]

    var body: some View {
        let maxCount = items.map(\.count).max() ?? 0
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
            Text(title)
                .font(AppFont.sectionTitle)
                .padding(.horizontal)

            VStack(spacing: 0) {
                ForEach(items, id: \.axisLabel) { item in
                    CountBarRow(title: item.title, subtitle: item.subtitle, count: item.count, maxCount: maxCount)
                    if item.axisLabel != items.last?.axisLabel {
                        Divider()
                    }
                }
            }
            .padding()
            .cardBackground()
        }
        .padding(.horizontal)
    }
}

// MARK: - 前后翻页标题

/// 「‹ 2026年9月 ›」式的导航行
struct PeriodNavigator: View {
    let title: String
    let previousLabel: LocalizedStringKey
    let nextLabel: LocalizedStringKey
    let onPrevious: () -> Void
    let onNext: () -> Void

    var body: some View {
        HStack {
            Button(action: onPrevious) {
                Image(systemName: "chevron.left")
                    .font(AppFont.title)
            }
            .accessibilityLabel(previousLabel)

            Spacer()

            Text(title)
                .font(AppFont.title)
                .fontWeight(.semibold)

            Spacer()

            Button(action: onNext) {
                Image(systemName: "chevron.right")
                    .font(AppFont.title)
            }
            .accessibilityLabel(nextLabel)
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.primary)
        .padding(.horizontal)
    }
}
