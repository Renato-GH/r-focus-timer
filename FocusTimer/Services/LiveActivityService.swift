//
//  LiveActivityService.swift
//  FocusTimer
//
//  自有实时活动（仅 iOS）：只保留「当前阶段 + 预约的下一阶段」两个
//
//  - 普通通知模式：当前阶段立即显示；自动循环时用 `start:` 预约下一阶段（后台 / 锁屏也会按时出现）
//  - AlarmKit 模式：运行中由闹钟自带的实时活动显示（扩展里的 AlarmLiveActivity），这里的全部结束，二者不同时出现
//  - 所有操作在同一条串行队列里执行，结束旧活动与启动新活动不会交错
//

#if os(iOS)
import ActivityKit
import Foundation
import os

@MainActor
final class LiveActivityService: LiveActivityDriving {
    static let shared = LiveActivityService()

    private let queue = SerialTaskQueue()
    /// App 自己结束过的活动标识：结束后同样是 `.dismissed`，要和用户划掉的区分开
    ///（例如 AlarmKit 模式运行中结束了自有活动，暂停时要用同一标识重新显示）
    private var endedByApp: Set<FocusTimerActivityAttributes> = []
    /// 见过仍在显示的活动标识：用户划掉的活动可能直接从 `Activity.activities` 消失（iOS 27 模拟器实测），
    /// 只能靠「见过、现在不见了、又不是 App 结束的」来判断
    private var seen: Set<FocusTimerActivityAttributes> = []
    nonisolated private static let logger = Logger.focusTimer("LiveActivity")

    private init() {}

    func sync(_ timeline: [TimerDisplay], settings: EngineSettings) {
        // 闹钟只在运行中存在（暂停会取消闹钟），暂停时仍显示自有实时活动
        let alarmShowing = settings.usesAlarm && timeline.first?.isRunning == true
        let desired = alarmShowing ? [] : Self.desiredDisplays(in: timeline, schedulesNext: settings.alertsEnabled)
        // 只保留时间线里还会出现的阶段：过去的阶段不会再被请求，记录随之丢弃，集合不会无限增长
        let upcoming = Set(timeline.map(\.activityAttributes))
        queue.enqueue { [self] in
            let result = await Self.apply(desired, endedByApp: endedByApp, seen: seen)
            endedByApp = endedByApp.subtracting(result.requested).union(result.ended).intersection(upcoming)
            seen = seen.union(result.seen).intersection(upcoming)
        }
    }

    // MARK: - 私有

    /// 需要显示的状态：非空闲的当前阶段，运行中且会自动开始时再加上下一阶段
    ///
    /// 关闭「启用通知」时不预约下一阶段：带 `start:` 的请求必须附带 AlertConfiguration，启动时会点亮屏幕、弹出横幅，
    /// 即使声音是静音文件。代价是后台自动循环时锁屏卡片停在「已结束」，打开 App 后才换成新阶段
    nonisolated private static func desiredDisplays(in timeline: [TimerDisplay], schedulesNext: Bool) -> [TimerDisplay] {
        guard let current = timeline.first, !current.isIdle else { return [] }
        if schedulesNext, current.isRunning, timeline.count > 1, timeline[1].isRunning {
            return [current, timeline[1]]
        }
        return [current]
    }

