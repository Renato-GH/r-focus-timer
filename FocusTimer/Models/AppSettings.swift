//
//  AppSettings.swift
//  FocusTimer
//
//  应用设置管理（单一数据源，@Observable）
//

import Foundation
import SwiftUI

/// 阶段结束提示音（App 自带的 .caf，前台播放与通知共用同一文件）
///
/// rawValue 即文件名（不含扩展名），文件在 Resources/Sounds，均为 ffmpeg 合成的占位音。
enum SoundType: String, CaseIterable, Codable {
    case bell
    case chime
    case bowl
    case marimba
    case harp
    case keys
    case droplet
    case musicBox
    case pad
    case dingDong

    var displayName: String {
        switch self {
        case .bell: String(localized: "Bell")
        case .chime: String(localized: "Wind Chime")
        case .bowl: String(localized: "Singing Bowl")
        case .marimba: String(localized: "Marimba")
        case .harp: String(localized: "Harp")
        case .keys: String(localized: "Electric Piano")
        case .droplet: String(localized: "Water Drop")
        case .musicBox: String(localized: "Music Box")
        case .pad: String(localized: "Warm Pad")
        case .dingDong: String(localized: "Ding-Dong")
        }
    }

    /// 打包在 App 里的音频文件名
    var fileName: String { "\(rawValue).caf" }
}

/// 应用主题
enum AppTheme: String, CaseIterable, Codable {
    case light = "light"
    case dark = "dark"
    case system = "system"

    var displayName: String {
        switch self {
        case .light:
            return String(localized: "Light")
        case .dark:
            return String(localized: "Dark")
        case .system:
            return String(localized: "System")
        }
    }

    /// 转换为 ColorScheme
    var colorScheme: ColorScheme? {
        switch self {
        case .light:
            return .light
        case .dark:
            return .dark
        case .system:
            return nil
        }
    }
}

/// 计时界面
enum TimerFace: String, CaseIterable, Codable {
    /// 圆环，数字在环内
    case ring
    /// 三环万向架，数字在下方
    case gimbal

    var displayName: String {
        switch self {
        case .ring: String(localized: "Ring")
        case .gimbal: String(localized: "Gimbal")
        }
    }
}

extension AlertStyle {
    var displayName: String {
        switch self {
        case .notification: String(localized: "Notification")
        case .alarm: String(localized: "Alarm")
        }
    }
}

/// 应用设置管理器
///
/// 全部设置经由该单例读写，并同步持久化到 UserDefaults。
/// 视图与运行时服务（计时器、声音、触觉、通知）都从这里读取，
/// 不要再另行使用 @AppStorage 直接读写 UserDefaults，避免双数据源分叉。
@Observable
@MainActor
final class AppSettingsManager {
    // MARK: - 单例
    static let shared = AppSettingsManager()

    // MARK: - UserDefaults 键（读写共用，避免两处拼写分叉）

    private enum Key {
        static let sound = "notification.sound"
        static let alert = "notification.alert"
        static let vibration = "notification.vibration"
        static let alertStyle = "notification.alertStyle"
        static let soundFile = "notification.soundFile"
        static let autoLoop = "timer.autoLoop"
        static let showSeconds = "timer.showSeconds"
        static let theme = "ui.theme"
        static let timerFace = "ui.timerFace"
    }

    // MARK: - 通知设置

    var soundEnabled: Bool = UserDefaults.standard.object(forKey: Key.sound) as? Bool ?? true {
        didSet { UserDefaults.standard.set(soundEnabled, forKey: Key.sound) }
    }

    var alertEnabled: Bool = UserDefaults.standard.object(forKey: Key.alert) as? Bool ?? true {
        didSet { UserDefaults.standard.set(alertEnabled, forKey: Key.alert) }
    }

    var vibrationEnabled: Bool = UserDefaults.standard.object(forKey: Key.vibration) as? Bool ?? true {
        didSet { UserDefaults.standard.set(vibrationEnabled, forKey: Key.vibration) }
    }

    /// 到点提醒方式（闹钟仅 iOS 可选）
    var alertStyle: AlertStyle = AlertStyle(rawValue: UserDefaults.standard.string(forKey: Key.alertStyle) ?? "") ?? .notification {
        didSet { UserDefaults.standard.set(alertStyle.rawValue, forKey: Key.alertStyle) }
    }

    var soundType: SoundType = SoundType(rawValue: UserDefaults.standard.string(forKey: Key.soundFile) ?? "") ?? .bell {
        didSet { UserDefaults.standard.set(soundType.rawValue, forKey: Key.soundFile) }
    }

    // MARK: - 计时设置

    var autoLoop: Bool = UserDefaults.standard.bool(forKey: Key.autoLoop) {
        didSet { UserDefaults.standard.set(autoLoop, forKey: Key.autoLoop) }
    }

    var showSeconds: Bool = UserDefaults.standard.object(forKey: Key.showSeconds) as? Bool ?? true {
        didSet { UserDefaults.standard.set(showSeconds, forKey: Key.showSeconds) }
    }

    // MARK: - 界面设置

    var theme: AppTheme = AppTheme(rawValue: UserDefaults.standard.string(forKey: Key.theme) ?? "") ?? .system {
        didSet { UserDefaults.standard.set(theme.rawValue, forKey: Key.theme) }
    }

    var timerFace: TimerFace = TimerFace(rawValue: UserDefaults.standard.string(forKey: Key.timerFace) ?? "") ?? .ring {
        didSet { UserDefaults.standard.set(timerFace.rawValue, forKey: Key.timerFace) }
    }

    // MARK: - 方法

    /// 重置所有设置为默认值
    func resetToDefaults() {
        soundEnabled = true
        alertEnabled = true
        vibrationEnabled = true
        soundType = .bell
        alertStyle = .notification
        autoLoop = false
        showSeconds = true
        theme = .system
        timerFace = .ring
    }
}

// MARK: - 提醒模式

extension AppSettingsManager {
    /// 实际生效的提醒方式：选了闹钟但未获 AlarmKit 授权（或在 Mac 上）时退回普通通知
    ///
    /// AlarmService.isAuthorized 可观察，系统设置里撤销授权后读到这里的视图与设置观察都会更新。
    var effectiveAlertStyle: AlertStyle {
        #if os(iOS)
        alertStyle == .alarm && AlarmService.shared.isAuthorized ? .alarm : .notification
        #else
        .notification
        #endif
    }

    /// 引擎与各服务共用的提醒设置：只在这里从设置与授权状态构造，下游不再各自回读单例
    var engineSettings: EngineSettings {
        EngineSettings(autoLoop: autoLoop, alertStyle: effectiveAlertStyle, alertsEnabled: alertEnabled)
    }
}
