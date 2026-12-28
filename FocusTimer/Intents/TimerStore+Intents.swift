//
//  TimerStore+Intents.swift
//  FocusTimer
//
//  执行 Siri / 快捷指令 / 实时活动 / 小组件 / 控制中心触发的计时操作
//

import Foundation

extension TimerStore {
    /// 执行 Intent 的操作，返回给 Siri 的回复
    func perform(_ action: TimerIntentAction) -> String {
        // 先补齐后台期间结束的阶段，再按最新状态判断
        send(.reconcile)
        switch action {
        case .start:
            switch session {
            case .running:
                return String(localized: "\(session.phase.displayName) is already running")
            case .paused:
                send(.resume)
                return String(localized: "Resuming \(session.phase.displayName)")
            case .idle:
                send(.start)
                return String(localized: "Starting \(session.phase.displayName), \(Self.minutesText(session.plannedSeconds))")
            }

        case .resume:
            guard session.isPaused else {
                return session.isRunning ? String(localized: "\(session.phase.displayName) is already running") : String(localized: "There’s no paused timer")
            }
            send(.resume)
            return String(localized: "Resuming \(session.phase.displayName)")

        case .pause:
            guard session.isRunning else { return String(localized: "The timer isn’t running") }
            send(.pause)
            return String(localized: "\(session.phase.displayName) paused")

        case .skip:
            guard !session.isIdle else { return String(localized: "The timer isn’t running") }
            send(.skip)
            return String(localized: "Skipped. Next phase: \(session.phase.displayName)")

        case .reset:
            send(.reset)
            return String(localized: "Timer reset")
        }
    }

    private static func minutesText(_ seconds: Int) -> String {
        seconds % 60 == 0
            ? String(localized: "\(seconds / 60) minutes")
            : String(localized: "\(seconds / 60) min \(seconds % 60) sec")
    }
}
