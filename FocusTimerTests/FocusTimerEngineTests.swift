//
//  FocusTimerEngineTests.swift
//  FocusTimerTests
//
//  引擎状态机：开始/暂停/恢复/重置、skip 与自然完成、对账、无人值守上限、提醒链
//

import Foundation
import Testing
@testable import FocusTimer

struct FocusTimerEngineTests {
    /// 固定起点：2026-09-28 10:00:00 UTC
    let t0 = Date(timeIntervalSince1970: 1_790_589_600)
    let config = SessionConfig(presetID: UUID(), presetName: "经典", workSeconds: 1500, restSeconds: 300)
    let manual = EngineSettings(autoLoop: false)
    let looping = EngineSettings(autoLoop: true)

    private func reduce(
        _ state: ActiveSession, _ event: TimerEvent, at offset: TimeInterval,
        settings: EngineSettings? = nil
    ) -> (ActiveSession, [Effect]) {
        FocusTimerEngine.reduce(state, event, now: t0.addingTimeInterval(offset), settings: settings ?? manual)
    }

    private var idle: ActiveSession { .idle(phase: .work, config: config) }

    private func records(_ effects: [Effect]) -> [FocusRecordDraft] {
        effects.compactMap { if case .record(let draft) = $0 { draft } else { nil } }
    }

    private func alertChains(_ effects: [Effect]) -> [[AlertSpec]] {
        effects.compactMap { if case .scheduleAlerts(let specs) = $0 { specs } else { nil } }
    }

    // MARK: - 基本操作

