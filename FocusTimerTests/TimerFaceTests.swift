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

    private func makeStore() -> TimerStore {
        TimerStore(snapshots: SessionSnapshotStore(defaults: UserDefaults(suiteName: "FocusTimerTests.\(UUID().uuidString)")!),
                   alerts: FakeAlerts(), feedback: FakeFeedback(), recorder: FakeRecorder(),
                   initialConfig: SessionConfig(presetID: UUID(), presetName: "经典", workSeconds: 1500, restSeconds: 300),
                   schedulesDeadline: false, settings: { EngineSettings(autoLoop: false) })
    }

    /// 等观察回调在主线程上跑完
    private func settle(_ director: GimbalDirector, after revision: Int) async {
        for _ in 0..<200 where director.revision == revision { try? await Task.sleep(for: .milliseconds(5)) }
    }

    @Test func directorFollowsTheStore() async {
        let store = makeStore(), director = GimbalDirector(store: store)
        director.start { 2 }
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
        director.start { 1 }
        let before = director.frame(at: CACurrentMediaTime(), reduceMotion: false)
        director.start { 1 }
        #expect(director.frame(at: CACurrentMediaTime(), reduceMotion: false) == before)
    }

    @Test func directorIsReleasedWithTheView() {
        let store = makeStore()
        weak var released: GimbalDirector?
        do {
            let director = GimbalDirector(store: store)
            director.start { 0 }
            released = director
        }
        #expect(released == nil)
    }
}
