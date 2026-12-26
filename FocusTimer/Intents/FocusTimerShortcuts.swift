//
//  FocusTimerShortcuts.swift
//  FocusTimer
//
//  App Shortcuts：安装后自动出现在「快捷指令」和 Siri 里，不需要用户手动添加
//
//  每条短语都必须包含 App 名称；不需要 Siri capability（免费账号可用）。
//

import AppIntents

struct FocusTimerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartTimerIntent(),
            phrases: [
                "用\(.applicationName)开始专注",
                "\(.applicationName)开始专注",
                "用\(.applicationName)开始计时",
                "\(.applicationName)开始一轮专注"
            ],
            shortTitle: "开始专注",
            systemImageName: "play.fill"
        )
        AppShortcut(
            intent: PauseTimerIntent(),
            phrases: [
                "暂停\(.applicationName)",
                "用\(.applicationName)暂停计时"
            ],
            shortTitle: "暂停计时",
            systemImageName: "pause.fill"
        )
        AppShortcut(
            intent: ResumeTimerIntent(),
            phrases: [
                "继续\(.applicationName)",
                "用\(.applicationName)继续计时"
            ],
            shortTitle: "继续计时",
            systemImageName: "playpause.fill"
        )
        AppShortcut(
            intent: SkipPhaseIntent(),
            phrases: [
                "\(.applicationName)跳过当前阶段",
                "用\(.applicationName)跳过这一阶段"
            ],
            shortTitle: "跳过阶段",
            systemImageName: "forward.fill"
        )
        AppShortcut(
            intent: ResetTimerIntent(),
            phrases: [
                "重置\(.applicationName)",
                "用\(.applicationName)重置计时"
            ],
            shortTitle: "重置计时",
            systemImageName: "arrow.counterclockwise"
        )
    }
}
