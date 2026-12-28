//
//  TimerIntents.swift
//  FocusTimer
//
//  计时控制 Intent：Siri / 快捷指令、实时活动按钮、小组件按钮、控制中心控件共用
//
//  iOS 上遵循 LiveActivityIntent：无论从哪里触发，都在 App 进程执行（App 被划掉也会在后台拉起）。
//  扩展里只编译类型本身（按钮需要引用），perform 不会在扩展进程运行。
//

import AppIntents

#if os(iOS)
/// iOS：在 App 进程执行，可以启动 / 更新实时活动
typealias TimerControlIntent = LiveActivityIntent
#else
typealias TimerControlIntent = AppIntent
#endif

/// Intent 对计时器的操作（由 App 里的 TimerStore 执行）
nonisolated enum TimerIntentAction: Sendable {
    case start
    case pause
    case resume
    case skip
    case reset
}

/// 执行操作并返回给 Siri 的回复
@MainActor
private func runTimerAction(_ action: TimerIntentAction) -> String {
    #if WIDGET_EXTENSION
    ""
    #else
    TimerStore.shared.perform(action)
    #endif
}

struct StartTimerIntent: TimerControlIntent {
    static let title: LocalizedStringResource = "Start Focusing"
    static let description = IntentDescription("Starts the timer for the current phase, or resumes it if paused.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(runTimerAction(.start))")
    }
}

struct PauseTimerIntent: TimerControlIntent {
    static let title: LocalizedStringResource = "Pause Timer"
    static let description = IntentDescription("Pauses the running timer.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(runTimerAction(.pause))")
    }
}

struct ResumeTimerIntent: TimerControlIntent {
    static let title: LocalizedStringResource = "Resume Timer"
    static let description = IntentDescription("Resumes the paused timer.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(runTimerAction(.resume))")
    }
}

struct SkipPhaseIntent: TimerControlIntent {
    static let title: LocalizedStringResource = "Skip Current Phase"
    static let description = IntentDescription("Ends the current phase and moves to the next one. Skipped focus sessions don’t count as completed.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(runTimerAction(.skip))")
    }
}

struct ResetTimerIntent: TimerControlIntent {
    static let title: LocalizedStringResource = "Reset Timer"
    static let description = IntentDescription("Stops the timer and returns to the start of the focus phase without recording the session.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(runTimerAction(.reset))")
    }
}

/// 控制中心的开始 / 暂停开关
struct ToggleTimerIntent: SetValueIntent, TimerControlIntent {
    static let title: LocalizedStringResource = "Start or Pause Timer"
    /// 只供控制中心开关使用，快捷指令里用上面几个
    static let isDiscoverable = false

    @Parameter(title: "Running") var value: Bool

    @MainActor
    func perform() async throws -> some IntentResult {
        // 开始在暂停时会继续，与开关「计时中」的语义一致
        _ = runTimerAction(value ? .start : .pause)
        return .result()
    }
}
