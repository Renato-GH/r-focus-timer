//
//  TimerPreset.swift
//  FocusTimer
//
//  计时预设的展示与转换（模型定义见 SchemaV1）
//

import Foundation
import SwiftData

extension TimerPreset {
    /// 列表里可见的预设（未隐藏），按顺序排好；快捷指令与「第一个预设」共用
    static var visibleDescriptor: FetchDescriptor<TimerPreset> {
        FetchDescriptor(predicate: #Predicate { !$0.isHidden }, sortBy: [SortDescriptor(\.order)])
    }

    /// 显示名称：内置预设跟随界面语言，自定义预设原样显示
    ///
    /// store 里的内置预设名固定用中文原名，不随语言变化，已有数据不需要迁移。
    var displayName: String {
        guard isBuiltIn else { return name }
        return switch name {
        case "经典": String(localized: "Classic")
        case "短冲刺": String(localized: "Short Sprint")
        case "深度工作": String(localized: "Deep Work")
        case "微专注": String(localized: "Micro Focus")
        default: name
        }
    }

    /// 拷贝成值类型配置，供计时状态使用
    var sessionConfig: SessionConfig {
        SessionConfig(presetID: id, presetName: displayName, workSeconds: workSeconds, restSeconds: restSeconds)
    }

    /// 显示文本（如 "25+5" 或 "25:30+05:00"）
    var displayText: String {
        if workSeconds % 60 == 0 && restSeconds % 60 == 0 {
            return "\(workSeconds / 60)+\(restSeconds / 60)"
        }
        return String(format: "%d:%02d+%d:%02d",
                      workSeconds / 60, workSeconds % 60, restSeconds / 60, restSeconds % 60)
    }

    /// 详细描述
    var detailedDescription: String {
        "\(focusDescription) · \(breakDescription)"
    }

    var focusDescription: String { String(localized: "Focus \(Self.durationText(workSeconds))") }
    var breakDescription: String { String(localized: "Break \(Self.durationText(restSeconds))") }

    private static func durationText(_ seconds: Int) -> String {
        seconds % 60 == 0
            ? String(localized: "preset.minutes", defaultValue: "\(seconds / 60) min")
            : String(localized: "\(seconds / 60) min \(seconds % 60, specifier: "%02lld") sec")
    }
}

// MARK: - 内置预设

extension TimerPreset {
    /// 内置预设列表（名称是写进 store 的固定标识，界面显示用 displayName）
    static func builtInPresets() -> [TimerPreset] {
        [
            TimerPreset(name: "经典", workSeconds: 25 * 60, restSeconds: 5 * 60, order: 0, isBuiltIn: true),
            TimerPreset(name: "短冲刺", workSeconds: 15 * 60, restSeconds: 3 * 60, order: 1, isBuiltIn: true),
            TimerPreset(name: "深度工作", workSeconds: 50 * 60, restSeconds: 10 * 60, order: 2, isBuiltIn: true),
            TimerPreset(name: "52/17", workSeconds: 52 * 60, restSeconds: 17 * 60, order: 3, isBuiltIn: true),
            TimerPreset(name: "微专注", workSeconds: 10 * 60, restSeconds: 2 * 60, order: 4, isBuiltIn: true)
        ]
    }
}
