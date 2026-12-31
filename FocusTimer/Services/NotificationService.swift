//
//  NotificationService.swift
//  FocusTimer
//
//  本地通知服务：阶段结束提醒链（标识符统一 phase-end- 前缀）
//
//  增删操作不在这里排队，由 AlertCenter 串行调用，避免「先取消后添加」被异步打乱。
//  注：不使用 .timeSensitive 中断级别——免费账号不支持 Time Sensitive entitlement。
//

import Foundation
import Observation
import UserNotifications
#if os(iOS)
import UIKit
#else
import AppKit
#endif
import os

@Observable
@MainActor
final class NotificationService: NSObject {
    static let shared = NotificationService()

    @ObservationIgnored private let center = UNUserNotificationCenter.current()

    /// 系统通知授权状态：设置页显示、设置观察（变化后重排提醒链）都读这里
    ///
    /// 快照，在启动、回到前台、每次排提醒、请求授权后刷新（refresh）。
    private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined

    /// 系统通知到点时能否出声（已授权且系统里的声音开关打开）
    ///
    /// 与授权状态同时刷新。App 不在前台时据此决定要不要自己播放完成音。
    private(set) var alertsCanPlaySound = false
    private static let logger = Logger.focusTimer("Notification")

    private override init() {
        super.init()
    }

    /// 设置代理（App 启动时调用，保证前台展示策略与点击处理生效）
    func activate() {
        center.delegate = self
        Task { await refresh() }
    }

    /// 刷新授权快照
    ///
    /// 只在值变化时写入：authorizationStatus 被设置观察追踪，写入会触发重排提醒链，
    /// 而重排时又会调用这里——值不变时不写，避免循环。
    func refresh() async {
        let settings = await center.notificationSettings()
        let status = settings.authorizationStatus
        let canPlaySound = status.isGranted && settings.soundSetting == .enabled
        if authorizationStatus != status {
            authorizationStatus = status
        }
        if alertsCanPlaySound != canPlaySound {
            alertsCanPlaySound = canPlaySound
        }
    }

    // MARK: - 权限

