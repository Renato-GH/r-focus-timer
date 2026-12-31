//
//  TimerStoreTests.swift
//  FocusTimerTests
//
//  TimerStore：副作用执行、进程被杀后恢复、预设编辑不影响运行中会话、闹钟按钮幂等、入库
//

import Foundation
import SwiftData
import Testing
@testable import FocusTimer

// MARK: - 测试替身

final class FakeAlerts: AlertScheduling {
    enum Call: Equatable {
        case replace([AlertSpec])
        case topUp([AlertSpec])
        case cancel
        case stop(String)
    }
    var calls: [Call] = []

    func replace(with specs: [AlertSpec], style: AlertStyle) { calls.append(.replace(specs)) }
    func topUp(with specs: [AlertSpec]) { calls.append(.topUp(specs)) }
    func cancelAll() { calls.append(.cancel) }
    func stopAlarm(id: String) { calls.append(.stop(id)) }
}

final class FakeFeedback: FeedbackPlaying {
    var sounds: [SoundCue] = []
    var haptics: [HapticCue] = []

    func play(_ cue: SoundCue) { sounds.append(cue) }
    func haptic(_ cue: HapticCue) { haptics.append(cue) }
}

final class FakeRecorder: FocusRecording {
    var drafts: [FocusRecordDraft] = []

    func insert(_ draft: FocusRecordDraft) { drafts.append(draft) }
}

final class FakeLiveActivities: LiveActivityDriving {
    var syncs: [[TimerDisplay]] = []

    func sync(_ timeline: [TimerDisplay], settings: EngineSettings) { syncs.append(timeline) }
}

/// 只放在内存里的 UserDefaults：测试不在磁盘上留下设置文件
///（removePersistentDomain 只清空内容，空的 plist 还会留着）
nonisolated final class MemoryDefaults: UserDefaults, @unchecked Sendable {
    private var values: [String: Any] = [:]

    convenience init() {
        self.init(suiteName: nil)!
    }

    override func object(forKey key: String) -> Any? { values[key] }
    override func set(_ value: Any?, forKey key: String) { values[key] = value }
    override func data(forKey key: String) -> Data? { values[key] as? Data }
    override func stringArray(forKey key: String) -> [String]? { values[key] as? [String] }
}

/// 可手动拨动的时钟
final class TestClock {
    var now: Date
    init(_ now: Date) { self.now = now }
    func advance(_ seconds: TimeInterval) { now = now.addingTimeInterval(seconds) }
}

// MARK: - 测试

struct TimerStoreTests {
    let t0 = Date(timeIntervalSince1970: 1_790_589_600)
    let config = SessionConfig(presetID: UUID(), presetName: "经典", workSeconds: 1500, restSeconds: 300)
    let defaults = MemoryDefaults()

    private func makeStore(
        clock: TestClock,
        alerts: FakeAlerts = FakeAlerts(),
        feedback: FakeFeedback = FakeFeedback(),
        recorder: FocusRecording = FakeRecorder(),
        liveActivities: LiveActivityDriving = NoLiveActivities(),
        autoLoop: Bool = false,
        latestConfig: @escaping (SessionConfig) -> SessionConfig = { $0 }
    ) -> TimerStore {
        TimerStore(
            snapshots: SessionSnapshotStore(defaults: defaults),
            alerts: alerts,
            feedback: feedback,
            recorder: recorder,
            liveActivities: liveActivities,
            initialConfig: config,
            schedulesDeadline: false,
            now: { clock.now },
            settings: { EngineSettings(autoLoop: autoLoop) },
            latestConfig: latestConfig
        )
    }

    @Test func freshStoreStartsIdleWithInitialConfig() {
        let store = makeStore(clock: TestClock(t0))
        #expect(store.session == .idle(phase: .work, config: config))
    }

