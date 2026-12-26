//
//  FocusTimerAlarmMetadata.swift
//  FocusTimer
//
//  AlarmKit 闹钟附带的元数据：App 调度闹钟时写入，扩展里的闹钟实时活动读取
//

#if os(iOS)
import AlarmKit

nonisolated struct FocusTimerAlarmMetadata: AlarmMetadata {
    var endingPhase: Phase = .work
}
#endif
