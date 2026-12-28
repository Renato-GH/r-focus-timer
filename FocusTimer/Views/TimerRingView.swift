//
//  TimerRingView.swift
//  FocusTimer
//
//  计时器圆环组件：倒计时文字由系统渲染（Text(timerInterval:)），圆环由 TimelineView 驱动
//

import SwiftUI

/// 计时器圆环视图
struct TimerRingView: View {
    /// 圆环直径（倒计时数字按直径等比缩放）
    let diameter: CGFloat

    @Environment(TimerStore.self) private var store
    private let settings = AppSettingsManager.shared

    private typealias Tokens = DesignTokens.Timer

    private var session: ActiveSession { store.session }

    var body: some View {
        TimelineView(.periodic(from: .now, by: session.isRunning ? Tokens.ringRefreshInterval : Tokens.idleRefreshInterval)) { context in
            let progress = session.progress(at: context.date)
            ZStack {
                // 背景圆环
                Circle()
                    .stroke(lineWidth: Tokens.ringLineWidth)
                    .foregroundStyle(session.phase.themeColor.opacity(DesignTokens.Opacity.track))

                // 进度圆环
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(
                        style: StrokeStyle(
                            lineWidth: Tokens.ringLineWidth,
                            lineCap: .round,
                            lineJoin: .round
                        )
                    )
                    .foregroundStyle(
                        LinearGradient(
                            colors: session.phase.gradientColors,
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .rotationEffect(.degrees(-90))
                    // 运行中每秒一格的变化很小，不做动画（逐秒接力的线性动画会让画面一直在渲染）；
                    // 开始 / 重置 / 跳过等跳变仍有过渡
                    .animation(session.isRunning ? nil : .default, value: progress)

                // 时间显示
                VStack(spacing: DesignTokens.Spacing.sm) {
                    timeText(at: context.date)
                        .font(.system(size: diameter * Tokens.digitsToDiameter, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(Tokens.digitsMinimumScale)
                        .foregroundStyle(session.phase.themeColor)

                    // 状态指示
                    if session.isPaused {
                        Text("Paused")
                            .font(AppFont.label)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, DesignTokens.Spacing.sm)
                            .padding(.vertical, DesignTokens.Spacing.xxs)
                            .background(.interruption.opacity(DesignTokens.Opacity.halo), in: Capsule())
                    }
                }
                .padding(Tokens.ringLineWidth * 2)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(session.phase.displayName) remaining")
            .accessibilityValue(accessibilityValue(at: context.date))
        }
    }

    /// 剩余时间：运行中且显示秒数时交给系统倒计时，其余情况按时刻计算
    @ViewBuilder
    private func timeText(at date: Date) -> some View {
        let remaining = session.remaining(at: date)
        if settings.showSeconds, let endDate = session.endDate, endDate > date {
            Text(timerInterval: date...endDate, countsDown: true, showsHours: false)
        } else if settings.showSeconds {
            // 与系统倒计时的格式一致（分钟不补零），开始 / 暂停时不跳变
            Text(TimerDisplay.remainingText(remaining))
        } else {
            // 关闭「显示秒数」时向上取整到分钟
            Text("\(Int((remaining / 60).rounded(.up)))")
        }
    }

    /// 旁白读出的剩余时间，如「12 分 30 秒，已暂停」
    private func accessibilityValue(at date: Date) -> String {
        let seconds = Int(session.remaining(at: date).rounded(.up))
        let value = String(localized: "\(seconds / 60) min \(seconds % 60) sec")
        if session.isPaused {
            return String(localized: "\(value), paused")
        } else if session.isIdle {
            return String(localized: "\(value), not started")
        }
        return value
    }
}

// MARK: - 预览

#Preview {
    TimerRingView(diameter: DesignTokens.Timer.ringMaxDiameter)
        .environment(TimerStore.shared)
        .frame(width: DesignTokens.Timer.ringMaxDiameter, height: DesignTokens.Timer.ringMaxDiameter)
}
