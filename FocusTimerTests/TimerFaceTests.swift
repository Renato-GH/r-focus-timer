//
//  TimerFaceTests.swift
//  FocusTimerTests
//
//  计时界面：设置项、当天完成次数、TimerStore 的变化能传到三环画面
//

import Foundation
import QuartzCore
import SwiftData
import Testing
@testable import FocusTimer

@Suite(.serialized)
struct TimerFaceTests {
    // MARK: - 设置项

    @Test func facesHaveStableRawValuesAndNames() {
        #expect(TimerFace.allCases.map(\.rawValue) == ["ring", "gimbal"])
        #expect(Set(TimerFace.allCases.map(\.displayName)).count == TimerFace.allCases.count)
        #expect(TimerFace(rawValue: "unknown") == nil)
    }

    @Test func faceIsSavedAndResetsToRing() {
        let settings = AppSettingsManager.shared
        let saved = (settings.soundEnabled, settings.alertEnabled, settings.vibrationEnabled, settings.soundType, settings.alertStyle,
                     settings.autoLoop, settings.showSeconds, settings.theme, settings.timerFace)
        defer {
            (settings.soundEnabled, settings.alertEnabled, settings.vibrationEnabled, settings.soundType, settings.alertStyle,
             settings.autoLoop, settings.showSeconds, settings.theme, settings.timerFace) = saved
        }
        settings.timerFace = .gimbal
        #expect(UserDefaults.standard.string(forKey: "ui.timerFace") == "gimbal")
        settings.resetToDefaults()
        #expect(settings.timerFace == .ring)
        #expect(UserDefaults.standard.string(forKey: "ui.timerFace") == "ring")
    }

    // MARK: - 当天完成次数

    @Test func countsOnlyTodaysCompletedFocus() throws {
        let persistence = Persistence(inMemory: true)
        let context = persistence.container.mainContext
        let calendar = Calendar.current
        let noon = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_790_589_600)).addingTimeInterval(12 * 3600)
        func add(_ outcome: RecordOutcome, at start: Date) {
            context.insert(FocusRecord(draft: FocusRecordDraft(phase: .work, outcome: outcome, startDate: start, endDate: start.addingTimeInterval(1500),
                                                               plannedSeconds: 1500, actualSeconds: 1500, pauseCount: 0, presetName: "经典")))
        }
        add(.completed, at: noon)
        add(.completed, at: noon.addingTimeInterval(3600))
        add(.abandoned, at: noon.addingTimeInterval(7200))
        // 前一天 23:50 开始、当天才结束的，和统计页一样算前一天
        add(.completed, at: calendar.startOfDay(for: noon).addingTimeInterval(-600))
        add(.completed, at: noon.addingTimeInterval(24 * 3600))
        try context.save()

        let service = RecordService(context: context)
        #expect(service.completedFocusCount(on: noon, calendar: calendar) == 2)
        service.deleteAll()
        #expect(service.completedFocusCount(on: noon, calendar: calendar) == 0)
    }

    // MARK: - 状态变化传到画面

    private func makeStore(recorder: FakeRecorder = FakeRecorder(), alerts: FakeAlerts = FakeAlerts(), autoLoop: Bool = false,
                           now: @escaping () -> Date = { Date() }) -> TimerStore {
        TimerStore(snapshots: SessionSnapshotStore(defaults: UserDefaults(suiteName: "FocusTimerTests.\(UUID().uuidString)")!),
                   alerts: alerts, feedback: FakeFeedback(), recorder: recorder,
                   initialConfig: SessionConfig(presetID: UUID(), presetName: "经典", workSeconds: 1500, restSeconds: 300),
                   schedulesDeadline: false, now: now, settings: { EngineSettings(autoLoop: autoLoop) })
    }

    /// 等观察回调在主线程上跑完
    private func settle(_ director: GimbalDirector, after revision: Int) async {
        for _ in 0..<200 where director.revision == revision { try? await Task.sleep(for: .milliseconds(5)) }
    }

    @Test func directorFollowsTheStore() async {
        let store = makeStore(), director = GimbalDirector(store: store)
        director.start { _ in 2 }
        let idle = director.frame(at: CACurrentMediaTime(), reduceMotion: false)
        #expect(!director.isMoving(at: CACurrentMediaTime() + 1))
        #expect(abs(idle.roundBead - 180) < 1e-9)

        var revision = director.revision
        store.send(.start)
        await settle(director, after: revision)
        #expect(director.revision > revision)
        #expect(director.isMoving(at: CACurrentMediaTime() + 100))
        // 12 点的齿亮起
        #expect(director.frame(at: CACurrentMediaTime() + 1, reduceMotion: false).teeth[0].to == .focusElapsed)

        revision = director.revision
        store.send(.pause)
        await settle(director, after: revision)
        #expect(director.isMoving(at: CACurrentMediaTime()))
        #expect(!director.isMoving(at: CACurrentMediaTime() + 3))
    }

    /// 视图反复出现（切标签页）不会重复登记，也不改画面
    @Test func startingAgainChangesNothing() {
        let director = GimbalDirector(store: makeStore())
        director.start { _ in 1 }
        let before = director.frame(at: CACurrentMediaTime(), reduceMotion: false)
        director.start { _ in 1 }
        #expect(director.frame(at: CACurrentMediaTime(), reduceMotion: false) == before)
    }

    /// 计时中重开窗口：按这一段开始的那天数，跨过零点也不归零
    @Test func runningSessionCountsTheDayItStarted() {
        let store = makeStore(), director = GimbalDirector(store: store)
        store.send(.start)
        var asked: [Date] = []
        director.start { asked.append($0); return 3 }
        #expect(asked == [store.session.phaseStart])
        #expect(abs(director.frame(at: CACurrentMediaTime(), reduceMotion: false).roundBead - 270) < 0.01)
    }

    /// 从后台回来、App 还没对账：画面已经是当前阶段，但状态和记录一样都不动
    @Test(arguments: [false, true])
    func returningShowsTheCurrentPhaseWithoutTouchingTheStore(autoLoop: Bool) async {
        // 1510 秒前开始的专注，10 秒前已经到点
        var clock = Date.now.addingTimeInterval(-1510)
        let recorder = FakeRecorder(), store = makeStore(recorder: recorder, autoLoop: autoLoop, now: { clock })
        store.send(.start)
        clock = .now
        let before = store.session, director = GimbalDirector(store: store)
        director.start { _ in 1 + recorder.drafts.count }
        director.willReturn()
        let shown = director.frame(at: CACurrentMediaTime() + 1, reduceMotion: false)
        #expect(shown.teeth[10].to == .focusPlanned && shown.teeth[0].to == (autoLoop ? .restElapsed : .focusPlanned))
        #expect(store.session == before && recorder.drafts.isEmpty)

        // 真正对账后还是同一个画面，珍珠也不会多走一轮
        let time = CACurrentMediaTime() + 1, revision = director.revision
        let expected = director.frame(at: time, reduceMotion: false)
        store.send(.reconcile)
        await settle(director, after: revision)
        #expect(director.revision > revision && recorder.drafts.count == 1)
        let now = director.frame(at: time, reduceMotion: false)
        #expect(now.teeth == expected.teeth && abs(now.roundBead - expected.roundBead) < 0.01)
    }

    @Test func directorIsReleasedWithTheView() {
        let store = makeStore()
        weak var released: GimbalDirector?
        do {
            let director = GimbalDirector(store: store)
            director.start { _ in 0 }
            released = director
        }
        #expect(released == nil)
    }
}
