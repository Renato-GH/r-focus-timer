//
//  TimerRingView.swift
//  FocusTimer
//
//  计时器圆环组件：倒计时文字由系统渲染（Text(timerInterval:)），圆环由 TimelineView 驱动
//

import SwiftUI

/// 计时器圆环视图：直径由外面给的尺寸决定，倒计时数字按直径等比缩放
struct TimerRingView: View {
    @Environment(TimerStore.self) private var store

    private typealias Tokens = DesignTokens.Timer

    private var session: ActiveSession { store.session }

    var body: some View {
        GeometryReader { proxy in
            ring(diameter: proxy.size.width)
        }
    }

    private func ring(diameter: CGFloat) -> some View {
        TimelineView(.periodic(from: .now, by: session.isRunning ? Tokens.ringRefreshInterval : Tokens.idleRefreshInterval)) { context in
            ZStack {
                // 背景圆环
                Circle()
                    .stroke(lineWidth: Tokens.ringLineWidth)
                    .foregroundStyle(session.phase.themeColor.opacity(DesignTokens.Opacity.track))

                TimerRingArc(session: session)

                VStack(spacing: DesignTokens.Spacing.sm) {
                    TimerDigits(session: session, date: context.date, fontSize: diameter * Tokens.digitsToDiameter)
                    if session.isPaused { PausedBadge() }
                }
                .padding(Tokens.ringLineWidth * 2)
            }
            .timerAccessibility(session, at: context.date)
        }
    }
}

/// 进度圆环。单独刷新：不足 1 分钟的阶段走得细，数字不用跟着重算
private struct TimerRingArc: View {
    let session: ActiveSession

    private typealias Tokens = DesignTokens.Timer

    /// 每秒走一格；不足 1 分钟的阶段一格太大，走得更细
    private var refreshInterval: TimeInterval {
        guard session.isRunning else { return Tokens.idleRefreshInterval }
        guard session.config.isShort(session.phase) else { return Tokens.ringRefreshInterval }
        return max(Tokens.ringFastestInterval, Double(session.plannedSeconds) / Tokens.ringShortSteps)
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: refreshInterval)) { context in
            let progress = session.progress(at: context.date)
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
                // 运行中一格的变化很小，不做动画（逐秒接力的线性动画会让画面一直在渲染）；
                // 开始 / 重置 / 跳过等跳变仍有过渡
                .animation(session.isRunning ? nil : .default, value: progress)
        }
    }
}

// MARK: - 预览

#Preview {
    TimerRingView()
        .environment(TimerStore.shared)
        .frame(width: DesignTokens.Timer.ringMaxDiameter, height: DesignTokens.Timer.ringMaxDiameter)
}
