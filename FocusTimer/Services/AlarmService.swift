//
//  AlarmService.swift
//  FocusTimer
//
//  AlarmKit 适配层（仅 iOS）：每个阶段一个倒计时闹钟，
//  闹钟上的次按钮执行 StartNextPhaseIntent 开始下一阶段
//

#if os(iOS)
import Foundation
import SwiftUI
import AlarmKit
import Observation
import os

@Observable
@MainActor
final class AlarmService {
    static let shared = AlarmService()

    /// 同步调用用；async 调用直接写 AlarmManager.shared，避免把 MainActor 上的实例 sending 出去
    private var manager: AlarmManager { .shared }
    private static let logger = Logger.focusTimer("Alarm")

    /// 是否已获得 AlarmKit 授权（模拟器会自动拒绝，只能真机使用）
    ///
    /// 可观察：在系统设置里撤销 / 授予后由 authorizationUpdates 更新，
    /// 实际提醒方式（effectiveAlertStyle）与设置观察随之变化，提醒链自动改用通知。
    private(set) var isAuthorized: Bool

    private init() {
        isAuthorized = AlarmManager.shared.authorizationState == .authorized
        Task { [weak self] in
            for await state in AlarmManager.shared.authorizationUpdates {
                self?.setAuthorized(state == .authorized)
            }
        }
    }

    /// 回前台时重读授权：在系统设置里撤销时 authorizationUpdates 不一定推送（iOS 27 真机实测），
    /// 不重读的话会一直按「已授权」调度闹钟、自动循环保持置灰
    func refresh() {
        setAuthorized(manager.authorizationState == .authorized)
    }

    /// 请求授权
    func requestAuthorization() async -> Bool {
        do {
            let authorized = try await AlarmManager.shared.requestAuthorization() == .authorized
            setAuthorized(authorized)
            return authorized
        } catch {
            Self.logger.error("请求 AlarmKit 授权失败: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    /// 只在值变化时写入：写入会触发设置观察并重排提醒链
    private func setAuthorized(_ authorized: Bool) {
        if isAuthorized != authorized {
            isAuthorized = authorized
        }
    }

    /// 为提醒链的第一条（当前阶段结束）调度倒计时闹钟
    ///
    /// AlarmKit 模式不做无人值守循环，引擎给出的提醒链只有当前阶段一条。
    /// 时长按调度这一刻的剩余时间算（与通知一致）：串行队列里前面的操作要等，用发起时的时刻会让闹钟晚响
    func schedule(_ spec: AlertSpec) async {
        let duration = spec.fireDate.timeIntervalSinceNow
        guard duration > 0 else { return }

        let id = UUID()
        let alert = AlarmPresentation.Alert(
            title: LocalizedStringResource(stringLiteral: NotificationService.plainTitle(for: spec)),
            secondaryButton: AlarmButton(
                text: "Start \(spec.endingPhase.next.shortName)",
                textColor: .primary,
                systemImageName: "play.fill"
            ),
            // .custom 不会自动关掉正在响的闹钟，Intent 里先 stop 再开始下一阶段
            secondaryButtonBehavior: .custom
        )
        let attributes = AlarmAttributes<FocusTimerAlarmMetadata>(
            presentation: AlarmPresentation(
                alert: alert,
                countdown: AlarmPresentation.Countdown(title: "\(spec.endingPhase.displayName) in progress")
            ),
            metadata: FocusTimerAlarmMetadata(endingPhase: spec.endingPhase),
            tintColor: spec.endingPhase.themeColor
        )
        let configuration = AlarmManager.AlarmConfiguration<FocusTimerAlarmMetadata>.timer(
            duration: duration,
            attributes: attributes,
            secondaryIntent: StartNextPhaseIntent(alarmID: id.uuidString)
        )
        do {
            _ = try await AlarmManager.shared.schedule(id: id, configuration: configuration)
        } catch {
            Self.logger.error("调度闹钟失败: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// 取消本 App 的全部闹钟
    func cancelAll() {
        let alarms = (try? manager.alarms) ?? []
        for alarm in alarms {
            do {
                try manager.cancel(id: alarm.id)
            } catch {
                Self.logger.error("取消闹钟失败: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// 停止正在响的闹钟
    func stop(id: String) {
        guard let uuid = UUID(uuidString: id) else { return }
        do {
            try manager.stop(id: uuid)
        } catch {
            Self.logger.error("停止闹钟失败: \(error.localizedDescription, privacy: .public)")
        }
    }
}
#endif
