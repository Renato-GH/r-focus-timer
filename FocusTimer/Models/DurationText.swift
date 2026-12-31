//
//  DurationText.swift
//  FocusTimer
//
//  时长的文字写法：预设说明、通知、实时活动、快捷指令、旁白共用。不足 1 分钟只写秒
//

import Foundation

nonisolated enum DurationText {
    /// 计划时长：「25 分钟」「1 分 05 秒」「30 秒」
    static func planned(_ seconds: Int) -> String {
        if seconds < 60 { return secondsOnly(seconds) }
        return seconds % 60 == 0
            ? String(localized: "preset.minutes", defaultValue: "\(seconds / 60) min")
            : String(localized: "\(seconds / 60) min \(seconds % 60, specifier: "%02lld") sec")
    }

    /// 读出来的时长：「12 分 5 秒」「30 秒」
    static func spoken(_ seconds: Int) -> String {
        seconds < 60 ? secondsOnly(seconds) : String(localized: "\(seconds / 60) min \(seconds % 60) sec")
    }

    private static func secondsOnly(_ seconds: Int) -> String { String(localized: "\(seconds) sec") }
}