    /// Activity 不是 Sendable，查询与结束 / 更新都放在同一个非隔离上下文里完成
    ///
    /// - Returns: 这次由 App 结束的、新请求的、仍在显示的活动标识
    @concurrent
    nonisolated private static func apply(
        _ desired: [TimerDisplay],
        endedByApp: Set<FocusTimerActivityAttributes>,
        seen: Set<FocusTimerActivityAttributes>
    ) async -> ApplyResult {
        let all = Activity<FocusTimerActivityAttributes>.activities
        let existing = all.filter { $0.activityState != .ended && $0.activityState != .dismissed }
        let alive = Set(existing.map(\.attributes))
        // 用户在锁屏上划掉的：同一阶段（暂停 / 继续 / 回前台对账）不再重新请求，下一阶段照常显示。
        // 划掉的活动有时以 `.dismissed` 留在列表里，有时直接消失
        let userDismissed = seen.subtracting(alive)
            .union(all.filter { $0.activityState == .dismissed }.map(\.attributes))
            .subtracting(endedByApp)

        // 先请求新的，再结束旧的：App 在后台（例如到点时进程恰好还活着）时请求会失败（Target is not foreground），
        // 这时保留上一阶段的卡片，过期后显示「已结束」，回前台对账时再换成新阶段
        var result = ApplyResult(ended: [], requested: [], seen: alive)
        var currentRequestFailed = false
        if ActivityAuthorizationInfo().areActivitiesEnabled {
            for (index, display) in desired.enumerated() where !alive.contains(display.activityAttributes) {
                guard !userDismissed.contains(display.activityAttributes) else {
                    logger.debug("\(display.phase.rawValue, privacy: .public) 阶段的实时活动已被用户划掉，不再请求")
                    continue
                }
                do {
                    if index == 0 {
                        _ = try Activity.request(attributes: display.activityAttributes, content: content(for: display, isNext: false))
                        // 立即显示的当前阶段直接记为见过：用户可能在下一次同步前就划掉它
                        result.seen.insert(display.activityAttributes)
                    } else {
                        _ = try Activity.request(
                            attributes: display.activityAttributes,
                            content: content(for: display, isNext: true),
                            pushType: nil,
                            style: .standard,
                            alertConfiguration: alertConfiguration(for: display),
                            start: display.validFrom
                        )
                    }
                    result.requested.insert(display.activityAttributes)
                } catch {
                    logger.error("启动实时活动失败: \(error.localizedDescription, privacy: .public)")
                    if index == 0 { currentRequestFailed = true }
                }
            }
        }

        // 不再需要的（阶段已过、暂停后取消的预约、空闲）立即结束；当前阶段更新内容
        for activity in existing {
            if let index = desired.firstIndex(where: { $0.activityAttributes == activity.attributes }) {
                if index == 0 {
                    await activity.update(content(for: desired[0], isNext: false))
                }
            } else if !currentRequestFailed {
                result.ended.insert(activity.attributes)
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
        return result
    }

    nonisolated private struct ApplyResult: Sendable {
        var ended: Set<FocusTimerActivityAttributes>
        var requested: Set<FocusTimerActivityAttributes>
        var seen: Set<FocusTimerActivityAttributes>
    }

    /// 运行中到结束时刻变为过期，界面显示「已结束」
    ///
    /// 后台时 App 结束不了上一阶段的卡片，两张会同时留在锁屏：预约的下一阶段优先级更高，启动后通常排在前面。
    /// 系统不保证按优先级排序，真机上偶尔仍先显示旧卡片，属已知现象。
    nonisolated private static func content(for display: TimerDisplay, isNext: Bool) -> ActivityContent<TimerDisplay> {
        ActivityContent(
            state: display,
            staleDate: display.isRunning ? display.endDate : nil,
            relevanceScore: isNext ? nextRelevance : currentRelevance
        )
    }

    nonisolated private static let currentRelevance: Double = 50
    nonisolated private static let nextRelevance: Double = 100

    /// 预约的下一阶段出现时的提醒：用静音文件，声音只留阶段结束通知那一次（真机反馈：否则同时响两次）
    nonisolated private static func alertConfiguration(for display: TimerDisplay) -> AlertConfiguration {
        let minutes = max(1, display.plannedSeconds / 60)
        return AlertConfiguration(
            title: "\(display.phase.displayName) started",
            body: "\(display.presetName) · \(minutes) min",
            sound: .named(SoundService.silentFileName)
        )
    }
}
#endif
