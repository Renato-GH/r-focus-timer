//
//  FocusTimerShortcuts.swift
//  FocusTimer
//
//  App Shortcuts：安装后自动出现在「快捷指令」和 Siri 里，不需要用户手动添加
//
//  短语的中文翻译在 AppShortcuts.xcstrings（以每组第一条英文短语为 key）。
//  每条短语都必须包含 App 名称；不需要 Siri capability（免费账号可用）。
//

import AppIntents

struct FocusTimerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartTimerIntent(),
            phrases: [
                "Start focusing with \(.applicationName)",
                "Start \(.applicationName)",
                "Start a timer with \(.applicationName)",
                "Start a focus session with \(.applicationName)"
            ],
            shortTitle: "Start Focusing",
            systemImageName: "play.fill"
        )
        AppShortcut(
            intent: PauseTimerIntent(),
            phrases: [
                "Pause \(.applicationName)",
                "Pause the timer in \(.applicationName)"
            ],
            shortTitle: "Pause Timer",
            systemImageName: "pause.fill"
        )
        AppShortcut(
            intent: ResumeTimerIntent(),
            phrases: [
                "Resume \(.applicationName)",
                "Resume the timer in \(.applicationName)"
            ],
            shortTitle: "Resume Timer",
            systemImageName: "playpause.fill"
        )
        AppShortcut(
            intent: SkipPhaseIntent(),
            phrases: [
                "Skip the current phase in \(.applicationName)",
                "Skip this phase in \(.applicationName)"
            ],
            shortTitle: "Skip Phase",
            systemImageName: "forward.fill"
        )
        AppShortcut(
            intent: ResetTimerIntent(),
            phrases: [
                "Reset \(.applicationName)",
                "Reset the timer in \(.applicationName)"
            ],
            shortTitle: "Reset Timer",
            systemImageName: "arrow.counterclockwise"
        )
    }
}
