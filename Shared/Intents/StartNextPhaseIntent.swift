//
//  StartNextPhaseIntent.swift
//  FocusTimer
//
//  AlarmKit 闹钟上的「开始下一阶段」按钮（遵循 LiveActivityIntent → 在 App 进程执行，锁屏也可用）
//  与扩展共用：闹钟的实时活动由扩展渲染，扩展里只编译类型本身
//

#if os(iOS)
import AppIntents

struct StartNextPhaseIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Start Next Phase"
    /// 只供闹钟按钮使用，不出现在快捷指令里（公开的计时 Intent 见 TimerIntents.swift）
    static let isDiscoverable = false

    @Parameter(title: "Alarm ID") var alarmID: String

    init() {}

    init(alarmID: String) {
        self.alarmID = alarmID
    }

    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        await TimerStore.shared.startNextPhase(fromAlarm: alarmID)
        #endif
        return .result()
    }
}
#endif
