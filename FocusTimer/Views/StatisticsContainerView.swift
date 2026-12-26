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

    enum StatsTab: String, CaseIterable {
        case today = "今日"
        case recent = "近 7 天"
        case monthly = "月度"
        case yearly = "年度"
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // 分段控制器
                Picker("统计类型", selection: $selectedTab) {
                    ForEach(StatsTab.allCases, id: \.self) { tab in
                        Text(tab.rawValue).tag(tab)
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
            .navigationTitle("统计")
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
                    title: "完成专注",
                    value: "\(total.count)",
                    icon: "checkmark.circle.fill",
                    color: .workPrimary
                )

                StatCard(
                    title: "专注时长",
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
                        title: "被打断次数",
                        value: "\(total.interruptions)",
                        icon: "exclamationmark.triangle.fill",
                        color: .interruption
                    )

                    Divider()

                    StatRow(
                        title: "连续完成",
                        value: "\(total.longestStreak) 次",
                        icon: "flame.fill",
                        color: .workPrimary
                    )
                }
                .padding()
                .cardBackground()

                Text("暂停或放弃专注都算一次打断；连续完成指一次接一次、中途没有暂停过的专注。")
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
        case 1...2: "不错的开始！继续保持~"
        case 3...5: "今天效率很高！"
        case 6...8: "太棒了！你是专注大师！"
        default: "简直不可思议！超人般的专注！"
        }
    }
}

// MARK: - 预览

#Preview {
    StatisticsContainerView()
        .modelContainer(Persistence.shared.container)
}
