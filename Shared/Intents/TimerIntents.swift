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
    static let title: LocalizedStringResource = "开始专注"
    static let description = IntentDescription("开始当前阶段的计时；暂停中则继续。")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(runTimerAction(.start))")
    }
}

struct PauseTimerIntent: TimerControlIntent {
    static let title: LocalizedStringResource = "暂停计时"
    static let description = IntentDescription("暂停正在进行的计时。")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(runTimerAction(.pause))")
    }
}

struct ResumeTimerIntent: TimerControlIntent {
    static let title: LocalizedStringResource = "继续计时"
    static let description = IntentDescription("继续已暂停的计时。")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(runTimerAction(.resume))")
    }
}

struct SkipPhaseIntent: TimerControlIntent {
    static let title: LocalizedStringResource = "跳过当前阶段"
    static let description = IntentDescription("结束当前阶段并切换到下一阶段；跳过的专注不计入完成次数。")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(runTimerAction(.skip))")
    }
}

struct ResetTimerIntent: TimerControlIntent {
    static let title: LocalizedStringResource = "重置计时"
    static let description = IntentDescription("停止计时并回到专注阶段的起点，不记录本次专注。")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(runTimerAction(.reset))")
    }
}

/// 控制中心的开始 / 暂停开关
struct ToggleTimerIntent: SetValueIntent, TimerControlIntent {
    static let title: LocalizedStringResource = "开始或暂停计时"
    /// 只供控制中心开关使用，快捷指令里用上面几个
    static let isDiscoverable = false

    @Parameter(title: "计时中") var value: Bool

    @MainActor
    func perform() async throws -> some IntentResult {
        // 开始在暂停时会继续，与开关「计时中」的语义一致
        _ = runTimerAction(value ? .start : .pause)
        return .result()
    }
}
