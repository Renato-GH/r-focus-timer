//
//  SettingsViewModel.swift
//  FocusTimer
//
//  设置界面状态：通知权限、提醒方式、测试音效（预设读写见 @Query 与 PresetService）
//

import SwiftUI
import UserNotifications
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// 设置 ViewModel
@Observable
@MainActor
final class SettingsViewModel {
    // MARK: - 属性

    /// 应用设置
    let settings = AppSettingsManager.shared

    /// 是否显示重置确认弹窗
    var showResetConfirmAlert = false

    /// 是否显示清除记录确认弹窗
    var showClearRecordsAlert = false

    /// 通知权限状态（由 NotificationService 持有，回到前台时刷新）
    var notificationStatus: UNAuthorizationStatus {
        NotificationService.shared.authorizationStatus
    }

    // MARK: - 计算属性

    /// 是否有通知权限
    var hasNotificationPermission: Bool {
        notificationStatus.isGranted
    }

    /// 关于页显示的版本号，如「1.0（1）」
    var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "—"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        return String(localized: "\(version) (\(build))")
    }

    // MARK: - 通知权限

    /// 请求通知权限
    func requestNotificationPermission() async {
        _ = await NotificationService.shared.requestAuthorization()
    }

    /// 打开系统通知设置（权限被拒绝时的补救入口）
    func openSystemNotificationSettings() {
        #if os(iOS)
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
        #else
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
        #endif
    }

    // MARK: - 提醒方式

    /// 选择提醒方式：选闹钟时先请求 AlarmKit 授权，未授权则退回通知
    func selectAlertStyle(_ style: AlertStyle) async {
        #if os(iOS)
        if style == .alarm, !AlarmService.shared.isAuthorized {
            guard await AlarmService.shared.requestAuthorization() else {
                settings.alertStyle = .notification
                return
            }
        }
        #endif
        settings.alertStyle = style
    }
}
