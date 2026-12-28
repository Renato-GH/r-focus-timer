//
//  FocusTimerFocusFilter.swift
//  FocusTimer
//
//  专注模式过滤器：在「设置 › 专注模式 › 专注模式过滤器」里为某个专注模式指定默认预设，
//  进入该专注模式时切换到这个预设（只在空闲时生效，不打断正在进行的计时）
//

import AppIntents
import Foundation

struct FocusTimerFocusFilter: SetFocusFilterIntent {
    static let title: LocalizedStringResource = "Timer Preset"
    static let description = IntentDescription("When this Focus turns on, R-FocusTimer switches to the timer preset you choose. A running timer isn’t interrupted.")

    @Parameter(title: "Preset") var preset: PresetEntity?

    var displayRepresentation: DisplayRepresentation {
        if let preset {
            DisplayRepresentation(title: "Switch to “\(preset.name)”", subtitle: "\(preset.summary)")
        } else {
            DisplayRepresentation(title: "Don’t Switch Preset")
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        // 退出专注模式时系统会用空参数再调用一次：保持当前预设不变
        guard let id = preset?.id,
              let current = try await PresetQuery().entities(for: [id]).first else {
            return .result()
        }
        // 用最新的预设内容（过滤器保存后预设可能被编辑过）；引擎只在空闲时接受切换
        TimerStore.shared.send(.select(current.config))
        return .result()
    }
}
