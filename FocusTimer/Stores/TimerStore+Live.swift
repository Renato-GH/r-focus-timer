//
//  TimerStore+Live.swift
//  FocusTimer
//
//  TimerStore 的真实依赖：通知 / AlarmKit、声音与触觉、SwiftData、实时活动、小组件与控制中心
//

import Foundation
import Observation
import SwiftData
import WidgetKit
import UserNotifications

extension TimerStore {
    static func live() -> TimerStore {
        let persistence = Persistence.shared
        let store = TimerStore(
            snapshots: .live(),
            alerts: AlertCenter(),
            feedback: LiveFeedback(),
            recorder: SwiftDataRecorder(container: persistence.container),
            liveActivities: liveActivityDriver,
            initialConfig: persistence.firstPresetConfig(),
            settings: { AppSettingsManager.shared.engineSettings },
            reloadWidgets: {
                WidgetCenter.shared.reloadAllTimelines()
                #if os(iOS)
                ControlCenter.shared.reloadAllControls()
                #endif
            },
            latestConfig: { config in
                PresetService(context: persistence.container.mainContext).currentConfig(for: config.presetID)
            }
        )
        observeAlertSettings(of: store)
        return store
    }

    /// 影响提醒链或实时活动的设置 / 授权变化后发送 `.settingsChanged`
    ///
    /// 追踪的是 engineSettings（自动循环、提醒方式、启用通知、AlarmKit 授权）、通知声音设置，
    /// 以及系统通知授权：在系统设置里改授权、刚获得授权，都会重排提醒链。
    /// 放在 App 级而不是视图里：Mac 的设置在单独窗口，主窗口关闭时也要生效。
    /// onChange 在属性写入前触发，下一轮主线程任务里再发送并重新登记；一次改多项（重置设置）只发一次。
    private static func observeAlertSettings(of store: TimerStore) {
        let settings = AppSettingsManager.shared
        withObservationTracking {
            _ = settings.engineSettings
            _ = settings.soundEnabled
            _ = settings.soundType
            _ = NotificationService.shared.authorizationStatus
        } onChange: { [weak store] in
            Task { @MainActor in
                guard let store else { return }
                store.send(.settingsChanged)
                observeAlertSettings(of: store)
            }
        }
    }

    private static var liveActivityDriver: LiveActivityDriving {
        #if os(iOS)
        LiveActivityService.shared
        #else
        NoLiveActivities()
        #endif
    }
}

// MARK: - 提醒

/// 把提醒链交给通知或 AlarmKit；所有增删在同一条串行队列里依次执行
///
/// 是否提醒、用哪种提醒由引擎按 EngineSettings 决定（关闭提醒时引擎发的是 cancelAlerts），这里只执行。
@MainActor
final class AlertCenter: AlertScheduling {
    private let queue = SerialTaskQueue()

    /// 设置里选的通知声音
    private var sound: UNNotificationSound? {
        let settings = AppSettingsManager.shared
        return settings.soundEnabled ? settings.soundType.notificationSound : nil
    }

    func replace(with specs: [AlertSpec], style: AlertStyle) {
        let sound = sound
        queue.enqueue {
            await Self.removeAll()
            // 顺便刷新系统通知授权与声音设置（用户可能在系统设置里改过）
            await NotificationService.shared.refresh()
            guard let first = specs.first else { return }
            #if os(iOS)
            if style == .alarm {
                await AlarmService.shared.schedule(first)
                return
            }
            #endif
            await NotificationService.shared.add(specs, sound: sound)
        }
    }

    func topUp(with specs: [AlertSpec]) {
        let sound = sound
        queue.enqueue { await NotificationService.shared.topUp(specs, sound: sound) }
    }

    func cancelAll() {
        queue.enqueue { await Self.removeAll() }
    }

    func stopAlarm(id: String) {
        #if os(iOS)
        AlarmService.shared.stop(id: id)
        #endif
    }

    /// 两种提醒都清掉：切换提醒方式后不会残留另一种
    private static func removeAll() async {
        await NotificationService.shared.removePhaseAlerts()
        #if os(iOS)
        AlarmService.shared.cancelAll()
        #endif
    }
}

// MARK: - 声音与触觉

@MainActor
struct LiveFeedback: FeedbackPlaying {
    func play(_ cue: SoundCue) {
        let sound = SoundService.shared
        switch cue {
        case .start, .pause, .phaseSwitched: sound.playCueSound()
        case .phaseEnded:
            guard !Self.systemAlertSounds else { return }
            sound.playCompletionSound()
        }
    }

    /// 阶段结束时系统提醒自己会出声，App 不再播放完成音（只保留一个声音来源）
    ///
    /// - AlarmKit 闹钟无论前后台都会响铃
    /// - 普通通知只有 App 处于 active 时才由 willPresent 去掉声音（下拉控制中心时的 inactive 保留通知声音）；
    ///   Mac 上 App 在后台仍在运行，也会走到这里。
    ///   系统里没有授权通知或关了通知声音时，通知不会出声，仍由 App 播放
    private static var systemAlertSounds: Bool {
        let settings = AppSettingsManager.shared.engineSettings
        guard settings.alertsEnabled else { return false }
        if settings.usesAlarm { return true }
        return !NotificationService.isAppActive && NotificationService.shared.alertsCanPlaySound
    }

    func haptic(_ cue: HapticCue) {
        HapticService.shared.play(cue)
    }
}

// MARK: - 入库

@MainActor
struct SwiftDataRecorder: FocusRecording {
    let container: ModelContainer

    func insert(_ draft: FocusRecordDraft) {
        let context = container.mainContext
        context.insert(FocusRecord(draft: draft))
        context.saveOrLog("保存专注记录")
    }
}
