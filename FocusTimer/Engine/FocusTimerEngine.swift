//
//  FocusTimerEngine.swift
//  FocusTimer
//
//  纯逻辑状态机：不读时钟、不访问单例，now 与 settings 全部由调用方传入
//

import Foundation

// MARK: - 输入

/// 计时事件
nonisolated enum TimerEvent: Equatable, Sendable {
    case start
    case pause
    case resume
    case reset
    case skip
    case select(SessionConfig)
    /// 对账：启动、回前台、Intent 执行时调用；补记期间跨过的阶段，不发声音
    case reconcile
    /// 前台计时到点：与对账相同，但刚结束的阶段会播放完成音
    case tick
    /// 影响提醒链或实时活动的设置变化、刚获得通知授权：运行中重排提醒链
    case settingsChanged
}

/// 到点提醒方式
nonisolated enum AlertStyle: String, Codable, Sendable, CaseIterable {
    /// 普通通知
    case notification
    /// AlarmKit 闹钟（仅 iOS）
    case alarm
}

/// 引擎需要的设置（值类型，由调用方传入）
nonisolated struct EngineSettings: Equatable, Sendable {
    /// 无人交互时至少连续完成的轮数
    static let defaultUnattendedCycles = 4
    /// 一轮很短时，无人交互至少循环这么多秒
    static let defaultUnattendedSeconds = 600
    /// 前台到点后多少秒内仍播放完成音（超过视为从后台恢复，只对账不出声）
    static let defaultForegroundCueTolerance: TimeInterval = 5

    var autoLoop: Bool
    /// 实际生效的提醒方式：选了闹钟但没有 AlarmKit 授权（或在 Mac 上）时为普通通知
    var alertStyle: AlertStyle = .notification
    /// 「启用通知」：关闭时不排任何到点提醒
    var alertsEnabled: Bool = true
    var unattendedCycles: Int = defaultUnattendedCycles
    var unattendedSeconds: Int = defaultUnattendedSeconds
    var foregroundCueTolerance: TimeInterval = defaultForegroundCueTolerance

    /// 无人交互时最多连续几轮：满了规定的轮数还不够时长，就继续到够时长的那一轮结束
    func unattendedCycleLimit(for config: SessionConfig) -> Int {
        let round = config.seconds(for: .work) + config.seconds(for: .rest)
        return max(1, unattendedCycles, (unattendedSeconds + round - 1) / round)
    }

    /// 自动循环是否可用：AlarmKit 模式下由用户点闹钟上的「开始下一阶段」推进，不做无人值守循环
    var autoLoopAvailable: Bool {
        alertStyle == .notification
    }

    /// 阶段结束后是否自动开始下一阶段
    var autoAdvance: Bool {
        autoLoop && autoLoopAvailable
    }

    /// 到点由 AlarmKit 闹钟提醒（运行中由闹钟自带的实时活动显示）
    var usesAlarm: Bool {
        alertsEnabled && alertStyle == .alarm
    }
}

// MARK: - 输出

/// 记录结果
nonisolated enum RecordOutcome: String, Codable, Sendable {
    case completed
    case abandoned
}

/// 待入库的专注记录
nonisolated struct FocusRecordDraft: Equatable, Sendable {
    var phase: Phase
    var outcome: RecordOutcome
    var startDate: Date
    var endDate: Date
    var plannedSeconds: Int
    var actualSeconds: Int
    var pauseCount: Int
    var presetName: String
}

/// 一条阶段结束提醒
nonisolated struct AlertSpec: Equatable, Sendable {
    /// 所有阶段结束提醒的标识符前缀（取消时按前缀全部移除）
    static let identifierPrefix = "phase-end-"

    var identifier: String
    var fireDate: Date
    var endingPhase: Phase
    /// 刚结束的阶段不足 1 分钟
    var isEndingPhaseShort = false
    /// 下一阶段是否会自动开始
    var nextPhaseAutoStarts: Bool
    var nextPhaseSeconds: Int
    var presetName: String
}

/// 声音提示
nonisolated enum SoundCue: Equatable, Sendable {
    case start
    case pause
    case phaseEnded(Phase)
    case phaseSwitched
}

/// 触觉提示
nonisolated enum HapticCue: Equatable, Sendable {
    case started
    case paused
    case reset
    case completed
    case phaseSwitched
    case presetSelected
}

/// 副作用：由 TimerStore 执行
nonisolated enum Effect: Equatable, Sendable {
    case record(FocusRecordDraft)
    /// 用这条提醒链替换已排的全部阶段提醒
    case scheduleAlerts([AlertSpec])
    /// 自动循环的阶段太多，一次排不完：只补上这条链里还没排的，已排的不动
    case topUpAlerts([AlertSpec])
    case cancelAlerts
    case play(SoundCue)
    case haptic(HapticCue)
    /// 展示状态变了：重写展示时间线，同步实时活动，刷新小组件与控制中心
    case publishDisplay
}

// MARK: - 引擎

