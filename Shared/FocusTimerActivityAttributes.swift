//
//  FocusTimerActivityAttributes.swift
//  FocusTimer
//
//  自有实时活动（普通通知模式）：锁屏、灵动岛、StandBy、Apple Watch 智能叠放
//

#if os(iOS)
import ActivityKit
import Foundation

nonisolated struct FocusTimerActivityAttributes: ActivityAttributes, Hashable {
    typealias ContentState = TimerDisplay

    /// 阶段标识：同一阶段（暂停 / 继续）只更新内容，换阶段时结束旧活动、启动新活动
    var phase: Phase
    var phaseStart: Date
}

extension TimerDisplay {
    /// 这一段状态对应的实时活动标识
    nonisolated var activityAttributes: FocusTimerActivityAttributes {
        FocusTimerActivityAttributes(phase: phase, phaseStart: phaseStart)
    }
}
#endif
