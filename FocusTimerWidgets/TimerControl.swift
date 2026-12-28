//
//  TimerControl.swift
//  FocusTimerWidgets
//
//  控制中心 / 锁屏 / 操作按钮控件：开始与暂停切换
//
//  开关执行 ToggleTimerIntent（LiveActivityIntent），在 App 进程里生效，App 被划掉也会在后台拉起。
//  小尺寸控件只显示图标，开 / 关由系统着色区分。
//

import SwiftUI
import WidgetKit
import AppIntents

struct TimerControl: ControlWidget {
    static let kind = "io.github.renato-gh.R-FocusTimer.TimerControl"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind, provider: Provider()) { isRunning in
            ControlWidgetToggle("R-FocusTimer", isOn: isRunning, action: ToggleTimerIntent()) { isOn in
                // 一格大小时只显示图标：用和实时活动、菜单栏一致的专注图标，开关状态由系统着色区分（真机反馈）
                Label(isOn ? "Running" : "Stopped", systemImage: Phase.work.symbolName)
            }
            .tint(.workPrimary)
        }
        .displayName("Start / Pause Timer")
        .description("Start or pause the current phase from Control Center.")
    }

    struct Provider: ControlValueProvider {
        var previewValue: Bool { false }

        func currentValue() async throws -> Bool {
            SessionSnapshotStore.live().display(at: .now)?.isRunning ?? false
        }
    }
}
