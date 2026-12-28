//
//  StatisticsContainerView.swift
//  FocusTimer
//
//  统计视图容器：各子视图用 @Query 按自己的时间范围读取记录，新记录入库后自动刷新
//

import SwiftUI
import SwiftData

/// 统计容器视图
struct StatisticsContainerView: View {
    @Environment(\.scenePhase) private var scenePhase

    @State private var selectedTab: StatsTab = .today
    /// 「今天」的 0 点；回前台时更新，跨过午夜后范围随之变化
    @State private var today = Calendar.current.startOfDay(for: .now)
    @State private var selectedMonth = Date.now
    @State private var selectedYear = Calendar.current.component(.year, from: .now)

    enum StatsTab: CaseIterable {
        case today
        case recent
        case monthly
        case yearly

        var title: LocalizedStringResource {
            switch self {
            case .today: LocalizedStringResource("stats.today", defaultValue: "Today")
            case .recent: "7 Days"
            case .monthly: "Month"
            case .yearly: "Year"
            }
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // 分段控制器
                Picker("Statistics Range", selection: $selectedTab) {
                    ForEach(StatsTab.allCases, id: \.self) { tab in
                        Text(tab.title).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding()

                // 内容区域
                ScrollView {
                    Group {
                        switch selectedTab {
                        case .today:
                            TodayStatsView(day: today)
                        case .recent:
                            WeeklyStatsView(today: today)
                        case .monthly:
                            MonthlyStatsView(month: $selectedMonth)
                        case .yearly:
                            YearlyStatsView(year: $selectedYear)
                        }
                    }
                    .padding(.top, DesignTokens.Spacing.lg)
                    .padding(.bottom, DesignTokens.Spacing.xxl)
                }
            }
            .navigationTitle("Statistics")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.large)
            #endif
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            today = Calendar.current.startOfDay(for: .now)
        }
    }
}

// MARK: - 今日统计

struct TodayStatsView: View {
    @Query private var records: [FocusRecord]
    private let range: Range<Date>

    init(day: Date) {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: day)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        range = start..<end
        _records = FocusRecord.workRecordsQuery(in: range)
    }

    private var total: DayTotal {
        records.dailyTotals(in: range)[range.lowerBound] ?? DayTotal()
    }

    var body: some View {
        let total = total
        VStack(spacing: DesignTokens.Spacing.lg) {
            // 主要统计卡片
            HStack(spacing: DesignTokens.Spacing.md) {
                StatCard(
                    title: "Sessions Completed",
                    value: "\(total.count)",
                    icon: "checkmark.circle.fill",
                    color: .workPrimary
                )

                StatCard(
                    title: "Time Focused",
                    value: StatsFormat.duration(minutes: total.minutes),
                    icon: "clock.fill",
                    color: .workSecondary
                )
            }
            .padding(.horizontal)

            // 详细统计
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
                VStack(spacing: DesignTokens.Spacing.sm) {
                    StatRow(
                        title: "Interruptions",
                        value: "\(total.interruptions)",
                        icon: "exclamationmark.triangle.fill",
                        color: .interruption
                    )

                    Divider()

                    StatRow(
                        title: "Longest Streak",
                        value: String(localized: "\(total.longestStreak) sessions"),
                        icon: "flame.fill",
                        color: .workPrimary
                    )
                }
                .padding()
                .cardBackground()

                Text("Pausing or abandoning a focus session counts as an interruption. A streak is a run of sessions completed back to back without pausing.")
                    .font(AppFont.detail)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, DesignTokens.Spacing.xxs)
            }
            .padding(.horizontal)

            // 激励语
            if total.count > 0 {
                VStack(spacing: DesignTokens.Spacing.xs) {
                    Image(systemName: "star.fill")
                        .font(.largeTitle)
                        .foregroundStyle(.celebrationStar)
                        .accessibilityHidden(true)

                    Text(Self.encouragement(for: total.count))
                        .font(AppFont.title)
                        .fontWeight(.semibold)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.primary)
                }
                .padding(.top, DesignTokens.Spacing.lg)
            }
        }
    }

    private static func encouragement(for count: Int) -> String {
        switch count {
        case 1...2: String(localized: "Good start! Keep it up.")
        case 3...5: String(localized: "What a productive day!")
        case 6...8: String(localized: "Amazing! You’re a focus master!")
        default: String(localized: "Unbelievable! Superhuman focus!")
        }
    }
}

// MARK: - 预览

#Preview {
    StatisticsContainerView()
        .modelContainer(Persistence.shared.container)
}