    @Test func effectsReachDependenciesInOrder() {
        let clock = TestClock(t0)
        let alerts = FakeAlerts()
        let feedback = FakeFeedback()
        let store = makeStore(clock: clock, alerts: alerts, feedback: feedback)

        store.send(.start)
        clock.advance(1)
        store.send(.pause)

        #expect(alerts.calls.count == 2)
        if case .replace(let specs) = alerts.calls.first {
            #expect(specs.map { $0.fireDate } == [t0.addingTimeInterval(1500)])
        } else {
            Issue.record("第一步应为排提醒")
        }
        #expect(alerts.calls.last == .cancel)
        #expect(feedback.sounds == [.start, .pause])
        #expect(feedback.haptics == [.started, .paused])
    }

    @Test func restoresAfterProcessKillAndRecordsMissedPhase() {
        let clock = TestClock(t0)
        let firstRecorder = FakeRecorder()
        let first = makeStore(clock: clock, recorder: firstRecorder)
        first.send(.start)

        // 进程被杀，30 分钟后重新启动：新实例从快照恢复并在初始化时对账
        clock.advance(30 * 60)
        let recorder = FakeRecorder()
        let feedback = FakeFeedback()
        let second = makeStore(clock: clock, feedback: feedback, recorder: recorder)

        #expect(firstRecorder.drafts.isEmpty)
        #expect(recorder.drafts.count == 1)
        #expect(recorder.drafts.first?.outcome == .completed)
        #expect(recorder.drafts.first?.startDate == t0)
        #expect(second.session == .idle(phase: .rest, config: config))
        // 对账不出声（系统已在真实时刻提醒过）
        #expect(feedback.sounds.isEmpty)
    }

    @Test func restoresRunningSessionWithoutDoubleRecording() {
        let clock = TestClock(t0)
        let first = makeStore(clock: clock)
        first.send(.start)

        clock.advance(10 * 60)
        let recorder = FakeRecorder()
        let second = makeStore(clock: clock, recorder: recorder)
        #expect(second.session == first.session)
        #expect(recorder.drafts.isEmpty)

        // 回前台多次对账，同一阶段只记一次
        clock.advance(20 * 60)
        second.send(.reconcile)
        second.send(.reconcile)
        #expect(recorder.drafts.count == 1)
    }

    @Test func editingOrDeletingPresetDoesNotAffectRunningSession() throws {
        let persistence = Persistence(inMemory: true)
        let context = persistence.container.mainContext
        let preset = TimerPreset(name: "自定义", workSeconds: 1200, restSeconds: 240, order: 10)
        context.insert(preset)
        try context.save()

        let clock = TestClock(t0)
        let store = makeStore(clock: clock)
        store.send(.select(preset.sessionConfig))
        store.send(.start)
        let running = store.session

        // 运行中编辑预设：会话只认开始时拷贝的配置
        preset.workSeconds = 60
        try context.save()
        store.send(.select(preset.sessionConfig))
        #expect(store.session == running)
        #expect(store.session.config.workSeconds == 1200)

        // 运行中删除预设：会话照常走完
        context.delete(preset)
        try context.save()
        clock.advance(1200)
        store.send(.tick)
        #expect(store.session.phase == .rest)
        #expect(store.session.config.presetName == "自定义")
    }

    @Test func presetEditedWhileRunningAppliesWhenSessionReturnsToIdle() throws {
        let persistence = Persistence(inMemory: true)
        let context = persistence.container.mainContext
        let preset = TimerPreset(name: "自定义", workSeconds: 1200, restSeconds: 240, order: 10)
        context.insert(preset)
        try context.save()

        let clock = TestClock(t0)
        let store = makeStore(clock: clock) { config in
            PresetService(context: context).currentConfig(for: config.presetID)
        }
        store.send(.select(preset.sessionConfig))
        store.send(.start)

        // 运行中改时长：本阶段不受影响，结束回到空闲后换成新时长，阶段不变
        preset.workSeconds = 1800
        try context.save()
        clock.advance(1200)
        store.send(.tick)
        #expect(store.session == .idle(phase: .rest, config: preset.sessionConfig))
    }

