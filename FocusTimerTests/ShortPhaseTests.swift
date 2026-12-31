//
//  ShortPhaseTests.swift
//  FocusTimerTests
//
//  不足 1 分钟的阶段：不写专注记录、自动循环至少 10 分钟、提醒分批排、文字按秒
//

import Foundation
import Testing
import UserNotifications
@testable import FocusTimer

struct ShortPhaseTests {
    private let t0 = Date(timeIntervalSince1970: 1_790_589_600)
    private let looping = EngineSettings(autoLoop: true)

    private func config(_ work: Int, _ rest: Int) -> SessionConfig {
        SessionConfig(presetID: nil, presetName: "测试", workSeconds: work, restSeconds: rest)
    }

    private func start(_ config: SessionConfig, phase: Phase = .work, _ settings: EngineSettings) -> (ActiveSession, [Effect]) {
        FocusTimerEngine.reduce(.idle(phase: phase, config: config), .start, now: t0, settings: settings)
    }

    private func records(_ effects: [Effect]) -> [FocusRecordDraft] {
        effects.compactMap { if case .record(let draft) = $0 { draft } else { nil } }
    }

    private func scheduled(_ effects: [Effect]) -> [AlertSpec]? {
        effects.compactMap { if case .scheduleAlerts(let specs) = $0 { specs } else { nil } }.first
    }

    private func toppedUp(_ effects: [Effect]) -> [AlertSpec]? {
        effects.compactMap { if case .topUpAlerts(let specs) = $0 { specs } else { nil } }.first
    }

    // MARK: - 记录

    @Test(arguments: [(1, false), (59, false), (60, true), (61, true)])
    func onlyFocusOfAMinuteOrMoreIsRecorded(work: Int, recorded: Bool) {
        let manual = EngineSettings(autoLoop: false), (running, _) = start(config(work, 300), manual)
        let (done, completed) = FocusTimerEngine.reduce(running, .tick, now: t0.addingTimeInterval(Double(work)), settings: manual)
        #expect(records(completed).count == (recorded ? 1 : 0))
        // 不写记录，其他照旧：出声、进入休息
        #expect(done == .idle(phase: .rest, config: config(work, 300)) && completed.contains(.play(.phaseEnded(.work))))

        let (_, skipped) = FocusTimerEngine.reduce(running, .skip, now: t0.addingTimeInterval(0.9), settings: manual)
        #expect(records(skipped).count == (recorded ? 1 : 0))
    }

    // MARK: - 自动循环

    @Test(arguments: [(1500, 300, 4), (90, 60, 4), (90, 59, 5), (60, 60, 5), (30, 30, 10), (4, 6, 60), (5, 2, 86), (1, 1, 300), (1500, 30, 4)])
    func loopRunsAtLeastFourRoundsAndTenMinutes(work: Int, rest: Int, rounds: Int) {
        let config = config(work, rest)
        #expect(looping.unattendedCycleLimit(for: config) == rounds)
        // 过了很久才回来，也正好停在那一轮结束
        let (running, _) = start(config, looping), length = Double(rounds * (work + rest))
        let (last, _) = FocusTimerEngine.reduce(running, .reconcile, now: t0.addingTimeInterval(length - 0.5), settings: looping)
        #expect(last.isRunning && last.phase == .rest && last.endDate == t0.addingTimeInterval(length))
        let (state, effects) = FocusTimerEngine.reduce(running, .reconcile, now: t0.addingTimeInterval(length + 36_000), settings: looping)
        #expect(state == .idle(phase: .work, config: config))
        #expect(records(effects).count == (work < 60 ? 0 : rounds))
    }

    @Test func plannedPhasesAreCapped() throws {
        let (running, effects) = start(config(1, 1), looping), chain = try #require(scheduled(effects))
        #expect(chain.count == FocusTimerEngine.maxPlannedPhases)
        #expect(chain.allSatisfy { $0.nextPhaseAutoStarts } && Set(chain.map(\.identifier)).count == chain.count)

        // 时间线省掉中间的，但仍以停下来的那一刻结尾
        let timeline = FocusTimerEngine.timeline(from: running, now: t0, settings: looping)
        #expect(timeline.count == FocusTimerEngine.maxPlannedPhases + 2)
        #expect(timeline.dropLast().allSatisfy { $0.isRunning })
        #expect(timeline.last?.isIdle == true && timeline.last?.validFrom == t0.addingTimeInterval(600))
    }