    /// 请求通知权限（正常弹出系统授权对话框，不用 .provisional；不显示角标）
    func requestAuthorization() async -> Bool {
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound])
            // 授权状态变化会经设置观察重排提醒链（开始时排的那次因未授权而失败）
            await refresh()
            return granted
        } catch {
            Self.logger.error("请求通知权限失败: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    /// 尚未决定时才弹出授权对话框（开始计时之后调用）
    func requestAuthorizationIfUndetermined() async {
        await refresh()
        guard authorizationStatus == .notDetermined else { return }
        _ = await requestAuthorization()
    }

    // MARK: - 阶段提醒

    /// 通知里记下刚结束的阶段是否不足 1 分钟，前台展示时用
    nonisolated private static let shortPhaseKey = "isEndingPhaseShort"

    /// 添加提醒链（调用方需先移除旧提醒）
    func add(_ specs: [AlertSpec], sound: UNNotificationSound?) async {
        for spec in specs {
            // 按添加时的剩余时间触发：日历触发器会截掉小数秒（提前最多 1 秒），夏令时回拨那一小时也有歧义
            let interval = spec.fireDate.timeIntervalSinceNow
            guard interval > 0 else { continue }
            let content = UNMutableNotificationContent()
            content.title = Self.title(for: spec)
            content.body = Self.body(for: spec)
            content.sound = sound
            content.userInfo = [Self.shortPhaseKey: spec.isEndingPhaseShort]

            let request = UNNotificationRequest(
                identifier: spec.identifier,
                content: content,
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            )
            do {
                try await center.add(request)
            } catch {
                Self.logger.error("添加提醒失败 \(spec.identifier, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// 只添加还没排的提醒；几秒一段的循环会送达很多条，顺便清掉旧的，免得堆满通知中心
    func topUp(_ specs: [AlertSpec], sound: UNNotificationSound?) async {
        let pending = Set(await pendingPhaseAlerts())
        await removeDeliveredPhaseAlerts()
        await add(specs.filter { !pending.contains($0.identifier) }, sound: sound)
    }

    /// 移除全部阶段提醒（待发送和已送达的都移除）
    func removePhaseAlerts() async {
        center.removePendingNotificationRequests(withIdentifiers: await pendingPhaseAlerts())
        await removeDeliveredPhaseAlerts()
    }

    private func pendingPhaseAlerts() async -> [String] {
        await center.pendingNotificationRequests()
            .map(\.identifier)
            .filter { $0.hasPrefix(AlertSpec.identifierPrefix) }
    }

    private func removeDeliveredPhaseAlerts() async {
        let delivered = await center.deliveredNotifications()
            .map(\.request.identifier)
            .filter { $0.hasPrefix(AlertSpec.identifierPrefix) }
        center.removeDeliveredNotifications(withIdentifiers: delivered)
    }

    // MARK: - 文案

    static func title(for spec: AlertSpec) -> String {
        "\(spec.endingPhase == .work ? "⏰" : "☕") \(plainTitle(for: spec))"
    }

    /// 不带表情的标题：AlarmKit 响铃界面自己会加闹钟图标
    static func plainTitle(for spec: AlertSpec) -> String {
        switch spec.endingPhase {
        case .work: String(localized: "Focus complete")
        case .rest: String(localized: "Break over")
        }
    }

    static func body(for spec: AlertSpec) -> String {
        let minutes = spec.nextPhaseSeconds / 60, isWhole = spec.nextPhaseSeconds % 60 == 0
        let length = DurationText.planned(spec.nextPhaseSeconds)
        return switch (spec.endingPhase, spec.nextPhaseAutoStarts) {
        case (.work, true) where isWhole: String(localized: "Focus session complete! Your \(minutes)-minute break has started.")
        case (.work, true): String(localized: "Focus session complete! Your \(length) break has started.")
        case (.work, false): String(localized: "Focus session complete! Open the app to start your break.")
        case (.rest, true) where isWhole: String(localized: "Break’s over. Your \(minutes)-minute focus session has started.")
        case (.rest, true): String(localized: "Break’s over. Your \(length) focus session has started.")
        case (.rest, false): String(localized: "Feeling rested? Open the app to start a new focus session.")
        }
    }
}

// MARK: - 前台判断

extension NotificationService {
    /// App 是否处于 active：完成音由 App 播放还是交给系统通知，两处共用这一个判断
    static var isAppActive: Bool {
        #if os(iOS)
        UIApplication.shared.applicationState == .active
        #else
        NSApplication.shared.isActive
        #endif
    }
}

// MARK: - UNUserNotificationCenterDelegate

// 用 completionHandler 版本并在调用线程上直接回调：async 版本会在后台线程回调，
// 系统随后在该线程更新 App 快照，触发 UIKit 主线程断言（真机点通知闪退 / 白屏）。
extension NotificationService: UNUserNotificationCenterDelegate {
    /// 前台收到阶段提醒：App 处于 active 时不出声，由 App 自己播放完成音，只保留一个声音来源。
    ///
    /// 下拉控制中心 / 通知中心时 App 是 inactive，系统仍会走到这里；此时 App 不放完成音
    /// （见 TimerStore 的 systemAlertSounds），必须保留通知声音，否则两边都不响（真机实测）。
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let request = notification.request
        // 委托在主线程回调；万一不在主线程，按 active 处理
        let isActive = !Thread.isMainThread || MainActor.assumeIsolated { Self.isAppActive }
        completionHandler(Self.presentation(
            isPhaseAlert: request.identifier.hasPrefix(AlertSpec.identifierPrefix),
            isShort: request.content.userInfo[Self.shortPhaseKey] as? Bool ?? false,
            isAppActive: isActive
        ))
    }

    /// App 开着时通知怎么显示：处于 active 时阶段提醒只显示横幅；几秒一段的循环会不停地弹，所以不足 1 分钟的连横幅也不显示
    nonisolated static func presentation(isPhaseAlert: Bool, isShort: Bool, isAppActive: Bool) -> UNNotificationPresentationOptions {
        guard isPhaseAlert, isAppActive else { return [.banner, .list, .sound] }
        return isShort ? [] : [.banner, .list]
    }

    /// 点击通知：切到计时页；对账由 App 回到前台时的 scenePhase 触发
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        Task { @MainActor in
            AppRouter.shared.selectedTab = .timer
        }
        completionHandler()
    }
}

// MARK: - 授权状态

extension UNAuthorizationStatus {
    /// 系统允许投递通知（含临时授权）
    var isGranted: Bool {
        switch self {
        case .authorized, .provisional, .ephemeral: true
        default: false
        }
    }
}

// MARK: - 提示音

extension SoundType {
    /// 通知使用的声音：与前台播放的是同一个打包文件
    var notificationSound: UNNotificationSound {
        UNNotificationSound(named: UNNotificationSoundName(fileName))
    }
}