    @Test func presetDeletedWhileRunningFallsBackToFirstPresetWhenIdle() throws {
        let persistence = Persistence(inMemory: true)
        let context = persistence.container.mainContext
        let preset = TimerPreset(name: "自定义", workSeconds: 1200, restSeconds: 240, order: 10)
        context.insert(preset)
        try context.save()

        let clock = TestClock(t0)
        let store = makeStore(clock: clock) { config in
            PresetService(context: context).currentConfig(for: config.presetID)
        }
        store.send(.select(preset.sessionConfig))
        store.send(.start)

        context.delete(preset)
        try context.save()
        clock.advance(600)
        store.send(.skip)
        #expect(store.session.isIdle)
        #expect(store.session.config == persistence.firstPresetConfig())
    }

    @Test func presetNamesAreTrimmedAndBlankNamesRejected() throws {
        let persistence = Persistence(inMemory: true)
        let context = persistence.container.mainContext
        let service = PresetService(context: context)
        let before = try context.fetchCount(FetchDescriptor<TimerPreset>())

        service.add(name: "   ", workSeconds: 600, restSeconds: 60)
        #expect(try context.fetchCount(FetchDescriptor<TimerPreset>()) == before)

        service.add(name: "  阅读 ", workSeconds: 600, restSeconds: 60)
        let added = try context.fetch(FetchDescriptor<TimerPreset>()).first { !$0.isBuiltIn }
        #expect(added?.name == "阅读")

        if let added {
            service.update(added, name: " \n", workSeconds: 900, restSeconds: 60)
            #expect(added.name == "阅读")
            #expect(added.workSeconds == 600)
        }
    }

