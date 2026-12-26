//
//  FocusTimerLiveActivity.swift
//  FocusTimerWidgets
//
//  自有实时活动（普通通知模式）：锁屏 / StandBy、灵动岛、Apple Watch 智能叠放（small）
//

import SwiftUI
import WidgetKit
import ActivityKit

struct FocusTimerLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FocusTimerActivityAttributes.self) { context in
            FocusTimerActivityView(display: context.state, isStale: context.isStale)
                .activitySystemActionForegroundColor(context.state.phase.themeColor)
        } dynamicIsland: { context in
            let display = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(display.phase.shortName, systemImage: display.phase.symbolName)
                        .font(.headline)
                        .foregroundStyle(display.phase.themeColor)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Group {
                        if context.isStale {
                            Text(display.endedLine)
                        } else {
                            CountdownText(display: display)
                        }
                    }
                    .font(.title2.weight(.semibold))
                    .multilineTextAlignment(.trailing)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: DesignTokens.Spacing.xs) {
                        PhaseProgressBar(display: display)
                        HStack {
                            Text(display.statusLine)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            if !context.isStale {
                                SkipControlButton(display: display)
                                PrimaryControlButton(display: display)
                            }
                        }
                    }
                }
            } compactLeading: {
                Image(systemName: display.statusSymbolName)
                    .foregroundStyle(display.phase.themeColor)
            } compactTrailing: {
                Group {
                    if context.isStale {
                        Image(systemName: "checkmark")
                    } else {
                        CountdownText(display: display)
                    }
                }
                .foregroundStyle(display.phase.themeColor)
                .frame(maxWidth: DesignTokens.Glance.compactCountdownWidth)
            } minimal: {
                PhaseProgressRing(display: display)
            }
            .keylineTint(display.phase.themeColor)
        }
        .supplementalActivityFamilies([.small])
    }
}

/// 锁屏 / StandBy / 通知中心的卡片；small family（Apple Watch 智能叠放、CarPlay）用紧凑布局
struct FocusTimerActivityView: View {
    let display: TimerDisplay
    let isStale: Bool

    @Environment(\.activityFamily) private var family

    var body: some View {
        switch family {
        case .small:
            compact
        default:
            full
        }
    }

    private var full: some View {
        VStack(spacing: DesignTokens.Spacing.sm) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.xxs) {
                    Label(display.phase.displayName, systemImage: display.phase.symbolName)
                        .font(.headline)
                        .foregroundStyle(display.phase.themeColor)
                    Text(isStale ? display.endedLine : display.statusLine)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if isStale {
                    Text(display.endedLine)
                        .font(.title3.weight(.semibold))
                        .opacity(DesignTokens.Glance.staleOpacity)
                } else {
                    CountdownText(display: display)
                        .font(.largeTitle.weight(.semibold))
                        .multilineTextAlignment(.trailing)
                }
            }
            HStack(spacing: DesignTokens.Spacing.sm) {
                PhaseProgressBar(display: display)
                if !isStale {
                    SkipControlButton(display: display)
                    PrimaryControlButton(display: display)
                }
            }
        }
        .padding(DesignTokens.Spacing.md)
    }

    private var compact: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.xxs) {
            Label(display.phase.shortName, systemImage: display.statusSymbolName)
                .font(.caption.weight(.semibold))
                .foregroundStyle(display.phase.themeColor)
            if isStale {
                Text(display.endedLine)
                    .font(.headline)
            } else {
                CountdownText(display: display)
                    .font(.title2.weight(.semibold))
            }
            PhaseProgressBar(display: display)
        }
        .padding(DesignTokens.Spacing.xs)
    }
}

// MARK: - 预览

#Preview("锁屏", as: .content, using: FocusTimerActivityAttributes(phase: .work, phaseStart: .now)) {
    FocusTimerLiveActivity()
} contentStates: {
    TimerDisplay(
        session: .running(phase: .work, config: .fallback, phaseStart: .now,
                          endDate: .now.addingTimeInterval(1500), pauseCount: 0, unattendedCycles: 0),
        at: .now
    )
    TimerDisplay(
        session: .paused(phase: .work, config: .fallback, phaseStart: .now,
                         remaining: 600, pauseCount: 1, unattendedCycles: 0),
        at: .now
    )
}
