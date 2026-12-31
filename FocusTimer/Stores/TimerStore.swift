//
//  TimerStore.swift
//  FocusTimer
//
//  App 级计时状态：把事件交给 FocusTimerEngine，执行返回的副作用，并持久化快照
//

import Foundation
import Observation

// MARK: - 依赖

/// 阶段提醒（通知 / AlarmKit）
@MainActor
protocol AlertScheduling: AnyObject {
    /// 用新的提醒链替换已排的全部提醒（style 为实际生效的提醒方式）
    func replace(with specs: [AlertSpec], style: AlertStyle)
    /// 补上还没排的提醒，已排的不动（只用于普通通知：闹钟模式不自动循环）
    func topUp(with specs: [AlertSpec])
    func cancelAll()
    /// 停止正在响的 AlarmKit 闹钟
    func stopAlarm(id: String)
}

/// 声音与触觉
@MainActor
protocol FeedbackPlaying {
    func play(_ cue: SoundCue)
    func haptic(_ cue: HapticCue)
}

/// 专注记录入库
@MainActor
protocol FocusRecording {
    func insert(_ draft: FocusRecordDraft)
}

/// 实时活动（仅 iOS 有真实实现）
@MainActor
protocol LiveActivityDriving {
    /// 按展示时间线同步：当前阶段 +（自动循环时）预约的下一阶段；空闲时全部结束
    func sync(_ timeline: [TimerDisplay], settings: EngineSettings)
}

/// 不做任何事的实时活动（macOS、测试）
struct NoLiveActivities: LiveActivityDriving {
    func sync(_ timeline: [TimerDisplay], settings: EngineSettings) {}
}

// MARK: - TimerStore

@Observable
@MainActor
final class TimerStore {
    static let shared = TimerStore.live()

    /// 当前会话
    private(set) var session: ActiveSession

    @ObservationIgnored private let snapshots: SessionSnapshotStore
    @ObservationIgnored private let alerts: AlertScheduling
    @ObservationIgnored private let feedback: FeedbackPlaying
    @ObservationIgnored private let recorder: FocusRecording
    @ObservationIgnored private let liveActivities: LiveActivityDriving
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let settings: () -> EngineSettings
    @ObservationIgnored private let reloadWidgets: () -> Void
    @ObservationIgnored private let latestConfig: (SessionConfig) -> SessionConfig
    @ObservationIgnored private let schedulesDeadline: Bool
    @ObservationIgnored private var deadlineTask: Task<Void, Never>?

    /// - Parameters:
    ///   - schedulesDeadline: 是否在运行中阶段的结束时刻自动发送 `.tick`（测试里关闭）
    ///   - latestConfig: 按会话里的预设查最新配置（预设已删除时返回第一个预设），会话回到空闲时用来对齐
    init(
        snapshots: SessionSnapshotStore,
        alerts: AlertScheduling,
        feedback: FeedbackPlaying,
        recorder: FocusRecording,
        liveActivities: LiveActivityDriving = NoLiveActivities(),
        initialConfig: @autoclosure () -> SessionConfig,
        schedulesDeadline: Bool = true,
        now: @escaping () -> Date = { Date() },
        settings: @escaping () -> EngineSettings,
        reloadWidgets: @escaping () -> Void = {},
        latestConfig: @escaping (SessionConfig) -> SessionConfig = { $0 }
    ) {
        self.snapshots = snapshots
        self.alerts = alerts
        self.feedback = feedback
        self.recorder = recorder
        self.liveActivities = liveActivities
        self.now = now
        self.settings = settings
        self.reloadWidgets = reloadWidgets
        self.schedulesDeadline = schedulesDeadline
        self.latestConfig = latestConfig
        session = snapshots.load() ?? .idle(phase: .work, config: initialConfig())
        // 恢复快照后立刻对账：进程被杀期间结束的阶段在这里补记
        send(.reconcile)
        // 快照里的预设可能已被改过或删除
        alignConfigIfIdle()
    }

    /// 发送事件
    func send(_ event: TimerEvent) {
        let wasActive = !session.isIdle
        let now = now()
        let settings = settings()
        let (next, effects) = FocusTimerEngine.reduce(session, event, now: now, settings: settings)
        if next != session {
            session = next
            snapshots.save(next)
        }
        perform(effects, settings: settings)

        // 对账（启动、回前台、Intent）时也同步一次：清掉进程外已过期的实时活动，补写首次安装时缺失的时间线
        let publishes = effects.contains(.publishDisplay)
        if publishes || event == .reconcile {
            let timeline = FocusTimerEngine.timeline(from: next, now: now, settings: settings)
            snapshots.saveTimeline(timeline)
            liveActivities.sync(timeline, settings: settings)
        }
        if publishes {
            reloadWidgets()
        }
        scheduleDeadline()

        // 运行中编辑 / 删除的预设被引擎忽略了，回到空闲时补上
        if wasActive {
            alignConfigIfIdle()
        }
    }

    /// 此刻对账会得到的状态，以及要补记的专注。只推算，不改动状态，也不写记录、不提醒：
    /// 从后台回来、App 还没激活时，画面靠它直接显示当前阶段
    func reconciled() -> (session: ActiveSession, records: [FocusRecordDraft]) {
        let (next, effects) = FocusTimerEngine.reduce(session, .reconcile, now: now(), settings: settings())
        return (next, effects.compactMap { if case .record(let draft) = $0 { draft } else { nil } })
    }

    /// 空闲时让配置跟上最新预设：选中的预设被编辑则刷新时长，已删除则换成第一个预设
    ///
    /// 启动时、会话回到空闲时、PresetService 改动预设后调用；运行中的会话只认开始时拷贝的配置，这里不动。
    /// 放在 store 而不是视图里：Mac 主窗口关闭时也生效。
    func alignConfigIfIdle() {
        guard session.isIdle else { return }
        let latest = latestConfig(session.config)
        if latest != session.config {
            send(.select(latest))
        }
    }

    /// AlarmKit 闹钟上的「开始下一阶段」：先停掉正在响的闹钟，同一闹钟只处理一次
    func startNextPhase(fromAlarm alarmID: String) {
        alerts.stopAlarm(id: alarmID)
        guard snapshots.markAlarmHandled(alarmID) else { return }
        send(.reconcile)
        if session.isIdle {
            send(.start)
        }
    }

    // MARK: - 私有

    private func perform(_ effects: [Effect], settings: EngineSettings) {
        for effect in effects {
            switch effect {
            case .record(let draft):
                recorder.insert(draft)
            case .scheduleAlerts(let specs):
                alerts.replace(with: specs, style: settings.alertStyle)
            case .topUpAlerts(let specs):
                alerts.topUp(with: specs)
            case .cancelAlerts:
                alerts.cancelAll()
            case .play(let cue):
                feedback.play(cue)
            case .haptic(let cue):
                feedback.haptic(cue)
            case .publishDisplay:
                // 需要先写好展示时间线，统一在 send 里处理
                break
            }
        }
    }

    /// 前台运行时在阶段结束时刻发送 `.tick`；倒计时显示由系统渲染，这里不做逐秒刷新
    private func scheduleDeadline() {
        deadlineTask?.cancel()
        deadlineTask = nil
        guard schedulesDeadline, let endDate = session.endDate else { return }
        let delay = max(0, endDate.timeIntervalSince(now()))
        deadlineTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.send(.tick)
        }
    }
}