    /// 逐段走完整个循环：任何时候都还有提醒排着，补的都是没排过的，最后一条正好是结束
    @Test(arguments: [(1, 1), (4, 6), (10, 11), (10, 12), (11, 10), (15, 15), (59, 59)], [Phase.work, .rest])
    func alertsNeverRunOut(lengths: (Int, Int), first: Phase) throws {
        let config = config(lengths.0, lengths.1), (running, effects) = start(config, phase: first, looping)
        var state = running, pending = try #require(scheduled(effects)), topUps = 0, phases = 0
        while state.isRunning {
            let end = try #require(state.endDate)
            #expect(pending.first?.fireDate == end && pending.first?.endingPhase == state.phase)
            pending.removeFirst()
            let (next, effects) = FocusTimerEngine.reduce(state, .tick, now: end, settings: looping)
            #expect(scheduled(effects) == nil)
            if let chain = toppedUp(effects) {
                topUps += 1
                let known = Set(pending.map(\.identifier))
                // 已排的都还在链里，不会留下多余的
                #expect(known.isSubset(of: chain.map(\.identifier)))
                pending += chain.filter { !known.contains($0.identifier) }
            }
            #expect(pending.count <= FocusTimerEngine.maxPlannedPhases)
            state = next
            phases += 1
        }
        #expect(pending.isEmpty)
        // 一次排得下就不补，补也不是每段都补
        #expect(topUps <= phases / (FocusTimerEngine.topUpInterval * 2))
        #expect((topUps == 0) == (phases < FocusTimerEngine.maxPlannedPhases))
    }

    /// 从后台回来时一次跨过好几轮，也要补
    @Test func returningAfterManyRoundsTopsUp() throws {
        let (running, _) = start(config(4, 6), looping)
        let (state, effects) = FocusTimerEngine.reduce(running, .reconcile, now: t0.addingTimeInterval(293), settings: looping)
        let chain = try #require(toppedUp(effects))
        #expect(chain.first?.fireDate == state.endDate && chain.count == FocusTimerEngine.maxPlannedPhases)
        let muted = EngineSettings(autoLoop: true, alertsEnabled: false)
        #expect(toppedUp(FocusTimerEngine.reduce(running, .reconcile, now: t0.addingTimeInterval(293), settings: muted).1) == nil)
    }

    // MARK: - 文字

    /// 不管界面语言，只看写出来的数字
    @Test(arguments: [(1, ["1"]), (30, ["30"]), (60, ["1"]), (90, ["1", "30"]), (65, ["1", "05"]), (1500, ["25"])])
    func plannedLengthsNeverShowZeroMinutes(seconds: Int, numbers: [String]) {
        #expect(DurationText.planned(seconds).split { !$0.isNumber }.map(String.init) == numbers)
        #expect(DurationText.spoken(seconds).first != "0")
    }

    /// 90 秒不能写成 1 分钟
    @Test func alertBodiesNameTheExactLength() {
        for (phase, seconds) in [(Phase.work, 4), (.rest, 90), (.work, 90), (.rest, 59)] {
            let spec = AlertSpec(identifier: "", fireDate: t0, endingPhase: phase, nextPhaseAutoStarts: true, nextPhaseSeconds: seconds, presetName: "")
            #expect(NotificationService.body(for: spec).contains(DurationText.planned(seconds)))
        }
    }

    @Test func presetDescriptionsLeaveOutZeroMinutes() {
        let preset = TimerPreset(name: "呼吸", workSeconds: 4, restSeconds: 90, order: 100)
        #expect(preset.focusDescription.split { !$0.isNumber } == ["4"] && preset.breakDescription.split { !$0.isNumber } == ["1", "30"])
        #expect(preset.displayText == "0:04+1:30")
    }

    // MARK: - 前台横幅

    @Test func shortPhasesShowNoBannerWhileTheAppIsActive() {
        func options(short: Bool, active: Bool) -> UNNotificationPresentationOptions {
            NotificationService.presentation(isPhaseAlert: true, isShort: short, isAppActive: active)
        }
        #expect(options(short: true, active: true) == [])
        // 1 分钟以上照旧；App 不在最前面时都有横幅和声音
        #expect(options(short: false, active: true) == [.banner, .list])
        #expect(options(short: true, active: false) == [.banner, .list, .sound])
        #expect(options(short: false, active: false) == [.banner, .list, .sound])
        #expect(NotificationService.presentation(isPhaseAlert: false, isShort: true, isAppActive: true) == [.banner, .list, .sound])
    }

    @Test func alertsKnowWhichPhaseWasShort() throws {
        let chain = try #require(scheduled(start(config(1500, 30), looping).1))
        #expect(chain.prefix(4).map(\.isEndingPhaseShort) == [false, true, false, true])
        #expect(try #require(scheduled(start(config(60, 60), looping).1)).allSatisfy { !$0.isEndingPhaseShort })
    }
}
