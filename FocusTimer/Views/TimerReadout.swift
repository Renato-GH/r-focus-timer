//
//  TimerReadout.swift
//  FocusTimer
//
//  倒计时数字、「已暂停」标记和旁白读法：圆环和三环两种计时界面共用
//

import SwiftUI

/// 倒计时数字
struct TimerDigits: View {
    let session: ActiveSession
    let date: Date
    let fontSize: CGFloat

    /// 不足 1 分钟的阶段始终显示秒数，否则会一直停在「1」
    private var showsSeconds: Bool {
        AppSettingsManager.shared.showSeconds || session.config.isShort(session.phase)
    }

    var body: some View {
        timeText
            .font(.system(size: fontSize, weight: .bold, design: .rounded))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(DesignTokens.Timer.digitsMinimumScale)
            .foregroundStyle(session.phase.themeColor)
    }

    /// 剩余时间：运行中且显示秒数时交给系统倒计时，其余情况按时刻计算
    @ViewBuilder
    private var timeText: some View {
        let remaining = session.remaining(at: date)
        if showsSeconds, let endDate = session.endDate, endDate > date {
            Text(timerInterval: date...endDate, countsDown: true, showsHours: false)
        } else if showsSeconds {
            // 与系统倒计时的格式一致（分钟不补零），开始 / 暂停时不跳变
            Text(TimerDisplay.remainingText(remaining))
        } else {
            // 关闭「显示秒数」时向上取整到分钟
            Text("\(Int((remaining / 60).rounded(.up)))")
        }
    }
}

/// 「已暂停」标记
struct PausedBadge: View {
    var body: some View {
        Text("Paused")
            .font(AppFont.label)
            .foregroundStyle(.secondary)
            .padding(.horizontal, DesignTokens.Spacing.sm)
            .padding(.vertical, DesignTokens.Spacing.xxs)
            .background(.interruption.opacity(DesignTokens.Opacity.halo), in: Capsule())
    }
}

extension View {
    /// 整块计时界面在旁白里是一个元素，读出阶段和剩余时间
    func timerAccessibility(_ session: ActiveSession, at date: Date) -> some View {
        accessibilityElement(children: .ignore)
            .accessibilityLabel("\(session.phase.displayName) remaining")
            .accessibilityValue(session.accessibilityValue(at: date))
    }
}

extension ActiveSession {
    /// 旁白读出的剩余时间，如「12 分 30 秒，已暂停」「8 秒」
    fileprivate func accessibilityValue(at date: Date) -> String {
        let seconds = Int(remaining(at: date).rounded(.up))
        let value = DurationText.spoken(seconds)
        if isPaused {
            return String(localized: "\(value), paused")
        } else if isIdle {
            return String(localized: "\(value), not started")
        }
        return value
    }
}