nonisolated enum FocusTimerEngine {
    /// 提醒链和展示时间线最多往后推演几段。
    /// iOS 待发送的本地通知最多 64 个，超出的系统会丢掉；时间线每次状态变化都要写盘
    static let maxPlannedPhases = 56
    /// 排不下整个循环时，每过几轮补一次提醒
    static let topUpInterval = 4

    static func reduce(
        _ state: ActiveSession,
        _ event: TimerEvent,
        now: Date,
        settings: EngineSettings
    ) -> (ActiveSession, [Effect]) {
        // 先按真实时间补齐已经跨过的阶段，再处理事件本身
        let catchUp = advance(state, to: now, settings: settings)
        var session = catchUp.state
        var effects = catchUp.records.map(Effect.record)

        if event == .tick,
           let last = catchUp.ended.last,
           now.timeIntervalSince(last.endDate) <= settings.foregroundCueTolerance {
            effects += [.play(.phaseEnded(last.phase)), .haptic(.completed)]
        }

        var changed = !catchUp.ended.isEmpty

        switch event {
        case .reconcile, .tick:
            if needsTopUp(from: state, to: session, settings: settings) {
                effects.append(.topUpAlerts(alertChain(from: session, settings: settings)))
            }

        case .start, .resume:
            switch session {
            case .idle(let phase, let config):
                session = .running(
                    phase: phase, config: config,
                    phaseStart: now,
                    endDate: now.addingTimeInterval(TimeInterval(config.seconds(for: phase))),
                    pauseCount: 0, unattendedCycles: 0
                )
            case .paused(let phase, let config, let phaseStart, let remaining, let pauseCount, _):
                session = .running(
                    phase: phase, config: config,
                    phaseStart: phaseStart,
                    endDate: now.addingTimeInterval(remaining),
                    pauseCount: pauseCount, unattendedCycles: 0
                )
            case .running:
                break
            }
            if session.isRunning && session != catchUp.state {
                changed = true
                effects += [
                    alertsEffect(for: session, settings: settings),
                    .play(.start),
                    .haptic(.started)
                ]
            }

        case .pause:
            if case .running(let phase, let config, let phaseStart, let endDate, let pauseCount, let cycles) = session {
                session = .paused(
                    phase: phase, config: config,
                    phaseStart: phaseStart,
                    remaining: endDate.timeIntervalSince(now),
                    pauseCount: pauseCount + 1, unattendedCycles: cycles
                )
                changed = true
                effects += [.cancelAlerts, .play(.pause), .haptic(.paused)]
            }

        case .reset:
            let target = ActiveSession.idle(phase: .work, config: session.config)
            if session != target {
                session = target
                changed = true
                effects += [.cancelAlerts, .haptic(.reset)]
            }

        case .skip:
            if !session.isIdle {
                if session.phase == .work,
                   let draft = abandonedDraft(for: session, now: now) {
                    effects.append(.record(draft))
                }
                session = .idle(phase: session.phase.next, config: session.config)
                changed = true
                effects += [.cancelAlerts, .play(.phaseSwitched), .haptic(.phaseSwitched)]
            }

        case .select(let config):
            // 只在空闲时生效：运行中的会话不受预设选择 / 编辑影响
            if case .idle(let phase, let current) = session, config != current {
                let samePreset = config.presetID == current.presetID
                session = .idle(phase: samePreset ? phase : .work, config: config)
                changed = true
                if !samePreset {
                    effects.append(.haptic(.presetSelected))
                }
            }

        case .settingsChanged:
            if session.isRunning {
                effects.append(alertsEffect(for: session, settings: settings))
            }
            // 自动循环 / 提醒方式影响后续阶段的推演和用哪种实时活动
            if !session.isIdle && !changed {
                effects.append(.publishDisplay)
            }
        }

        if changed {
            effects.append(.publishDisplay)
        }
        return (session, effects)
    }

    /// 从运行中的状态推演出提醒链：当前阶段结束 +（自动循环时）后续各阶段结束，最多 maxPlannedPhases 条
    static func alertChain(from state: ActiveSession, settings: EngineSettings) -> [AlertSpec] {
        let states = projection(from: state, settings: settings).prefix(maxPlannedPhases + 1)
        return zip(states, states.dropFirst()).compactMap { current, next in
            guard case .running(let phase, let config, _, let endDate, _, _) = current else { return nil }
            return AlertSpec(
                identifier: "\(AlertSpec.identifierPrefix)\(Int(endDate.timeIntervalSince1970))-\(phase.rawValue)",
                fireDate: endDate,
                endingPhase: phase,
                isEndingPhaseShort: config.isShort(phase),
                nextPhaseAutoStarts: next.isRunning,
                nextPhaseSeconds: config.seconds(for: phase.next),
                presetName: config.presetName
            )
        }
    }

    /// 展示时间线：当前状态 +（自动循环时）后续各阶段，直到停在非运行状态。
    /// 段数太多时省掉中间的，最后那次停下来始终保留
    ///
    /// 小组件按 validFrom 排时间线，实时活动据此预约下一阶段；state 应是已对账的状态。
    static func timeline(from state: ActiveSession, now: Date, settings: EngineSettings) -> [TimerDisplay] {
        let states = projection(from: state, settings: settings)
        var displays = [TimerDisplay(session: state, at: now)]
        for (current, next) in zip(states, states.dropFirst()) where displays.count <= maxPlannedPhases || !next.isRunning {
            guard let endDate = current.endDate else { break }
            displays.append(TimerDisplay(session: next, at: endDate))
        }
        return displays
    }

    // MARK: - 私有

    /// 运行中的到点提醒：关闭了提醒就全部清掉，否则用整条提醒链替换
    private static func alertsEffect(for session: ActiveSession, settings: EngineSettings) -> Effect {
        settings.alertsEnabled ? .scheduleAlerts(alertChain(from: session, settings: settings)) : .cancelAlerts
    }

    /// 整个循环排不完，又过了 topUpInterval 轮
    private static func needsTopUp(from old: ActiveSession, to new: ActiveSession, settings: EngineSettings) -> Bool {
        guard settings.alertsEnabled, settings.autoAdvance,
              case .running(_, let config, _, _, _, let cycles) = new,
              case .running(_, _, _, _, _, let before) = old,
              // 从休息开始时会多一段
              settings.unattendedCycleLimit(for: config) * 2 >= maxPlannedPhases else { return false }
        return cycles / topUpInterval > before / topUpInterval
    }

    /// 按自动循环往后推演：state 及其后各阶段，停在非运行状态，或推进满 unattendedCycleLimit 轮
    ///（每轮含专注 + 休息两段）。提醒链与展示时间线共用，推演规则保持一致
    private static func projection(from state: ActiveSession, settings: EngineSettings) -> [ActiveSession] {
        var states = [state]
        let limit = settings.unattendedCycleLimit(for: state.config) * 2 + 1
        while let last = states.last, last.isRunning, states.count <= limit {
            states.append(phaseEnded(last, settings: settings).state)
        }
        return states
    }

    private struct CatchUp {
        var state: ActiveSession
        var records: [FocusRecordDraft] = []
        var ended: [(phase: Phase, endDate: Date)] = []
    }

    /// 把 now 之前已经结束的阶段逐个结算
    private static func advance(_ state: ActiveSession, to now: Date, settings: EngineSettings) -> CatchUp {
        var result = CatchUp(state: state)
        while case .running(let phase, _, _, let endDate, _, _) = result.state, endDate <= now {
            let step = phaseEnded(result.state, settings: settings)
            if let draft = step.record {
                result.records.append(draft)
            }
            result.ended.append((phase, endDate))
            result.state = step.state
        }
        return result
    }

    /// 一个运行中的阶段在 endDate 自然结束后的状态
    private static func phaseEnded(
        _ state: ActiveSession,
        settings: EngineSettings
    ) -> (state: ActiveSession, record: FocusRecordDraft?) {
        guard case .running(let phase, let config, let phaseStart, let endDate, let pauseCount, let cycles) = state else {
            return (state, nil)
        }

        var record: FocusRecordDraft?
        var completedCycles = cycles
        if phase == .work {
            if config.recordsFocus {
                let planned = config.seconds(for: .work)
                record = FocusRecordDraft(
                    phase: .work, outcome: .completed,
                    startDate: phaseStart, endDate: endDate,
                    plannedSeconds: planned, actualSeconds: planned,
                    pauseCount: pauseCount, presetName: config.presetName
                )
            }
            completedCycles += 1
        }

        let nextPhase = phase.next
        // 达到无人值守上限后，最后一段休息照常进行，但不再自动开始新的专注
        let reachedLimit = nextPhase == .work && completedCycles >= settings.unattendedCycleLimit(for: config)
        if settings.autoAdvance && !reachedLimit {
            let next = ActiveSession.running(
                phase: nextPhase, config: config,
                phaseStart: endDate,
                endDate: endDate.addingTimeInterval(TimeInterval(config.seconds(for: nextPhase))),
                pauseCount: 0, unattendedCycles: completedCycles
            )
            return (next, record)
        }
        return (.idle(phase: nextPhase, config: config), record)
    }

    /// 跳过工作阶段时的放弃记录（没有实际运行时长、或计划不足 1 分钟则不记）
    private static func abandonedDraft(for state: ActiveSession, now: Date) -> FocusRecordDraft? {
        guard state.config.recordsFocus else { return nil }
        let phaseStart: Date
        let pauseCount: Int
        switch state {
        case .running(_, _, let start, _, let count, _), .paused(_, _, let start, _, let count, _):
            phaseStart = start
            pauseCount = count
        case .idle:
            return nil
        }
        let planned = state.plannedSeconds
        let actual = Int((TimeInterval(planned) - state.remaining(at: now)).rounded())
        guard actual > 0 else { return nil }
        return FocusRecordDraft(
            phase: state.phase, outcome: .abandoned,
            startDate: phaseStart, endDate: now,
            plannedSeconds: planned, actualSeconds: min(actual, planned),
            pauseCount: pauseCount, presetName: state.config.presetName
        )
    }
}