    @Test func alarmNextPhaseIsIdempotent() {
        let clock = TestClock(t0)
        let alerts = FakeAlerts()
        let recorder = FakeRecorder()
        let store = makeStore(clock: clock, alerts: alerts, recorder: recorder)
        store.send(.start)

        // 闹钟到点后用户连点「开始下一阶段」
        clock.advance(1500)
        store.startNextPhase(fromAlarm: "alarm-1")
        let afterFirst = store.session
        clock.advance(2)
        store.startNextPhase(fromAlarm: "alarm-1")

        #expect(afterFirst == .running(phase: .rest, config: config, phaseStart: t0.addingTimeInterval(1500),
                                       endDate: t0.addingTimeInterval(1800), pauseCount: 0, unattendedCycles: 0))
        #expect(store.session == afterFirst)
        #expect(recorder.drafts.count == 1)
        // 每次点击都会停掉正在响的闹钟，但只排一次新提醒
        #expect(alerts.calls.filter { $0 == .stop("alarm-1") }.count == 2)
        #expect(alerts.calls.filter { if case .replace = $0 { true } else { false } }.count == 2)
    }

    @Test func swiftDataRecorderPersistsFocusRecord() throws {
        let persistence = Persistence(inMemory: true)
        let recorder = SwiftDataRecorder(container: persistence.container)
        let clock = TestClock(t0)
        let store = makeStore(clock: clock, recorder: recorder)

        store.send(.start)
        clock.advance(600)
        store.send(.skip)

        let records = try persistence.container.mainContext.fetch(FetchDescriptor<FocusRecord>())
        #expect(records.count == 1)
        #expect(records.first?.outcomeRaw == RecordOutcome.abandoned.rawValue)
        #expect(records.first?.phaseRaw == Phase.work.rawValue)
        #expect(records.first?.actualSeconds == 600)
    }

    @Test func deleteAllRecordsKeepsPresets() throws {
        let persistence = Persistence(inMemory: true)
        let context = persistence.container.mainContext
        let recorder = SwiftDataRecorder(container: persistence.container)
        let clock = TestClock(t0)
        let store = makeStore(clock: clock, recorder: recorder)
        store.send(.start)
        clock.advance(600)
        store.send(.skip)
        #expect(try context.fetchCount(FetchDescriptor<FocusRecord>()) == 1)

        RecordService(context: context).deleteAll()

        #expect(try context.fetchCount(FetchDescriptor<FocusRecord>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<TimerPreset>()) == TimerPreset.builtInPresets().count)
    }

    @Test func persistenceSeedsBuiltInPresetsOnce() throws {
        let persistence = Persistence(inMemory: true)
        let presets = try persistence.container.mainContext.fetch(FetchDescriptor<TimerPreset>())
        #expect(presets.count == TimerPreset.builtInPresets().count)
        #expect(presets.allSatisfy { $0.isBuiltIn })
        #expect(persistence.firstPresetConfig().presetName == String(localized: "Classic"))
        #expect(persistence.fallbackReason == nil)
    }

    /// 内置预设名跟随界面语言，自定义预设与内置同名时也原样显示
    @Test func builtInPresetNamesFollowInterfaceLanguage() throws {
        let classic = try #require(TimerPreset.builtInPresets().first)
        #expect(classic.displayName == String(localized: "Classic"))
        #expect(classic.sessionConfig.presetName == classic.displayName)

        let custom = TimerPreset(name: classic.name, workSeconds: 600, restSeconds: 60, order: 100)
        #expect(custom.displayName == classic.name)
    }

    // MARK: - 实时活动与小组件时间线

    @Test func stateChangesWriteTimelineAndSyncLiveActivities() {
        let clock = TestClock(t0)
        let live = FakeLiveActivities()
        let store = makeStore(clock: clock, liveActivities: live, autoLoop: true)
        // 启动时的对账也同步一次（清理进程外过期的实时活动）
        #expect(live.syncs.count == 1)
        #expect(live.syncs[0].first?.isIdle == true)

        store.send(.start)
        let snapshots = SessionSnapshotStore(defaults: defaults)
        let timeline = snapshots.loadTimeline()
        #expect(live.syncs.last == timeline)
        #expect(timeline.first?.isRunning == true)
        #expect(timeline.count == EngineSettings.defaultUnattendedCycles * 2 + 1)
        #expect(snapshots.display(at: t0.addingTimeInterval(1600))?.phase == .rest)

        clock.advance(60)
        store.send(.pause)
        #expect(live.syncs.last?.count == 1)
        #expect(live.syncs.last?.first?.isPaused == true)
        #expect(snapshots.loadTimeline().count == 1)
    }

    @Test func noOpEventDoesNotResync() {
        let clock = TestClock(t0)
        let live = FakeLiveActivities()
        let store = makeStore(clock: clock, liveActivities: live)
        store.send(.pause)
        store.send(.skip)
        #expect(live.syncs.count == 1)
    }

    // MARK: - Intent

    @Test func intentActionsDriveSession() {
        let clock = TestClock(t0)
        let store = makeStore(clock: clock)

        #expect(store.perform(.pause) == String(localized: "The timer isn’t running"))
        let duration = String(localized: "\(config.workSeconds / 60) minutes")
        #expect(store.perform(.start) == String(localized: "Starting \(Phase.work.displayName), \(duration)"))
        #expect(store.session.isRunning)
        #expect(store.perform(.start) == String(localized: "\(Phase.work.displayName) is already running"))

        clock.advance(60)
        #expect(store.perform(.pause) == String(localized: "\(Phase.work.displayName) paused"))
        #expect(store.session.isPaused)
        #expect(store.perform(.start) == String(localized: "Resuming \(Phase.work.displayName)"))
        #expect(store.session.isRunning)

        #expect(store.perform(.skip) == String(localized: "Skipped. Next phase: \(Phase.rest.displayName)"))
        #expect(store.session == .idle(phase: .rest, config: config))
        #expect(store.perform(.resume) == String(localized: "There’s no paused timer"))

        store.send(.start)
        #expect(store.perform(.reset) == String(localized: "Timer reset"))
        #expect(store.session == .idle(phase: .work, config: config))
    }

    @Test func intentStartReconcilesMissedPhasesFirst() {
        let clock = TestClock(t0)
        let recorder = FakeRecorder()
        let store = makeStore(clock: clock, recorder: recorder)
        store.send(.start)
        // 工作阶段在后台结束，Intent 触发时先补记，再开始休息
        clock.advance(1600)
        _ = store.perform(.start)
        #expect(recorder.drafts.count == 1)
        #expect(store.session.phase == .rest)
        #expect(store.session.isRunning)
    }
}
