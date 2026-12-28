//
//  TimerDisplay.swift
//  FocusTimer
//
//  计时状态的展示快照：实时活动、小组件、控制中心、Mac 菜单栏共用
//
//  App 在每次状态变化后把「当前 + 自动循环推演出的后续阶段」写成一串 TimerDisplay，
//  小组件按 validFrom 排成时间线，后台阶段切换时不需要 App 运行也能显示正确阶段。
//

import Foundation

nonisolated struct TimerDisplay: Codable, Hashable, Sendable {
    enum Status: String, Codable, Hashable, Sendable {
        case idle
        case running
        case paused
    }

    var status: Status
    var phase: Phase
    var presetName: String
    var plannedSeconds: Int
    /// 阶段开始时刻（暂停 / 继续不变；空闲时等于 validFrom），用作实时活动的阶段标识
    var phaseStart: Date
    /// 这段状态开始生效的时刻
    var validFrom: Date
    /// 运行中为阶段结束时刻；暂停 / 空闲时为 validFrom + 剩余时长，只用于换算
    var endDate: Date
    /// 暂停 / 空闲时的剩余秒数（静止值）
    var remainingSeconds: TimeInterval

    init(session: ActiveSession, at date: Date) {
        let remaining = session.remaining(at: date)
        status = switch session {
        case .idle: .idle
        case .running: .running
        case .paused: .paused
        }
        phase = session.phase
        presetName = session.config.presetName
        plannedSeconds = session.plannedSeconds
        phaseStart = session.phaseStart ?? date
        validFrom = date
        endDate = session.endDate ?? date.addingTimeInterval(remaining)
        remainingSeconds = remaining
    }

    var isRunning: Bool { status == .running }
    var isPaused: Bool { status == .paused }
    var isIdle: Bool { status == .idle }

    /// 倒计时区间：起点 = 结束 - 计划时长（暂停过的阶段会整体后移），
    /// 供 `Text(timerInterval:)` 与 `ProgressView(timerInterval:)` 使用
    var timerRange: ClosedRange<Date> {
        endDate.addingTimeInterval(-TimeInterval(plannedSeconds))...endDate
    }

    /// 指定时刻的剩余秒数
    func remaining(at now: Date) -> TimeInterval {
        isRunning ? max(0, endDate.timeIntervalSince(now)) : remainingSeconds
    }

    /// 指定时刻的进度（0...1）
    func progress(at now: Date) -> Double {
        let total = TimeInterval(max(1, plannedSeconds))
        return min(1, max(0, (total - remaining(at: now)) / total))
    }

    /// 剩余时间文本（m:ss，超过一小时显示为分钟总数）
    func remainingText(at now: Date) -> String {
        Self.remainingText(remaining(at: now))
    }

    /// 剩余时间文本：秒向上取整，分钟不补零，与系统倒计时 `Text(timerInterval:)` 的格式一致
    static func remainingText(_ remaining: TimeInterval) -> String {
        Duration.seconds(remaining.rounded(.up)).formatted(.time(pattern: .minuteSecond))
    }

    /// 时间线里 `now` 时刻生效的那一段
    static func current(in timeline: [TimerDisplay], at now: Date) -> TimerDisplay? {
        timeline.last { $0.validFrom <= now } ?? timeline.first
    }
}

// MARK: - 状态文字

nonisolated extension TimerDisplay {
    /// 「专注中 · 经典」「已暂停 · 经典」「准备专注 · 经典」
    var statusLine: String {
        let state = switch (status, phase) {
        case (.running, .work): String(localized: "Focusing")
        case (.running, .rest): String(localized: "On break")
        case (.paused, _): String(localized: "Paused")
        case (.idle, .work): String(localized: "Ready to focus")
        case (.idle, .rest): String(localized: "Ready for a break")
        }
        return "\(state) · \(presetName)"
    }

    /// 状态图标：暂停时显示暂停，否则显示阶段图标
    var statusSymbolName: String {
        isPaused ? "pause.fill" : phase.symbolName
    }

    /// 阶段结束后仍在显示的实时活动
    var endedLine: String {
        String(localized: "\(phase.shortName) ended")
    }

    /// 没有任何快照时的占位（刚安装、还没打开过 App）
    static let placeholder = TimerDisplay(session: .idle(phase: .work, config: .fallback), at: .now)
}
