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
                return "\(session.phase.displayName)已经在计时了"
            case .paused:
                send(.resume)
                return "继续\(session.phase.displayName)"
            case .idle:
                send(.start)
                return "开始\(session.phase.displayName)，\(Self.minutesText(session.plannedSeconds))"
            }

        case .resume:
            guard session.isPaused else {
                return session.isRunning ? "\(session.phase.displayName)已经在计时了" : "没有暂停中的计时"
            }
            send(.resume)
            return "继续\(session.phase.displayName)"

        case .pause:
            guard session.isRunning else { return "当前没有在计时" }
            send(.pause)
            return "已暂停\(session.phase.displayName)"

        case .skip:
            guard !session.isIdle else { return "当前没有在计时" }
            send(.skip)
            return "已跳过，下一阶段：\(session.phase.displayName)"

        case .reset:
            send(.reset)
            return "已重置计时"
        }
    }

    private static func minutesText(_ seconds: Int) -> String {
        seconds % 60 == 0 ? "\(seconds / 60) 分钟" : "\(seconds / 60) 分 \(seconds % 60) 秒"
    }
}
