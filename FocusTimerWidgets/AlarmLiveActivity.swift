//
//  AlarmLiveActivity.swift
//  FocusTimerWidgets
//
//  AlarmKit 模式下闹钟自带的实时活动（倒计时阶段的锁屏 / 灵动岛界面）
//
//  到点时的全屏闹钟界面由系统显示；与自有实时活动二选一，由 App 里的 LiveActivityService 保证。
//

import SwiftUI
import WidgetKit
import ActivityKit
import AlarmKit

struct AlarmLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AlarmAttributes<FocusTimerAlarmMetadata>.self) { context in
            let phase = context.attributes.metadata?.endingPhase ?? .work
            AlarmActivityView(phase: phase, mode: context.state.mode)
                .activitySystemActionForegroundColor(phase.themeColor)
        } dynamicIsland: { context in
            let phase = context.attributes.metadata?.endingPhase ?? .work
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(phase.shortName, systemImage: phase.symbolName)
                        .font(.headline)
                        .foregroundStyle(phase.themeColor)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    AlarmCountdownText(mode: context.state.mode)
                        .font(.title2.weight(.semibold))
                        .multilineTextAlignment(.trailing)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    AlarmProgressBar(phase: phase, mode: context.state.mode)
                }
            } compactLeading: {
                Image(systemName: "alarm.fill")
                    .foregroundStyle(phase.themeColor)
            } compactTrailing: {
                AlarmCountdownText(mode: context.state.mode)
                    .foregroundStyle(phase.themeColor)
                    .frame(maxWidth: DesignTokens.Glance.compactCountdownWidth)
            } minimal: {
                Image(systemName: "alarm.fill")
                    .foregroundStyle(phase.themeColor)
            }
            .keylineTint(phase.themeColor)
        }
        .supplementalActivityFamilies([.small])
    }
}

/// 锁屏卡片
private struct AlarmActivityView: View {
    let phase: Phase
    let mode: AlarmPresentationState.Mode

    @Environment(\.activityFamily) private var family

    var body: some View {
        VStack(alignment: .leading, spacing: family == .small ? DesignTokens.Spacing.xxs : DesignTokens.Spacing.sm) {
            HStack {
                Label(family == .small ? phase.shortName : phase.displayName, systemImage: "alarm.fill")
                    .font(family == .small ? .caption.weight(.semibold) : .headline)
                    .foregroundStyle(phase.themeColor)
                Spacer()
                if family != .small {
                    AlarmCountdownText(mode: mode)
                        .font(.largeTitle.weight(.semibold))
                }
            }
            if family == .small {
                AlarmCountdownText(mode: mode)
                    .font(.title2.weight(.semibold))
            }
            AlarmProgressBar(phase: phase, mode: mode)
        }
        .padding(family == .small ? DesignTokens.Spacing.xs : DesignTokens.Spacing.md)
    }
}

/// 闹钟倒计时：倒计时中自动走动，暂停时静止，响铃时显示「到点」
private struct AlarmCountdownText: View {
    let mode: AlarmPresentationState.Mode

    var body: some View {
        switch mode {
        case .countdown(let countdown):
            // 到点后、模式切到响铃前仍可能按倒计时渲染；下界不能超过 fireDate，否则 ClosedRange 会让扩展崩溃
            Text(timerInterval: min(Date.now, countdown.fireDate)...countdown.fireDate, countsDown: true)
                .monospacedDigit()
        case .paused(let paused):
            Text(TimerDisplay.remainingText(paused.totalCountdownDuration - paused.previouslyElapsedDuration))
                .monospacedDigit()
        default:
            Text("Time’s up")
        }
    }
}

private struct AlarmProgressBar: View {
    let phase: Phase
    let mode: AlarmPresentationState.Mode

    var body: some View {
        Group {
            switch mode {
            case .countdown(let countdown):
                ProgressView(
                    timerInterval: countdown.fireDate.addingTimeInterval(-countdown.totalCountdownDuration)...countdown.fireDate,
                    countsDown: false
                ) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
            case .paused(let paused):
                ProgressView(value: paused.previouslyElapsedDuration, total: max(1, paused.totalCountdownDuration))
            default:
                ProgressView(value: 1)
            }
        }
        .progressViewStyle(.linear)
        .tint(phase.themeColor)
        .accessibilityHidden(true)
    }
}
