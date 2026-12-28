//
//  TimerWidget.swift
//  FocusTimerWidgets
//
//  主屏（small / medium）与锁屏（circular / rectangular / inline）小组件
//
//  时间线直接用 App 写入 App Group 的展示时间线：自动循环时后续阶段的切换点都已排好，
//  后台阶段切换不需要 App 运行；状态变化后 App 会调用 reloadAllTimelines()。
//

import SwiftUI
import WidgetKit

// MARK: - 时间线

struct TimerEntry: TimelineEntry {
    let date: Date
    let display: TimerDisplay
}

struct TimerTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> TimerEntry {
        TimerEntry(date: .now, display: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (TimerEntry) -> Void) {
        let now = Date.now
        let display = SessionSnapshotStore.live().display(at: now) ?? .placeholder
        completion(TimerEntry(date: now, display: display))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TimerEntry>) -> Void) {
        let now = Date.now
        let timeline = SessionSnapshotStore.live().loadTimeline()
        let current = TimerDisplay.current(in: timeline, at: now) ?? .placeholder
        let upcoming = timeline.filter { $0.validFrom > now }
        let entries = [TimerEntry(date: now, display: current)]
            + upcoming.map { TimerEntry(date: $0.validFrom, display: $0) }
        // 最后一段一定是非运行状态，之后只有 App 的操作会改变它
        completion(Timeline(entries: entries, policy: .never))
    }
}

// MARK: - 小组件

struct TimerWidget: Widget {
    static let kind = "io.github.renato-gh.R-FocusTimer.TimerWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: TimerTimelineProvider()) { entry in
            TimerWidgetView(display: entry.display)
        }
        .configurationDisplayName("R-FocusTimer")
        .description("See the current phase and time remaining, and start or pause right away.")
        .supportedFamilies([
            .systemSmall, .systemMedium,
            .accessoryCircular, .accessoryRectangular, .accessoryInline
        ])
    }
}

struct TimerWidgetView: View {
    let display: TimerDisplay

    @Environment(\.widgetFamily) private var family

    var body: some View {
        content
            .containerBackground(for: .widget) {
                display.phase.themeColor.opacity(DesignTokens.Glance.backgroundTintOpacity)
            }
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .systemMedium:
            medium
        case .accessoryCircular:
            circular
        case .accessoryRectangular:
            rectangular
        case .accessoryInline:
            inline
        default:
            small
        }
    }

    // MARK: 主屏

    private var small: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
            HStack {
                Label(display.phase.shortName, systemImage: display.phase.symbolName)
                    .font(.headline)
                    .foregroundStyle(display.phase.themeColor)
                Spacer()
            }
            Spacer(minLength: 0)
            CountdownText(display: display)
                .font(.title.weight(.semibold))
                .minimumScaleFactor(DesignTokens.Timer.digitsMinimumScale)
                .lineLimit(1)
            PhaseProgressBar(display: display)
            HStack {
                Text(display.presetName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                PrimaryControlButton(display: display)
            }
        }
    }

    private var medium: some View {
        HStack(spacing: DesignTokens.Spacing.md) {
            ZStack {
                PhaseProgressRing(display: display)
                    .frame(width: DesignTokens.Glance.mediumRingDiameter, height: DesignTokens.Glance.mediumRingDiameter)
            }
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
                Text(display.statusLine)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                CountdownText(display: display)
                    .font(.largeTitle.weight(.semibold))
                    .minimumScaleFactor(DesignTokens.Timer.digitsMinimumScale)
                    .lineLimit(1)
                HStack(spacing: DesignTokens.Spacing.sm) {
                    ResetControlButton(display: display)
                    SkipControlButton(display: display)
                    PrimaryControlButton(display: display)
                }
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: 锁屏

    private var circular: some View {
        Group {
            if display.isRunning {
                ProgressView(timerInterval: display.timerRange, countsDown: true) {
                    EmptyView()
                } currentValueLabel: {
                    Image(systemName: display.phase.symbolName)
                }
            } else {
                ProgressView(value: 1 - display.progress(at: display.validFrom)) {
                    EmptyView()
                } currentValueLabel: {
                    Image(systemName: display.statusSymbolName)
                }
            }
        }
        .progressViewStyle(.circular)
        .widgetAccentable()
        .accessibilityLabel(display.statusLine)
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.hairline) {
            Label(display.statusLine, systemImage: display.phase.symbolName)
                .font(.caption)
                .lineLimit(1)
                .widgetAccentable()
            CountdownText(display: display)
                .font(.title2.weight(.semibold))
            PhaseProgressBar(display: display)
        }
    }

    private var inline: some View {
        HStack {
            Image(systemName: display.statusSymbolName)
            if display.isRunning {
                Text(timerInterval: display.timerRange, countsDown: true)
            } else {
                Text("\(display.phase.shortName) \(display.remainingText(at: display.validFrom))")
            }
        }
    }
}

// MARK: - 预览

#Preview("小号", as: .systemSmall) {
    TimerWidget()
} timeline: {
    TimerEntry(date: .now, display: .placeholder)
}

#Preview("中号", as: .systemMedium) {
    TimerWidget()
} timeline: {
    TimerEntry(date: .now, display: .placeholder)
}