    @Test func startFromIdleRunsUntilEndDateAndSchedulesAlert() {
        let (state, effects) = reduce(idle, .start, at: 0)

        #expect(state == .running(phase: .work, config: config, phaseStart: t0,
                                  endDate: t0.addingTimeInterval(1500), pauseCount: 0, unattendedCycles: 0))
        let chains = alertChains(effects)
        #expect(chains.count == 1)
        #expect(chains.first?.map { $0.fireDate } == [t0.addingTimeInterval(1500)])
        #expect(effects.contains(.play(.start)))
        #expect(effects.contains(.haptic(.started)))
        #expect(effects.contains(.publishDisplay))
    }

    @Test func startWhileRunningIsNoOp() {
        let (running, _) = reduce(idle, .start, at: 0)
        let (state, effects) = reduce(running, .start, at: 10)
        #expect(state == running)
        #expect(effects.isEmpty)
    }

    @Test func pauseKeepsRemainingAndResumeMovesEndDate() {
        let (running, _) = reduce(idle, .start, at: 0)
        let (paused, pauseEffects) = reduce(running, .pause, at: 600)

        #expect(paused == .paused(phase: .work, config: config, phaseStart: t0,
                                  remaining: 900, pauseCount: 1, unattendedCycles: 0))
        #expect(pauseEffects.contains(.cancelAlerts))
        #expect(alertChains(pauseEffects).isEmpty)

        // 暂停 10 分钟后恢复：结束时刻顺延
        let (resumed, resumeEffects) = reduce(paused, .resume, at: 1200)
        #expect(resumed.endDate == t0.addingTimeInterval(2100))
        #expect(alertChains(resumeEffects).first?.first?.fireDate == t0.addingTimeInterval(2100))

        // 暂停期间不会结束，恢复后到点记录暂停次数
        let (_, endEffects) = reduce(resumed, .reconcile, at: 2100)
        #expect(records(endEffects).first?.pauseCount == 1)
        #expect(records(endEffects).first?.startDate == t0)
    }

    @Test func startOnPausedResumes() {
        let (running, _) = reduce(idle, .start, at: 0)
        let (paused, _) = reduce(running, .pause, at: 100)
        let (state, _) = reduce(paused, .start, at: 200)
        #expect(state.endDate == t0.addingTimeInterval(1600))
    }

    @Test func pauseRightAfterStartCancelsAlerts() {
        // 真机验收 ④：开始后立刻暂停，已排的提醒必须被取消
        let (running, startEffects) = reduce(idle, .start, at: 0)
        let (_, pauseEffects) = reduce(running, .pause, at: 1)
        #expect(!alertChains(startEffects).isEmpty)
        #expect(pauseEffects.first == .cancelAlerts)
    }

    @Test func resetReturnsToIdleWorkWithoutRecord() {
        let (running, _) = reduce(idle, .start, at: 0)
        let (state, effects) = reduce(running, .reset, at: 600)
        #expect(state == .idle(phase: .work, config: config))
        #expect(records(effects).isEmpty)
        #expect(effects.contains(.cancelAlerts))
        #expect(effects.contains(.publishDisplay))
    }

    // MARK: - skip 与完成

    @Test func skipRecordsAbandonedWorkWithActualSeconds() {
        let (running, _) = reduce(idle, .start, at: 0)
        let (state, effects) = reduce(running, .skip, at: 600)

        #expect(state == .idle(phase: .rest, config: config))
        let draft = records(effects).first
        #expect(draft?.outcome == .abandoned)
        #expect(draft?.actualSeconds == 600)
        #expect(draft?.plannedSeconds == 1500)
        #expect(effects.contains(.cancelAlerts))
        #expect(!effects.contains(.play(.phaseEnded(.work))))
    }

    @Test func skipRestRecordsNothing() {
        let rest = ActiveSession.running(phase: .rest, config: config, phaseStart: t0,
                                         endDate: t0.addingTimeInterval(300), pauseCount: 0, unattendedCycles: 0)
        let (state, effects) = reduce(rest, .skip, at: 60)
        #expect(state == .idle(phase: .work, config: config))
        #expect(records(effects).isEmpty)
    }

    @Test func skipWhileIdleIsNoOp() {
        let (state, effects) = reduce(idle, .skip, at: 0)
        #expect(state == idle)
        #expect(effects.isEmpty)
    }

    @Test func foregroundTickCompletesWithSoundAndRecord() {
        let (running, _) = reduce(idle, .start, at: 0)
        let (state, effects) = reduce(running, .tick, at: 1501)

        #expect(state == .idle(phase: .rest, config: config))
        let draft = records(effects).first
        #expect(draft == FocusRecordDraft(phase: .work, outcome: .completed,
                                          startDate: t0, endDate: t0.addingTimeInterval(1500),
                                          plannedSeconds: 1500, actualSeconds: 1500,
                                          pauseCount: 0, presetName: "经典"))
        #expect(effects.contains(.play(.phaseEnded(.work))))
        #expect(effects.contains(.haptic(.completed)))
    }

    @Test func reconcileCatchesUpSilently() {
        let (running, _) = reduce(idle, .start, at: 0)
        let (state, effects) = reduce(running, .reconcile, at: 1500 + 3600)

        #expect(state == .idle(phase: .rest, config: config))
        #expect(records(effects).count == 1)
        #expect(!effects.contains { if case .play = $0 { true } else { false } })
        #expect(!effects.contains { if case .haptic = $0 { true } else { false } })
    }

    @Test func lateTickAfterBackgroundDoesNotPlaySound() {
        let (running, _) = reduce(idle, .start, at: 0)
        let (_, effects) = reduce(running, .tick, at: 1500 + EngineSettings.defaultForegroundCueTolerance + 1)
        #expect(records(effects).count == 1)
        #expect(!effects.contains(.play(.phaseEnded(.work))))
    }

    @Test func reconcileBeforeEndDoesNothing() {
        let (running, _) = reduce(idle, .start, at: 0)
        let (state, effects) = reduce(running, .reconcile, at: 1499)
        #expect(state == running)
        #expect(effects.isEmpty)
    }

    // MARK: - 自动循环与对账

    @Test func reconcileAcrossSeveralPhasesWithAutoLoop() {
        let (running, _) = reduce(idle, .start, at: 0, settings: looping)
        // 25+5 一个番茄 30 分钟；70 分钟后：两个番茄完成，第三个工作阶段进行中
        let (state, effects) = reduce(running, .reconcile, at: 70 * 60, settings: looping)

        let drafts = records(effects)
        #expect(drafts.count == 2)
        #expect(drafts.map { $0.startDate } == [t0, t0.addingTimeInterval(1800)])
        #expect(drafts.allSatisfy { $0.outcome == .completed })
        #expect(state == .running(phase: .work, config: config,
                                  phaseStart: t0.addingTimeInterval(3600),
                                  endDate: t0.addingTimeInterval(3600 + 1500),
                                  pauseCount: 0, unattendedCycles: 2))
    }

    @Test func unattendedLoopStopsAfterMaxCycles() {
        let (running, _) = reduce(idle, .start, at: 0, settings: looping)
        let (state, effects) = reduce(running, .reconcile, at: 10 * 3600, settings: looping)

        #expect(records(effects).count == EngineSettings.defaultMaxUnattendedCycles)
        // 第 4 个番茄后的休息照常进行，结束后停在空闲的工作阶段
        #expect(state == .idle(phase: .work, config: config))
    }

    @Test func resumeResetsUnattendedCycles() {
        let (running, _) = reduce(idle, .start, at: 0, settings: looping)
        let (midway, _) = reduce(running, .reconcile, at: 70 * 60, settings: looping)
        let (paused, _) = reduce(midway, .pause, at: 70 * 60, settings: looping)
        let (resumed, _) = reduce(paused, .resume, at: 71 * 60, settings: looping)
        guard case .running(_, _, _, _, _, let cycles) = resumed else {
            Issue.record("应为运行中")
            return
        }
        #expect(cycles == 0)
    }

    @Test func alarmStyleNeverAutoAdvances() {
        let alarm = EngineSettings(autoLoop: true, alertStyle: .alarm)
        let (running, effects) = reduce(idle, .start, at: 0, settings: alarm)
        #expect(alertChains(effects).first?.count == 1)

        let (state, _) = reduce(running, .reconcile, at: 1500, settings: alarm)
        #expect(state == .idle(phase: .rest, config: config))
    }

    // MARK: - 提醒链

    @Test func alertChainWithoutAutoLoopHasOnlyCurrentPhase() {
        let (_, effects) = reduce(idle, .start, at: 0)
        let chain = alertChains(effects).first ?? []
        #expect(chain.count == 1)
        #expect(chain.first?.endingPhase == .work)
        #expect(chain.first?.nextPhaseAutoStarts == false)
        #expect(chain.first?.identifier.hasPrefix(AlertSpec.identifierPrefix) == true)
    }

    @Test func alertChainWithAutoLoopCoversUnattendedLimit() {
        let (_, effects) = reduce(idle, .start, at: 0, settings: looping)
        let chain = alertChains(effects).first ?? []
        let cycles = EngineSettings.defaultMaxUnattendedCycles

        #expect(chain.count == cycles * 2)
        #expect(chain.map { $0.endingPhase } == Array(repeating: [Phase.work, .rest], count: cycles).flatMap { $0 })
        #expect(chain.map { $0.fireDate } == chain.indices.map { index in
            t0.addingTimeInterval(TimeInterval((index / 2) * 1800 + (index % 2 == 0 ? 1500 : 1800)))
        })
        // 只有最后一段休息结束后不会自动开始
        #expect(chain.dropLast().allSatisfy { $0.nextPhaseAutoStarts })
        #expect(chain.last?.nextPhaseAutoStarts == false)
        #expect(Set(chain.map { $0.identifier }).count == chain.count)
        #expect(chain.allSatisfy { $0.identifier.hasPrefix(AlertSpec.identifierPrefix) })
    }

    @Test func settingsChangedReschedulesRunningChain() {
        let (running, _) = reduce(idle, .start, at: 0)
        let (state, effects) = reduce(running, .settingsChanged, at: 60, settings: looping)
        #expect(state == running)
        #expect(alertChains(effects).first?.count == EngineSettings.defaultMaxUnattendedCycles * 2)

        let (_, idleEffects) = reduce(idle, .settingsChanged, at: 60, settings: looping)
        #expect(idleEffects.isEmpty)
    }

    @Test func disabledAlertsCancelInsteadOfScheduling() {
        let off = EngineSettings(autoLoop: true, alertsEnabled: false)
        let (running, startEffects) = reduce(idle, .start, at: 0, settings: off)
        #expect(running.isRunning)
        #expect(startEffects.contains(.cancelAlerts))
        #expect(alertChains(startEffects).isEmpty)

        let (_, changedEffects) = reduce(running, .settingsChanged, at: 60, settings: off)
        #expect(changedEffects.contains(.cancelAlerts))
        #expect(alertChains(changedEffects).isEmpty)
    }

    @Test func alertModeDerivesAutoLoopAndAlarmUse() {
        let alarm = EngineSettings(autoLoop: true, alertStyle: .alarm)
        #expect(!alarm.autoLoopAvailable)
        #expect(!alarm.autoAdvance)
        #expect(alarm.usesAlarm)

        // 关了提醒：不用闹钟，但自动循环仍按提醒方式判断（与开关置灰一致）
        let alarmOff = EngineSettings(autoLoop: true, alertStyle: .alarm, alertsEnabled: false)
        #expect(!alarmOff.usesAlarm)
        #expect(!alarmOff.autoAdvance)

        #expect(looping.autoAdvance)
        #expect(!looping.usesAlarm)
    }

    @Test func settingsChangedResyncsGlancesWhileActive() {
        let (running, _) = reduce(idle, .start, at: 0)
        let (_, runningEffects) = reduce(running, .settingsChanged, at: 60, settings: looping)
        #expect(runningEffects.contains(.publishDisplay))

        let (paused, _) = reduce(running, .pause, at: 60)
        let (_, pausedEffects) = reduce(paused, .settingsChanged, at: 90, settings: looping)
        #expect(pausedEffects == [.publishDisplay])
    }

    // MARK: - 展示时间线

    @Test func timelineOfManualSessionEndsAtNextIdlePhase() {
        let (running, _) = reduce(idle, .start, at: 0)
        let timeline = FocusTimerEngine.timeline(from: running, now: t0.addingTimeInterval(60), settings: manual)
        #expect(timeline.count == 2)
        #expect(timeline[0].status == .running)
        #expect(timeline[0].validFrom == t0.addingTimeInterval(60))
        #expect(timeline[0].endDate == t0.addingTimeInterval(1500))
        #expect(timeline[0].remaining(at: t0.addingTimeInterval(60)) == 1440)
        #expect(timeline[1].status == .idle)
        #expect(timeline[1].phase == .rest)
        #expect(timeline[1].validFrom == t0.addingTimeInterval(1500))
        #expect(timeline[1].remainingSeconds == 300)
    }

    @Test func timelineFollowsAutoLoopUpToUnattendedLimit() {
        let (running, _) = reduce(idle, .start, at: 0, settings: looping)
        let timeline = FocusTimerEngine.timeline(from: running, now: t0, settings: looping)
        let limit = EngineSettings.defaultMaxUnattendedCycles
        // 每个番茄工作 + 休息两段，最后停在空闲的工作阶段
        #expect(timeline.count == limit * 2 + 1)
        #expect(timeline.dropLast().allSatisfy { $0.isRunning })
        #expect(timeline.last?.status == .idle)
        #expect(timeline.last?.phase == .work)
        for (previous, next) in zip(timeline, timeline.dropFirst()) {
            #expect(next.validFrom == previous.endDate)
            #expect(next.phaseStart == previous.endDate)
        }
    }

    @Test func pausedTimelineIsSingleStaticSegment() {
        let (running, _) = reduce(idle, .start, at: 0, settings: looping)
        let (paused, _) = reduce(running, .pause, at: 100, settings: looping)
        let timeline = FocusTimerEngine.timeline(from: paused, now: t0.addingTimeInterval(500), settings: looping)
        #expect(timeline.count == 1)
        #expect(timeline[0].isPaused)
        #expect(timeline[0].remaining(at: t0.addingTimeInterval(9_999)) == 1400)
        #expect(timeline[0].phaseStart == t0)
    }

    @Test func currentDisplayPicksSegmentInEffect() {
        let (running, _) = reduce(idle, .start, at: 0, settings: looping)
        let timeline = FocusTimerEngine.timeline(from: running, now: t0, settings: looping)
        #expect(TimerDisplay.current(in: timeline, at: t0.addingTimeInterval(10))?.phase == .work)
        #expect(TimerDisplay.current(in: timeline, at: t0.addingTimeInterval(1600))?.phase == .rest)
        #expect(TimerDisplay.current(in: timeline, at: t0.addingTimeInterval(1800))?.phase == .work)
        #expect(TimerDisplay.current(in: [], at: t0) == nil)
    }

    @Test func displayRangeAccountsForPauses() {
        let (running, _) = reduce(idle, .start, at: 0)
        let (paused, _) = reduce(running, .pause, at: 100)
        let (resumed, _) = reduce(paused, .resume, at: 400)
        let display = TimerDisplay(session: resumed, at: t0.addingTimeInterval(400))
        // 暂停 300 秒后结束时刻后移，倒计时区间整体后移，进度仍从暂停前的位置继续
        #expect(display.timerRange.upperBound == t0.addingTimeInterval(1800))
        #expect(display.timerRange.lowerBound == t0.addingTimeInterval(300))
        #expect(abs(display.progress(at: t0.addingTimeInterval(400)) - 100.0 / 1500.0) < 0.0001)
        #expect(display.remainingText(at: t0.addingTimeInterval(400)) == "23:20")
    }

    // MARK: - 预设

    @Test func selectIsIgnoredWhileRunningOrPaused() {
        let other = SessionConfig(presetID: UUID(), presetName: "短冲刺", workSeconds: 900, restSeconds: 180)
        let (running, _) = reduce(idle, .start, at: 0)
        #expect(reduce(running, .select(other), at: 10).0 == running)

        let (paused, _) = reduce(running, .pause, at: 10)
        #expect(reduce(paused, .select(other), at: 20).0 == paused)
    }

    @Test func selectingOtherPresetResetsToWork() {
        let other = SessionConfig(presetID: UUID(), presetName: "短冲刺", workSeconds: 900, restSeconds: 180)
        let (state, effects) = reduce(.idle(phase: .rest, config: config), .select(other), at: 0)
        #expect(state == .idle(phase: .work, config: other))
        #expect(effects.contains(.haptic(.presetSelected)))
    }

    @Test func editedSamePresetKeepsPhaseSilently() {
        var edited = config
        edited.restSeconds = 600
        let (state, effects) = reduce(.idle(phase: .rest, config: config), .select(edited), at: 0)
        #expect(state == .idle(phase: .rest, config: edited))
        #expect(!effects.contains(.haptic(.presetSelected)))
    }

    // MARK: - 快照

    @Test func sessionRoundTripsThroughCodable() throws {
        let (running, _) = reduce(idle, .start, at: 0)
        let (paused, _) = reduce(running, .pause, at: 30)
        for state in [idle, running, paused] {
            let data = try JSONEncoder().encode(state)
            let decoded = try JSONDecoder().decode(ActiveSession.self, from: data)
            #expect(decoded == state)
        }
    }
}
