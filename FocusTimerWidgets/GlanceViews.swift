//
//  GlanceViews.swift
//  FocusTimerWidgets
//
//  实时活动与小组件共用的小部件：倒计时文本、进度、控制按钮
//
//  运行中的倒计时和进度都交给系统按时间区间渲染，扩展进程不需要逐秒刷新。
//

import SwiftUI
import WidgetKit
import AppIntents

// MARK: - 倒计时

/// 运行中自动走动；暂停 / 空闲时显示静止的剩余时间
struct CountdownText: View {
    let display: TimerDisplay

    var body: some View {
        if display.isRunning {
            Text(timerInterval: display.timerRange, countsDown: true)
                .monospacedDigit()
        } else {
            Text(display.remainingText(at: display.validFrom))
                .monospacedDigit()
        }
    }
}

// MARK: - 进度

/// 线性进度条
struct PhaseProgressBar: View {
    let display: TimerDisplay

    var body: some View {
        Group {
            if display.isRunning {
                ProgressView(timerInterval: display.timerRange, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
            } else {
                ProgressView(value: display.progress(at: display.validFrom))
            }
        }
        .progressViewStyle(.linear)
        .tint(display.phase.themeColor)
        .accessibilityHidden(true)
    }
}

/// 圆形进度（系统圆环样式，中间放图标）
struct PhaseProgressRing: View {
    let display: TimerDisplay

    var body: some View {
        Group {
            if display.isRunning {
                ProgressView(timerInterval: display.timerRange, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    icon
                }
            } else {
                ProgressView(value: display.progress(at: display.validFrom)) {
                    EmptyView()
                } currentValueLabel: {
                    icon
                }
            }
        }
        .progressViewStyle(.circular)
        .tint(display.phase.themeColor)
    }

    private var icon: some View {
        Image(systemName: display.statusSymbolName)
            .foregroundStyle(display.phase.themeColor)
    }
}

// MARK: - 控制按钮

/// 开始 / 暂停 / 继续主按钮（执行 Intent，在 App 进程里生效）
struct PrimaryControlButton: View {
    let display: TimerDisplay

    var body: some View {
        Group {
            switch display.status {
            case .running:
                Button(intent: PauseTimerIntent()) { icon("pause.fill") }
                    .accessibilityLabel("Pause")
            case .paused:
                Button(intent: ResumeTimerIntent()) { icon("play.fill") }
                    .accessibilityLabel("Resume")
            case .idle:
                Button(intent: StartTimerIntent()) { icon("play.fill") }
                    .accessibilityLabel("Start")
            }
        }
        .buttonStyle(.plain)
    }

    private func icon(_ name: String) -> some View {
        GlanceButtonIcon(systemName: name, tint: display.phase.themeColor, prominent: true)
    }
}

/// 跳过当前阶段
struct SkipControlButton: View {
    let display: TimerDisplay

    var body: some View {
        Button(intent: SkipPhaseIntent()) {
            GlanceButtonIcon(systemName: "forward.fill", tint: display.phase.themeColor, prominent: false)
        }
        .buttonStyle(.plain)
        .disabled(display.isIdle)
        .accessibilityLabel("Skip Current Phase")
    }
}

/// 重置
struct ResetControlButton: View {
    let display: TimerDisplay

    var body: some View {
        Button(intent: ResetTimerIntent()) {
            GlanceButtonIcon(systemName: "arrow.counterclockwise", tint: display.phase.themeColor, prominent: false)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Reset")
    }
}

/// 圆形按钮图标：主按钮实心阶段色，次按钮浅色底
struct GlanceButtonIcon: View {
    let systemName: String
    let tint: Color
    let prominent: Bool

    private typealias Tokens = DesignTokens.Glance

    var body: some View {
        Image(systemName: systemName)
            .font(.body.weight(.semibold))
            .foregroundStyle(prominent ? Color.onAccent : tint)
            .frame(width: Tokens.buttonDiameter, height: Tokens.buttonDiameter)
            .background(prominent ? tint : tint.opacity(Tokens.buttonTintOpacity), in: Circle())
    }
}
