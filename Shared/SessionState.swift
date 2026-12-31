//
//  SessionState.swift
//  FocusTimer
//
//  计时状态（值类型，可持久化）：运行中只存结束时刻，暂停时只存剩余时长
//

import Foundation

/// 番茄钟阶段
nonisolated enum Phase: String, Codable, Sendable, CaseIterable {
    case work
    case rest

    /// 下一阶段
    var next: Phase {
        self == .work ? .rest : .work
    }
}

/// 会话配置：选中预设时拷贝成值，状态里不持有任何 @Model 引用
nonisolated struct SessionConfig: Codable, Hashable, Sendable {
    var presetID: UUID?
    var presetName: String
    var workSeconds: Int
    var restSeconds: Int

    /// 指定阶段的时长（秒，至少 1 秒）
    func seconds(for phase: Phase) -> Int {
        max(1, phase == .work ? workSeconds : restSeconds)
    }

    /// 不足这么多秒算短阶段：专注不写记录，时间按秒显示，三环不凑整圈
    static let shortPhaseLimit = 60

    func isShort(_ phase: Phase) -> Bool {
        seconds(for: phase) < Self.shortPhaseLimit
    }

    /// 专注是否写进记录
    var recordsFocus: Bool { !isShort(.work) }

    /// 没有任何预设时使用的配置
    static let fallback = SessionConfig(
        presetID: nil,
        presetName: String(localized: "Classic"),
        workSeconds: 25 * 60,
        restSeconds: 5 * 60
    )
}

/// 当前计时会话
nonisolated enum ActiveSession: Codable, Equatable, Sendable {
    case idle(phase: Phase, config: SessionConfig)
    case running(phase: Phase, config: SessionConfig,
                 phaseStart: Date, endDate: Date,
                 pauseCount: Int, unattendedCycles: Int)
    case paused(phase: Phase, config: SessionConfig,
                phaseStart: Date, remaining: TimeInterval,
                pauseCount: Int, unattendedCycles: Int)

    var phase: Phase {
        switch self {
        case .idle(let phase, _), .running(let phase, _, _, _, _, _), .paused(let phase, _, _, _, _, _):
            return phase
        }
    }

    var config: SessionConfig {
        switch self {
        case .idle(_, let config), .running(_, let config, _, _, _, _), .paused(_, let config, _, _, _, _):
            return config
        }
    }

    var isIdle: Bool {
        if case .idle = self { return true }
        return false
    }

    var isRunning: Bool {
        if case .running = self { return true }
        return false
    }

    var isPaused: Bool {
        if case .paused = self { return true }
        return false
    }

    /// 运行中的结束时刻
    var endDate: Date? {
        if case .running(_, _, _, let endDate, _, _) = self { return endDate }
        return nil
    }

    /// 运行 / 暂停中的阶段开始时刻
    var phaseStart: Date? {
        switch self {
        case .running(_, _, let start, _, _, _), .paused(_, _, let start, _, _, _): start
        case .idle: nil
        }
    }

    /// 当前阶段的计划时长（秒）
    var plannedSeconds: Int {
        config.seconds(for: phase)
    }

    /// 指定时刻的剩余时长（秒，不小于 0）
    func remaining(at now: Date) -> TimeInterval {
        switch self {
        case .idle:
            return TimeInterval(plannedSeconds)
        case .running(_, _, _, let endDate, _, _):
            return max(0, endDate.timeIntervalSince(now))
        case .paused(_, _, _, let remaining, _, _):
            return max(0, remaining)
        }
    }

    /// 指定时刻的进度（0...1）
    func progress(at now: Date) -> Double {
        let total = TimeInterval(plannedSeconds)
        return min(1, max(0, (total - remaining(at: now)) / total))
    }
}
